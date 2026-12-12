// Run from the repository root with Playwright and Chromium available to Node.
// Use Silas's browser mock. No native calls, recordings, or external pages.
const { chromium } = require("playwright");
const { buildSync } = require("esbuild");
const assert = require("node:assert/strict");

const { outputFiles } = buildSync({
  stdin: { resolveDir: process.cwd(), contents: `
    import { api } from "./src/api";
    import { store, notify } from "./src/store";
    const sim = window.sim = { store, notify, api, downloads: 0, loads: 0, saves: [] };
    sim.forbidden = [];
    for (const key of ["typeAgain", "openPermission", "resetAccessibility", "toggleRecording"]) {
      api[key] = async () => { sim.forbidden.push(key); };
    }
    Object.defineProperty(navigator, "clipboard", { get() { sim.forbidden.push("clipboard"); return {}; } });
    document.execCommand = command => { sim.forbidden.push(command); return false; };
    const save = api.correctHistory;
    api.correctHistory = async (id, text) => {
      sim.saves.push(id);
      await new Promise(resolve => sim.finish = resolve);
      return save(id, text);
    };
    if (location.search.includes("onboarding")) {
      const select = api.selectModel;
      api.downloadModel = async id => {
        if (++sim.downloads === 1) throw Error("Connection lost");
        const list = api.listModels;
        api.listModels = async () => (await list()).map(m => m.id === id ? { ...m, installed: true } : m);
      };
      api.selectModel = async (id, auto) => {
        if (++sim.loads === 1) {
          sim.progress({ id, stage: "loading", downloaded: 0, total: 0 });
          throw Error("Failed to load");
        }
        sim.selection = { id, auto };
        if (auto && store.settings.modelSource === "user") return;
        return select(id, auto);
      };
    }
    import("./src/main").then(m => sim.progress = m.modelProgress);
  ` },
  bundle: true, write: false, outdir: "bundle", format: "iife",
});
const content = ext => outputFiles.find(file => file.path.endsWith(ext)).text;

async function check(page) {
  const errors = [];
  page.on("pageerror", error => errors.push(error.message));
  await page.route("**/*", route => route.fulfill({
    contentType: "text/html",
    body: `<!doctype html><meta charset=utf-8><style>${content(".css")}</style><div id=app></div><script>${content(".js")}</script>`,
  }));
  const button = name => page.getByRole("button", { name });
  await page.clock.install();
  await page.goto("http://silas.invalid/?onboarding&platform=windows");
  await button("Get started").click();
  const practice = page.getByLabel("Practice area");
  await practice.fill("Keep my words.");
  await button("Retry download").waitFor();
  assert.doesNotMatch(await page.locator(".onb-card").innerText(), /Preparing dictation|while Silas sets up/);
  await page.evaluate(() => {
    sim.field = document.querySelector(".try-area");
    sim.model = sim.store.models.find(m => m.recommended).id;
    sim.progress({ id: sim.model, stage: "error", downloaded: 0, total: 0 });
  });
  await page.clock.fastForward(8100);
  assert.ok(await page.evaluate(() => !sim.store.progress[sim.model] && sim.field === document.querySelector(".try-area")));
  assert.equal(await practice.inputValue(), "Keep my words.");
  assert.ok(await button("Skip for now").isVisible());
  assert.ok(await page.locator(".onb-card").evaluate(card => {
    const box = card.getBoundingClientRect();
    return box.top >= 0 && box.bottom <= innerHeight;
  }));
  await button("Retry download").evaluate(b => { b.click(); b.click(); });
  await page.waitForFunction(() => sim.loads === 1 && !sim.store.progress[sim.model], null, { timeout: 5000 });
  await page.evaluate(() => {
    // An installed, explicitly chosen model can differ from the recommendation.
    const selected = sim.store.models.find(m => !m.recommended);
    sim.chosen = selected.id;
    Object.assign(sim.store.settings, { model: selected.id, modelSource: "user" });
    const list = sim.api.listModels;
    sim.api.listModels = async () => (await list()).map(m =>
      m.id === sim.chosen ? { ...m, installed: true, active: true } : { ...m, active: false });
  });
  assert.doesNotMatch(await page.locator(".onb-card").innerText(), /Preparing dictation|while Silas sets up/);
  await button("Retry loading").click();
  await page.waitForFunction(() => sim.loads === 2);
  assert.ok(await page.evaluate(() => sim.selection.id === sim.chosen && !sim.selection.auto));
  await button("Start using Silas").waitFor();
  assert.deepEqual(await page.evaluate(() => [sim.downloads, sim.loads]), [2, 2]);
  assert.equal(await practice.inputValue(), "Keep my words.");

  assert.deepEqual(await page.evaluate(() => sim.forbidden), []);
  await page.goto("http://silas.invalid/");
  const target = page.locator(".recent-item").nth(1);
  const text = await target.locator("p").innerText();
  const id = await page.evaluate(() => sim.store.history[1].id);
  await target.getByRole("button", { name: /Teach a fix/ }).click();
  const editor = page.getByLabel("Corrected text");
  assert.equal(await editor.inputValue(), text);
  // Let the History editor finish placing its caret on the next frame.
  await editor.evaluate(() => new Promise(resolve => requestAnimationFrame(resolve)));
  await editor.fill("Silas learned a word.");
  await page.evaluate(() => {
    sim.store.history.unshift({ ...sim.store.history[0], id: "new", text: "Incoming" });
    sim.notify("history");
  });
  assert.equal(await editor.inputValue(), "Silas learned a word.");
  await editor.evaluate(area => {
    for (let i = 0; i < 2; i++) area.dispatchEvent(new KeyboardEvent("keydown", { key: "Enter" }));
  });
  assert.deepEqual(await page.evaluate(() => sim.saves), [id]);
  // Switch routes and work on B while the first request for A is still pending.
  await page.locator(".nav-item").first().click();
  assert.ok(await page.locator(".recent-item").nth(2).getByRole("button").isDisabled());
  await page.locator(".recent-item").first().getByRole("button").click();
  // Let the History editor finish placing its caret on the next frame.
  await editor.evaluate(() => new Promise(resolve => requestAnimationFrame(resolve)));
  await editor.fill("A second draft");
  assert.ok(await page.locator(".entry").nth(2).locator(".teach").isDisabled());
  await page.evaluate(() => sim.finish());
  await page.locator(".lesson").waitFor();
  assert.equal(await editor.inputValue(), "A second draft");
  assert.ok(await page.locator(".entry").nth(2).locator(".teach").isEnabled());
  assert.deepEqual(await page.evaluate(() => sim.forbidden), []);
  await page.waitForFunction(() => sim.store.dict.corrections[0]?.to === "Silas learned a word");
  await page.locator(".nav-item").first().click();
  assert.equal(await page.locator(".recent-item p").nth(2).innerText(), "Silas learned a word.");
  assert.deepEqual(errors, []);
}

(async () => {
  const browser = await chromium.launch();
  try {
    await check(await browser.newPage({ viewport: { width: 820, height: 560 } }));
    console.log("Practice recovery and direct correction passed.");
  } finally {
    await browser.close();
  }
})().catch(error => { console.error(error); process.exitCode = 1; });
