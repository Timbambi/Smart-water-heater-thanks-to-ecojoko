// Tests of the calculation and rendering functions of index.html (hot water tank).
// Run from the project folder:  node --test tests/
// No browser: the page is loaded in a JS context with a fake DOM.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';
import { gunzipSync } from 'node:zlib';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url));
const pagePath = process.env.PAGE || path.join(here, '..', '..', 'index', 'index.html');
const html = readFileSync(pagePath, 'utf8');
const scripts = [...html.matchAll(/<script>([\s\S]*?)<\/script>/g)].map(m => m[1]);

// Fake DOM element: accepts any property or method.
function makeEl() {
  const f = function () { return makeEl(); };
  return new Proxy(f, {
    get(t, p) {
      if (p === Symbol.toPrimitive) return () => '';
      if (p === 'then') return undefined;
      if (p in t) return t[p];
      return makeEl();
    },
    set(t, p, v) { t[p] = v; return true; },
    apply() { return makeEl(); },
  });
}

const ctx = {
  document: {
    hidden: true, // no polling while loading
    querySelector: () => makeEl(),
    querySelectorAll: () => makeEl(),
    getElementById: () => makeEl(),
    createElement: () => makeEl(),
    addEventListener() {},
    body: makeEl(), documentElement: makeEl(),
  },
  window: null, self: null,
  addEventListener() {},
  matchMedia: () => ({ matches: false, addEventListener() {} }),
  // simulated network: request never completes (no stray asynchronous error)
  fetch: () => new Promise(() => {}),
  setInterval: () => 0, clearInterval() {}, setTimeout: () => 0, clearTimeout() {},
  requestAnimationFrame: () => 0,
  location: { hash: '', pathname: '/', href: '/' },
  history: { replaceState() {}, pushState() {} },
  alert() {}, confirm: () => false,
  navigator: {}, console, Intl, Date, Math, JSON, Promise, URL,
  Blob: function () {}, Number, String, Array, Object, Error, RegExp,
  AbortController: class { constructor() { this.signal = {}; } abort() {} },
};
ctx.window = ctx; ctx.self = ctx;
vm.createContext(ctx);
for (const s of scripts) vm.runInContext(s, ctx, { filename: 'index.html' });

const call = expr => vm.runInContext(expr, ctx);

// ---------- loading ----------
test('the page loads without error', () => {
  assert.equal(call('typeof render'), 'function');
  assert.equal(call('typeof poll'), 'function');
});

test('the page version has the right format', () => {
  assert.match(call('UI_VERSION'), /^\d{4}\.\d{2}\.\d{2}-\d+$/);
});

// ---------- version comparison (7.3) ----------
test('verLt compares revision numbers as numbers', () => {
  assert.equal(call("verLt('2026.11.04-9','2026.11.04-10')"), true);
  assert.equal(call("verLt('2026.11.04-10','2026.11.04-9')"), false);
  assert.equal(call("verLt('2026.11.04-1','2026.11.04-1')"), false);
  assert.equal(call("verLt('2026.10.30-3','2026.11.04-1')"), true);
  assert.equal(call("verLt('2026.11.05-5','2026.11.04-1')"), false);
});

// ---------- escaping (3.b) ----------
test('sosEsc neutralises HTML coming from the ESP', () => {
  const out = call(`sosEsc('<img src=x onerror=alert(1)>"&')`);
  assert.ok(!out.includes('<'));
  assert.ok(!out.includes('>'));
  assert.equal(out, '&lt;img src=x onerror=alert(1)&gt;&quot;&amp;');
});

// ---------- dates and cycles ----------
// Cycle identifier = year * 1000 + day of the year from 0 (like tm_yday in C).
test('isoDay converts a cycle identifier into a date', () => {
  assert.equal(call('isoDay(2026000)'), '2026-01-01');
  assert.equal(call('isoDay(2026364)'), '2026-12-31');
});

test('dayOff counts the days between two instants', () => {
  const noonUTC = Date.UTC(2026, 10, 11, 12) / 1000;
  assert.equal(call(`dayOff(${noonUTC + 86400}, ${noonUTC})`), 1);
  assert.equal(call(`dayOff(${noonUTC}, ${noonUTC})`), 0);
});

// ---------- off-peak hours (HC end = config.hcEnd, 420 = 07:00) ----------
test('jHM shows Paris time', () => {
  // 11 Nov 2026 10:00 in Paris = 09:00 UTC
  assert.equal(call(`jHM(${Date.UTC(2026, 10, 11, 9) / 1000})`), '10:00');
});

test('jPos gives the hours since the end of off-peak hours', () => {
  call('config.hcEnd = 420');
  assert.equal(call(`jPos(${Date.UTC(2026, 10, 11, 6) / 1000})`), 0); // 07:00 Paris
  assert.equal(call(`jPos(${Date.UTC(2026, 10, 11, 9) / 1000})`), 3); // 10:00 Paris
});

test('jKey attaches the night hours to the previous day', () => {
  call('config.hcEnd = 420');
  // 03:00 Paris : still in the previous day
  assert.equal(call(`jKey(${Date.UTC(2026, 10, 11, 2) / 1000})`), '2026-11-10');
  // 08:00 Paris : new day
  assert.equal(call(`jKey(${Date.UTC(2026, 10, 11, 7) / 1000})`), '2026-11-11');
});

// ---------- solar forecast ----------
test('solModel returns null without weather data', () => {
  assert.equal(call('solModel({})'), null);
  assert.equal(call('solModel(null)'), null);
});

test('solModel groups the sunny hours into windows', () => {
  const t0 = Date.UTC(2026, 10, 11, 12) / 1000;
  const r = [100, 300, 300, 100];
  const wx = r.map((v, i) => ({ e: t0 + i * 3600, r: v, t: 10 }));
  const m = call(`solModel(${JSON.stringify({ nowEpoch: t0, wx, antKValid: false })})`);
  assert.equal(m.wins.length, 1);
  assert.equal(m.wins[0].n, 2);
  assert.equal(m.wins[0].s, t0 + 3600);
  assert.equal(m.wins[0].end, t0 + 3 * 3600);
});

// ---------- settings (export / import) ----------
test('cfgPick keeps valid values and drops passwords', () => {
  const out = call(`cfgPick(${JSON.stringify({
    hcStart: 600, heaterW: 99999, wifiPassword: 'secret', ecoPassword: 'secret2', hp: '0.25',
  })}, [])`);
  assert.equal(out.hcStart, 600);
  assert.equal('heaterW' in out, false);
  assert.equal('wifiPassword' in out, false);
  assert.equal('ecoPassword' in out, false);
  assert.equal('hp' in out, false); // wrong type
});

test('cfgPick reports out-of-range values', () => {
  const bad = [];
  const out = vm.runInContext(`(() => { const b = []; cfgPick({heaterW: 99999}, b); return b; })()`, ctx);
  assert.deepEqual([...out], ['heaterW']);
});

test('cfgPick ignores an entry that is not an object', () => {
  // objects created in the page context: compare the keys, not the prototype
  assert.deepEqual(Object.keys(call('cfgPick(null)')), []);
  assert.deepEqual(Object.keys(call('cfgPick("text")')), []);
});

// ---------- rendering without needless rewriting (4.c) ----------
test('setH does not rewrite the DOM if the content is identical', () => {
  let writes = 0, value = '';
  const el = { set innerHTML(v) { writes++; value = v; }, get innerHTML() { return value; } };
  vm.runInContext('globalThis.__el = null', ctx);
  ctx.__el = el;
  call('setH(__el, "<b>a</b>")');
  call('setH(__el, "<b>a</b>")');
  call('setH(__el, "<b>b</b>")');
  assert.equal(writes, 2);
  assert.equal(value, '<b>b</b>');
});

// ---------- data freshness (5.c) ----------
test('freshTick shows "live" right after a reply', () => {
  let text = '', cls = '';
  const fake = { set textContent(v) { text = v; }, get textContent() { return text; }, set className(v) { cls = v; }, get className() { return cls; } };
  const prev = ctx.document.querySelector;
  ctx.document.querySelector = s => (s === '#fresh' ? fake : makeEl());
  call('lastOk = Date.now()');
  call('freshTick()');
  assert.equal(text, '● live');
  assert.equal(cls, 'muted');
  ctx.document.querySelector = prev;
});

test('freshTick reports old data', () => {
  let text = '', cls = '';
  const fake = { set textContent(v) { text = v; }, get textContent() { return text; }, set className(v) { cls = v; }, get className() { return cls; } };
  const prev = ctx.document.querySelector;
  ctx.document.querySelector = s => (s === '#fresh' ? fake : makeEl());
  call('lastOk = Date.now() - 30000');
  call('freshTick()');
  assert.match(text, /30 s ago/);
  assert.equal(cls, 'bad');
  ctx.document.querySelector = prev;
});

// ---------- update over Wi-Fi ----------
test('upText describes each state of the update', () => {
  assert.match(call("upText({pending:true,version:'2',res:'trial'})"), /check in progress/);
  assert.match(call("upText({pending:false,version:'2',from:'1',res:'ok'})"), /successful/);
  assert.match(call("upText({pending:false,version:'1',to:'2',res:'cancelled'})"), /previous version 1/);
  assert.equal(call("upText({pending:false,version:'1',res:''})"), '');
});
test('page_web.h contains the latest version of index.html', () => {
  const h = readFileSync(path.join(here, '..', 'page_web.h'), 'utf8');
  const bytes = h.slice(h.indexOf('PROGMEM = {') + 11).match(/\d+/g).map(Number);
  assert.equal(Number(h.match(/PAGE_GZ_LEN = (\d+)/)[1]), bytes.length);
  const lf = t => t.replace(/\r\n/g, '\n'); // line endings: Git may change them
  assert.equal(lf(gunzipSync(Buffer.from(bytes)).toString('utf8')), lf(html), 'run again: node index/generate_page.mjs');
});

// ---------- automatic forecast mode in the settings import ----------
test('cfgPick accepts the auto mode of the forecast', () => {
  assert.equal(call(`cfgPick({antMode:'auto'}, []).antMode`), 'auto');
});

// ---------- Shelly module connections ----------
// The real .ino code (wearTrack, wearLevel) is translated to JavaScript, then replayed on simulated nights.
const fw = readFileSync(path.join(here, '..', 'EN_esp32_ballon_ecojoko.ino'), 'utf8').replace(/\r/g, '');
const wear = (() => {
  const consts = [...fw.matchAll(/^constexpr \w+\s+(WEAR_[^;]+);/gm)].map(m => 'const ' + m[1] + ';').join('\n');
  const fn = (name, args) => {
    const a = fw.indexOf(' ' + name + '(', fw.indexOf('static WearTrack wearTk;')), b = fw.indexOf('{', a);
    return `function ${name}(${args}) ` + fw.slice(b, fw.indexOf('\n}\n', b) + 2);
  };
  const js = (consts + '\n' + fn('wearTrack', 'k, ms, on, tC, w, heaterW, thermoW, out') + fn('wearLevel', 'base10, now10, last10'))
    .replace(/\((?:float|uint32_t|int16_t|uint16_t)\)/g, '').replace(/\bfloat (\w+) =/g, 'let $1 =').replace(/(\d)f\b/g, '$1');
  return new Function('INT16_MIN', 'isnan', 'fminf', 'fmaxf', 'lroundf', js + '\nreturn { wearTrack, wearLevel };')(-32768, isNaN, Math.min, Math.max, Math.round);
})();
// Typical night: heating for loadMin, then relay closed without current for idleMin. rise = part due to the current (degC) at 3270 W.
function night({ rise = 8, loadMin = 100, idleMin = 100, amb = 25, watts = 3270, gapAt = -1, offAt = -1 } = {}) {
  const k = { lastMs: 0, loadSec: 0, idleSec: 0, hotT: 0, hotW: 0, idleT: 0, hotOk: false }, res = [];
  let T = amb;
  for (let s = 0, ms = 1e6; s < (loadMin + idleMin) * 60; s += 5) {
    const load = s < loadMin * 60, target = amb + 14.5 + (load ? rise * (watts / 3270) ** 2 : 0);
    T += (target - T) * 5 / 500;
    ms += s === gapAt * 60 ? 300000 : 5000;
    const out = {};
    if (wear.wearTrack(k, ms, s !== offAt * 60, T, load ? watts : 2, 3300, 100, out)) res.push(out);
  }
  return res;
}
test('a normal night gives a single, accurate measurement', () => {
  const r = night();
  assert.equal(r.length, 1);
  assert.ok(Math.abs(r[0].r10 / 10 - 8 * (3000 / 3270) ** 2) < 0.4, String(r[0].r10));
});
test('ambient air and power barely change the measurement', () => {
  const ref = night()[0].r10;
  assert.ok(Math.abs(night({ amb: 5 })[0].r10 - ref) <= 1);
  assert.ok(Math.abs(night({ watts: 2900 })[0].r10 - ref) <= 3);
});
test('unusable night: no measurement', () => {
  assert.equal(night({ loadMin: 20 }).length, 0);
  assert.equal(night({ idleMin: 20 }).length, 0);
  assert.equal(night({ offAt: 110 }).length, 0);
  assert.equal(night({ gapAt: 110 }).length, 0);
});
test('levels: learning, normal, watch, abnormal', () => {
  assert.equal(wear.wearLevel(-32768, 70, 70), 0);
  assert.equal(wear.wearLevel(70, 85, 90), 1);
  assert.equal(wear.wearLevel(70, 112, 112), 2);
  assert.equal(wear.wearLevel(70, 155, 155), 3);
  assert.equal(wear.wearLevel(70, 75, 230), 3); // sudden jump in one night
  assert.equal(wear.wearLevel(70, 75, 120), 1); // a single odd night
});
test('wearHtml shows each level', () => {
  assert.match(call('wearHtml({lvl:0,n:0,need:7,pts:[]})'), /Learning: 0 night out of 7/);
  const pts = '[[1798600000,72,482,394,3270]]';
  assert.match(call(`wearHtml({lvl:1,n:8,need:7,base:70,now:72,pts:${pts}})`), /Normal/);
  assert.match(call(`wearHtml({lvl:3,n:8,need:7,base:70,now:160,pts:${pts}})`), /circuit breaker/);
});
