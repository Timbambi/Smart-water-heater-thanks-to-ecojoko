<p align="center">
  <img src="doc/capt_1.png" alt="Web interface of the smart water heater" width="100%">
</p>

**🌐 Language: English | [Français](./ballon_eau_chaude_fr/README.md)**

# Smart Water Heater (ESP32 + Ecojoko + Shelly/Ogemray)

> [!CAUTION]
> ## ⚠️ SAFETY WARNING – MAINS VOLTAGE (230 V) AND HIGH POWER
>
> This project controls an electric water heater: **230 V mains voltage and a load of several kilowatts** (typically 2 to 3 kW, i.e. 10 to 15 A or more). Mistakes can cause **electrocution, fire, or death**.
>
> - **Always switch off the circuit at the breaker and verify the absence of voltage** before touching any wiring, relay, or contactor.
> - **Any work on the 230 V side must be carried out by a qualified electrician**, or by someone who fully understands and is legally allowed to do this work in their country. If in doubt, do not do it.
> - Make sure the relay (Shelly / Ogemray) is **rated for the load** (current, continuous duty, heat dissipation) and that the **wire gauge, terminals and protections** (circuit breaker, 30 mA residual-current device) are correct.
> - **Keep the low-voltage electronics (ESP32, C3, buzzer, wiring) strictly separated from mains parts**, in a closed, insulated enclosure with no exposed live conductors.
> - **Do not remove or bypass the water heater's own safety devices** (thermostat, thermal safety cut-out, pressure relief valve). Software is never a substitute for hardware safety.
> - The firmware can fail (network outage, bug, crash). The relay may stay on or off unexpectedly: **never rely on this system as the only safety barrier.**
> - This project is provided **as is, without any warranty**. You build, install and use it **at your own risk and under your own responsibility**. The author cannot be held liable for any damage, injury or loss.

Electric water heater controller driven by an ESP32, which optimises when heating is triggered based on:
- **solar surplus** (retrieved from **Ecojoko**'s internal API),
- **off-peak / peak hours** (Linky tariff),
- and **tariff logic** (off-peak vs peak profitability, demand forecast).

The power relay (**Shelly 1PM Gen3**, since replaced by an **Ogemray 25A** module compatible with the Shelly API) switches the water heater on and off, while the original day/night contactor stays permanently forced in the closed position. A second ESP32-C3 acts as an external **watchdog**, independent from the main system, with an alarm buzzer.

> *The firmware and documentation are available in both languages: French in [`ballon_eau_chaude_fr/`](./ballon_eau_chaude_fr) (main version), English in [`hot_water_tank_EN/`](./hot_water_tank_EN).*

---

## Repository structure

```
arduino-hot-water-tank/
├── README.md                                   English README (repository home page)
├── doc/
│   ├── capt_1.png                              Screenshot of the web interface (README banner)
│   ├── box/                                    Photos of the enclosure assembly
│   │   └── animation_montage/                  Assembly animations: videos and 3D page (FR + EN)
│   └── web/                                    Screenshots of the web interface, old interface in ancien_index/
├── stl/                                        3D-printable enclosure parts
│   ├── 1_esp/
│   │   ├── 1_esp.STL                           Single-ESP enclosure (body)
│   │   └── 1_esp_top.STL                       Single-ESP enclosure (top)
│   └── 2_esp/
│       ├── 2_esp.STL                           Dual-ESP enclosure (body)
│       └── 2_esp_top.STL                       Dual-ESP enclosure (top)
│
├── ballon_eau_chaude_fr/                       French version (main)
│   ├── README.md                               French README
│   ├── index/
│   │   ├── index.html                          Web interface source (readable version)
│   │   ├── generer_page.mjs                    Puts index.html into page_web.h
│   │   └── ancien_2026.12.30-1/                Previous web page
│   ├── installation_usb/                       Last installation by cable, with copy of the data
│   ├── esp32-ballon-ecojoko/                   Main firmware (ESP32)
│   │   ├── esp32-ballon-ecojoko.ino            Arduino program
│   │   ├── page_web.h                          Compressed web page, included in the program (generated)
│   │   ├── partitions.csv                      Memory: 2 program slots + data
│   │   ├── ota_rollback.c                      Automatic return to the previous version
│   │   └── tests/
│   │       └── index.test.mjs                  Tests for the interface's JS functions
│   ├── C3/
│   │   └── watchdog_c3/
│   │       └── watchdog_c3.ino                 Watchdog firmware (ESP32-C3)
│   ├── Guide_de_demarrage_Ballon_eau_chaude.docx/.pdf   Installation and setup
│   ├── Manuel_utilisation_Ballon.docx/.pdf              Daily use (interface, settings, glossary)
│   ├── Reference_technique_Ballon.docx/.pdf             Internals (Wi-Fi, Ecojoko/Shelly, diagnostics, troubleshooting)
│   └── montage_boitier_esp.docx/.pdf                    Physical enclosure assembly (single or dual ESP)
│
└── hot_water_tank_EN/                          English version
    ├── index/
    │   ├── index.html                          Web interface source (readable version)
    │   ├── generate_page.mjs                   Puts index.html into page_web.h
    │   └── old_2026.12.30-1/                   Previous web page
    ├── usb_install/                            Last installation by cable, with copy of the data
    ├── EN_esp32_ballon_ecojoko/
    │   ├── EN_esp32_ballon_ecojoko.ino
    │   ├── page_web.h, partitions.csv, ota_rollback.c
    │   └── tests/
    │       └── index.test.mjs
    ├── C3/
    │   └── watchdog_c3/
    │       └── watchdog_c3.ino
    ├── ESP_Enclosure_Assembly.docx/.pdf
    ├── Getting_Started_Guide_Hot_Water_Tank.docx/.pdf
    ├── Hot_Water_Tank_Technical_Reference.docx/.pdf
    └── Hot_Water_Tank_User_Manual.docx/.pdf
```

---

## Hardware

| Component | Role |
|---|---|
| ESP32 (classic dual-core) | Main board: control logic, web server, Ecojoko/Shelly API |
| ESP32-C3 (SuperMini) | Independent watchdog: monitors the main ESP and sounds a passive buzzer on prolonged failure |
| Shelly 1PM Gen3 *(replaced by an Ogemray 25A module, Shelly-compatible RPC API)* | Power relay that switches the water heater |
| Day/night contactor | Forced in permanent position ("EDF pilot" circuit cut); the relay now does all the work |
| Linky meter | Provides off-peak/peak schedules (read via NTP, no direct wiring) |
| Ecojoko | Provides real-time solar production (internal API, *Little Monkey* integration type) |
| Passive buzzer + on/off button | On the C3, for the alarm and its acknowledgement |

No dependency on Home Assistant or any cloud for basic operation: the ESP32 talks directly to Ecojoko (HTTPS) and to the relay (local HTTP).

---

## Software

- **Firmware**: Arduino C++ (`.ino`), **LittleFS** storage for the settings and history; web interface included in the program
- **Web interface**: single page (`index.html`), served gzipped, with Home / History / Forecast / Settings / System tabs
- **Operating modes**: `auto` (quota, history), `manual`, `monitor`, **`full`** (recommended default: heats as soon as it is profitable during peak hours, and systematically during off-peak hours)
- **Forecast**: estimate of demand and solar production from learned history (no temperature sensor for now). Four states: disabled, observation, active, and **auto**, which switches by itself between observation and active according to a profitability verdict (“Can the plan run by itself?”)
- **Automatic relay switch-off**: every switch-on order carries a timer counted by the module (`toggle_after`). If the ESP32 fails, the relay opens by itself: after 15 min when heating on solar, 10 min after the end of the off-peak hours at night. If the module does not support this timer, the error log says so after 3 switch-ons
- **Stabilised solar heating**: switches on with a 200 W margin, stops after 2 min below the threshold, runs for at least 5 min (thermal protection keeps priority)
- **Shelly module connection monitoring**: every night, the heating caused by the current is compared with a reference learned over 7 measurements; a rise points to a loose module terminal or a worn relay contact (System page, no cut-off, no buzzer). A separate contactor and its terminals are not monitored: the sensor is inside the module
- **Protected files**: each write is checked before it replaces the old file, backup copy of the settings (`/config.bak`), a damaged file is set aside as `.bad` instead of being overwritten
- **C3 watchdog**: GPIO link (heartbeat / alarm) + serial link to silence the alarm remotely

---

## Quick start

> [!WARNING]
> Read the safety warning at the top of this page first. Do the low-voltage part (flashing, Wi-Fi, web interface) with the relay **disconnected from mains**, and have the 230 V wiring done or checked by a qualified electrician.

1. New ESP32: upload `EN_esp32_ballon_ecojoko.ino` (or the French `esp32-ballon-ecojoko.ino`) over USB from the Arduino IDE, with **Tools > Partition Scheme > No OTA (2MB APP/2MB SPIFFS)** (the `partitions.csv` file of the folder replaces this scheme by itself; this choice only serves to allow the size of the program). There are no `data/` files to send any more.
   ESP32 already installed with a version older than 2026.12.26-1: see “Updates” below, **do not upload directly from the IDE** (settings and history would be lost).
2. Flash `watchdog_c3.ino` on the ESP32-C3.
3. Connect to the Wi-Fi access point broadcast by the ESP32 and enter your home Wi-Fi credentials.
4. In the web interface: enter the Ecojoko credentials, the relay IP, the tariffs and the off-peak/peak schedules.
5. Keep `full` mode (recommended default); the forecast can stay in observation mode until it is judged reliable, or be set to `auto` mode, which turns it on by itself once it becomes profitable.

For full details, see the **Getting Started Guide** (`Getting_Started_Guide_Hot_Water_Tank.docx` / `.pdf`).

---

## Updates

**Over Wi-Fi (normal case)**: tank page > System > “Program update”, choose the `.bin` file, “Install”. Settings, passwords and history are kept. The new program is validated after about one minute of stable Wi-Fi; otherwise the previous one comes back by itself (10 minutes at most). To get the `.bin`, use **Sketch > Export Compiled Binary** in the IDE (`EN_esp32_ballon_ecojoko.ino.bin`, not `merged` or `bootloader`). The update is only accepted from the home network, not from the rescue access point; like the rest of the page, it has no password. The English program refuses a French `.bin`, and the other way round.

**Only once, over USB** (from a version older than 2026.12.26-1): the memory has to be divided differently. `usb_install/install.bat` copies the whole memory of the ESP32 to the PC, copies the settings, passwords and history into the new layout, checks the copy, then asks for confirmation before writing. It expects the build files `bootloader.bin`, `partitions.bin`, `boot_app0.bin` and `tank.bin` in `usb_install/program/`. The backup created in Documents contains the passwords in plain text: do not share it.

After a change to `index/index.html`: `node index/generate_page.mjs`, then compile again. The settings also have an internal copy (NVS) that survives an erasure of the files; only “Erase All Flash” erases everything.

---

## Documentation

| Document | Content |
|---|---|
| `ESP_Enclosure_Assembly` | Physical enclosure assembly (single ESP or dual ESP with buzzer/button) |
| `doc/box/animation_montage/enclosure_assembly_*` | Assembly animation: one video per enclosure (single or dual ESP) and an interactive 3D page (download the `.html`, then open it in a browser) |
| `Getting_Started_Guide_Hot_Water_Tank` | Installation and setup (fallback network, program and page update, final check) |
| `Hot_Water_Tank_User_Manual` | Daily use: discovering the system, the interface, settings, glossary |
| `Hot_Water_Tank_Technical_Reference` | Internals: startup sequence, Wi-Fi, Ecojoko/Shelly exchanges, C3 watchdog role, diagnostics and troubleshooting |

*(French equivalents in `ballon_eau_chaude_fr/`: `montage_boitier_esp`, `Guide_de_demarrage_Ballon_eau_chaude`, `Manuel_utilisation_Ballon`, `Reference_technique_Ballon`.)*

---

## Current status

- Network resilience (Ecojoko/Shelly recovery after outage), automatic reboot if Ecojoko keeps failing
- Detailed history + monthly/yearly summary, export/import (CSV/JSON)
- "Forecast vs actual" tracking for solar and demand (shadow mode)
- "Can the plan run by itself?" verdict (forecast profitability) and Auto mode that switches by itself between observation and active, with a log of the switches
- Fully reworked web interface (dark theme, mobile/PC responsive)
- C3 watchdog operational (alarm, programmable quiet period, remote silencing)

Work in progress / ideas: possible switch to `ESPAsyncWebServer`, splitting `index.html` into HTML/CSS/JS, advanced thermal protection of the relay.

---

## Disclaimer

This project is shared for educational and personal use, **without any warranty**. It involves mains voltage and high power; you are solely responsible for its installation, compliance with local electrical regulations, and safe use.
