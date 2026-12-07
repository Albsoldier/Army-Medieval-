// Phase 12A (GRAPHICS_PHASE_12A_PLAYER_PROGRESSION.md): the Progression page
// in a real browser (WebGL 2): loads the game, starts it, opens the character
// screen with K, clicks the Progression tab, a category and a skill, resizes
// through desktop, landscape-phone and portrait-tablet sizes (screenshotting
// each), closes it with K, and reports any errors. With ?progression=0 there
// is no tab: the screenshots show 8C's screen.
// usage: node run_progression_test.cjs <url> <out prefix>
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
  await page.keyboard.press('k');
  await page.waitForTimeout(4000);
  await page.screenshot({ path: `${out}-character.png`, timeout: 120000 });
  // At 1280x720 the 980x560 screen sits at (150, 80): the Progression tab is
  // at (292..442, 16..44) in the screen, a category tab and a skill below it.
  await page.mouse.click(150 + 367, 80 + 30);
  await page.waitForTimeout(2500);
  await page.screenshot({ path: `${out}-progression.png`, timeout: 120000 });
  await page.mouse.click(150 + 432, 80 + 82);   // Gathering
  await page.waitForTimeout(1500);
  await page.mouse.click(150 + 490, 80 + 200);  // its second skill
  await page.waitForTimeout(2000);
  await page.screenshot({ path: `${out}-skill.png`, timeout: 120000 });
  for (const [w, h] of [[1920, 1080], [1024, 768], [844, 390], [768, 1024]]) {
    await page.setViewportSize({ width: w, height: h });
    await page.waitForTimeout(2500);
    await page.screenshot({ path: `${out}-${w}x${h}.png`, timeout: 120000 });
    console.log('shot', w, h);
  }
  await page.setViewportSize({ width: 1280, height: 720 });
  await page.waitForTimeout(1500);
  await page.keyboard.press('k');
  await page.waitForTimeout(2000);
  await page.screenshot({ path: `${out}-closed.png`, timeout: 120000 });
  require('fs').writeFileSync(`${out}.json`, JSON.stringify({ load_ms: loadMs, logs: logs.slice(-12), errors }, null, 1));
  console.log(JSON.stringify({ load_ms: loadMs, errors: errors.length }));
  await browser.close();
})().catch(e => { console.error(e); process.exit(1); });
