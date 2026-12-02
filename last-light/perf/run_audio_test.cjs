// Phase 6C (GRAPHICS_PHASE_6C_AMBIENT_AUDIO.md): the ambient sound in a real
// browser. Watches every Web Audio context the page makes, and checks:
// silent (suspended) before any click, as browsers require; running after a
// click; still running, with the same players, after switching tabs away and
// back; and what plays in clear weather and in a storm.
// usage: node run_audio_test.cjs <base url> <out.json>
const { chromium } = require('playwright');
(async () => {
  const base = process.argv[2];
  const out = process.argv[3];
  const browser = await chromium.launch({ headless: !process.env.HEADFUL,
    // The normal rule of real browsers: no sound before the user interacts.
    args: ['--ignore-gpu-blocklist', '--use-gl=angle', '--use-angle=gl', '--autoplay-policy=document-user-activation-required'] });
  const context = await browser.newContext({ viewport: { width: 1280, height: 720 } });
  await context.addInitScript(() => {
    window.__ctxs = [];
    const Orig = window.AudioContext;
    window.AudioContext = class extends Orig {
      // As a browser's autoplay rule does: no sound until the page resumes it
      // after the user interacts (this Chromium, under automation, doesn't
      // enforce the rule itself, so it is done here).
      constructor(...a) { super(...a); window.__ctxs.push(this); this.suspend(); }
    };
  });
  const result = { steps: [] };
  const errors = [];
  const states = (p) => p.evaluate(() => ({ contexts: window.__ctxs.map(c => c.state),
    visibility: document.visibilityState, ambience: window.llAmbience || null }));
  const page = await context.newPage();
  page.on('console', m => { if (m.type() === 'error') errors.push(m.text()); });
  page.on('pageerror', e => errors.push(String(e)));
  await page.goto(base + '?perf=1&weather=clear', { waitUntil: 'load' });
  await page.waitForFunction(() => window.llAmbience, null, { timeout: 240000 });
  await page.waitForTimeout(3000);
  result.steps.push({ step: 'loaded, no click yet', ...(await states(page)) });
  await page.mouse.click(640, 360);
  await page.waitForTimeout(4000);
  result.steps.push({ step: 'after a click', ...(await states(page)) });
  // Away from the tab: the browser hides it and then freezes it, as it does to
  // a background tab; then it comes back.
  const cdp = await context.newCDPSession(page);
  await cdp.send('Emulation.setFocusEmulationEnabled', { enabled: false }).catch(() => {});
  await page.evaluate(() => { Object.defineProperty(document, 'visibilityState', { value: 'hidden', configurable: true });
    document.dispatchEvent(new Event('visibilitychange')); window.dispatchEvent(new Event('blur')); });
  await cdp.send('Page.setWebLifecycleState', { state: 'frozen' });
  await new Promise(r => setTimeout(r, 5000));
  await cdp.send('Page.setWebLifecycleState', { state: 'active' });
  await page.evaluate(() => { Object.defineProperty(document, 'visibilityState', { value: 'visible', configurable: true });
    document.dispatchEvent(new Event('visibilitychange')); window.dispatchEvent(new Event('focus')); });
  await page.waitForTimeout(4000);
  result.steps.push({ step: 'tab hidden and frozen for 5 s, then back', ...(await states(page)) });
  await page.mouse.click(640, 360);
  await page.waitForTimeout(3000);
  result.steps.push({ step: 'back, after another click', ...(await states(page)) });
  await page.close();
  // A storm: rain, wind and thunder.
  const storm = await context.newPage();
  storm.on('pageerror', e => errors.push(String(e)));
  await storm.goto(base + '?perf=1&weather=storm', { waitUntil: 'load' });
  await storm.waitForFunction(() => window.llAmbience, null, { timeout: 240000 });
  await storm.mouse.click(640, 360);
  await storm.waitForTimeout(8000);
  result.steps.push({ step: 'storm, after a click', ...(await states(storm)) });
  result.errors = errors.filter(e => !/material.*null/i.test(e)).slice(0, 20);
  require('fs').writeFileSync(out, JSON.stringify(result, null, 1));
  console.log(JSON.stringify(result, null, 1));
  await browser.close();
})();
