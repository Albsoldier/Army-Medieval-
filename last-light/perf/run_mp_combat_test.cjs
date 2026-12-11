// MP5 (MULTIPLAYER_MP5_COOPERATIVE_COMBAT.md): N players in real browsers
// fighting the host's enemies together. Player 1 makes the room (and is its
// host); the others join with its invitation. Through the ?nettest=1 hook
// (window.llTest: give a sword, make it night, put a wolf by the host, step up
// to the nearest enemy, strike with the game's own attack):
//   1. a dire wolf (26 health) appears for everyone;
//   2. everyone steps up to it and strikes at once (steel swords, 10): the
//      room applies three blows, the wolf falls once for everyone, and one
//      player gets its loot;
//   3. a grey wolf hunts the party: its bites reach players through the room;
//   4. player 2 refreshes mid-fight: back with the live enemy as it is.
// usage: node run_mp_combat_test.cjs <game url> <api url> <out prefix> <players> [--dev]
const { chromium } = require('playwright');
const fs = require('fs');
(async () => {
  const [game, api, out, nArg] = process.argv.slice(2);
  const N = Number(nArg || 2);
  const dev = process.argv.includes('--dev');
  const browsers = [];
  const pages = [];
  const logs = [];
  const errors = [];
  const t0 = Date.now();
  const q = `perf=1&mp=1&nettest=1&api=${encodeURIComponent(api)}${dev ? '&mpdev=1' : ''}`;
  const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
  const waitFor = async (pred, secs) => { for (let i = 0; i < secs * 4; i++) { if (pred()) return true; await sleep(250); } return pred(); };
  const lines = (i, re, from = 0) => logs[i].slice(from).filter((l) => re.test(l.text));
  async function open(i, url) {
    const browser = await chromium.launch({ headless: !process.env.HEADFUL, args: ['--ignore-gpu-blocklist', '--use-gl=angle', '--use-angle=gl'] });
    browsers[i] = browser;
    const big = (i < 2 && N <= 4) || i === 0;
    const ctx = await browser.newContext({ viewport: big ? { width: 1280, height: 720 } : { width: 480, height: 270 }, deviceScaleFactor: 1 });
    const page = await ctx.newPage();
    logs[i] = logs[i] || [];
    page.on('console', (m) => { const text = m.text(); if (m.type() === 'error') errors.push(`P${i + 1}: ${text}`); logs[i].push({ at: Date.now() - t0, text }); });
    page.on('pageerror', (e) => errors.push(`P${i + 1}: ${e}`));
    await page.goto(url, { waitUntil: 'load' });
    await page.waitForFunction(() => window.llAmbience, null, { timeout: 300000 });
    await page.mouse.click(big ? 640 : 240, big ? 360 : 135);
    await page.keyboard.press('Enter');
    pages[i] = { page, ctx, big };
    return page;
  }
  const test = (i, cmd) => pages[i].page.evaluate((c) => window.llTest && window.llTest(c), cmd);
  const all = (cmd) => Promise.all(pages.map((_, i) => test(i, cmd)));
  const result = { players: N, steps: {}, timeline: [] };
  const step = (k, v, detail) => { result.steps[k] = v; result.timeline.push(`${((Date.now() - t0) / 1000).toFixed(0)}s ${k} ${v ? 'PASS' : 'FAIL'} ${detail ?? ''}`); console.log(result.timeline[result.timeline.length - 1]); };
  const slow = N >= 8 ? 3 : 1;
  await open(0, `${game}?${q}&room=new`);
  await waitFor(() => lines(0, /^NET_JOINED /).length > 0, 90);
  for (let i = 1; i < N; i++) {
    const inv = new URL(pages[0].page.url()).searchParams.get('invite');
    await open(i, `${game}?${q}&${inv ? `invite=${inv}` : `room=${lines(0, /^NET_JOINED /)[0].text.split(' ')[1]}`}`);
    await waitFor(() => lines(i, /^NET_JOINED /).length > 0, 90);
  }
  // Swords in everyone's saved kit (the room reads it again), and night.
  await all('sword');
  await test(0, 'night');
  let kits = false;
  for (let k = 0; k < 6 && !kits; k++) {
    kits = await waitFor(() => pages.every((_, i) => lines(i, /^NET_PROPS kit .*"sw": 1/).length > 0), 15 * slow);
    if (!kits) await Promise.all(pages.map((_, i) => (lines(i, /^NET_PROPS kit .*"sw": 1/).length ? null : test(i, 'sword'))));   // (again, once the room is ready)
  }
  step('everyone_has_a_sword_in_kit', kits, pages.map((_, i) => lines(i, /^NET_PROPS kit/).length > 0).join(','));
  // 1. A dire wolf beside the host: everyone sees it.
  await test(0, 'wolf dire');
  await waitFor(() => lines(0, /^NET_COMBAT enemy \d+ dire/).length > 0, 30);
  const id = (lines(0, /^NET_COMBAT enemy \d+ dire/)[0] || { text: 'x x x' }).text.split(' ')[2];
  const seen = await waitFor(() => pages.every((_, i) => lines(i, new RegExp(`^NET_COMBAT enemy ${id} dire hp 26`)).length > 0), 60 * slow);
  step('enemy_seen_by_everyone', seen, `dire wolf ${id}: ${pages.map((_, i) => lines(i, new RegExp(`^NET_COMBAT enemy ${id} `)).length > 0).join(',')}`);
  // 2. Everyone steps up to it and strikes at once.
  const mark = pages.map((_, i) => logs[i].length);
  let rounds = 0;
  while (rounds < 4 && !pages.every((_, i) => lines(i, new RegExp(`^NET_COMBAT died ${id} `), mark[i]).length > 0)) {
    rounds++;
    await all('hitnear go');
    await sleep(3000 * slow);   // (the room hears each jump: one every 2 s, and slow pages here)
    if (rounds === 1) {
      await pages[0].page.screenshot({ path: `${out}-host-fight.png`, timeout: 120000 });
      if (pages[1].big) await pages[1].page.screenshot({ path: `${out}-guest-fight.png`, timeout: 120000 });
    }
    await all('hitnear');
    await waitFor(() => pages.every((_, i) => lines(i, new RegExp(`^NET_COMBAT died ${id} `), mark[i]).length > 0), 20 * slow);
  }
  const hits = pages.map((_, i) => lines(i, new RegExp(`^NET_COMBAT hit ${id} -10`), mark[i]).length);
  const totalHits = hits.reduce((a, b) => a + b, 0);
  const died = pages.map((_, i) => lines(i, new RegExp(`^NET_COMBAT died ${id} `), mark[i]).length);
  const loot = pages.filter((_, i) => lines(i, /^NET_COMBAT loot /, mark[i]).length > 0).length;
  step('struck_together_falls_once', totalHits === 3 && died.every((d) => d === 1) && loot === 1,
    `${rounds} round(s): blows that landed ${hits.join(',')} (3 needed for 26); fell once for each ${died.join(',')}; loot to ${loot} player`);
  await pages[0].page.screenshot({ path: `${out}-host-after.png`, timeout: 120000 });
  // 3. A grey wolf hunts the party: bites reach players through the room.
  const markB = pages.map((_, i) => logs[i].length);
  await test(0, 'night');   // (night again: by day wolves flee)
  await test(0, 'away');   // (the host steps away: the wolf, by another player, goes for them)
  await sleep(1000 * slow);
  await test(0, 'wolf grey party');
  const dbg = setInterval(() => test(0, 'dbg').catch(() => {}), 4000);
  const bit = await waitFor(() => pages.slice(1).some((_, i) => lines(i + 1, /^NET_COMBAT bitten /, markB[i + 1]).length > 0)
    || lines(0, /^NET_COMBAT enemy \d+ grey/, markB[0]).length > 0 && pages.length === 1, 60 * slow);
  clearInterval(dbg);
  const bitten = pages.map((_, i) => lines(i, /^NET_COMBAT bitten /, markB[i]).length);
  step('host_wolf_bites_through_room', bit, `bites taken by guests: ${bitten.slice(1).join(',')} (the host's own bites stay in its game)`);
  // 4. Player 2 refreshes mid-fight: back with the live grey wolf.
  if (N >= 2) {
    const grey = (lines(0, /^NET_COMBAT enemy \d+ grey/, markB[0])[0] || { text: 'x x x' }).text.split(' ')[2];
    const before = logs[1].length;
    await pages[1].page.reload({ waitUntil: 'load' });
    await pages[1].page.waitForFunction(() => window.llAmbience, null, { timeout: 300000 });
    await pages[1].page.mouse.click(pages[1].big ? 640 : 240, pages[1].big ? 360 : 135);
    await pages[1].page.keyboard.press('Enter');
    const back = await waitFor(() => lines(1, new RegExp(`^NET_COMBAT enemy ${grey} grey`), before).length > 0
      || lines(0, new RegExp(`^NET_COMBAT died ${grey} `)).length > 0, 120 * slow);
    const deadMeanwhile = lines(0, new RegExp(`^NET_COMBAT died ${grey} `)).length > 0;
    step('refresh_mid_fight', back, deadMeanwhile ? `the wolf fell meanwhile (${grey})` : `back with the grey wolf ${grey} as it is`);
  }
  // 5. Soldiers: the host and player 2 each recruit one; everyone sees both.
  if (N >= 2) {
    const markS = pages.map((_, i) => logs[i].length);
    await test(0, 'soldier archer');
    await test(1, 'soldier legionary');
    const seenS = await waitFor(() => pages.every((_, i) => lines(i, /^NET_COMBAT soldier of seat \d+: (archer|legionary)/, markS[i]).length >= (i <= 1 ? 1 : 2)), 60 * slow);
    step('soldiers_seen_by_everyone', seenS, pages.map((_, i) => lines(i, /^NET_COMBAT soldier of seat/, markS[i]).length).join(','));
  }
  result.errors = [...new Set(errors.map((e) => e.replace(/^P\d+: /, '')))].slice(0, 20);
  result.error_count = errors.length;
  result.combat_lines = logs.map((l) => l.filter((x) => /^NET_(COMBAT|TEST)/.test(x.text)).slice(0, 80).map((x) => `${(x.at / 1000).toFixed(0)}s ${x.text}`));
  result.ok = Object.values(result.steps).every(Boolean);
  fs.writeFileSync(`${out}.json`, JSON.stringify(result, null, 1));
  console.log(JSON.stringify({ ok: result.ok, steps: result.steps }));
  for (const b of browsers) { try { await b.close(); } catch {} }
  process.exit(result.ok ? 0 : 2);
})().catch((e) => { console.error(e); process.exit(1); });
