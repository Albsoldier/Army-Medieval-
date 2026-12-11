// MP3 (MULTIPLAYER_MP3_LOBBIES_AND_INVITATIONS.md): a lobby in real browsers
// (WebGL 2), one browser per player. Player 1 makes a private lobby
// (?mp=1&lobby=new) and its address carries the invitation; the others open the
// game with that invitation. Each guest presses Enter on the lobby screen
// (Ready), then the host presses Enter (Start): everyone must be in the game and
// see the others moving (MP2). Then player 2 refreshes and must be back in once.
// Screenshots: the lobby on a desktop (1280x720), a phone held upright (390x844)
// and sideways (844x390).
// usage: node run_mp_lobby_test.cjs <game url> <api url> <out prefix> <players> [--dev]
const { chromium } = require('playwright');
const fs = require('fs');
(async () => {
  const [game, api, out, nArg] = process.argv.slice(2);
  const N = Number(nArg || 2);
  const dev = process.argv.includes('--dev');
  const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
  const t0 = Date.now();
  const browsers = [], pages = [], logs = [], errors = [];
  const sizes = [[1280, 720], [390, 844], [844, 390]];
  const base = `perf=1&mp=1&nettest=1&api=${encodeURIComponent(api)}${dev ? '&mpdev=1' : ''}`;
  const lobbies = (i) => logs[i].filter((l) => l.text.startsWith('NET_LOBBY ')).map((l) => {
    const [, room, phase, min, ...ms] = l.text.split(' ');
    return { at: l.at, room, phase, min: Number(min), members: ms.filter(Boolean).map((m) => ({ n: Number(m.split(':')[0]), flags: m.split(':')[1] || '' })) };
  });
  const lastLobby = (i) => { const l = lobbies(i); return l[l.length - 1]; };
  const syncs = (i) => logs[i].filter((l) => l.text.startsWith('NET_SYNC '));
  const waitFor = async (pred, secs) => { for (let k = 0; k < secs * 4; k++) { if (pred()) return true; await sleep(250); } return pred(); };
  async function open(i, url) {
    const b = await chromium.launch({ headless: !process.env.HEADFUL, args: ['--ignore-gpu-blocklist', '--use-gl=angle', '--use-angle=gl'] });
    browsers[i] = b;
    const [w, h] = sizes[i] ?? [480, 270];
    const ctx = await b.newContext({ viewport: { width: w, height: h }, deviceScaleFactor: 1, hasTouch: i === 1 || i === 2 });
    const page = await ctx.newPage();
    logs[i] = logs[i] || [];
    page.on('console', (m) => { const text = m.text(); if (m.type() === 'error') errors.push(`P${i + 1}: ${text}`); logs[i].push({ at: Date.now() - t0, text }); });
    page.on('pageerror', (e) => errors.push(`P${i + 1}: ${e}`));
    await page.goto(url, { waitUntil: 'load' });
    await page.waitForFunction(() => window.llAmbience, null, { timeout: 300000 });
    await page.keyboard.press('F3');   // (the developer overlay off, for the screenshots)
    pages[i] = { page, ctx };
    return page;
  }
  const result = { players: N, steps: {}, timeline: [] };
  const step = (k, v, d) => { result.steps[k] = v; const s = `${((Date.now() - t0) / 1000).toFixed(0)}s ${k} ${v ? 'PASS' : 'FAIL'} ${d ?? ''}`; result.timeline.push(s); console.log(s); };
  // Player 1: a private lobby, two needed to start.
  const P1 = await open(0, `${game}?${base}&lobby=new&lobbyname=${encodeURIComponent('The Ember Hall')}&min=2`);
  await waitFor(() => lastLobby(0)?.phase === 'lobby', 90);
  await sleep(2500);
  const invite = new URL(P1.url()).searchParams.get('invite') || '';
  step('p1_lobby_made', /^[A-Z2-9]{6}-[A-Z2-9]{10}$/.test(invite), invite.slice(0, 8) + '…');
  await P1.screenshot({ path: `${out}-host-alone.png`, timeout: 120000 });
  // The others, with the invitation from the address.
  for (let i = 1; i < N; i++) {
    await open(i, `${game}?${base}&invite=${invite}`);
    const ok = await waitFor(() => lastLobby(i)?.phase === 'lobby', 90);
    if (!ok) step(`p${i + 1}_in_lobby`, false);
  }
  step('everyone_in_lobby', await waitFor(() => (lastLobby(0)?.members.length ?? 0) === N && pages.every((_, i) => (lastLobby(i)?.members.length ?? 0) === N), 120),
    pages.map((_, i) => lastLobby(i)?.members.length).join(','));
  await sleep(3000);
  await P1.screenshot({ path: `${out}-host-full.png`, timeout: 120000 });
  if (N >= 2) await pages[1].page.screenshot({ path: `${out}-phone-upright.png`, timeout: 120000 });
  if (N >= 3) await pages[2].page.screenshot({ path: `${out}-phone-sideways.png`, timeout: 120000 });
  // Each guest: Enter = Ready (the first button). Then the host: Enter = Start.
  for (let i = 1; i < N; i++) { await pages[i].page.mouse.click(5, 5); await pages[i].page.keyboard.press('Enter'); }
  const allReady = await waitFor(() => (lastLobby(0)?.members ?? []).filter((m) => !m.flags.includes('H')).every((m) => m.flags.includes('R')), 120);
  step('guests_ready', allReady, (lastLobby(0)?.members ?? []).map((m) => `${m.n}:${m.flags}`).join(' '));
  await sleep(2500);
  await P1.screenshot({ path: `${out}-host-all-ready.png`, timeout: 120000 });
  const goAt = Date.now();
  await P1.mouse.click(5, 5);
  await P1.keyboard.press('Enter');
  const started = await waitFor(() => pages.every((_, i) => lastLobby(i)?.phase === 'playing'), 180);
  result.start_to_all_playing_ms = Date.now() - goAt;
  step('host_starts_everyone_playing', started, `${(result.start_to_all_playing_ms / 1000).toFixed(1)} s to reach all ${N}`);
  // In the game: everyone sees everyone (MP2 on after the start).
  const seen = await waitFor(() => pages.every((_, i) => { const s = syncs(i); const l = s[s.length - 1]; return l && / remotes=(\d+)/.exec(l.text)?.[1] == String(N - 1); }), 240);
  step('everyone_sees_everyone_in_game', seen, pages.map((_, i) => { const s = syncs(i); return / remotes=(\d+)/.exec(s[s.length - 1]?.text ?? '')?.[1]; }).join(','));
  await sleep(2000);
  await P1.screenshot({ path: `${out}-in-game.png`, timeout: 120000 });
  // Player 2 refreshes: back in once (its address still has the invitation).
  if (N >= 2) {
    const before = logs[1].length;
    await pages[1].page.reload({ waitUntil: 'load' });
    await pages[1].page.waitForFunction(() => window.llAmbience, null, { timeout: 300000 });
    const back = await waitFor(() => logs[1].slice(before).some((l) => l.text.startsWith('NET_JOINED ')), 120);
    // (the host's page hears it with its next frames: with many software-rendered
    // browsers on one machine that can be many seconds)
    await waitFor(() => (lastLobby(0)?.members ?? []).every((m) => !m.flags.includes('A')), 90);
    const l = lastLobby(0);
    step('refresh_returns_once', back && l?.members.length === N && l.members.every((m) => !m.flags.includes('A')), `back ${back}; host sees ${l?.members.length} (${l?.members.map((m) => m.flags).join(',')})`);
  }
  result.errors = [...new Set(errors.map((e) => e.replace(/^P\d+: /, '')))].slice(0, 12);
  result.error_count = errors.length;
  result.ok = Object.values(result.steps).every(Boolean);
  fs.writeFileSync(`${out}.json`, JSON.stringify(result, null, 1));
  for (const b of browsers) { try { await b.close(); } catch {} }
  process.exit(result.ok ? 0 : 2);
})().catch((e) => { console.error(e); process.exit(1); });
