// Phase 9A (GRAPHICS_PHASE_9A_MELEE_COMBAT_ANIMATIONS.md): the combat clips
// in a real browser (WebGL 2): the game starts and bakes its combat clips
// (logged), the right mouse held shows the guard (block) pose, Space swings,
// and any errors. A new game has no sword or soldiers: those are checked
// natively (tools/combat_shots.gd); the web benchmark's ?combatbench=1 scene
// measures a fight of thirty soldiers.
// usage: node run_combat_test.cjs "<url>/index.html?perf=1[&combatAnimations=0]" <out prefix>
const { chromium } = require('playwright');
(async () => {
  const url = process.argv[2];
  const out = process.argv[3];
  const browser = await chromium.launch({ headless: !process.env.HEADFUL, args: ['--ignore-gpu-blocklist', '--use-gl=angle', '--use-angle=gl'] });
  const page = await browser.newPage({ viewport: { width: 1280, height: 720 }, deviceScaleFactor: 1 });
  const errors = [];
  const logs = [];
  page.on('console', m => { const t = m.text(); if (/Combat clips/.test(t)) logs.push(t); if (m.type() === 'error' || /error/i.test(t)) errors.push(t); });
  page.on('pageerror', e => errors.push(String(e)));
  const shot = (n) => page.screenshot({ path: `${out}-${n}.png`, timeout: 120000 });
  await page.goto(url, { waitUntil: 'load' });
  await page.waitForFunction(() => window.llAmbience, null, { timeout: 300000 });
  await page.waitForTimeout(2000);
  await page.mouse.click(640, 331);
  await page.keyboard.type('Tester');
  await page.keyboard.press('Enter');
  await page.waitForTimeout(4000);
  await page.keyboard.press('h');   // the help panel away, to see the character
  await page.waitForTimeout(800);
  await page.mouse.click(640, 360);   // take the mouse
  await page.waitForTimeout(1500);
  await shot('idle');
  await page.mouse.down({ button: 'right' });
  await page.waitForTimeout(2000);
  await shot('block');
  await page.mouse.up({ button: 'right' });
  await page.waitForTimeout(1000);
  await page.keyboard.press('Space');
  await page.waitForTimeout(250);
  await shot('swing');
  require('fs').writeFileSync(out + '.json', JSON.stringify({ logs, errors: errors.filter(e => !/material.*null/i.test(e)).slice(0, 20) }, null, 1));
  console.log(JSON.stringify({ logs, errors: errors.length }));
  await browser.close();
})().catch(e => { console.error(e); process.exit(1); });
