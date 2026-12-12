// From the repo root, with Playwright and its Chromium available:
// node tests/permission-guide.cjs
const assert = require("node:assert/strict");
const { chromium } = require("playwright");
const { buildSync } = require("esbuild");

const files = buildSync({
  stdin: { resolveDir: process.cwd(), contents: `
    import { api } from "./src/api";
    import { applyEngineStatus } from "./src/store";
    window.finishRecording = () => {
      for (const status of ["recording", "ready"]) {
        applyEngineStatus(status, null);
      }
    };
    window.publishStatus = applyEngineStatus;
    const get = api.getState;
    window.calls = [];
    window.permissions = {microphone:location.search.includes("both") ? "denied" : "granted",accessibility:"denied"};
    window.engine = {};
    api.getState = async () => {
      const state = {...await get(), ...window.engine, permissions:{...window.permissions}};
      if (window.delay) {
        window.delay = false;
        await new Promise(resolve => window.release = resolve);
      }
      return state;
    };
    api.openPermission = async kind => { window.calls.push(kind) };
    api.resetAccessibility = async () => { window.calls.push("reset") };
    api.fixAccessibility = async () => { window.calls.push("fix") };
    import("./src/main");
  ` },
  bundle: true, write: false, outdir: "bundle", format: "iife",
}).outputFiles;
const bundle = ext => files.find(f => f.path.endsWith(ext)).text;

(async () => {
  const browser = await chromium.launch({ headless: true });
  try {
    const page = await browser.newPage({ viewport: { width: 820, height: 560 } });
    page.setDefaultTimeout(20000);
    await page.route("**/*", r => r.fulfill({
      contentType: "text/html",
      body: `<!doctype html><meta charset=utf-8><style>${bundle(".css")}</style><div id="app"></div><script>${bundle(".js")}</script>`,
    }));
    await page.clock.install();
    await page.goto("http://silas.invalid/?platform=macos");
    const key = page.locator(".perm").last();
    const calls = () => page.evaluate(() => window.calls);
    await key.getByRole("button").click();
    assert.deepEqual(await calls(), ["accessibility"]);
    assert.match(await key.innerText(), /guide/i);
    assert.doesNotMatch(await key.innerText(), /drag/i, "Only the native guide knows whether dragging is supported");
    const reset = key.getByRole("button", {name: "Reset permission"});
    assert.equal(await reset.count(), 0);
    const reopen = key.getByRole("button", {name: "Open Settings"});
    await reopen.click();
    await page.clock.fastForward(8_000);
    assert.equal(await reset.count(), 0);
    await page.clock.fastForward(3_000);
    await reset.waitFor();
    assert.ok(await page.locator(".onb-card").evaluate(b => b.getBoundingClientRect().top >= 0));
    assert.ok(await reset.evaluate(b => b.getBoundingClientRect().bottom <= innerHeight));
    assert.deepEqual(await calls(), ["accessibility", "accessibility"]);
    await reset.click();
    await page.getByRole("button", {name: "Skip for now"}).click();
    const banner = page.locator(".banner");
    const status = page.locator(".side-status");
    const blocked = async label => {
      assert.equal(await status.innerText(), label);
      assert.doesNotMatch(await page.locator(".page-home").innerText(), /\bReady\b|\bHold\b|Release to type/i);
    };
    const focus = patch => page.evaluate(p => {
      Object.assign(window.engine, p);
      window.dispatchEvent(new Event("focus"));
    }, patch);
    const open = banner.getByRole("button", {name:"Open Settings"});
    await open.waitFor();
    await blocked("Keyboard access");
    if (process.env.SHOTS) {
      for (const width of [820, 1180]) {
        await page.setViewportSize({width, height:width === 820 ? 560 : 760});
        await page.locator(".page-home").evaluate(el => Promise.all(el.getAnimations().map(a => a.finished)));
        await page.screenshot({animations:"disabled",path:process.env.SHOTS + "/key-" + width + ".png"});
      }
      await page.setViewportSize({width:820, height:560});
    }
    const fix = banner.getByRole("button", {name: "Reset permission"});
    await fix.focus();
    for (const state of [{status:"error", detail:"Silas can't hear your key"}, {status:"ready", detail:null}]) {
      await focus(state);
      await page.clock.runFor(150);
      assert.ok(await fix.evaluate(b => b === document.activeElement), "listener change replaced Reset permission");
    }
    await open.click();
    await page.clock.fastForward(2400);
    assert.ok(await open.evaluate(b => b === document.activeElement));
    await open.click();
    assert.match(await banner.innerText(), /restarts Silas/i);
    assert.deepEqual(await calls(), ["accessibility", "accessibility", "reset", "accessibility", "accessibility"]);
    await banner.getByRole("button", {name: "Reset permission"}).click();
    assert.equal((await calls()).at(-1), "fix");
    await page.evaluate(() => { window.permissions.accessibility = "granted"; });
    await page.clock.fastForward(1500);
    await banner.waitFor({ state:"hidden" });
    const ready = async () => {
      await page.locator(".side-status.live-ready").waitFor();
      assert.match(await page.locator(".hero").innerText(), /Hold/);
      assert.equal(await banner.count(), 0);
    };
    await ready();
    for (const state of [{status:"needs_model", model:null}, {status:"ready", model:null}]) {
      await focus(state);
      await banner.getByRole("button", {name:"Choose a model"}).waitFor();
      await blocked("No model yet");
      await focus({status:"ready", model:"parakeet-v3"});
      await ready();
    }
    await page.evaluate(() => {
      window.delay = true;
      window.dispatchEvent(new Event("focus"));
    });
    await page.waitForFunction(() => !!window.release);
    await page.evaluate(() => { window.permissions = {accessibility:"denied",microphone:"denied"}; });
    await focus({});
    await open.waitFor();
    await open.focus();
    await page.evaluate(() => window.release());
    await blocked("Keyboard access");
    assert.ok(await open.evaluate(b => b === document.activeElement));
    await page.evaluate(() => { window.permissions.microphone = "granted"; });
    await page.clock.fastForward(1500);
    await page.clock.runFor(100);
    assert.ok(await open.evaluate(b => b === document.activeElement), "microphone grant stole keyboard focus");
    await page.evaluate(() => { window.permissions = {accessibility:"granted", microphone:"denied"}; });
    await focus({status:"error", detail:"Silas can't hear your key"});
    await page.clock.runFor(150);
    await blocked("Microphone access");
    await focus({status:"error", detail:"Microphone unavailable"});
    await page.clock.runFor(150);
    await page.locator(".side-status.live-needs_mic").waitFor();
    assert.match(await banner.innerText(), /Microphone unavailable/);
    await blocked("Microphone access");
    await open.click();
    assert.equal((await calls()).at(-1), "microphone");
    await page.evaluate(() => {
      window.permissions.microphone = "granted";
      window.engine = {};
    });
    await page.clock.fastForward(1500);
    await ready();
    await page.evaluate(() => {
      window.delay = true;
      window.release = null;
    });
    await focus({status:"recording"});
    await page.waitForFunction(() => !!window.release);
    await page.evaluate(() => {
      window.finishRecording();
      window.release();
    });
    assert.equal(await status.innerText(), "Ready");
    await page.evaluate(() => {
      window.delay = true;
      window.release = null;
    });
    await focus({status:"loading", model:null});
    await page.waitForFunction(() => !!window.release);
    await page.evaluate(() => {
      window.engine = {status:"ready", model:"new-model"};
      window.publishStatus("loading", null);
      window.publishStatus("ready", null);
      window.release();
    });
    await page.clock.runFor(150);
    await ready();
    await page.goto("http://silas.invalid/?platform=macos&both");
    await reopen.click();
    await page.locator(".perm").first().getByRole("button", {name:"Open Settings"}).click();
    await reopen.click();
    assert.deepEqual(await calls(), ["accessibility", "microphone", "accessibility"]);
    await page.evaluate(() => { window.permissions = {microphone:"granted",accessibility:"granted"}; });
    await page.clock.fastForward(1500);
    await page.getByText("You're all set").waitFor();
    await page.clock.fastForward(1000);
    await page.locator(".recent-list").waitFor();
    assert.equal(await banner.count(), 0);
    console.log("Denied Mac: visible guidance, reopen, explicit reset, Home and grant passed");
  } finally {
    await browser.close();
  }
})().catch(error => { console.error(error); process.exitCode = 1; });
