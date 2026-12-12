import { expect, test } from "bun:test";
import { dictationStatus } from "../src/store";

const ready = {
  platform: "macos", status: "ready", detail: null, model: "local",
  permissions: { accessibility: "granted", microphone: "granted" },
} as const;

test("only offer a shortcut that can work", () => {
  expect(dictationStatus(ready)).toBe("ready");
  for (const permission of ["denied", "unknown"] as const) {
    const permissions = { accessibility: permission, microphone: permission };
    expect(dictationStatus({ ...ready, permissions })).toBe("needs_key");
    expect(dictationStatus({ ...ready, permissions: { ...permissions, accessibility: "granted" } })).toBe("needs_mic");
    expect(dictationStatus({ ...ready, model: null, permissions })).toBe("needs_model");
    for (const platform of ["windows", "linux"] as const) {
      expect(dictationStatus({ ...ready, platform, permissions })).toBe(permission === "denied" ? "needs_key" : "ready");
    }
    for (const status of ["recording", "loading", "typing", "transcribing", "needs_model"] as const) {
      expect(dictationStatus({ ...ready, permissions, status })).toBe(status);
    }
  }
  expect(dictationStatus({ ...ready, status: "error" })).toBe("error");
  expect(dictationStatus({ ...ready, status: "error", permissions: { ...ready.permissions, microphone: "denied" } })).toBe("needs_mic");
  expect(dictationStatus({ ...ready, status: "error", detail: "Silas can't hear your key" })).toBe("needs_key");
});
