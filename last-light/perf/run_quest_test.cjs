// Phase 12C (GRAPHICS_PHASE_12C_QUESTS_MISSIONS.md): the Quest log and the
// map's quest marker in a real browser (WebGL 2): loads the game, starts it
// (the story's first chapter begins), opens the Quest log with L, picks the
// chapter, resizes through desktop, landscape-phone and upright-tablet sizes
// (screenshotting each), closes it with L, opens the island map with M (the
// chapter's place marked), and reports any errors. With ?quests=0: no log, no marker.
// usage: node run_quest_test.cjs <url> <out prefix>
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
  await page.keyboard.press('l');
  await page.waitForTimeout(3500);
  // The first quest row (the chapter) at (20..320, 86..118) in the 980x560 screen at (150, 80).
  await page.mouse.click(150 + 170, 80 + 100);
  await page.waitForTimeout(1500);
  await page.screenshot({ path: `${out}-log.png`, timeout: 120000 });
  for (const [w, h] of [[1920, 1080], [1024, 768], [844, 390], [768, 1024]]) {
    await page.setViewportSize({ width: w, height: h });
    await page.waitForTimeout(2500);
    await page.screenshot({ path: `${out}-${w}x${h}.png`, timeout: 120000 });
    console.log('shot', w, h);
  }
  await page.setViewportSize({ width: 1280, height: 720 });
  await page.waitForTimeout(1500);
  await page.keyboard.press('l');
  await page.waitForTimeout(1500);
  await page.keyboard.press('m');
  await page.waitForTimeout(2500);
  await page.screenshot({ path: `${out}-map.png`, timeout: 120000 });
  await page.keyboard.press('m');
  await page.waitForTimeout(1500);
  require('fs').writeFileSync(`${out}.json`, JSON.stringify({ load_ms: loadMs, logs: logs.slice(-12), errors }, null, 1));
  console.log(JSON.stringify({ load_ms: loadMs, errors: errors.length }));
  await browser.close();
})().catch(e => { console.error(e); process.exit(1); });
