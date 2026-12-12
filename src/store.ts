// App-wide data and a tiny publish/subscribe. Views read from `store` and
// subscribe to the topics they draw from.

import {
  api,
  errorText,
  type AppState,
  type BenchmarkProgress,
  type CommunityDevice,
  type Device,
  type FileProgress,
  type Dictionary,
  type HistoryItem,
  type ModelEntry,
  type ModelProgress,
  type Report,
  type Settings,
  type ShareReply,
  type Stats,
  type Status,
  type SyncStatus,
  type UpdateInfo,
  type UpdateProgress,
} from "./api";
import { toast } from "./ui";

export type Topic = "state" | "settings" | "models" | "history" | "dict" | "stats" | "progress" | "update" | "benchmark" | "microphones" | "sync" | "file";

export const store = {
  state: null as unknown as AppState,
  settings: null as unknown as Settings,
  models: [] as ModelEntry[],
  history: [] as HistoryItem[],
  savingFixes: new Set<string>(),
  dict: { terms: [], corrections: [], pending: [], fillers: [], snippets: [] } as Dictionary,
  stats: null as Stats | null,
  progress: {} as Record<string, ModelProgress>,
  microphones: [] as string[],
  device: null as Device | null,
  /** The last saved benchmark of this computer. */
  benchmark: null as Report | null,
  /** The benchmark in flight (or its last error); `null` when none has run since launch. */
  bench: null as BenchRun | null,
  /** What people with the same device key shared; `null` when offline with no saved copy. */
  community: null as CommunityDevice | null,
  /** The share sheet; `null` when closed. */
  share: null as ShareSheet | null,
  update: null as UpdateInfo | null,
  /** Result of the last manual check: "none" means up to date. */
  updateCheck: "idle" as "idle" | "checking" | "none" | "found" | "error",
  updateProgress: null as UpdateProgress | null,
  /** Dictionary sync; `null` until read at launch, or when this build has none. */
  sync: null as SyncStatus | null,
  /** The file being transcribed, or the last one for a moment after it ends. */
  file: null as FileProgress | null,
  /** Files are being dragged over the window. */
  dragging: false,
};

export interface BenchRun {
  running: boolean;
  progress: BenchmarkProgress | null;
  error: string | null;
}

export interface ShareSheet {
  /** The exact JSON that Send posts. */
  payload: string;
  sending: boolean;
  reply: ShareReply | null;
  error: string | null;
}

const subs = new Map<Topic, Set<() => void>>();

export function subscribe(topics: Topic[], fn: () => void): () => void {
  for (const t of topics) {
    if (!subs.has(t)) subs.set(t, new Set());
    subs.get(t)!.add(fn);
  }
  return () => topics.forEach((t) => subs.get(t)?.delete(fn));
}

export function notify(topic: Topic) {
  // Copy first: a subscriber may unsubscribe while we iterate.
  [...(subs.get(topic) ?? [])].forEach((fn) => fn());
}

export const HISTORY_LIMIT = 200;

let latestRequest = 0;
let statusRevision = 0;

export function applyEngineStatus(status: Status, detail: string | null) {
  const was = store.state.status;
  statusRevision++;
  store.state = { ...store.state, status, detail };
  notify("state");
  if (status === "ready" && (was === "loading" || !store.state.model)) void refreshState();
}

export async function refreshState() {
  const request = ++latestRequest;
  const revision = statusRevision;
  const before = store.state;
  const next = await api.getState();
  // A focus refresh can pass an earlier permission poll. A native status event can
  // also arrive during either read. Never restore an older status over that event.
  if (request !== latestRequest) return;
  const current = store.state;
  store.state = {
    ...next,
    ...(revision !== statusRevision ? { status: current.status, detail: current.detail } : {}),
    ...(before.app !== current.app ? { app: current.app } : {}),
  };
  notify("state");
}
export async function refreshModels() {
  store.models = await api.listModels();
  notify("models");
}
export async function refreshHistory() {
  store.history = await api.getHistory(HISTORY_LIMIT);
  notify("history");
}
export async function refreshDict() {
  store.dict = await api.getDictionary();
  notify("dict");
}
export async function refreshStats() {
  store.stats = await api.getStats();
  notify("stats");
}

/** Read in the background at launch and when the window comes back, so Settings opens with the list ready. */
export async function refreshMicrophones() {
  try {
    store.microphones = await api.listMicrophones();
  } catch {
    return;
  }
  notify("microphones");
}

export async function refreshBenchmark() {
  store.benchmark = await api.getBenchmark();
  notify("benchmark");
}

/** Read at launch so Settings opens with it ready; `sync` events keep it current. */
export async function refreshSync() {
  try {
    store.sync = await api.getSync();
  } catch {
    store.sync = null;
  }
  notify("sync");
}

export function setSync(s: SyncStatus) {
  store.sync = s;
  notify("sync");
}

export function setDict(d: Dictionary) {
  store.dict = d;
  notify("dict");
}

/** Apply a settings change at once, then persist it. Reverts and explains on failure. */
export async function updateSettings(patch: Partial<Settings>) {
  const before = store.settings;
  store.settings = { ...before, ...patch };
  notify("settings");
  try {
    store.settings = await api.setSettings(store.settings);
    notify("settings");
    if ("hotkey" in patch || "retypeHotkey" in patch || "appStyles" in patch || "model" in patch) await refreshState();
  } catch (e) {
    store.settings = before;
    notify("settings");
    toast(`Couldn't save that setting. ${errorText(e)}`, "error");
  }
}

type DisplayStatus = Status | "needs_key" | "needs_mic";

export function dictationStatus(s: Pick<AppState, "status" | "platform" | "permissions" | "model" | "detail">): DisplayStatus {
  if (s.status !== "ready" && s.status !== "error") return s.status;
  if (s.status === "ready" && !s.model) return "needs_model";
  const mac = s.platform === "macos";
  if (s.permissions.accessibility === "denied" || (mac && s.permissions.accessibility !== "granted")) return "needs_key";
  if (mac && s.permissions.microphone !== "granted") return "needs_mic";
  if (s.status === "error" && s.detail?.includes("can't hear your key")) return "needs_key";
  return s.status;
}

export const statusText: Record<DisplayStatus, string> = {
  needs_key: "Keyboard access",
  needs_mic: "Microphone access",
  loading: "Loading model…",
  needs_model: "No model yet",
  ready: "Ready",
  recording: "Listening",
  transcribing: "Writing…",
  typing: "Typing…",
  error: "Something went wrong",
};

export function hotkeyLabel(): string {
  return store.state?.hotkeyLabel ?? "Right ⌘";
}

/** Download a model; progress arrives through the model-progress event. */
export async function downloadModel(id: string, showsInlineError?: (reason: string) => boolean) {
  store.progress[id] = { id, downloaded: 0, total: 0, stage: "downloading" };
  notify("progress");
  try {
    await api.downloadModel(id);
  } catch (e) {
    delete store.progress[id];
    notify("progress");
    const reason = errorText(e);
    if (!showsInlineError?.(reason)) toast(`Voice model download failed. ${reason}`, "error", 6000);
  }
  await refreshModels();
}

export async function selectModel(id: string, auto = false) {
  let failedLoad: ModelProgress | undefined;
  try {
    await api.selectModel(id, auto);
    // The core decides: an automatic choice is ignored when the user already chose.
    store.settings = await api.getSettings();
    notify("settings");
  } catch (e) {
    if (store.progress[id]?.stage === "loading") failedLoad = store.progress[id];
    toast(`Couldn't load that model. ${errorText(e)}`, "error", 6000);
  }
  try {
    await Promise.all([refreshModels(), refreshState()]);
  } finally {
    // A rejected load may never emit a terminal event. Leave newer attempts alone.
    if (failedLoad && store.progress[id] === failedLoad) {
      delete store.progress[id];
      notify("progress");
    }
  }
}

/** Measure the active model, or every installed one. Progress arrives as events. */
export async function runBenchmark(all: boolean) {
  store.bench = { running: true, progress: null, error: null };
  notify("benchmark");
  try {
    await api.runBenchmark(all);
  } catch (e) {
    store.bench = { running: false, progress: null, error: errorText(e) };
    notify("benchmark");
    return;
  }
  // The benchmark-done event has normally landed already; this covers one that didn't.
  await Promise.all([refreshBenchmark(), refreshModels()]);
  store.bench = { running: false, progress: null, error: null };
  notify("benchmark");
}

/** Open the share sheet with exactly what Send will post. */
export async function openShare() {
  try {
    const payload = await api.sharePreview();
    if (!payload) {
      toast("Run the benchmark first.", "error");
      return;
    }
    store.share = { payload, sending: false, reply: null, error: null };
  } catch (e) {
    toast(`Couldn't prepare the report. ${errorText(e)}`, "error", 6000);
  }
  notify("benchmark");
}

export function closeShare() {
  store.share = null;
  notify("benchmark");
}

/** One tap: post the previewed report to the service. */
export async function sendShare() {
  const sheet = store.share;
  if (!sheet || sheet.sending) return;
  sheet.sending = true;
  sheet.error = null;
  notify("benchmark");
  try {
    sheet.reply = await api.shareBenchmark(sheet.payload);
  } catch (e) {
    sheet.error = errorText(e);
  }
  sheet.sending = false;
  notify("benchmark");
  if (sheet.reply) await refreshCommunity();
}

/** The older way: a prefilled GitHub issue the user reviews and submits. */
export async function shareOnGithub() {
  try {
    await api.shareBenchmarkGithub();
  } catch (e) {
    toast(`Couldn't open the report. ${errorText(e)}`, "error", 6000);
  }
}

/** Shared results for this device. Offline, this keeps the last good copy or nothing. */
export async function refreshCommunity() {
  try {
    store.community = await api.getCommunity();
  } catch {
    // The page works without shared results.
  }
  notify("benchmark");
}

export async function checkForUpdate() {
  store.updateCheck = "checking";
  notify("update");
  try {
    store.update = await api.checkUpdate();
    store.updateCheck = store.update ? "found" : "none";
  } catch (e) {
    store.updateCheck = "error";
    toast(`Couldn't check for updates. ${errorText(e)}`, "error");
  }
  notify("update");
}

/** Downloads, installs and relaunches. Progress arrives through update-progress. */
export async function installUpdate() {
  store.updateProgress = { downloaded: 0, total: null };
  notify("update");
  try {
    await api.installUpdate();
  } catch (e) {
    store.updateProgress = null;
    notify("update");
    toast(`The update didn't install. ${errorText(e)}`, "error", 6000);
  }
}

/** "Transcribe a file": the picker, then the core. Progress and the outcome arrive as `file-progress`
 * events, which main.ts shows; this only reports what never became an event (the picker failing). */
export async function transcribeFile(path?: string) {
  try {
    await api.transcribeFile(path);
  } catch (e) {
    const message = errorText(e);
    if (store.file?.message !== message && lastRefusal !== message) toast(`Couldn't transcribe that file. ${message}`, "error", 6000);
  }
}

/** The last refusal's text, so the rejected call doesn't show it twice. */
export let lastRefusal = "";
export function noteRefusal(message: string) {
  lastRefusal = message;
}
