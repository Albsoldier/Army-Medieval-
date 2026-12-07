// Phase 14A (GRAPHICS_PHASE_14A_ADVANCED_BUILDING_SYSTEM.md): build mode in a
// real browser (WebGL 2): loads the game, starts it, enters build mode (B),
// picks the chest (5) and turns it (R), aims the mouse at the ground in front,
// turns the palette's page (Tab), resizes through desktop, landscape-phone and
// upright-tablet sizes (screenshotting each), leaves build mode (B), and
// reports any errors. With ?buildSystem=0: 8D's build mode.
// usage: node run_building_test.cjs <url> <out prefix>
const { chromium } = require('playwright');
(async () => {
  const url = process.argv[2];
  const out = process.argv[3];
  const browser = await chromium.launch({ headless: !process.env.HEADFUL, args: ['--ignore-gpu-blocklist', '--use-gl=angle', '--use-angle=gl'] });
  const page = await browser.newPage({ viewport: { width: 1280, height: 720 }, deviceScaleFactor: 1 });
  const errors = [];
  const logs = [];
  page.on('console', m => { if (m.type() === 'error' || /error/i.test(m.text())) errors.push(m.text()); else logs.push(m.text()); });
  page.on('pageerror', e => errors.push(String(e)));
  const t0 = Date.now();
  await page.goto(url, { waitUntil: 'load' });
  await page.waitForFunction(() => window.llAmbience, null, { timeout: 240000 });
  const loadMs = Date.now() - t0;
  await page.mouse.click(640, 360);
  await page.keyboard.press('Enter');
  await page.waitForTimeout(3000);
  await page.keyboard.press('b');
  await page.waitForTimeout(1500);
  await page.keyboard.press('5');
  await page.waitForTimeout(800);
  await page.keyboard.press('r');
  await page.waitForTimeout(800);
  await page.mouse.move(640, 250);
  await page.waitForTimeout(2500);
  await page.screenshot({ path: `${out}-build.png`, timeout: 120000 });
  await page.keyboard.press('Tab');
  await page.waitForTimeout(2000);
  await page.screenshot({ path: `${out}-page2.png`, timeout: 120000 });
  for (const [w, h] of [[1920, 1080], [1024, 768], [844, 390], [768, 1024]]) {
    await page.setViewportSize({ width: w, height: h });
    await page.waitForTimeout(2500);
    await page.screenshot({ path: `${out}-${w}x${h}.png`, timeout: 120000 });
    console.log('shot', w, h);
  }
  await page.setViewportSize({ width: 1280, height: 720 });
  await page.waitForTimeout(1500);
  await page.keyboard.press('b');
  await page.waitForTimeout(1000);
  require('fs').writeFileSync(`${out}.json`, JSON.stringify({ load_ms: loadMs, logs: logs.slice(-12), errors }, null, 1));
  console.log(JSON.stringify({ load_ms: loadMs, errors: errors.length }));
  await browser.close();
})().catch(e => { console.error(e); process.exit(1); });
