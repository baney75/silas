import { api, errorText, type AppState, type ModelProgress, type PermissionState } from "./api";
import { modelCard } from "./models";
import { downloadModel, hotkeyLabel, refreshModels, refreshState, selectModel, statusText, store, subscribe, updateSettings } from "./store";
import { clear, h, icon, keycap, logo, toast } from "./ui";

type Step = "welcome" | "permissions" | "model" | "try";

/** Model metadata describes the selected file. Only the engine can report readiness. */
export function practiceStatus(
  state: Pick<AppState, "status" | "model" | "detail">,
  installed: boolean,
  preparing: boolean,
  progress?: ModelProgress,
  downloadFailed = false,
) {
  const { status, model, detail } = state;
  const message = (text: string, retry: string | null = null) => ({ text, retry });
  const incomplete = status === "ready" && !model && !installed && downloadFailed;
  if (incomplete || status === "needs_model" || (status === "error" && !model)) {
    if (progress?.stage === "loading") return message("Loading model…");
    if (!installed && progress?.stage === "downloading" && progress.total > 0) {
      return message(`Getting the voice model · ${Math.round(100 * progress.downloaded / progress.total)}%`);
    }
    if (!installed && progress?.stage === "unpacking") return message("Unpacking the voice model…");
    if (preparing || (!installed && progress?.stage === "downloading")) return message(installed ? "Loading model…" : "Getting the voice model…");
    return installed
      ? message("The voice model couldn't start.", "Retry loading")
      : message("The voice model didn't download.", "Retry download");
  }
  return message(status === "error" && detail ? detail : statusText[status]);
}

/** Mac and Linux need the hotkey listener; without access Silas can't hear its key. */
export function needsAccess(): boolean {
  const s = store.state;
  // Windows needs nothing; on Linux a missing udev grant is shown as a Home banner rather
  // than reopening setup on every launch.
  if (s.platform !== "macos") return false;
  // An undecided microphone counts as missing: the hotkey never asks, so setup's Allow is the
  // only place the prompt can come from.
  return s.permissions.accessibility !== "granted" || s.permissions.microphone !== "granted";
}

export function mountOnboarding(root: HTMLElement, onDone: () => void, opts: { start?: Step } = {}): () => void {
  const platform = store.state.platform;
  // The model downloads in the background from the first screen, so it needs no step of its own.
  const steps: Step[] = opts.start === "permissions" ? ["permissions"] : platform === "windows" ? ["welcome", "try"] : ["welcome", "permissions", "try"];
  const repair = opts.start === "permissions";
  let index = 0;
  let asked: Record<string, number> = {};
  let advancing = 0;
  let lastPermKey = "";
  let practiceText = "";
  let poll = 0;
  let unsub: (() => void) | null = null;
  let autoSelected = false;

  const card = h("div", { class: "onb-card" });
  const dots = h("ol", { class: "onb-dots", "aria-label": "Setup progress" });
  const bg = h("div", { class: "onb-bg", role: "status", "aria-live": "polite" });
  root.append(h("div", { class: "onb", "data-tauri-drag-region": true }, card, h("div", { class: "onb-foot" }, dots, bg)));

  // Start the model download at once so it is done by the time permissions are.
  const recommended = () => store.models.find((x) => x.recommended) ?? store.models[0];
  const setupModel = () => store.models.find((x) => x.active) ?? recommended();
  let preparing = false;
  let downloadFailure = "";
  async function prepareModel(retry = false) {
    if (preparing) return;
    downloadFailure = "";
    preparing = true;
    drawBg();
    try {
      if (!retry) await api.waitDevicePick().catch(() => undefined);
      await refreshModels();
      const m = setupModel();
      if (!m) return;
      const stage = store.progress[m.id]?.stage;
      if (stage === "loading" || store.state.status === "loading") return;
      if (!m.installed && stage !== "downloading" && stage !== "unpacking") {
        await downloadModel(m.id, reason => {
          downloadFailure = reason;
          return card.isConnected && !!practiceStatus(store.state, false, false, undefined, true).retry;
        });
      }
      const fresh = store.models.find((x) => x.id === m.id);
      if (fresh?.installed && ((retry && m.installed) || !store.models.some((x) => x.active))) {
        autoSelected = true;
        // Retry an explicit choice only if it is still the selected, installed model.
        const chosen = retry && fresh.active && store.settings.modelSource === "user" && store.settings.model === fresh.id;
        await selectModel(fresh.id, !chosen);
      }
    } catch (error) {
      toast(`Couldn't check the voice model. ${errorText(error)}`, "error");
    } finally {
      preparing = false;
      drawBg();
    }
  }
  const recoveryText = h("span", { role: "status" });
  const retryModel = h("button", {
    type: "button", class: "btn btn-ghost btn-sm",
    onclick: () => void prepareModel(true),
  });
  const recovery = h("div", { class: "model-recovery" }, icon("x", 16), recoveryText, retryModel);
  let updatePractice: (() => void) | null = null;
  function drawBg() {
    if (updatePractice) {
      updatePractice();
      return clear(bg);
    }
    const m = setupModel();
    if (!m) {
      recovery.remove();
      return clear(bg);
    }
    const p = store.progress[m.id];
    const pct = p && p.total > 0 ? Math.round((p.downloaded / p.total) * 100) : null;
    const ready = store.state.status === "ready" && !!store.state.model;
    let text = "";
    if (p && p.stage === "downloading") text = pct === null ? "Getting the voice model…" : `Getting the voice model · ${pct}%`;
    else if (p && (p.stage === "unpacking" || p.stage === "loading")) text = "Setting up the voice model…";
    else if (ready) text = "Voice model ready";
    const status = practiceStatus(store.state, m.installed, preparing, p, !!downloadFailure);
    if (!repair && status.retry && steps[index] !== "model") {
      recoveryText.textContent = status.text;
      retryModel.textContent = status.retry;
      recovery.title = downloadFailure;
      if (!recovery.isConnected) card.querySelector(".onb-nav")?.before(recovery);
    } else {
      recovery.remove();
    }
    bg.className = `onb-bg${ready ? " ok" : ""}`;
    clear(bg, text && steps[index] !== "model" ? h("span", null, ready ? icon("check", 14) : preparing ? h("span", { class: "spinner sm" }) : null, text) : null);
  }
  const unsubBg = subscribe(["models", "progress", "state"], drawBg);

  function stopLive() {
    updatePractice = null;
    window.clearInterval(poll);
    poll = 0;
    unsub?.();
    unsub = null;
  }

  function go(i: number) {
    const field = card.querySelector<HTMLTextAreaElement>(".try-area");
    if (field) practiceText = field.value;
    stopLive();
    window.clearTimeout(advancing);
    advancing = 0;
    index = i;
    draw();
    requestAnimationFrame(() => (card.querySelector("[data-autofocus]") as HTMLElement | null)?.focus());
  }
  const next = () => go(index + 1);

  function nav(primary: HTMLElement, opts: { back?: boolean } = { back: true }): HTMLElement {
    return h(
      "div",
      { class: "onb-nav" },
      opts.back && index > 0 ? h("button", { class: "btn btn-ghost", type: "button", onclick: () => go(index - 1) }, "Back") : h("span"),
      primary,
    );
  }

  function welcome(): HTMLElement[] {
    return [
      h("div", { class: "onb-mark" }, logo(72)),
      h("h1", { class: "onb-title display" }, "Silas"),
      h("p", { class: "onb-tagline" }, "Speak. Silas writes."),
      h(
        "p",
        { class: "onb-body" },
        "Hold a key, say what you mean, and let go. Silas types it into whatever app you're using. It runs entirely on this computer and learns the words you use.",
      ),
      nav(h("button", { class: "btn btn-primary btn-lg", type: "button", "data-autofocus": true, onclick: next }, "Get started", icon("arrow", 16)), { back: false }),
    ];
  }

  function permRow(
    title: string,
    why: string,
    state: PermissionState,
    kind: "microphone" | "accessibility" | "input",
    enabled: boolean,
  ): HTMLElement {
    const granted = state === "granted";
    // On Linux there is nothing to click: the installer's udev rule grants keyboard access.
    const actionable = kind !== "input";
    // A Mac reports denied until the switch actually changes. Keep the guide
    // available even if the user closed it while approving a system prompt.
    const requested = actionable && !granted && asked[kind] !== undefined;
    const slow = requested && Date.now() - asked[kind] > 9000;
    const waiting = requested && kind === "microphone" && state !== "denied" && !slow;
    const primary = enabled && (kind !== "accessibility" || store.state.permissions.microphone === "granted");
    const hint =
      kind === "accessibility"
        ? "Use the guide to add Silas in Accessibility."
        : waiting
          ? "Click Allow in the macOS prompt."
          : "In Microphone settings, turn on Silas.";
    const label = kind === "accessibility" || state === "denied" || slow ? "Open Settings" : "Allow";
    return h(
      "div",
      { class: `perm${granted ? " ok" : ""}${enabled || granted ? "" : " later"}` },
      h("span", { class: "perm-icon" }, icon(kind === "microphone" ? "mic" : "keyboard", 20)),
      h(
        "div",
        { class: "perm-text" },
        h("strong", null, title),
        h("p", null, requested || (kind === "microphone" && state === "denied") ? hint : why),
        slow && kind === "accessibility"
          ? h(
              "p",
              { class: "perm-fix" },
              "Already on? Reset removes the entry and restarts Silas. ",
              h(
                "button",
                {
                  class: "linklike",
                  type: "button",
                  onclick: async () => {
                    asked[kind] = Date.now();
                    await api.resetAccessibility();
                    draw();
                  },
                },
                "Reset permission",
              ),
            )
          : null,
      ),
      granted
        ? h("span", { class: "state-pill active" }, icon("check", 14), "Allowed")
        : !actionable
          ? h("span", { class: "state-pill" }, "Not yet")
          : waiting
          ? h("span", { class: "state-pill" }, h("span", { class: "spinner sm" }), "Waiting")
          : h(
              "button",
              {
                class: `btn ${primary ? "btn-primary" : "btn-ghost"} btn-sm`,
                "aria-label": label === "Open Settings" ? `${label} for ${title}` : null,
                type: "button",
                disabled: enabled ? null : true,
                "data-autofocus": enabled ? true : null,
                onclick: async () => {
                  if (kind !== "microphone" || !requested) asked[kind] = Date.now();
                  lastPermKey = permKey();
                  draw();
                  await api.openPermission(kind);
                },
              },
              label,
            ),
    );
  }

  function permKey(): string {
    const p = store.state.permissions;
    const slow = Object.entries(asked).map(([k, t]) => `${k}:${Date.now() - t > 9000}`);
    return [p.microphone, p.accessibility, ...slow].join("|");
  }

  function permissions(): HTMLElement[] {
    const p = store.state.permissions;
    if (!poll) {
      // Redraw only when something visible changed, so clicks and focus survive the poll.
      const redraw = () => {
        const key = permKey();
        if (key === lastPermKey) return;
        lastPermKey = key;
        const hadFocus = card.contains(document.activeElement);
        draw();
        if (hadFocus) (card.querySelector("[data-autofocus]") as HTMLElement | null)?.focus();
      };
      poll = window.setInterval(() => {
        void refreshState();
        redraw(); // the "already switched on?" hint appears with time
      }, 1000);
      unsub = subscribe(["state"], redraw);
      lastPermKey = permKey();
    }
    const leave = () => (index + 1 < steps.length ? next() : finish());
    if (platform === "linux") {
      const ok = p.accessibility === "granted";
      if (ok && !advancing) advancing = window.setTimeout(leave, 700);
      return [
        h("h1", { class: "onb-title" }, ok ? "Silas can hear your hotkey" : "Let Silas hear your hotkey"),
        h(
          "p",
          { class: "onb-body" },
          ok
            ? "All set."
            : "On Linux, Silas reads the hotkey straight from your keyboard. The installer adds a rule for that. If this stays unchecked, log out and back in once.",
        ),
        h("div", { class: "perm-list" }, permRow("Keyboard access", "So Silas can see when you hold the hotkey.", p.accessibility, "input", true)),
        nav(h("button", { class: "btn btn-ghost btn-lg", type: "button", onclick: leave }, ok ? "Continue" : "Continue anyway")),
      ];
    }
    const micOk = p.microphone === "granted";
    const all = micOk && p.accessibility === "granted";
    if (!all && advancing) {
      window.clearTimeout(advancing);
      advancing = 0;
    }
    if (all && !advancing) advancing = window.setTimeout(async () => {
      const pending = advancing;
      try {
        await refreshState();
        if (pending === advancing && !needsAccess()) leave();
      } catch (error) {
        if (pending !== advancing) return;
        advancing = 0;
        lastPermKey = "";
        toast(errorText(error), "error");
      }
    }, 800);
    return [
      h("h1", { class: "onb-title" }, all ? "You're all set" : repair ? "Silas needs access again" : "Two quick permissions"),
      h(
        "p",
        { class: "onb-body" },
        all
          ? "Microphone and keyboard access are on."
          : !micOk && p.accessibility !== "granted" && (p.microphone === "denied" || asked.microphone !== undefined)
            ? "Turn on Microphone first, then add Silas in Accessibility."
          : repair && p.microphone === "unknown" && p.accessibility === "granted" && asked.microphone === undefined
            ? "Silas hasn't been allowed to use the microphone yet. Click Allow, then Allow in the macOS prompt."
            : repair
              ? "Check the missing permission below."
            : "Allow each one when asked. Silas moves on by itself when both are on.",
      ),
      h(
        "div",
        { class: "perm-list" },
        permRow("Microphone", "Your voice stays on this Mac.", p.microphone, "microphone", true),
        permRow(
          "Keyboard access",
          "So Silas can notice your hotkey and type into other apps.",
          p.accessibility,
          "accessibility",
          micOk || p.microphone === "denied" || asked.microphone !== undefined,
        ),
      ),
      all
        ? h("div", { class: "onb-nav" }, h("span"), h("span", { class: "state-pill active" }, icon("check", 14), "Continuing…"))
        : nav(h("button", { class: "btn btn-ghost", type: "button", onclick: leave }, "Skip for now"), { back: !repair }),
    ];
  }

  async function finish(checkGrant = false) {
    // Repair only runs for an already onboarded user. Complete synchronously
    // on the verified grant, without writing settings again.
    if (!repair) {
      const buttons = card.querySelectorAll<HTMLButtonElement>(".onb-nav button");
      buttons.forEach(button => { button.disabled = true; });
      try {
        await updateSettings({ onboarded: true });
        if (!store.settings.onboarded) return;
        if (checkGrant && platform === "macos") {
          try {
            if (!needsAccess()) await refreshState();
          } catch (error) {
            await updateSettings({ onboarded: false });
            toast(errorText(error), "error");
            return;
          }
          if (needsAccess()) {
            await updateSettings({ onboarded: false });
            return;
          }
        }
      } finally {
        buttons.forEach(button => { button.disabled = false; });
      }
    }
    onDone();
  }

  function model(): HTMLElement[] {
    if (!unsub) unsub = subscribe(["models", "progress", "state"], draw);
    const m = store.models.find((x) => x.recommended) ?? store.models[0];
    const ready = !!m && m.installed;
    if (m && ready && !autoSelected && !store.models.some((x) => x.active)) {
      // Downloaded but not loaded yet: load it so the next step works.
      autoSelected = true;
      void selectModel(m.id, true);
    }
    return [
      h("h1", { class: "onb-title" }, ready ? "Your voice model is ready" : "Getting your voice model"),
      h("p", { class: "onb-body" }, "Silas turns speech into text with a model that lives on this computer. It downloads once, then works offline."),
      m ? h("div", { class: "onb-model" }, modelCard(m, { compact: true })) : h("p", null, "Loading models…"),
      h("p", { class: "onb-note" }, "You can switch models any time in Model."),
      nav(
        h(
          "button",
          { class: `btn ${ready ? "btn-primary" : "btn-ghost"} btn-lg`, type: "button", "data-autofocus": ready ? true : null, onclick: next },
          ready ? "Continue" : "Skip for now",
        ),
      ),
    ];
  }

  function tryIt(): HTMLElement[] {
    const live = h("div", { class: "live", role: "status", "aria-live": "polite" });
    const area = h("textarea", {
      class: "try-area",
      rows: 4,
      placeholder: "Your words will appear here.",
      "aria-label": "Practice area",
      "data-autofocus": true,
    });
    area.value = practiceText;
    const instruction = h("p", { class: "onb-try-line" });
    const description = h("p", { class: "onb-body center" });
    const hint = h("p", { class: "onb-note" });
    let previous = "";
    let ready = false;
    const finishButton = h("button", { type: "button", onclick: () => void finish(ready) });
    const retry = h("button", {
      class: "btn btn-primary btn-sm", type: "button",
      onclick: () => {
        area.focus();
        void prepareModel(true);
      },
    });
    updatePractice = () => {
      const m = setupModel();
      const status = practiceStatus(store.state, !!m?.installed, preparing, m && store.progress[m.id], !!downloadFailure);
      live.className = `live live-${status.retry ? "error" : store.state.status}`;
      const skippedAccess = needsAccess() || (platform === "linux" && store.state.permissions.accessibility !== "granted");
      ready = !skippedAccess && store.state.status === "ready" && !!store.state.model;
      const key = JSON.stringify([ready, skippedAccess, status.retry, hotkeyLabel(), store.settings.tapToToggle, store.state.status]);
      if (previous !== key) {
        previous = key;
        if (ready) {
          clear(instruction, "Hold ", keycap(hotkeyLabel(), "lg"), " and say something");
          description.textContent = "Click below first. Silas types into the focused field.";
          hint.textContent = store.settings.tapToToggle ? "Tap once for hands-free. Tap again to stop." : "";
        } else {
          const busy = ["recording", "transcribing", "typing"].includes(store.state.status);
          const paused = !!status.retry || store.state.status === "error";
          clear(instruction, busy ? statusText[store.state.status] : skippedAccess ? "Finish setting up access"
            : paused ? "Dictation paused" : "Preparing dictation");
          description.textContent = busy ? "" : skippedAccess
            ? "Go back to check permissions. You can still type here."
            : paused ? "You can still type in the practice area." : "You can type here while Silas sets up the speech model.";
          hint.textContent = "";
        }
      }
      finishButton.className = `btn btn-lg ${ready ? "btn-primary" : "btn-ghost"}`;
      finishButton.textContent = ready ? "Start using Silas" : "Skip for now";
      live.title = status.retry && !m?.installed ? downloadFailure : "";
      retry.hidden = !status.retry;
      retry.textContent = status.retry;
      const missingAccess = !status.retry && skippedAccess && store.state.status === "ready";
      const waitingForModel = !status.retry && !store.state.model && store.state.status === "ready";
      if (missingAccess) live.className = "live live-error";
      else if (waitingForModel) live.className = "live live-loading";
      clear(live, h("span", { class: "dot" }), missingAccess ? "Waiting for access" : waitingForModel ? "Waiting for the speech model" : status.text);
    };
    return [
      h("h1", { class: "onb-title" }, "Try it"),
      instruction,
      description,
      area,
      h("div", { class: "practice-status" }, live, retry),
      hint,
      nav(finishButton),
    ];
  }

  function draw() {
    const step = steps[index];
    // Redrawing the practice step would wipe what the user dictated.
    if (step === "try" && card.querySelector(".try-area")) return;
    card.setAttribute("data-step", step);
    clear(card, ...(step === "welcome" ? welcome() : step === "permissions" ? permissions() : step === "model" ? model() : tryIt()));
    drawBg();
    clear(
      dots,
      ...steps.map((s, i) =>
        h("li", { class: i === index ? "on" : i < index ? "done" : null, "aria-current": i === index ? "step" : null }, h("span", { class: "sr-only" }, `Step ${i + 1} of ${steps.length}: ${s}`)),
      ),
    );
  }

  draw();
  // Repair mode is only about permissions; never start a download the user didn't ask for.
  if (!repair) void prepareModel();
  requestAnimationFrame(() => (card.querySelector("[data-autofocus]") as HTMLElement | null)?.focus());
  return () => {
    window.clearTimeout(advancing);
    advancing = 0;
    stopLive();
    unsubBg();
  };
}
