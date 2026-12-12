import "./styles.css";
import { api, errorText, inTauri, on, type ModelProgress } from "./api";
import { mountDictionary } from "./dictionary";
import { mountHistory } from "./history";
import { mountHome } from "./home";
import { mountModels } from "./models";
import { mountOnboarding, needsAccess } from "./onboarding";
import { mountSettings } from "./settings";
import {
  HISTORY_LIMIT,
  noteRefusal,
  notify,
  refreshDict,
  refreshCommunity,
  refreshMicrophones,
  refreshModels,
  refreshState,
  refreshStats,
  refreshSync,
  setDict,
  setSync,
  dictationStatus,
  statusText,
  store,
  subscribe,
} from "./store";
import { clear, h, icon, logo, toast } from "./ui";

export type Route = "home" | "history" | "dictionary" | "model" | "settings";
export type Navigate = (r: Route, editId?: string) => void;

const routes: Array<{ id: Route; label: string; icon: string; mount: (root: HTMLElement, go: Navigate, editId?: string) => () => void }> = [
  { id: "home", label: "Home", icon: "home", mount: mountHome },
  { id: "history", label: "History", icon: "history", mount: (root, _, id) => mountHistory(root, id) },
  { id: "dictionary", label: "Dictionary", icon: "book", mount: mountDictionary },
  { id: "model", label: "Model", icon: "model", mount: mountModels },
  { id: "settings", label: "Settings", icon: "settings", mount: mountSettings },
];

const app = document.getElementById("app")!;
let current: Route = "home";
let unmount: (() => void) | null = null;

async function boot() {
  try {
    const [state, settings, models, history, dict, stats, device, benchmark] = await Promise.all([
      api.getState(),
      api.getSettings(),
      api.listModels(),
      api.getHistory(HISTORY_LIMIT),
      api.getDictionary(),
      api.getStats(),
      api.getDevice(),
      api.getBenchmark(),
    ]);
    Object.assign(store, { state, settings, models, history, dict, stats, device, benchmark });
  } catch (e) {
    clear(app, h("div", { class: "fatal" }, logo(48), h("h1", null, "Silas couldn't start"), h("p", null, errorText(e))));
    return;
  }
  document.documentElement.dataset.platform = store.state.platform;
  if (!inTauri) document.documentElement.dataset.preview = "true";
  wireEvents();
  void refreshMicrophones();
  void refreshSync();
  void refreshCommunity();
  if (!store.settings.onboarded) onboarding();
  else if (needsAccess()) onboarding("permissions");
  else shell();
}

export function modelProgress(p: ModelProgress) {
  store.progress[p.id] = p;
  notify("progress");
  if (p.stage === "done" || p.stage === "error") {
    if (p.stage === "error") toast(p.message ?? "The model download failed.", "error", 6000);
    window.setTimeout(() => {
      if (store.progress[p.id] === p) delete store.progress[p.id];
      notify("progress");
    }, p.stage === "done" ? 600 : 8000);
    void refreshModels();
    void refreshState();
  }
}

function wireEvents() {
  void on("status", ({ status, detail }) => {
    const was = store.state.status;
    store.state = { ...store.state, status, detail };
    notify("state");
    if (status === "ready" && !store.state.model) void refreshState();
    if (status === "ready" && was === "loading") void refreshModels();
  });
  void on("transcript", (item) => {
    store.history = [item, ...store.history.filter((x) => x.id !== item.id)].slice(0, HISTORY_LIMIT);
    notify("history");
    void refreshStats();
  });
  void on("file-progress", (p) => {
    if (p.stage === "refused") {
      // It never started: say why, and leave any file in progress on screen.
      const message = p.message ?? "Silas can't transcribe a file right now.";
      noteRefusal(message);
      toast(message, "error", 6000);
      return;
    }
    store.file = p;
    notify("file");
    if (p.stage === "done" && p.item) {
      const item = p.item;
      store.history = [item, ...store.history.filter((x) => x.id !== item.id)].slice(0, HISTORY_LIMIT);
      notify("history");
      toast(`${p.name} is in History.`, "learned", 4200);
    }
    if (p.stage === "error") toast(`Couldn't transcribe ${p.name}. ${p.message ?? ""}`.trim(), "error", 6000);
    if (p.stage === "done" || p.stage === "error" || p.stage === "cancelled") {
      window.setTimeout(() => {
        if (store.file === p) {
          store.file = null;
          notify("file");
        }
      }, p.stage === "done" ? 1200 : 4000);
    }
  });
  void on("file-drag", ({ active }) => {
    store.dragging = active;
    notify("file");
  });
  void on("notice", ({ kind, message }) => toast(message, kind === "error" ? "error" : "info", 5000));
  // The app a dictation went to, for Settings → App styles.
  void on("app", (app) => {
    if (JSON.stringify(store.state.app) === JSON.stringify(app)) return;
    store.state = { ...store.state, app };
    notify("state");
  });
  void on("learned", (res) => {
    for (const c of res.learned) toast(`Learned: ${c.from} → ${c.to}`, "learned", 4200);
    void refreshDict();
    void refreshStats();
  });
  void on("model-progress", modelProgress);
  void on("benchmark-progress", (progress) => {
    store.bench = { running: true, progress, error: null };
    notify("benchmark");
  });
  void on("benchmark-done", (report) => {
    store.benchmark = report;
    // A share sheet left open shows the old numbers; the user reopens it to see the new ones.
    store.share = null;
    store.bench = { running: false, progress: null, error: null };
    notify("benchmark");
    // The pick may have changed the recommended model or the one in use.
    void refreshModels();
    void refreshState();
    void api.getSettings().then((next) => {
      store.settings = next;
      notify("settings");
    });
  });
  void on("benchmark-error", ({ message }) => {
    store.bench = { running: false, progress: null, error: message };
    notify("benchmark");
  });
  void on("update-available", (info) => {
    store.update = info;
    store.updateCheck = "found";
    notify("update");
  });
  // Sync merged another device's words in: the dictionary is new already, in the core too.
  void on("dictionary", (d) => setDict(d));
  void on("sync", (s) => setSync(s));
  void on("update-progress", (p) => {
    store.updateProgress = p;
    notify("update");
  });
  // Pick up permission or model changes made while the window was hidden.
  window.addEventListener("focus", () => {
    void refreshState();
    void refreshMicrophones();
  });
}

function onboarding(start?: "permissions") {
  unmount?.();
  const root = h("div", { class: "onb-root" });
  clear(app, root);
  unmount = mountOnboarding(
    root,
    () => {
      unmount?.();
      unmount = null;
      shell();
    },
    { start },
  );
}

function shell() {
  const nav = h("nav", { class: "nav", "aria-label": "Sections" });
  const status = h("div", { class: "side-status", role: "status", "aria-live": "polite" });
  const view = h("div", { class: "view", tabindex: -1 });

  const sidebar = h(
    "aside",
    { class: "sidebar" },
    h("div", { class: "side-drag", "data-tauri-drag-region": true }),
    h("div", { class: "brand", "data-tauri-drag-region": true }, logo(26), h("span", { class: "wordmark" }, "Silas")),
    nav,
    status,
  );
  const main = h("main", { class: "main" }, h("div", { class: "topbar", "data-tauri-drag-region": true }), view);
  // Shown while files are dragged over the window; the drop itself is handled by the core.
  const dropZone = h(
    "div",
    { class: "drop-zone", "aria-hidden": "true" },
    h("div", { class: "drop-card" }, icon("file", 28), h("p", { class: "drop-title" }, "Drop to transcribe"), h("p", { class: "hint" }, "Audio or video. The text goes to History; nothing is typed.")),
  );
  clear(app, h("div", { class: "app" }, sidebar, main, dropZone));

  function drawNav() {
    const pending = store.dict.pending.length;
    clear(
      nav,
      ...routes.map((r) =>
        h(
          "button",
          {
            type: "button",
            class: `nav-item${r.id === current ? " active" : ""}`,
            "aria-current": r.id === current ? "page" : null,
            onclick: () => go(r.id),
          },
          icon(r.icon, 18),
          h("span", null, r.label),
          r.id === "dictionary" && pending ? h("span", { class: "nav-badge", title: `${pending} waiting` }, String(pending)) : null,
          r.id === "model" && dictationStatus(store.state) === "needs_model" ? h("span", { class: "nav-dot", title: "No model installed" }) : null,
        ),
      ),
    );
  }

  function drawStatus() {
    const s = store.state;
    const state = dictationStatus(s);
    status.className = `side-status live-${state}`;
    status.title = s.detail ?? "";
    clear(status, h("span", { class: "dot" }), h("span", null, statusText[state]));
  }

  function go(r: Route, editId?: string) {
    current = r;
    unmount?.();
    view.replaceChildren();
    view.scrollTop = 0;
    const page = h("div", { class: `page page-${r}` });
    view.append(page);
    unmount = routes.find((x) => x.id === r)!.mount(page, go, editId);
    drawNav();
  }

  drawNav();
  drawStatus();
  let shownFile: string | null = null;
  subscribe(["file"], () => {
    dropZone.classList.toggle("on", store.dragging);
    // A file that just started (dropped from any page) is followed on the History page.
    const started = store.file && store.file.stage === "decoding" ? store.file.name : null;
    if (started && started !== shownFile && current !== "history") go("history");
    shownFile = store.file ? store.file.name : null;
  });
  subscribe(["dict", "state"], drawNav);
  subscribe(["state"], drawStatus);

  // Cmd/Ctrl+1..5 jumps between sections.
  window.addEventListener("keydown", (e) => {
    if (!(e.metaKey || e.ctrlKey) || e.altKey || e.shiftKey) return;
    const i = Number(e.key) - 1;
    if (i >= 0 && i < routes.length) {
      e.preventDefault();
      go(routes[i].id);
    }
  });

  go(store.state.status === "needs_model" ? "model" : current);
}

void boot();
