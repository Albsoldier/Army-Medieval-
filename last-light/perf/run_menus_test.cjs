// Phase 8E (GRAPHICS_PHASE_8E_MENUS_SETTINGS.md): the menus in a real
// browser, by keyboard and mouse: the title screen (type a name, Enter), Esc
// for the pause menu, arrow keys to Settings, Sound off (and the sound the
// page actually plays, measured at the Web Audio output), the save screen,
// Load (asks, then reloads the save: the title's Continue comes back with the
// setting kept), the window resized through the phase's sizes, and errors.
// usage: node run_menus_test.cjs "<url>/index.html?perf=1[&menusUI=0]" <out prefix>
// (?perf=1 publishes window.llAmbience, which the test waits for as "loaded")
const { chromium } = require('playwright');
(async () => {
  const url = process.argv[2];
  const out = process.argv[3];
  const old = /menusUI=0/.test(url);
  const browser = await chromium.launch({ headless: !process.env.HEADFUL, args: ['--ignore-gpu-blocklist', '--use-gl=angle', '--use-angle=gl'] });
  const page = await browser.newPage({ viewport: { width: 1280, height: 720 }, deviceScaleFactor: 1 });
  const errors = [];
  page.on('console', m => { if (m.type() === 'error' || /error/i.test(m.text())) errors.push(m.text()); });
  page.on('pageerror', e => errors.push(String(e)));
  // Measure what reaches the speakers: every connection to the output goes through an analyser.
  await page.addInitScript(() => {
    window.__ctx = [];
    const Orig = window.AudioContext;
    window.AudioContext = function (...a) {
      const c = new Orig(...a); const an = c.createAnalyser(); an.fftSize = 2048; an.connect(c.destination);
      c.__an = an; window.__ctx.push(c); return c;
    };
    window.AudioContext.prototype = Orig.prototype;
    const conn = AudioNode.prototype.connect;
    AudioNode.prototype.connect = function (d, ...r) {
      if (d instanceof AudioDestinationNode && this.context.__an && this !== this.context.__an) return conn.call(this, this.context.__an, ...r);
      return conn.call(this, d, ...r);
    };
  });
  const level = () => page.evaluate(() => {
    let best = 0;
    for (const c of window.__ctx) { const a = new Float32Array(2048); c.__an.getFloatTimeDomainData(a); let s = 0; for (const v of a) s += v * v; best = Math.max(best, Math.sqrt(s / a.length)); }
    return Math.round(best * 10000) / 10000;
  });
  const shot = async (n) => page.screenshot({ path: `${out}-${n}.png`, timeout: 120000 });
  const key = async (k, wait = 1200) => { await page.keyboard.press(k); await page.waitForTimeout(wait); };
  const res = { old };
  await page.goto(url, { waitUntil: 'load' });
  await page.waitForFunction(() => window.llAmbience, null, { timeout: 300000 });
  await page.waitForTimeout(2000);
  await shot('title');
  await page.mouse.click(640, 331);   // the name field (new) / the dialog's field (old)
  await page.keyboard.type('Tester');
  await key('Enter', 4000);
  res.level_playing = await level();
  await key('Escape', 2000);
  await shot('pause');
  if (!old) {
    // Down x3 + Enter: Settings. Down x3: Sound effects. Enter: off.
    for (let i = 0; i < 3; i++) await key('ArrowDown', 400);
    await key('Enter', 1500);
    await shot('settings');
    for (let i = 0; i < 3; i++) await key('ArrowDown', 400);
    await key('Enter', 800);
    // Music off too (one more down), so nothing should play at all.
    await key('ArrowDown', 400);
    await key('Enter', 2500);
    res.level_sound_and_music_off = await level();
    await shot('settings-off');
    await key('Escape', 1200);
    // Down x2 + Enter: Load game (the save screen).
    await key('ArrowDown', 400); await key('ArrowDown', 400);
    await key('Enter', 1500);
    await shot('saves');
    // Load: right once (Save now -> Load), Enter: asks; Enter on "Load" (left of Cancel).
    await key('ArrowRight', 400);
    await key('Enter', 1500);
    await shot('confirm');
    await key('ArrowLeft', 400);
    await key('Enter', 8000);
    await page.waitForFunction(() => window.llAmbience, null, { timeout: 300000 });
    await page.waitForTimeout(3000);
    await shot('after-load');
    res.level_after_reload_muted = await level();
    await key('Enter', 3000);   // Continue
    res.level_continue_still_muted = await level();
    // Back on: Esc, Settings, Sound and Music on.
    await key('Escape', 1500);
    for (let i = 0; i < 3; i++) await key('ArrowDown', 400);
    await key('Enter', 1500);
    for (let i = 0; i < 3; i++) await key('ArrowDown', 400);
    await key('Enter', 800);
    await key('ArrowDown', 400);
    await key('Enter', 2500);
    res.level_back_on = await level();
    await key('Escape', 1200);
  }
  const sizes = [[1920, 1080], [1600, 900], [1366, 768], [1280, 720], [1024, 768], [1440, 900], [1680, 1050]];
  for (const [w, h] of sizes) {
    await page.setViewportSize({ width: w, height: h });
    await page.waitForTimeout(2500);
    await shot(`pause-${w}x${h}`);
  }
  await page.setViewportSize({ width: 1280, height: 720 });
  await key('Escape', 2000);
  await shot('resumed');
  res.heap = await page.evaluate(() => performance.memory ? performance.memory.usedJSHeapSize : 0);
  res.errors = errors.filter(e => !/material.*null/i.test(e)).slice(0, 30);
  require('fs').writeFileSync(out + '.json', JSON.stringify(res, null, 1));
  console.log(JSON.stringify(res));
  await browser.close();
})().catch(e => { console.error(e); process.exit(1); });
