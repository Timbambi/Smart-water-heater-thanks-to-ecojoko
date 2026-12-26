/* ============================================================
   watchdog_c3 — external watchdog of the hot water tank (ESP32-C3)
   ============================================================
   IMPORTANT: this file must be in ITS OWN FOLDER (watchdog_c3/watchdog_c3.ino).
   The Arduino IDE compiles all the .ino files of a folder together: next to
   EN_esp32_ballon_ecojoko.ino it would be mixed with the main program.

   Role: sound a buzzer when heating is compromised, without depending on the main program.
   This program uses no Wi-Fi, no files, no network and no blocking delay(): the loop runs
   continuously and a hardware watchdog restarts the C3 if it ever freezes.

   Wiring (3.3 V everywhere; the C3 is powered by the main ESP32):
     Main ESP32 VIN  ---- 5V of the C3
     Main ESP32 GND  ---- GND of the C3
     HB pin  of the main ESP32 (Settings) ---- GPIO4 of the C3 (PIN_HB_IN)   heartbeat
     ERR pin of the main ESP32 (Settings) ---- GPIO3 of the C3 (PIN_ERR_IN)  alarm
     GPIO20 (PIN_BUZZER) ---- PASSIVE buzzer, other terminal of the buzzer to GND. The C3 generates the tones itself (LEDC).
                     Piezo buzzer: direct. Magnetic buzzer (coil, > ~10 mA): NPN transistor + resistor + diode.
     GPIO7 (PIN_ACK)   ---- on/off button, other terminal of the button to GND
     TX pin (Settings) of the main ESP32 ---- GPIO1 of the C3 (PIN_MUTE_RX)   one-way serial link: silences the alarm

   The C3 sounds in two cases:
     1. No heartbeat for HB_TIMEOUT_MS: the main program is frozen, crashing in a loop or missing.
        Sound: low 800 Hz / high 4100 Hz alternating (x2), pause.
     2. ERR stays at 1 for more than ERR_CONFIRM_MS: the main program has detected and confirmed a problem
        that compromises heating (Shelly unreachable, inconsistent relay, etc.). Sound: 4100 Hz / 3200 Hz siren, pause.
        The delay before ERR is raised is set on the web page (Settings > Watchdog).

   ACK button (on/off switch or push button):
     - ANY change of position (on->off or off->on), with or without an alarm, silences the ringing for
       ACK_SNOOZE_MS (24 h) and makes a short beep (3200 Hz) as confirmation.
     - This silence is unconditional: it continues even if the problem disappears, or if ANOTHER problem appears.
     - Each new change of position starts the 24 h again from zero.
     - It can only end in two ways: the 24 h have elapsed, or the C3 restarts (power cut, internal watchdog).

   Silence requested by the main ESP32 (quiet window or "Disable for X h" button of the web page):
     the main ESP32 sends frames "$M<minutes>*<XX>" on GPIO1 (9600 baud, XX = XOR of the characters between $ and *, in hex).
     The C3 counts the silence itself with millis(): it needs neither the time nor the main ESP32 to know when it ends.
     Even if the main ESP32 freezes during the silence, the C3 stays quiet until it expires, then sounds if the problem lasts.
     Ceiling MUTE_MAX_MIN (a larger frame is brought down to this ceiling). An invalid frame is ignored.
     "$M0*.." cancels the silence: the main ESP32 sends it during overheating, a buzzer test or when the ringing is turned back on.
     If the wire is cut or missing, the C3 receives nothing: the alarm sounds normally (safe default).
     The ACK button of the C3 stays independent and has priority (it works even without the link).

   Power cuts are not handled: the C3 is powered by the main ESP32, so no power = no tank either. */

#include <Arduino.h>
#include <esp_task_wdt.h>

/* ---------- Pins (ESP32-C3 SuperMini: avoid GPIO 2, 8, 9 = boot; 18, 19 = USB; 21 = serial TX; 20 = serial RX, free here because the serial port goes through USB) ---------- */
constexpr uint8_t PIN_HB_IN  = 4;    // C3 GPIO4  <- HB  of the main ESP32
constexpr uint8_t PIN_ERR_IN = 3;    // C3 GPIO3  <- ERR of the main ESP32
constexpr uint8_t PIN_BUZZER = 20;   // C3 GPIO20 -> passive buzzer (other terminal to GND)
constexpr uint8_t PIN_ACK    = 7;    // C3 GPIO7  <- on/off button (other terminal to GND)
constexpr uint8_t PIN_MUTE_RX = 1;   // C3 GPIO1  <- TX of the main ESP32 (silence frames, one way)

/* ---------- Buzzer tones (Hz), chosen for the frequencies at which your buzzer sounds best ---------- */
constexpr uint32_t FREQ_HIGH = 4100;
constexpr uint32_t FREQ_MID  = 3200;
constexpr uint32_t FREQ_LOW  = 800;

/* ---------- Delays ---------- */
constexpr uint32_t HB_TIMEOUT_MS      = 10UL * 60UL * 1000UL; // no heartbeat for 10 min -> alarm
constexpr uint32_t HB_MIN_STABLE_MS   = 300;                  // an edge is only valid if the previous level lasted >= 300 ms
constexpr uint32_t ERR_CONFIRM_MS     = 3000;                 // ERR must stay at 1 for 3 s (filters out interference)
constexpr uint32_t ACK_SNOOZE_MS = 24UL * 60UL * 60UL * 1000UL; // 24 hours
constexpr uint32_t ACK_DEBOUNCE_MS    = 60;
constexpr uint32_t BEEP_SHORT_MS      = 250;
constexpr uint32_t WDT_TIMEOUT_S      = 8;                    // hardware watchdog of the C3 itself
constexpr uint32_t MUTE_BAUD          = 9600;                 // serial silence link (must be identical on the main ESP32 side)
constexpr uint32_t MUTE_MAX_MIN       = 720;                  // ceiling of a silence requested by the main ESP32: 12 h
constexpr uint8_t  MUTE_RX_MAX_BYTES  = 32;                   // bytes read at most on each pass of loop()

#define C3_DEBUG 0  // 1 = messages on the serial port (only useful when connected to a computer)
#if C3_DEBUG
  #define DBG(...) Serial.printf(__VA_ARGS__)
#else
  #define DBG(...) do {} while (0)
#endif

enum : uint8_t { CAUSE_HB = 1, CAUSE_ERR = 2 };

/* ---------- State ---------- */
static bool     hbLast        = false;
static uint32_t hbChangeMs    = 0;   // last raw level change of HB
static uint32_t hbValidMs     = 0;   // last valid edge
static uint32_t errHighSince  = 0;   // 0 = ERR low
static bool     snoozed       = false;   // ringing silenced for 24 h by the button (all causes)
static uint32_t snoozeStartMs = 0;
static bool     ackRaw        = false, ackStable = false;
static uint32_t ackChangeMs   = 0;
static uint32_t beepUntilMs   = 0;
static uint8_t  lastMask      = 0;
static uint32_t curFreq       = 0;   // tone currently emitted (0 = silence)
static uint32_t muteStartMs   = 0;   // silence requested by the main ESP32: start ...
static uint32_t muteDurMs     = 0;   // ... and duration (0 = no silence)
static char     rxBuf[16];
static uint8_t  rxLen         = 0;
static bool     rxInFrame     = false;

// Short beep in progress? (beepUntilMs == 0: none; comparison safe against millis() overflow)
static bool shortBeepOn(uint32_t now) {
  if (beepUntilMs == 0) return false;
  if ((int32_t)(beepUntilMs - now) > 0) return true;
  beepUntilMs = 0;
  return false;
}
static void startShortBeep(uint32_t now) {
  beepUntilMs = now + BEEP_SHORT_MS;
  if (beepUntilMs == 0) beepUntilMs = 1;
}

// Tone wanted for the causes (t = ms since the start of the alarm); 0 = silence.
static uint32_t patternFreq(uint32_t t, uint8_t mask) {
  if (mask & CAUSE_HB) {            // low / high / low / high (250 ms each), then pause: main program silent
    uint32_t p = t % 2400;
    if (p >= 1000) return 0;
    return ((p / 250) % 2 == 0) ? FREQ_LOW : FREQ_HIGH;
  }
  uint32_t p = t % 1200;            // high / medium siren (300 ms each), then pause: problem reported by the main ESP32
  if (p >= 600) return 0;
  return ((p / 300) % 2 == 0) ? FREQ_HIGH : FREQ_MID;
}

// LEDC output (compatible with Arduino-ESP32 2.x and 3.x boards). Only reconfigured if the tone changes.
#if ESP_ARDUINO_VERSION_MAJOR < 3
constexpr uint8_t BUZZER_LEDC_CH = 0;
#endif
static void buzzerBegin() {
#if ESP_ARDUINO_VERSION_MAJOR >= 3
  ledcAttach(PIN_BUZZER, FREQ_MID, 8);
  ledcWriteTone(PIN_BUZZER, 0);
#else
  ledcSetup(BUZZER_LEDC_CH, FREQ_MID, 8);
  ledcAttachPin(PIN_BUZZER, BUZZER_LEDC_CH);
  ledcWriteTone(BUZZER_LEDC_CH, 0);
#endif
}
static void buzzerTone(uint32_t freq) {
  if (freq == curFreq) return;
  curFreq = freq;
#if ESP_ARDUINO_VERSION_MAJOR >= 3
  ledcWriteTone(PIN_BUZZER, freq);   // 0 = off (duty cycle 0: no direct current in the buzzer)
#else
  ledcWriteTone(BUZZER_LEDC_CH, freq);
#endif
}

/* ---------- Silence requested by the main ESP32 (serial link, one way) ---------- */
static void applyMute(uint32_t minutes, uint32_t now) {
  if (minutes > MUTE_MAX_MIN) minutes = MUTE_MAX_MIN;   // ceiling
  if (minutes == 0) { muteDurMs = 0; DBG("[C3] silence cancelled\n"); return; }
  muteStartMs = now;
  muteDurMs = minutes * 60000UL;
  DBG("[C3] silence %lu min\n", (unsigned long)minutes);
}

// Silence in progress? Clears the state when it expires (avoids a false silence after millis() overflows, ~49 days).
static bool muteActive(uint32_t now) {
  if (muteDurMs == 0) return false;
  if ((uint32_t)(now - muteStartMs) < muteDurMs) return true;
  muteDurMs = 0;
  return false;
}

// Frame (without the '$' or the '\n'): M<minutes>*<XX>, XX = XOR of the characters before '*', 2 hex digits. Any error: ignored.
static void parseMuteFrame(const char *s, uint32_t now) {
  const char *star = strchr(s, '*');
  if (!star || s[0] != 'M' || star == s + 1 || (star - s) > 5) return;   // 'M' + 1 to 4 digits
  if (strlen(star + 1) != 2) return;
  uint8_t cs = 0;
  for (const char *p = s; p < star; p++) cs ^= (uint8_t)*p;
  const char hex[3] = { star[1], star[2], 0 };
  char *end = nullptr;
  const long v = strtol(hex, &end, 16);
  if (*end != 0 || v != (long)cs) return;
  uint32_t minutes = 0;
  for (const char *p = s + 1; p < star; p++) {
    if (*p < '0' || *p > '9') return;
    minutes = minutes * 10 + (uint32_t)(*p - '0');
  }
  applyMute(minutes, now);
}

static void muteRxByte(char c, uint32_t now) {
  if (c == '$') { rxLen = 0; rxInFrame = true; return; }           // start of frame: start again from zero
  if (!rxInFrame) return;
  if (c == '\n' || c == '\r') {
    rxInFrame = false;
    rxBuf[rxLen] = 0;
    parseMuteFrame(rxBuf, now);
    rxLen = 0;
    return;
  }
  if (rxLen >= sizeof(rxBuf) - 1) { rxInFrame = false; rxLen = 0; return; }   // too long: discarded
  rxBuf[rxLen++] = c;
}

static void serviceMuteRx(uint32_t now) {
  for (uint8_t i = 0; i < MUTE_RX_MAX_BYTES && Serial1.available() > 0; i++) muteRxByte((char)Serial1.read(), now);
}

static void setupWatchdog() {
#if ESP_ARDUINO_VERSION_MAJOR >= 3
  const esp_task_wdt_config_t cfg = { .timeout_ms = WDT_TIMEOUT_S * 1000, .idle_core_mask = 0, .trigger_panic = true };
  if (esp_task_wdt_reconfigure(&cfg) != ESP_OK) esp_task_wdt_init(&cfg);
#else
  esp_task_wdt_init(WDT_TIMEOUT_S, true);
#endif
  esp_task_wdt_add(NULL); // watches the loop() task: if it freezes, the C3 restarts
}

void setup() {
  buzzerBegin();
  pinMode(PIN_HB_IN, INPUT_PULLDOWN);   // floating line (main ESP32 in reset) = low level, never "alarm"
  pinMode(PIN_ERR_IN, INPUT_PULLDOWN);
  pinMode(PIN_ACK, INPUT_PULLUP);
  pinMode(PIN_MUTE_RX, INPUT_PULLUP);   // idle line = high level (idle state of a serial link)
  Serial1.begin(MUTE_BAUD, SERIAL_8N1, PIN_MUTE_RX, -1);   // receive only
#if C3_DEBUG
  Serial.begin(115200);
  Serial.setTxTimeoutMs(0); // never block if no computer is connected
#endif
  uint32_t now = millis();
  hbLast = digitalRead(PIN_HB_IN);
  hbChangeMs = hbValidMs = now;         // full grace period at startup (the main ESP32 takes ~30 s to start)
  ackRaw = ackStable = digitalRead(PIN_ACK);
  ackChangeMs = now;
  startShortBeep(now);                  // short self-test beep
  setupWatchdog();
  DBG("[C3] started\n");
}

void loop() {
  esp_task_wdt_reset();
  const uint32_t now = millis();

  /* --- HB: only edges preceded by a stable level count (rejects interference and ringing) --- */
  bool hb = digitalRead(PIN_HB_IN);
  if (hb != hbLast) {
    if ((uint32_t)(now - hbChangeMs) >= HB_MIN_STABLE_MS) hbValidMs = now;
    hbLast = hb;
    hbChangeMs = now;
  }
  const bool hbLost = (uint32_t)(now - hbValidMs) >= HB_TIMEOUT_MS;

  /* --- ERR: must stay at 1 for ERR_CONFIRM_MS --- */
  if (digitalRead(PIN_ERR_IN) == HIGH) { if (errHighSince == 0) errHighSince = now ? now : 1; }
  else errHighSince = 0;
  const bool errOn = errHighSince != 0 && (uint32_t)(now - errHighSince) >= ERR_CONFIRM_MS;

  const uint8_t mask = (hbLost ? CAUSE_HB : 0) | (errOn ? CAUSE_ERR : 0);
  if (mask != lastMask) { DBG("[C3] causes=%u\n", mask); }
  static uint32_t alarmStartMs = 0;
  if (mask != 0 && lastMask == 0) alarmStartMs = now;
  lastMask = mask;

  /* --- ACK button (push button or switch: any change of position counts) --- */
  bool a = digitalRead(PIN_ACK);
  if (a != ackRaw) { ackRaw = a; ackChangeMs = now; }
  if (ackRaw != ackStable && (uint32_t)(now - ackChangeMs) >= ACK_DEBOUNCE_MS) {
    ackStable = ackRaw;
    snoozed = true;                     // 24 h silence, with or without an alarm in progress
    snoozeStartMs = now;
    startShortBeep(now);                // beep = confirms that the silence is active
    DBG("[C3] 24h silence\n");
  }

  /* --- Button silence: only expires after ACK_SNOOZE_MS (neither the end of the problem nor a new problem cancels it) --- */
  if (snoozed && (uint32_t)(now - snoozeStartMs) >= ACK_SNOOZE_MS) snoozed = false;

  serviceMuteRx(now);
  const bool silenced = snoozed || muteActive(now);   // local ACK OR silence requested by the main ESP32
  uint32_t freq = (mask != 0 && !silenced) ? patternFreq(now - alarmStartMs, mask) : 0;
  if (freq == 0 && shortBeepOn(now)) freq = FREQ_MID;
  buzzerTone(freq);

  delay(2); // yields (FreeRTOS); the loop stays at ~400 Hz, plenty for 1 Hz signals
}
