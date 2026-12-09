// Phase 14C (GRAPHICS_PHASE_14C_SETTLEMENT_UPGRADES.md): upgrading a building in
// a real browser (WebGL 2). With ?entertest=1&upgradetest=1 the game puts a
// cottage up in front of you (with the materials for its upgrades). This
// starts the game, screenshots it at level 1, presses P (the work begins:
// scaffolding), screenshots that, holds E to help the work until the game
// says it's done, screenshots the cottage at level 2 from outside and from
// inside (walking in, W), resizes to a phone, and reports what the game said
// ("UPGRADE_START house 2", "UPGRADE_DONE house 2", "ROOM_IN house") and errors.
// usage: node run_upgrade_test.cjs <url> <out prefix>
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
  await page.keyboard.press('h');
  await page.waitForTimeout(1500);
  await page.screenshot({ path: `${out}-level1.png`, timeout: 120000 });
  await page.keyboard.press('p');
  for (let i = 0; i < 40 && !logs.some(l => l.startsWith('UPGRADE_START')); i++) await page.waitForTimeout(500);
  await page.waitForTimeout(2500);
  await page.screenshot({ path: `${out}-work.png`, timeout: 120000 });
  // Help the work along (E), until it's done (or 6 minutes: a software renderer runs about a frame a second).
  for (let i = 0; i < 180 && !logs.some(l => l.startsWith('UPGRADE_DONE')); i++) {
    await page.keyboard.press('e');
    await page.waitForTimeout(2000);
  }
  await page.waitForTimeout(2500);
  await page.screenshot({ path: `${out}-level2.png`, timeout: 120000 });
  await page.keyboard.down('w');
  for (let i = 0; i < 120 && !logs.some(l => l.startsWith('ROOM_IN')); i++) await page.waitForTimeout(500);
  await page.keyboard.up('w');
  await page.waitForTimeout(2500);
  await page.screenshot({ path: `${out}-level2-inside.png`, timeout: 120000 });
  await page.setViewportSize({ width: 844, height: 390 });
  await page.waitForTimeout(2500);
  await page.screenshot({ path: `${out}-level2-inside-844x390.png`, timeout: 120000 });
  const said = logs.filter(l => /ROOM_|ENTER_TEST_SETUP|UPGRADE_/.test(l));
  const result = { load_ms: loadMs, said, started: said.some(l => l.startsWith('UPGRADE_START house 2')),
    finished: said.some(l => l.startsWith('UPGRADE_DONE house 2')), walked_in: said.some(l => l.startsWith('ROOM_IN house')), errors };
  require('fs').writeFileSync(`${out}.json`, JSON.stringify(result, null, 1));
  console.log(JSON.stringify({ load_ms: loadMs, said, errors: errors.length }));
  await browser.close();
})().catch(e => { console.error(e); process.exit(1); });
