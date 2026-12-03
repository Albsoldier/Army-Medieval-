// Phase 8D (GRAPHICS_PHASE_8D_BUILDING_ARMY_MANAGEMENT_UI.md): the build
// palette in a real browser: loads the game, starts it, enters build mode
// with B, turns the page with Tab, clicks a card, resizes the page through
// the phase's sizes (16:9, 16:10, 4:3), screenshotting each, leaves with B,
// and reports any errors (shaders, textures, fonts, scripts) and the JS heap.
// A new game has no barracks or soldiers, so the barracks screen, building
// card and selection panel are checked natively (tools/management_shots.gd).
// usage: node run_management_test.cjs "<url>/index.html?perf=1[&managementUI=0]" <out prefix>
// (?perf=1 publishes window.llAmbience, which the test waits for as "loaded")
const { chromium } = require('playwright');
(async () => {
  const url = process.argv[2];
  const out = process.argv[3];
  const browser = await chromium.launch({ headless: !process.env.HEADFUL, args: ['--ignore-gpu-blocklist', '--use-gl=angle', '--use-angle=gl'] });
  const page = await browser.newPage({ viewport: { width: 1280, height: 720 }, deviceScaleFactor: 1 });
  const errors = [];
  page.on('console', m => { if (m.type() === 'error' || /error/i.test(m.text())) errors.push(m.text()); });
  page.on('pageerror', e => errors.push(String(e)));
  await page.goto(url, { waitUntil: 'load' });
  await page.waitForFunction(() => window.llAmbience, null, { timeout: 240000 });
  await page.mouse.click(640, 360);
  await page.keyboard.press('Enter');
  await page.waitForTimeout(3000);
  const heap = async () => page.evaluate(() => performance.memory ? performance.memory.usedJSHeapSize : 0);
  const heapBefore = await heap();
  await page.keyboard.press('b');
  await page.waitForTimeout(3000);
  await page.screenshot({ path: `${out}-build.png`, timeout: 120000 });
  await page.keyboard.press('Tab');
  await page.waitForTimeout(2000);
  await page.screenshot({ path: `${out}-page2.png`, timeout: 120000 });
  // Click the first card (bottom left, 1280x720): it picks it, as its key would.
  await page.mouse.click(12 + 14 + 35, 720 - 8 - 184 + 104 + 38);
  await page.waitForTimeout(2000);
  await page.screenshot({ path: `${out}-clicked.png`, timeout: 120000 });
  const sizes = [[1920, 1080], [1600, 900], [1366, 768], [1280, 720], [1024, 768], [1440, 900], [1680, 1050]];
  for (const [w, h] of sizes) {
    await page.setViewportSize({ width: w, height: h });
    await page.waitForTimeout(2500);
    await page.screenshot({ path: `${out}-${w}x${h}.png`, timeout: 120000 });
    console.log('shot', w, h);
  }
  await page.keyboard.press('b');
  await page.waitForTimeout(2000);
  await page.screenshot({ path: `${out}-closed.png`, timeout: 120000 });
  const heapAfter = await heap();
  require('fs').writeFileSync(out + '.json', JSON.stringify({ sizes, heapBefore, heapAfter,
    errors: errors.filter(e => !/material.*null/i.test(e)).slice(0, 30) }, null, 1));
  console.log('errors', errors.length, 'heap', heapBefore, heapAfter);
  await browser.close();
})().catch(e => { console.error(e); process.exit(1); });
