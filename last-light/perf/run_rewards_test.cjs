// Phase 12E (GRAPHICS_PHASE_12E_REWARDS_SYSTEM.md): the Rewards page in a
// real browser (WebGL 2): loads the game, starts it, opens the Rewards page
// with O, resizes through desktop, landscape-phone and upright-tablet sizes
// (screenshotting each), closes it with O, shows the pause menu (its Rewards
// entry), and reports any errors. With ?rewards=0: no page, no entry.
// usage: node run_rewards_test.cjs <url> <out prefix>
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
  // The Rewards page: O opens it (a new game: no achievements yet, an empty history).
  await page.keyboard.press('o');
  await page.waitForTimeout(3000);
  await page.screenshot({ path: `${out}-page.png`, timeout: 120000 });
  for (const [w, h] of [[1920, 1080], [1024, 768], [844, 390], [768, 1024]]) {
    await page.setViewportSize({ width: w, height: h });
    await page.waitForTimeout(2500);
    await page.screenshot({ path: `${out}-${w}x${h}.png`, timeout: 120000 });
    console.log('shot', w, h);
  }
  await page.setViewportSize({ width: 1280, height: 720 });
  await page.waitForTimeout(1500);
  await page.keyboard.press('o');
  await page.waitForTimeout(1500);
  // The pause menu (its Rewards entry).
  await page.keyboard.press('Escape');
  await page.waitForTimeout(2000);
  await page.screenshot({ path: `${out}-pause.png`, timeout: 120000 });
  await page.keyboard.press('Escape');
  await page.waitForTimeout(1000);
  require('fs').writeFileSync(`${out}.json`, JSON.stringify({ load_ms: loadMs, logs: logs.slice(-12), errors }, null, 1));
  console.log(JSON.stringify({ load_ms: loadMs, errors: errors.length }));
  await browser.close();
})().catch(e => { console.error(e); process.exit(1); });
