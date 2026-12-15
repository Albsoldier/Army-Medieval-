// The mouse-look camera and blocking in a real browser: after the first click
// the page holds the mouse (pointer lock); moving it turns the view; holding
// the right button blocks ("Blocking"); Alt lets the mouse go; a click takes
// it back. Reports the pointer-lock state at each step, errors, screenshots.
// usage: node run_look_test.cjs "<url>/index.html?perf=1" <out prefix>
const { chromium } = require('playwright');
(async () => {
  const url = process.argv[2];
  const out = process.argv[3];
  const browser = await chromium.launch({ headless: !process.env.HEADFUL, args: ['--ignore-gpu-blocklist', '--use-gl=angle', '--use-angle=gl'] });
  const page = await browser.newPage({ viewport: { width: 1280, height: 720 }, deviceScaleFactor: 1 });
  const errors = [];
  page.on('console', m => { if (m.type() === 'error' || /error/i.test(m.text())) errors.push(m.text()); });
  page.on('pageerror', e => errors.push(String(e)));
  const locked = () => page.evaluate(() => document.pointerLockElement !== null);
  const shot = (n) => page.screenshot({ path: `${out}-${n}.png`, timeout: 120000 });
  const res = {};
  await page.goto(url, { waitUntil: 'load' });
  await page.waitForFunction(() => window.llAmbience, null, { timeout: 300000 });
  await page.waitForTimeout(2000);
  await page.mouse.click(640, 331);
  await page.keyboard.type('Tester');
  await page.keyboard.press('Enter');
  await page.waitForTimeout(4000);
  res.locked_before_click = await locked();
  await shot('free');
  await page.mouse.click(640, 360);
  await page.waitForTimeout(1500);
  res.locked_after_click = await locked();
  await shot('before-turn');
  for (let i = 0; i < 10; i++) { await page.mouse.move(640 + (i + 1) * 30, 360); await page.waitForTimeout(120); }
  await page.waitForTimeout(1500);
  await shot('after-turn');
  await page.mouse.down({ button: 'right' });
  await page.waitForTimeout(1500);
  await shot('blocking');
  await page.mouse.up({ button: 'right' });
  await page.waitForTimeout(800);
  await page.keyboard.down('Alt');
  await page.waitForTimeout(1500);
  res.locked_with_alt = await locked();
  await shot('alt');
  await page.keyboard.up('Alt');
  await page.waitForTimeout(800);
  await page.mouse.click(640, 360);
  await page.waitForTimeout(1500);
  res.locked_after_click_again = await locked();
  res.errors = errors.filter(e => !/material.*null/i.test(e)).slice(0, 20);
  require('fs').writeFileSync(out + '.json', JSON.stringify(res, null, 1));
  console.log(JSON.stringify(res));
  await browser.close();
})().catch(e => { console.error(e); process.exit(1); });
