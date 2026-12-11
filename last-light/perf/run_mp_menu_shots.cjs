// MP3: screenshots of the multiplayer menus (?mpmenu=menu|create|join|browse),
// on a desktop (1280x720) and a phone held upright (390x844).
// usage: node run_mp_menu_shots.cjs <game url> <api url> <out dir>
const { chromium } = require('playwright');
(async () => {
  const [game, api, out] = process.argv.slice(2);
  const b = await chromium.launch({ headless: !process.env.HEADFUL, args: ['--ignore-gpu-blocklist', '--use-gl=angle', '--use-angle=gl'] });
  const errors = [];
  for (const [w, h, tag] of [[1280, 720, 'desktop'], [390, 844, 'phone']]) {
    for (const screen of ['menu', 'create', 'join', 'browse']) {
      const ctx = await b.newContext({ viewport: { width: w, height: h }, deviceScaleFactor: 1 });
      const page = await ctx.newPage();
      page.on('pageerror', (e) => errors.push(String(e)));
      await page.goto(`${game}?perf=1&mpdev=1&api=${encodeURIComponent(api)}&mpmenu=${screen}`, { waitUntil: 'load' });
      await page.waitForFunction(() => window.llAmbience, null, { timeout: 300000 });
      await page.keyboard.press('F3');
      await page.waitForTimeout(screen === 'browse' ? 9000 : 6000);
      await page.screenshot({ path: `${out}/menu-${screen}-${tag}.png`, timeout: 120000 });
      await ctx.close();
      console.log('shot', screen, tag);
    }
  }
  console.log(JSON.stringify({ errors }));
  await b.close();
})().catch((e) => { console.error(e); process.exit(1); });
