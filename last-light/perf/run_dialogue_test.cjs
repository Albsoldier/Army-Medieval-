// Phase 16C (GRAPHICS_PHASE_16C_NPC_DIALOGUE.md): a conversation in a real
// browser (WebGL 2). With ?talktest=1 the game puts a settler in front of you.
// This starts the game, presses E to talk (screenshot), answers "How is the
// village?" (2), goes on (Space), opens "What do you know about..." (key of
// its row), resizes to a landscape phone and an upright tablet mid-conversation
// (screenshots), and ends it with Esc; it reports what the game said
// ("TALK_OPEN", "TALK_AT", "TALK_CLOSED") and any errors.
// usage: node run_dialogue_test.cjs <url> <out prefix>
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
  const waitFor = async (re, secs) => { for (let i = 0; i < secs * 2 && !logs.some(l => re.test(l)); i++) await page.waitForTimeout(500); };
  for (let i = 0; i < 20 && !logs.some(l => l.startsWith('TALK_OPEN')); i++) { await page.keyboard.press('e'); await page.waitForTimeout(1500); }
  await page.keyboard.press('Space');   // (all of the line at once)
  await page.waitForTimeout(2500);
  await page.screenshot({ path: `${out}-open.png`, timeout: 120000 });
  // "How is the village?" is the second answer when there's a request, else the first.
  const open = logs.find(l => l.startsWith('TALK_OPEN')) || '';
  const n = Number(open.split(' ').pop() || 0);
  await page.keyboard.press(n >= 5 ? '2' : '1');
  await waitFor(/^TALK_AT village/, 30);
  await page.keyboard.press('Space');
  await page.waitForTimeout(2500);
  await page.screenshot({ path: `${out}-village.png`, timeout: 120000 });
  await page.keyboard.press('Space');   // Continue, back to the start
  await waitFor(/^TALK_AT hub/, 30);
  for (const [w, h] of [[844, 390], [768, 1024]]) {
    await page.setViewportSize({ width: w, height: h });
    await page.waitForTimeout(3000);
    await page.screenshot({ path: `${out}-${w}x${h}.png`, timeout: 120000 });
  }
  await page.setViewportSize({ width: 1280, height: 720 });
  await page.waitForTimeout(1500);
  await page.keyboard.press('Escape');
  await waitFor(/^TALK_CLOSED/, 30);
  await page.waitForTimeout(1500);
  await page.screenshot({ path: `${out}-closed.png`, timeout: 120000 });
  const browserVoices = await page.evaluate(() => (window.speechSynthesis ? speechSynthesis.getVoices().length : -1));
  const said = logs.filter(l => /^TALK_/.test(l));
  const result = { load_ms: loadMs, said, opened: said.some(l => l.startsWith('TALK_OPEN')), village: said.some(l => l.startsWith('TALK_AT village')),
    back: said.some(l => l.startsWith('TALK_AT hub')), closed: said.includes('TALK_CLOSED'), browser_voices: browserVoices, errors };
  require('fs').writeFileSync(`${out}.json`, JSON.stringify(result, null, 1));
  console.log(JSON.stringify({ load_ms: loadMs, said, errors: errors.length }));
  await browser.close();
})().catch(e => { console.error(e); process.exit(1); });
