import { expect, test } from "bun:test";
import { practiceStatus } from "../src/onboarding";

const missing = { status: "needs_model", model: null, detail: null } as const;

test("a failed download stays actionable after its progress event expires", () => {
  expect(practiceStatus(missing, false, false)).toEqual({
    text: "The voice model didn't download.", retry: "Retry download",
  });
  expect(practiceStatus(missing, false, true).retry).toBeNull();
  expect(practiceStatus(missing, false, true, {
    id: "tiny", stage: "downloading", downloaded: 4, total: 8,
  }).text).toContain("50%");
});

test("a selected file is not proof that the model loaded", () => {
  expect(practiceStatus({ ...missing, status: "error" }, true, false).retry).toBe("Retry loading");
  expect(practiceStatus(missing, true, false, {
    id: "tiny", stage: "downloading", downloaded: 0, total: 0,
  }).retry).toBe("Retry loading");
  expect(practiceStatus({ ...missing, status: "loading" }, true, false).retry).toBeNull();
  expect(practiceStatus({ ...missing, status: "ready" }, true, false)).toEqual({ text: "Ready", retry: null });
  expect(practiceStatus({ status: "error", model: "tiny", detail: "Microphone unavailable" }, true, false)).toEqual({
    text: "Microphone unavailable", retry: null,
  });
});

test("loading progress can arrive before engine status", () => {
  expect(practiceStatus(missing, true, false, {
    id: "tiny", stage: "loading", downloaded: 0, total: 0,
  })).toEqual({ text: "Loading model…", retry: null });
});
