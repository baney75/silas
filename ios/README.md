# Silas for iPhone and iPad

Silas targets iOS and iPadOS 17 or later. Hold Record, speak, then let go. Silas writes
what you said using your spellings. The Silas Keyboard brings dictation to other apps.

- **Speech:** Parakeet TDT v3 on the device through [FluidAudio](https://github.com/FluidInference/FluidAudio)
  0.9.1 (CoreML). The model (about 480 MB) downloads once from Hugging Face on first launch.
  Audio never leaves the device and there are no analytics.
- **Record** starts hands-free on a tap under 0.28 seconds. Tap Stop to write.
  You can also hold Record and release to write. To discard the recording, tap Cancel
  or slide onto Cancel before releasing a hold. Recording stops at 5 minutes.
- **Live text:** while you speak, Silas re-reads what it has heard every second or so with the
  same loaded model and shows it.
- **Spoken punctuation** lets you preview “Meet at noon period new paragraph Bring lunch”
  as two paragraphs. Tap Apply to keep the change or Cancel to keep the original.
  Undo restores the exact text until the next edit or dictation. This action does
  not teach your dictionary any replacements.
- **Spoken restart** works in the same preview. “Bring two mugs. Scratch that. Bring three mugs.”
  offers “Bring three mugs.” Say the cue as its own sentence between two thoughts on one line.
  Check the result before applying it. Undo restores the original.
- **Cleanup and dictionary:** the desktop's rules, ported to Swift in `SilasCore`: fillers and
  stutters, your words (close-sounding words snap to your spelling, by Double Metaphone and
  edit distance), corrections with the common-word guard, and learning from your edits. Edit a
  dictation and Silas learns the fix, as the desktop does from its history. The tests reuse the
  desktop's own cases from `core/voice/src/dictionary.rs`.
- **Sync:** your words, corrections and fillers sync with your other Silas devices per
  [`docs/sync.md`](../docs/sync.md): on the local network while the app is open, through peers
  by address (a tailnet name), or through a folder you pick (iCloud Drive works). Pair by
  scanning the desktop's QR code or typing the code. The key stays in the Keychain.
- **Copy, Share, Save to Obsidian, History:** Copy touches the pasteboard only when you tap it.
  Save to Obsidian opens `obsidian://new?vault=BaneyVault&file=0_Inbox/Dictation <date>`.
  History is in `Application Support/Silas/history.json`; tap one to reopen it.
- **Shortcuts and the Action button:** "Dictate with Silas" opens Silas already listening.
  "Last Silas dictation" returns the last text to any shortcut.

## The Silas Keyboard

Type directly with the letter keys, even when Full Access is off. Tap Shift for
one capital, or tap twice quickly to lock it. Tap **123** for numbers and
**#+=** for symbols. **ABC** brings the letters back. Use the keyboard-down
button to see the voice controls alone. In a short window, tap **ABC** to type
and **Voice** to get back to dictation.

Tap Space to insert a space. Drag left or right on it to move the cursor.
With VoiceOver, swipe up or down on Space to move a character, or double tap
to type a space. Return follows the field's action, such as Search or Send.

Silas records through the app. To dictate, follow these steps.

1. Switch to the Silas keyboard and tap **Open Silas**. If the host allows
   the switch, Silas opens and begins listening.
2. Speak, return to your original field and tap **Stop**. The keyboard
   inserts the result when the field still matches.
3. For five minutes the microphone stays armed and iOS shows its microphone
   indicator. Tap **Dictate** and **Stop** to speak again without leaving the app.

If the switch fails, open Silas yourself, dictate there and return to the
original field. If the text is missing, tap **Replay** to insert your last dictation.

The app and keyboard talk through the App Group `group.com.baney.silas`
(`SilasCore/Sources/SilasCore/Handoff.swift`) and Darwin notifications. The keyboard needs
**Allow Full Access** to read that shared folder. Manual typing goes directly to the
active field. The globe switches keyboards when iOS asks the extension to show it.

Cancel prevents a late result from being typed automatically. The keyboard can claim a result
only once. If you return to another field, tap Replay to insert the last completed dictation there.

If the keyboard says **Voice off**, open Settings › General › Keyboard › Keyboards › Silas
and turn on **Allow Full Access**. If Silas is missing from that list, choose Add New Keyboard
and select Silas first.

If the keyboard says **Setup issue**, open Silas › Settings › Silas Keyboard to check whether
the build supports the shared App Group. Changing Full Access alone cannot add that capability.

## What ships when

Checked on 2026-11-22: Xcode made free Personal Team profiles for both `com.baney.silas.ios` and
`com.baney.silas.ios.keyboard`, each with `group.com.baney.silas`, and a `generic/platform=iOS`
Release build of the app with the keyboard signed with them.

| What | Free Apple account (Personal Team), today | Paid Apple Developer Program ($99 a year) |
| --- | --- | --- |
| The app: dictation, live text, dictionary, history, Copy, Share, Obsidian | Yes | Yes |
| Silas Keyboard (App Group, Full Access, background mic session) | Yes | Yes |
| Shortcuts, Siri, the Action button | Yes | Yes |
| Sync: local network, peers by address, a synced folder (iCloud Drive through the picker) | Yes | Yes |
| How long an install lasts | 7 days; run `install.sh` again (history, dictionary and model are kept) | A year |
| Devices | Up to 3 per device type, plugged into the Mac | Up to 100, over the air |
| TestFlight, App Store, installing on someone else's phone | No | Yes |

Nothing in Silas needs a paid-only capability; the program buys longer signatures and distribution.
If the App Group is ever missing (a build signed without it), the app runs without the keyboard
handoff and Settings says so.

## Layout

| Path | What |
| --- | --- |
| `project.yml` | XcodeGen spec. `Silas.xcodeproj` is generated and not committed. |
| `Silas/` | The app: `SpeechEngine` (FluidAudio), `Recorder`, `DictationModel` (+`Keyboard`), `SyncController`, views, `Intents`. |
| `SilasKeyboard/` | The keyboard extension. |
| `SilasCore/` | Swift package: cleanup, dictionary, Double Metaphone, sync, keyboard handoff, history, hold/tap. The root `Package.swift` points at it so `swift test` runs from the repo root. |
| `SilasUITests/` | XCUITests: launch, model ready plus a bundled clip, the keyboard typing handed-off text. |
| `Config/` | Info.plists and entitlements. |
| `scripts/install.sh` | Build, install and launch on a USB-connected device (free signing works). |
| `scripts/screenshots.sh` | Run the UI tests and export their screenshots to `docs/`. |

## Check

```sh
swift test                                   # at the repo root: SilasCore, sync vectors included
cd ios && xcodegen generate && xcodebuild -project Silas.xcodeproj -scheme Silas \
  -destination "platform=iOS Simulator,name=iPhone 17" -derivedDataPath build test
scripts/check-deployment.sh build/Build/Products/Debug-iphonesimulator
```

The first UI test run on a fresh simulator downloads the speech model (about 480 MB).

## Install on a device

Needs Xcode signed in to the Apple ID behind team `54H7JX2PD4` (Xcode › Settings › Accounts).
With the iPhone or iPad on USB, in Terminal on the Mac (codesign can't reach the keychain over ssh):

```sh
ios/scripts/install.sh <udid>      # or SILAS_DEVICE=<udid>; list with: xcrun devicectl list devices
```

Then turn on the keyboard (above). Debug builds accept `-selftest <file.wav>`: once the model is
loaded they transcribe that file and log `SILAS-SELFTEST`.
