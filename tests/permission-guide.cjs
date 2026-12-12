// From the repo root, with Playwright and its Chromium available:
// node tests/permission-guide.cjs
const assert = require("node:assert/strict");
const { chromium } = require("playwright");
const { buildSync } = require("esbuild");

const files = buildSync({
  stdin: { resolveDir: process.cwd(), contents: `
    import { api } from "./src/api";
    import { applyEngineStatus, store, notify } from "./src/store";
    window.finishRecording = () => {
      for (const status of ["recording", "ready"]) {
        applyEngineStatus(status, null);
      }
    };
    window.publishStatus = applyEngineStatus;
    window.update = patch => {
      Object.assign(window.engine, patch);
      store.state = {...store.state, ...patch, permissions:{...window.permissions}};
      notify("state");
    };
    if (location.search.includes("onboarding")) {
      api.waitDevicePick = async () => {};
      window.downloads = 0;
      api.downloadModel = async () => { window.downloads++;
        if (!window.online) throw Error("Offline");
        store.progress = {};
        window.update({status:"ready", model:"parakeet-v3"});
       };
    }
    const get = api.getState;
    window.calls = [];
    window.permissions = {microphone:location.search.includes("both") ? "denied" : "granted",accessibility:"denied"};
    if (location.search.includes("undecided")) window.permissions.microphone = "unknown";
    window.settingsWrites = 0;
    window.saved = [];
    const interval = window.setInterval.bind(window);
    window.setInterval = (fn, ms, ...args) => interval((...xs) => {
      if (ms !== 1000 || !window.pausePoll) fn(...xs);
    }, ms, ...args);
    const save = api.setSettings;
    api.setSettings = async s => {
      window.settingsWrites++;
      if (window.delaySave && s.onboarded) {
        window.delaySave = false;
        await new Promise(resolve => window.finishSave = resolve);
      }
      const result = await save(s);
      window.saved.push(result.onboarded);
      return result;
    };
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
    assert.equal(await page.evaluate(() => window.settingsWrites), 0, "repair must not resave completed setup");
    assert.equal(await banner.count(), 0);
    const button = name => page.getByRole("button", {name,exact:true});
    const shot = async (name, width) => {
      const bounds = await page.locator(".onb").evaluate(el => {
        const card = el.querySelector(".onb-card");
        const foot = el.querySelector(".onb-foot");
        return [card.getBoundingClientRect().top, Math.ceil(foot.getBoundingClientRect().bottom), innerHeight];
      });
      if (process.env.SHOTS) {
        await page.screenshot({animations:"disabled",path:process.env.SHOTS + "/" + name + "-" + width + ".png"});
      }
      assert.ok(bounds[0] >= 0 && bounds[1] <= bounds[2], name + " outside setup viewport " + bounds);
    };
    for (const width of [820,1180]) {
      await page.setViewportSize({width,height:width === 820 ? 560 : 760});
      for (const repair of [false, true]) {
        await page.goto("http://silas.invalid/?platform=macos&undecided" + (repair ? "" : "&onboarding"));
        if (!repair) await button("Get started").click();
        const mic = page.locator(".perm").first();
        const openMic = mic.getByRole("button", {name:"Open Settings"});
        await button("Allow").click();
        await reopen.click();
        await page.clock.runFor(8000);
        assert.match(await mic.innerText(), /Waiting/);
        assert.equal(await openMic.count(), 0);
        await page.clock.runFor(2500);
        assert.deepEqual(await calls(), ["microphone", "accessibility"]);
        assert.equal(await openMic.count(), 1, "undecided microphone must offer a recovery action");
        assert.ok(await openMic.isEnabled());
        assert.equal(await openMic.getAttribute("aria-label"), "Open Settings for Microphone");
        assert.equal(await reopen.getAttribute("aria-label"), "Open Settings for Keyboard access");
        assert.equal(await page.locator(".perm .btn-primary").count(), 1);
        assert.ok(await reopen.isEnabled());
        assert.match(await mic.innerText(), /turn on Silas/i);
        assert.match(await key.innerText(), /Accessibility/);
        assert.doesNotMatch(await page.locator(".onb-body").innerText(), /when asked|missing permission below/i);
        await openMic.click();
        await openMic.click();
        assert.deepEqual(await calls(), ["microphone", "accessibility", "microphone", "microphone"]);
        await reset.waitFor();
        await shot(repair ? "repair-pending" : "pending", width);
        await page.evaluate(() => {
          window.permissions = {microphone:"granted",accessibility:"granted"};
          window.update({});
          window.pausePoll = true;
          // No subsequent frontend notification. Only reading IPC again can catch this.
          window.permissions.accessibility = "denied";
        });
        await page.clock.runFor(950);
        await reopen.waitFor();
        assert.equal(await page.evaluate(() => window.settingsWrites), 0);
      }
      await page.goto("http://silas.invalid/?platform=macos&undecided");
      await button("Allow").click();
      await page.evaluate(() => { window.permissions.microphone = "denied"; window.update({}); });
      assert.ok(await page.locator(".perm").first().getByRole("button", {name:"Open Settings"}).isEnabled());
      await page.goto("http://silas.invalid/?platform=macos&onboarding&both");
      await button("Get started").waitFor();
      await shot("welcome", width);
      await button("Get started").click();
      await shot("permissions", width);
      assert.equal(await page.locator(".toast-error").count(), 0, "keep recovery inline, clear of the controls");
      await page.evaluate(() => window.update({status:"error",model:"installed",detail:"Audio input unavailable"}));
      assert.doesNotMatch(await page.locator(".onb").innerText(), /retry/i);
      await page.evaluate(() => window.update({status:"ready",model:null}));
      assert.doesNotMatch(await page.locator(".onb").innerText(), /Voice model ready/i);
      const retryModel = button("Retry download");
      assert.equal(await retryModel.count(), 1);
      assert.match(await page.locator(".onb-card").innerText(), /voice model.*download/i);
      await retryModel.click();
      await retryModel.waitFor();
      assert.equal(await page.evaluate(() => window.downloads), 2);
      assert.equal(await page.locator(".model-recovery").getAttribute("title"), "Offline");
      await reopen.click();
      await page.clock.fastForward(11000);
      await reset.waitFor();
      await shot("reset", width);
      const larger = await page.addStyleTag({content:".onb-card * { font-size: 22px !important }"});
      await button("Skip for now").focus();
      assert.ok(await button("Skip for now").evaluate(el => el === document.activeElement && el.getBoundingClientRect().bottom <= innerHeight));
      await larger.evaluate(el => el.remove());
      await button("Skip for now").click();
      const field = page.getByLabel("Practice area");
      await field.fill("Preserve this sentence");
      await button("Retry download").waitFor();
      await shot("retry", width);
      assert.doesNotMatch(await page.locator(".practice-status").innerText(), /Waiting/);
      await page.evaluate(() => { window.online = true; });
      await retryModel.click();
      await retryModel.waitFor({state:"hidden"});
      await page.waitForFunction(() => window.engine.model === "parakeet-v3");
      assert.equal(await page.evaluate(() => window.downloads), 3);
      assert.equal(await page.evaluate(() => window.engine.model), "parakeet-v3");
      assert.equal(await page.locator(".toast-error").count(), 0);
      await page.evaluate(() => {
        window.permissions = {microphone:"granted",accessibility:"granted"};
        window.update({});
      });
      assert.doesNotMatch(await page.locator(".onb-card").innerText(), /Preparing dictation|while Silas sets up/);
      await page.evaluate(() => {
        window.permissions = {microphone:"denied",accessibility:"denied"};
        window.update({});
      });
      assert.doesNotMatch(await page.locator(".onb-card").innerText(), /Hold |Tap again|hands-free/i);
      await page.evaluate(() => window.update({status:"loading"}));
      await shot("loading", width);
      await page.evaluate(() => window.update({status:"ready",model:"parakeet-v3"}));
      assert.doesNotMatch(await page.locator(".onb-card").innerText(), /Hold |hands-free/i);
      assert.equal(await field.inputValue(), "Preserve this sentence");
      await shot("skipped", width);
      await button("Back").click();
      const access = (mic,key) => page.evaluate(([microphone,accessibility]) => {
        window.permissions = {microphone,accessibility};
        window.update({});
      },[mic,key]);
      await access("granted","denied");
      await shot("partial", width);
      await access("granted","granted");
      await page.getByText("You're all set").waitFor();
      await shot("confirmed", width);
      await access("granted","denied");
      await page.clock.fastForward(1200);
      await reopen.waitFor();
      assert.equal(await field.count(), 0);
      await access("granted","granted");
      await page.clock.fastForward(1100);
      await field.waitFor();
      await button("Start using Silas").waitFor();
      assert.match(await page.locator(".onb-card").innerText(), /Hold/);
      assert.equal(await field.inputValue(), "Preserve this sentence");
      await shot("practice", width);
      await page.evaluate(() => { window.delaySave = true; });
      await button("Start using Silas").click();
      await page.waitForFunction(() => !!window.finishSave);
      await access("granted","denied");
      await page.evaluate(() => window.finishSave());
      await page.clock.runFor(200);
      assert.deepEqual(await page.evaluate(() => window.saved.slice(-2)), [true,false]);
      assert.equal(await field.inputValue(), "Preserve this sentence");
      await button("Skip for now").click();
      await page.locator(".recent-list").waitFor();
      assert.equal(await page.evaluate(() => window.saved.at(-1)), true);
    }
    console.log("Denied Mac: visible guidance, reopen, explicit reset, Home and grant passed");
  } finally {
    await browser.close();
  }
})().catch(error => { console.error(error); process.exitCode = 1; });
