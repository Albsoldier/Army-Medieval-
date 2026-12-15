// PE1 step 2 (PE1_STEP2_CHARACTER_CUSTOMIZATION_REPORT.md): character looks in
// real browsers (WebGL 2), two players, one room on a room server.
// Each player, on the title screen, opens "Your survivor" with the keyboard,
// changes options with the arrow keys (player 1: plate armour, closed helmet,
// crimson clothes; player 2: leather armour, bare-headed, earth clothes), saves
// with Enter, then begins. Player 1 makes the room; player 2 joins with its
// invitation. The game's NET_SYNC lines (?nettest=1) give each player's own look
// and the look they see on the other: each must see the other's. Then player 2
// refreshes the page: their look must come back (kept in this browser) and
// player 1 must see it again. Screenshots: the character screen at desktop
// (1280x720), landscape phone (844x390) and upright phone (390x844) sizes, and
// player 1's view of the two together.
// usage: node run_appearance_test.cjs <game url> <api url> <out prefix> [--dev]
const { chromium } = require('playwright');
const fs = require('fs');
(async () => {
  const [game, api, out] = process.argv.slice(2);
  const dev = process.argv.includes('--dev');
  const browsers = [];
  const logs = [[], [], []];
  const errors = [];
  const t0 = Date.now();
  const q = `perf=1&mp=1&nettest=1&api=${encodeURIComponent(api)}${dev ? '&mpdev=1' : ''}`;
  const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
  const waitFor = async (pred, secs) => { for (let i = 0; i < secs * 4; i++) { if (pred()) return true; await sleep(250); } return pred(); };
  const result = { steps: {}, timeline: [] };
  const step = (k, v, detail) => { result.steps[k] = v; result.timeline.push(`${((Date.now() - t0) / 1000).toFixed(0)}s ${k} ${v ? 'PASS' : 'FAIL'} ${detail ?? ''}`); console.log(result.timeline[result.timeline.length - 1]); };
  const lastSync = (i, after = 0) => {
    const s = logs[i].filter((l) => l.at >= after && l.text.startsWith('NET_SYNC '));
    if (!s.length) return null;
    const text = s[s.length - 1].text;
    const self = (text.match(/ look=(\S+)/) || [])[1];
    const at = (text.split(' at=')[1] || '').trim().split(' ').filter(Boolean).map((r) => { const p = r.split(':'); return { n: Number(p[0]), anim: p[2], look: p[3] }; });
    return { self, remotes: at };
  };
  async function open(i, url, viewport) {
    const browser = await chromium.launch({ headless: !process.env.HEADFUL, args: ['--ignore-gpu-blocklist', '--use-gl=angle', '--use-angle=gl'] });
    browsers.push(browser);
    const ctx = await browser.newContext({ viewport, deviceScaleFactor: 1 });
    const page = await ctx.newPage();
    page.on('console', (m) => { const text = m.text(); if (m.type() === 'error') errors.push(`P${i + 1}: ${text}`); logs[i].push({ at: Date.now() - t0, text }); });
    page.on('pageerror', (e) => errors.push(`P${i + 1}: ${e}`));
    await page.goto(url, { waitUntil: 'load' });
    await page.waitForFunction(() => window.llAmbience, null, { timeout: 300000 });
    await sleep(3000);
    await page.mouse.click(4, 4);   // (focus the game; a corner, away from the menu)
    return page;
  }
  const press = async (page, keys) => { for (const k of keys) { await page.keyboard.press(k); await sleep(700); } };
  // The character screen from the title: Down to Begin, Down to "Your survivor", Enter.
  const openScreen = async (page) => { await press(page, ['ArrowDown', 'ArrowDown', 'Enter']); await sleep(4000); };   // (the first Down leaves the name field for Begin)

  // Upright phone: the screen alone (no room).
  {
    const p = await open(2, `${game}?perf=1`, { width: 390, height: 844 });
    await openScreen(p);
    await p.screenshot({ path: `${out}-screen-390x844.png`, timeout: 120000 });
    await press(p, ['ArrowLeft', 'ArrowDown', 'ArrowRight', 'ArrowRight']);
    await sleep(2500);
    await p.screenshot({ path: `${out}-screen-390x844-changed.png`, timeout: 120000 });
    await press(p, ['Escape']);
    await browsers[0].close();
    browsers.length = 0;
  }
  // Player 1, desktop: plate, closed helmet, crimson.
  const p1 = await open(0, `${game}?${q}&room=new`, { width: 1280, height: 720 });
  await openScreen(p1);
  await p1.screenshot({ path: `${out}-screen-1280x720.png`, timeout: 120000 });
  await press(p1, ['ArrowLeft', 'ArrowDown', 'ArrowLeft', 'ArrowDown', 'ArrowRight', 'ArrowRight']);
  await sleep(2500);
  await p1.screenshot({ path: `${out}-screen-1280x720-changed.png`, timeout: 120000 });
  await press(p1, ['Enter']);   // Save
  await sleep(1500);
  await press(p1, ['Enter']);   // Begin
  await waitFor(() => logs[0].some((l) => l.text.startsWith('NET_JOINED ')), 120);
  const inv = new URL(p1.url()).searchParams.get('invite');
  step('p1_made_room', !!inv, inv ? 'invitation in the address' : 'no invitation');
  // Player 2, landscape phone: leather, no headgear, earth.
  const p2url = `${game}?${q}&invite=${inv}`;
  const p2 = await open(1, p2url, { width: 844, height: 390 });
  await openScreen(p2);
  await p2.screenshot({ path: `${out}-screen-844x390.png`, timeout: 120000 });
  await press(p2, ['ArrowRight', 'ArrowRight', 'ArrowRight', 'ArrowDown', 'ArrowRight', 'ArrowDown', 'ArrowRight']);
  await press(p2, ['Enter']);   // Save
  await sleep(1500);
  await press(p2, ['Enter']);   // Begin
  step('p2_joined', await waitFor(() => logs[1].some((l) => l.text.startsWith('NET_JOINED ')), 120));
  const want1 = 'plate/closed_helm';
  const want2 = 'leather/none';
  const seesEach = (after) => {
    const a = lastSync(0, after); const b = lastSync(1, after);
    return a && b && a.self === want1 && b.self === want2 && a.remotes.length === 1 && b.remotes.length === 1 && a.remotes[0].look === want2 && b.remotes[0].look === want1;
  };
  const ok = await waitFor(() => seesEach(0), 120);
  const a = lastSync(0); const b = lastSync(1);
  step('each_sees_the_others_look', ok, `P1 is ${a?.self}, sees ${a?.remotes.map((r) => r.look)}; P2 is ${b?.self}, sees ${b?.remotes.map((r) => r.look)}`);
  await press(p1, ['h']);
  await sleep(4000);
  await p1.screenshot({ path: `${out}-together.png`, timeout: 120000 });
  // Player 2 refreshes: the same look comes back, and player 1 sees it.
  const before = Date.now() - t0;
  await p2.reload({ waitUntil: 'load' });
  await p2.waitForFunction(() => window.llAmbience, null, { timeout: 300000 });
  await sleep(3000);
  await p2.mouse.click(4, 4);
  await press(p2, ['Enter']);   // Continue
  const back = await waitFor(() => seesEach(before + 1), 150);
  const a2 = lastSync(0, before + 1); const b2 = lastSync(1, before + 1);
  step('refresh_keeps_look', back, `after the refresh P2 is ${b2?.self}, P1 sees ${a2?.remotes.map((r) => r.look)}`);
  result.errors = errors.filter((e) => !/favicon|AudioContext|net::ERR/.test(e)).slice(0, 20);
  result.pass = Object.values(result.steps).every(Boolean);
  fs.writeFileSync(`${out}.json`, JSON.stringify(result, null, 2));
  for (const br of browsers) await br.close();
  console.log(result.pass ? 'LOOK_BROWSER PASS' : 'LOOK_BROWSER FAIL');
  process.exit(result.pass ? 0 : 1);
})().catch((e) => { console.error(e); process.exit(2); });
