// Phase 14B (GRAPHICS_PHASE_14B_ENTERABLE_BUILDINGS.md): walking into a
// building in a real browser (WebGL 2). With ?entertest=1 the game puts a
// cottage up in front of you, its door towards the camera. This starts the
// game, walks in through the door (W held), screenshots inside (the roof cut
// away), resizes to a landscape phone and an upright tablet inside, walks out
// (S held), and reports what the game said ("ROOM_IN house", "ROOM_OUT") and
// any errors.
// usage: node run_enterable_test.cjs <url> <out prefix>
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
  await page.waitForTimeout(4000);
  await page.keyboard.press('h');   // (the controls list, out of the way)
  await page.waitForTimeout(1500);
  await page.screenshot({ path: `${out}-door.png`, timeout: 120000 });
  // (A software renderer runs a frame a second or so: hold W until the game says you're in, up to 60 s.)
  await page.keyboard.down('w');
  for (let i = 0; i < 120 && !logs.some(l => l.startsWith('ROOM_IN')); i++) await page.waitForTimeout(500);
  await page.keyboard.up('w');
  const inMs = Date.now();
  await page.waitForTimeout(2500);
  await page.screenshot({ path: `${out}-inside.png`, timeout: 120000 });
  for (const [w, h] of [[844, 390], [768, 1024]]) {
    await page.setViewportSize({ width: w, height: h });
    await page.waitForTimeout(2500);
    await page.screenshot({ path: `${out}-inside-${w}x${h}.png`, timeout: 120000 });
  }
  await page.setViewportSize({ width: 1280, height: 720 });
  await page.waitForTimeout(1500);
  await page.keyboard.down('s');
  for (let i = 0; i < 120 && !logs.includes('ROOM_OUT'); i++) await page.waitForTimeout(500);
  await page.waitForTimeout(1500);
  await page.keyboard.up('s');
  await page.waitForTimeout(2500);
  await page.screenshot({ path: `${out}-out.png`, timeout: 120000 });
  const said = logs.filter(l => /ROOM_|ENTER_TEST_SETUP/.test(l));
  const result = { load_ms: loadMs, said, went_in: said.some(l => l.startsWith('ROOM_IN house')), came_out: said.includes('ROOM_OUT'), errors };
  require('fs').writeFileSync(`${out}.json`, JSON.stringify(result, null, 1));
  console.log(JSON.stringify({ load_ms: loadMs, said, errors: errors.length }));
  await browser.close();
})().catch(e => { console.error(e); process.exit(1); });
