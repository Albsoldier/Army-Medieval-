// Phase 8B (GRAPHICS_PHASE_8B_INVENTORY_EQUIPMENT_INTERFACE.md): the
// inventory screen in a real browser: loads the game, starts it, opens the
// inventory with the I key, then resizes the page through the phase's sizes
// (16:9, 16:10, 4:3), screenshotting each, closes it with Escape, and reports
// any errors (missing textures or fonts, shader or script errors).
// usage: node run_inventory_test.cjs <url> <out prefix>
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
  await page.keyboard.press('i');
  await page.waitForTimeout(3000);
  const sizes = [[1920, 1080], [1600, 900], [1366, 768], [1280, 720], [1024, 768], [1440, 900], [1680, 1050]];
  for (const [w, h] of sizes) {
    await page.setViewportSize({ width: w, height: h });
    await page.waitForTimeout(2500);
    await page.screenshot({ path: `${out}-${w}x${h}.png`, timeout: 120000 });
    console.log('shot', w, h);
  }
  await page.keyboard.press('Escape');
  await page.waitForTimeout(2000);
  await page.screenshot({ path: `${out}-closed.png`, timeout: 120000 });
  require('fs').writeFileSync(out + '.json', JSON.stringify({ sizes, errors: errors.filter(e => !/material.*null/i.test(e)).slice(0, 30) }, null, 1));
  console.log('errors', errors.length);
  await browser.close();
})().catch(e => { console.error(e); process.exit(1); });
