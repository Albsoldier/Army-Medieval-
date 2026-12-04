// Phase 8F (GRAPHICS_PHASE_8F_GAMEPLAY_FEEDBACK_POLISH.md): gameplay feedback
// in a real browser: starts the game, walks to the nearest thing to use (the
// prompt above it), presses E there a few times (gains rising, added up),
// tries to make a torch without wood three times (one warning, counted ×3,
// with the soft click), swings (Space), resizes the page through the phase's
// sizes, and reports errors and the JS heap.
// usage: node run_feedback_test.cjs "<url>/index.html?perf=1[&feedbackUI=0]" <out prefix>
const { chromium } = require('playwright');
(async () => {
  const url = process.argv[2];
  const out = process.argv[3];
  const browser = await chromium.launch({ headless: !process.env.HEADFUL, args: ['--ignore-gpu-blocklist', '--use-gl=angle', '--use-angle=gl'] });
  const page = await browser.newPage({ viewport: { width: 1280, height: 720 }, deviceScaleFactor: 1 });
  const errors = [];
  page.on('console', m => { if (m.type() === 'error' || /error/i.test(m.text())) errors.push(m.text()); });
  page.on('pageerror', e => errors.push(String(e)));
  const shot = async (n) => page.screenshot({ path: `${out}-${n}.png`, timeout: 120000 });
  const key = async (k, wait = 900) => { await page.keyboard.press(k); await page.waitForTimeout(wait); };
  await page.goto(url, { waitUntil: 'load' });
  await page.waitForFunction(() => window.llAmbience, null, { timeout: 300000 });
  await page.waitForTimeout(2000);
  await page.mouse.click(640, 331);
  await page.keyboard.type('Tester');
  await key('Enter', 4000);
  await shot('start');
  // Walk a little each way until something is in reach (the spawn is by the shore and the woods).
  for (const dir of ['w', 'a', 'd', 's']) {
    await page.keyboard.down(dir); await page.waitForTimeout(700); await page.keyboard.up(dir);
    await page.waitForTimeout(800);
  }
  await shot('prompt');
  for (let i = 0; i < 3; i++) await key('e', 700);
  await shot('gather');
  for (let i = 0; i < 3; i++) await key('r', 400);   // a torch: needs wood
  await shot('warning');
  await key('Space', 300);
  await shot('swing');
  const sizes = [[1920, 1080], [1600, 900], [1366, 768], [1280, 720], [1024, 768], [1440, 900], [1680, 1050]];
  for (const [w, h] of sizes) {
    await page.setViewportSize({ width: w, height: h });
    await page.waitForTimeout(1500);
    for (let i = 0; i < 2; i++) await key('r', 300);
    await shot(`${w}x${h}`);
  }
  const heap = await page.evaluate(() => performance.memory ? performance.memory.usedJSHeapSize : 0);
  require('fs').writeFileSync(out + '.json', JSON.stringify({ sizes, heap, errors: errors.filter(e => !/material.*null/i.test(e)).slice(0, 30) }, null, 1));
  console.log('errors', errors.length, 'heap', heap);
  await browser.close();
})().catch(e => { console.error(e); process.exit(1); });
