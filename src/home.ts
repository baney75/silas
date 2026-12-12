import { dictationStatus, hotkeyLabel, installUpdate, refreshState, statusText, store, subscribe } from "./store";
import { clear, h, icon, keycap, num, timeAgo } from "./ui";
import type { Navigate } from "./main";
import { api } from "./api";

// Hidden until the next launch once the user says "later".
let dismissed = false;

export function mountHome(root: HTMLElement, go: Navigate): () => void {
  const updateBar = h("div");
  const hero = h("section", { class: "hero" });
  const stats = h("section", { class: "stats", "aria-label": "Your numbers" });
  const recent = h("section", { class: "recent" });
  root.append(updateBar, hero, stats, recent);

  function drawUpdate() {
    const u = store.update;
    const p = store.updateProgress;
    if (!u || dismissed) return clear(updateBar);
    const pct = p && p.total ? Math.round((p.downloaded / p.total) * 100) : null;
    clear(
      updateBar,
      h(
        "div",
        { class: "update-bar", role: "status" },
        h("span", { class: "update-dot", "aria-hidden": "true" }),
        h("span", { class: "update-text" }, h("strong", null, `Silas ${u.version}`), p ? (pct === null ? " is downloading…" : ` is downloading… ${pct}%`) : " is ready."),
        p
          ? null
          : h(
              "span",
              { class: "update-actions" },
              h("button", { class: "link", type: "button", onclick: () => go("settings") }, "What's new"),
              h("button", { class: "btn btn-primary btn-sm", type: "button", onclick: () => void installUpdate() }, "Install and restart"),
              h(
                "button",
                {
                  class: "icon-btn",
                  type: "button",
                  "aria-label": "Hide until next launch",
                  title: "Later",
                  onclick: () => {
                    dismissed = true;
                    drawUpdate();
                  },
                },
                icon("x", 14),
              ),
            ),
      ),
    );
  }

  // Leave focused recovery buttons in place while polling.
  let lastHero = "";
  const error = h("p", { class: "banner-note" });
  function drawHero() {
    const s = store.state;
    const state = dictationStatus(s);
    const permission = state === "needs_key" || state === "needs_mic";
    const message = s.status === "error" ? s.detail ?? "" : "";
    if (permission && error.textContent !== message) error.textContent = message;
    error.hidden = !message;
    const key = JSON.stringify([state, s.platform, !permission && s.detail, state === "needs_mic" && s.permissions.microphone,
      state === "ready" && hotkeyLabel(), state === "ready" && store.settings.tapToToggle]);
    if (key === lastHero) return;
    lastHero = key;
    if (state === "ready") {
      clear(
        hero,
        h("div", { class: "hero-line" }, h("span", null, "Hold"), keycap(hotkeyLabel(), "lg"), h("span", null, "and speak")),
        h(
          "p",
          { class: "hero-sub" },
          "Release to type",
          store.settings.tapToToggle ? h("span", { class: "sep", "aria-hidden": "true" }, "·") : null,
          store.settings.tapToToggle ? "Tap for hands-free" : null,
        ),
      );
      return;
    }
    if (state !== "needs_model" && state !== "needs_key" && state !== "needs_mic") {
      const detail = state === "error" ? s.detail : null;
      clear(
        hero,
        h("div", { class: "hero-line" }, statusText[state]),
        detail ? h("p", { class: "hero-sub" }, detail) : null,
      );
      return;
    }
    clear(
      hero,
      state === "needs_model"
        ? h(
            "div",
            { class: "banner" },
            icon("model", 20),
            h("div", null, h("strong", null, "Silas needs a speech model."), " It downloads once and runs on this computer."),
            h("button", { class: "btn btn-primary", type: "button", onclick: () => go("model") }, "Choose a model"),
          )
        : state === "needs_key"
          ? h(
              "div",
              { class: "banner" },
              icon("keyboard", 20),
              h(
                "div",
                null,
                h("strong", null, s.platform === "macos" ? "Allow keyboard access" : "Silas can't hear your key yet."),
                // A switch that looks on may belong to an older Silas build. Turning it off and
                // on keeps that build's signature, so only clearing the entry fixes it.
                ...(s.platform === "macos"
                  ? [
                      error,
                      "Follow the guide in Settings so Silas can recognize your shortcut and type for you.",
                      h("p", { class: "banner-note" }, "Already enabled? Reset permission removes the old entry and restarts Silas."),
                    ]
                  : [error]),
              ),
              s.platform === "macos"
                ? h(
                    "span",
                    { class: "banner-actions" },
                    h("button", { class: "btn btn-primary", type: "button", onclick: () => void api.openPermission("accessibility") }, "Open Settings"),
                    h("button", { class: "btn btn-ghost", type: "button", onclick: () => void api.fixAccessibility() }, "Reset permission"),
                  )
                : null,
            )
          : h(
              "div",
              { class: "banner" },
              icon("mic", 20),
              h("div", null, h("strong", null, "Allow microphone access"), error,
                s.permissions.microphone === "denied"
                  ? "In Privacy & Security, open Microphone and turn on Silas."
                  : "Choose Allow when macOS asks to use the microphone."),
              // Unknown asks once (PermissionGate); denied, or a second click, opens Settings.
              h(
                "button",
                { class: "btn btn-primary", type: "button", onclick: () => void api.openPermission("microphone") },
                s.permissions.microphone === "denied" ? "Open Settings" : "Allow",
              ),
            ),
    );
  }

  function drawStats() {
    const st = store.stats;
    const card = (label: string, value: string, hint: string) =>
      h("div", { class: "stat" }, h("div", { class: "stat-value" }, value), h("div", { class: "stat-label" }, label), h("div", { class: "stat-hint" }, hint));
    clear(
      stats,
      card("Words today", st ? num(st.wordsToday) : "–", st ? `${num(st.avgWpm)} wpm average pace` : ""),
      card("Total words", st ? num(st.wordsTotal) : "–", st ? `${num(st.dictations)} dictations` : ""),
      card("Minutes saved", st ? num(st.minutesSaved) : "–", "Compared with typing at 40 wpm"),
      card("Words learned", st ? num(st.learned) : "–", "From your fixes"),
    );
  }

  function drawRecent() {
    const items = store.history.slice(0, 3);
    clear(
      recent,
      h(
        "div",
        { class: "section-head" },
        h("h2", null, "Recent"),
        store.history.length > 3
          ? h("button", { class: "link", type: "button", onclick: () => go("history") }, "See all", icon("arrow", 14))
          : null,
      ),
      items.length
        ? h(
            "ul",
            { class: "recent-list" },
            ...items.map((it) =>
              h(
                "li",
                { class: "recent-item" },
                h("p", null, it.corrected ?? it.text),
                h("time", { datetime: it.ts }, timeAgo(it.ts)),
                h("button", {
                  class: "link", type: "button", disabled: store.savingFixes.has(it.id), onclick: () => go("history", it.id),
                  "aria-label": `Teach a fix for ${(it.corrected ?? it.text).slice(0, 60)}`,
                }, icon("nib", 14), "Teach a fix"),
              ),
            ),
          )
        : h(
            "div",
            { class: "empty" },
            h("p", null, "Your first dictation will appear here."),
          ),
    );
  }

  drawUpdate();
  drawHero();
  drawStats();
  drawRecent();
  // While either permission is missing, re-read permissions every second so it clears as soon as
  // macOS trusts this build, without a restart or a click back into Silas.
  let polling = false;
  const poll = window.setInterval(() => {
    if (polling) return;
    const state = dictationStatus(store.state);
    if (state !== "needs_key" && state !== "needs_mic") return;
    polling = true;
    void refreshState().finally(() => { polling = false; });
  }, 1000);
  const unsubs = [
    subscribe(["state", "settings"], drawHero),
    subscribe(["stats"], drawStats),
    subscribe(["history", "settings"], drawRecent),
    subscribe(["update"], drawUpdate),
  ];
  return () => {
    window.clearInterval(poll);
    unsubs.forEach((u) => u());
  };
}
