<p align="center"><img src="brand/icon-1024.png" width="128" alt="Silas"></p>

<h1 align="center">Silas</h1>
<p align="center"><em>Speak. Silas writes.</em></p>
<p align="center"><a href="https://dbaney.com/silas/">Website</a> · <a href="https://github.com/baney75/silas/releases">Releases</a> · <a href="#install">One-line install</a></p>

Cloud dictation sends private speech to remote servers, and clipboard-based tools overwrite your clipboard or trigger paste prompts. Silas is private, on-device dictation for macOS, Windows, and Linux: hold a key, speak, let go, and Silas types real keystrokes into whatever app has focus while learning your vocabulary locally.

| | |
| --- | --- |
| **Live site** | **[dbaney.com/silas](https://dbaney.com/silas/)** · [Releases](https://github.com/baney75/silas/releases) |
| **Architecture** | Tauri 2 (Rust `polycarp-voice` core + TypeScript UI), local quantized speech models on `transcribe.cpp` / ONNX, real OS keystrokes (including Wayland virtual-keyboard), zero audio upload |
| **Benchmarks** | **9 local models** measured across **250 clips** (English, accented, noise, code) on a 4-core laptop CPU; default **Parakeet v3** (485 MB) hits **4.4% WER overall / 12.0% accented** in ~1 s, with SHA-256 pinned downloads and hardware-aware model selection |
| **Quick start** | macOS/Linux: `curl -fsSL https://raw.githubusercontent.com/baney75/silas/main/install.sh \| sh` · Windows: `irm https://raw.githubusercontent.com/baney75/silas/main/install.ps1 \| iex` |

<p align="center"><img src="docs/home.png" width="720" alt="Silas home screen: hold Right Command and speak, with words dictated today and recent dictations"></p>

## Install

Paste one line into a terminal. It downloads Silas, installs it and opens it.

**macOS** (Apple silicon, macOS 12 or newer):

```sh
curl -fsSL https://raw.githubusercontent.com/baney75/silas/main/install.sh | sh
```

**Windows** (10 or 11, 64-bit), in PowerShell:

```powershell
irm https://raw.githubusercontent.com/baney75/silas/main/install.ps1 | iex
```

**Linux** (x86_64, glibc 2.39 or newer, e.g. Ubuntu 24.04+ or Fedora 40+): the macOS line. It
installs the `.deb` on Debian and Ubuntu, the `.rpm` on Fedora and openSUSE Tumbleweed, and otherwise an
AppImage with a launcher entry and a udev rule so Silas can read the hold-to-talk key.

**Arch Linux and Omarchy**: the same line builds the native `silas-git` package from source (a few
minutes), which installs `/usr/bin/silas` and `silas-ctl`, the udev rule for the hold-to-talk key, and
Hyprland keybindings. By hand:

```sh
git clone https://github.com/baney75/silas && cd silas/packaging/arch && makepkg -si
```

Then put Silas on Omarchy's dictation keys (hold **F9** to talk, **Super + Ctrl + X** for
hands-free) by adding this to `~/.config/hypr/bindings.lua`:

```lua
local silas = dofile("/usr/share/silas/hyprland.lua")
silas.hold("SUPER + SHIFT + code:201") -- optional: the Copilot key
```

The bindings run `silas-ctl press` and `silas-ctl release`. Hyprland swallows the keys, so
apps never see them. Silas types through Wayland's virtual-keyboard protocol, floats its
overlay as a layer surface that never takes the keyboard, and on Hyprland puts the text back
in the window where you started. The package is built on your machine and isn't in a repository,
so `pacman -Syu` won't update it and Silas doesn't update itself: run the install line again to update.
If you used voxtype, stop it so two apps don't share the keys:
`systemctl --user disable --now voxtype`.

Run the same line again to update by hand. Silas also updates itself. Every installer gets the
stable channel; set `SILAS_CHANNEL=nightly` first for nightly. On Linux, a Silas package
installed from nightly keeps updating from nightly unless you set `SILAS_CHANNEL=stable`. Pick any
channel later in Settings › Updates.

<details>
<summary>Rather download it yourself?</summary>

- **macOS:** [Silas_aarch64.dmg](https://github.com/baney75/silas/releases/latest/download/Silas_aarch64.dmg).
  Drag Silas to Applications and open it. Silas isn't notarized by Apple yet, so the first time
  macOS says it can't verify the app. Click **Done**, open **System Settings › Privacy &
  Security**, scroll down and click **Open Anyway**. The one-line installer skips this step.
- **Windows and Linux:** the `.exe`, `.deb`, `.rpm` and `.AppImage` are on the
  [latest release](https://github.com/baney75/silas/releases/latest). Windows SmartScreen
  may warn about a new app: click **More info › Run anyway**.

</details>

### First run

1. Silas opens a short setup. The speech model (485 MB) starts downloading right away.
2. On macOS, click **Allow** for **Microphone**, then **Open Settings** beside **Keyboard control**.
   Before macOS 27.3, drag Silas from the guide into the list and turn it on. On macOS 27.3
   or later, use **Add** in Settings to choose Silas and review which apps it can control.
   Silas moves on by itself once both are on. Windows asks for nothing. On Linux the installer
   already granted keyboard access; if setup says it can't see your key, log out and back in once.
3. Try it in the practice box. When you see **Ready**, hold the key, say a sentence and let go.
   If setup stops, click **Retry download** or **Retry loading**. Your practice text stays in place.

Silas lives in the menu bar (macOS) or system tray. Close the window and it keeps listening
for your key.

## Use it

| Do this | And Silas |
| --- | --- |
| Hold the **microphone key** (Apple silicon Macs), **Right ⌘** (Intel Macs) or **Right Ctrl** (Windows, Linux), speak, release | types what you said |
| Tap the key once | listens hands-free until you tap it again |
| Press **Esc** while it listens | cancels |
| Press the key with another key (Right ⌘ + C) | does nothing; your shortcut still works |
| Press your **Type it again** key, or pick *Type Last Dictation Again* in the tray menu | types your last dictation again where you are (Windows: the key only; the menu item is off until Silas can put your window back in front) |

New lines are typed as Shift+Return, so chat boxes don't send early. Change the key,
typing speed and the rest in Settings. The *Type it again* key is unset until you pick one
in Settings → Dictation.

**Each app gets its style.** Silas checks which app you're typing into:

| Style | For | What changes |
| --- | --- | --- |
| Terminal | Terminal, iTerm2, Ghostty, kitty, Windows Terminal, PowerShell, foot and others | Spoken code on, no capital at the start, no period at the end |
| Code | VS Code, Cursor, Zed, Xcode, JetBrains IDEs and others | Spoken code on; no period after a line that reads as code |
| Chat | Slack, Discord, Messages, Signal, Telegram and others | New lines always go out as Shift+Return |
| Prose | everything else | Nothing: your words as you said them |

Settings → App styles shows the app your last dictation went to and its style. Pick another
style for it, or add any app by its id.

**Spoken code** (Terminal and Code styles): "cargo test dash dash release" types
`cargo test --release`; "cd tilde slash dot config" types `cd ~/.config`; "all caps node
underscore env equals production" types `NODE_ENV=production`; "print open paren name close
paren" types `print(name)`; "camel case user name" types `userName`. Also: dot, slash, back
slash, underscore, tilde, pipe, equals, double equals, at sign, dollar sign, open and close
bracket or brace, snake case, pascal case, kebab case, constant case, new line, new paragraph.
Words that read as prose stay words: "a dash of salt", "results underscore the need" and "a red
dot appears" are typed as you said them. Underscore, equals, pipe, dot, tilde and all caps turn
into code only next to other code ("node underscore env equals production", "console dot log",
"pipe grep"). Say "new line" on its own, between pauses, for a line break in a Code app; a
Terminal never gets one from spoken code, since it would press Return.

**Snippets.** Dictionary → Snippets saves text to type when you say a phrase: say "my
address" on its own and Silas types your address. Inside a sentence, say "insert" first:
"send it to insert my address". The phrase's words in ordinary speech ("I changed my address")
are left alone.

Music or a video playing when you press the key pauses while you speak and plays again after.
Silas only restarts what it paused, so something you stopped yourself stays stopped. Turn it off
in Settings → Audio.

## Transcribe a file

Click *Transcribe a file* in History, or drop an audio or video file on the window. Silas writes
what was said into History; nothing is typed. It reads WAV, MP3, M4A, FLAC, OGG, Opus, AIFF and the
sound of MP4, MOV and WebM videos, and works through long recordings a piece at a time. It waits
while you dictate, so the key keeps working.

From a terminal:

```sh
silas transcribe meeting.m4a           # prints the text
silas transcribe meeting.m4a --json    # text, the model's raw words, and timings
silas transcribe meeting.m4a --raw     # without your dictionary
```

It uses the model and dictionary the app uses. On macOS the command is
`/Applications/Silas.app/Contents/MacOS/silas`.

## It learns

- **Fix it where it typed.** Right after Silas types, backspace over a wrong word and type
  the right one. Silas follows the edit. A name it didn't know ("Argon1") is learned at
  once; an ordinary word is learned the second time you make the same fix.
- **Teach a fix.** On Home, click *Teach a fix* next to a recent dictation, or find an older one in History. Edit the text and press Enter to save.
- **Add words.** Dictionary → Words takes names and jargon; Corrections maps what it hears
  to what you mean. Import a TypeWhisper export or another Silas dictionary.

Silas only bends rare words toward your dictionary. Everyday English ("better", "make sure")
is never rewritten into jargon, which is the failure that made us leave TypeWhisper.

## Models

Every model runs on your computer; the Model page groups them by what each is best at and links each
one's model card and license.

| Model | Size | Word errors: all, accented speech | Best for |
| --- | --- | --- | --- |
| **Parakeet v3** (default) | 485 MB | 4.4%, 12.0% | Most people. 25 European languages, the best with accents, about 1 s from key up to text |
| Parakeet v3 (ONNX) | 478 MB | 5.8%, 19.8% | The same model on the older engine, for x86 processors without AVX2 |
| Parakeet v2 | 475 MB | 4.4%, 16.5% | English only. The best of the fast models with code (14.7%) |
| Canary 180M Flash | 218 MB | 5.5%, 22.4% | Older laptops: less than half the download and a shorter wait (0.9 s). Choose its language in Settings |
| Moonshine Tiny | 35 MB | 10.7%, 30.6% | The smallest and lightest; English only, more than twice the mistakes |
| Qwen3-ASR 0.6B | 590 MB | 5.1%, 15.3% | Chinese, Japanese, Korean, Arabic, Hindi and 25 more; about 2 s wait |
| Whisper Large v3 Turbo | 536 MB | 5.5%, 19.9% | 99 languages; slow on a laptop (13 s wait), fine for transcribing files |
| Canary-Qwen 2.5B | 1.7 GB | 4.4%, 16.0% | English only. The fewest mistakes with code (13.8%) and dictation; waits about 4 s on a laptop CPU |
| Cohere Transcribe | 2 GB | 4.5%, 20.2% | 14 languages, as good with code as Canary-Qwen; waits about 4.5 s on a laptop CPU |

Measured through Silas's dictation path on all 250 clips of the [bench set](bench/README.md) (English),
on a 4-core laptop CPU ([the catalog study](bench/models/catalog-2026-11.md); the default and its ONNX
build come from [the accent study](bench/models/accent-2026-11.md)). Every download is pinned to one
revision and checked against its SHA-256 before Silas uses it. Pick your language in Settings for the
models that take one.

### The right model for your computer

Silas picks the model for your computer by itself:

1. Your computer's own measurement, once it has one, always wins.
2. Otherwise it looks your computer up (operating system, processor, core count) in the
   [device registry](registry/devices.json), which a maintainer approves.
3. If the registry has no entry, it asks the [report service](registry/service/README.md) what
   people with the same kind of computer shared. It uses that only when at least 3 shared results
   agree on a model that passes both bars; fewer show on the Model page as information only. The
   service gets 3 seconds, and the last answer is kept, so Silas works the same offline.
4. With no answer from any of these, once the default model is ready it measures it in the background
   on 84 seconds of bundled speech with known text: clean, noisy and accented speech, dictation,
   commands and code ([the clips](core/voice/bench/LICENSES.md)), along with every other model you've
   already downloaded (Silas downloads nothing for this). A model passes when it runs at least
   **10x real time** (10 s of speech ready in 1 s) and gets at least **92% of words** right. Silas
   switches to the most accurate model that passes. If none passes, it shows the numbers and keeps
   your model. The Model page also shows the wait: how long after you stop talking the text of a
   5 to 10 s sentence is ready. Measuring the other models starts only after 30 seconds without
   dictation, and while it runs it can make a dictation slower.
5. You can still pick any model. Once you choose one, Silas never switches it for you.

**Share results** shows exactly what will be sent, then sends it in one tap with no account:
your device type, OS, Silas version and the measured numbers. No audio or dictated text is sent.
**Share on GitHub instead** opens the same report as a GitHub issue for a maintainer to approve
into the registry. `silas-bench suite` runs the same measurement from a terminal.

## Updates

| Channel | For | Source |
| --- | --- | --- |
| Stable | Everyone. The default. | `vX.Y.Z` releases, promoted from a nightly at least 72 hours old, for macOS, Windows and Linux since 0.1.7 |
| Nightly | People who want new work first | the rolling `nightly` pre-release, rebuilt by CI each night when `main` changed |
| Dev | Testing a change | the rolling `dev` pre-release, rebuilt by CI on every merge to `main` |

Choose the channel in Settings › Updates. Switching replaces the install, and it may go to a lower
version. A Windows or Linux copy on stable reads nightly only if the latest stable release lacks
its platform.
Silas checks at launch and every four hours. With auto-update on, it installs once it has been
idle for two minutes. Stable has its own signing key, which never leaves the release Mac; nightly
and dev share a second one, and Silas refuses an update that isn't signed by its channel's key. Mac
nightly and dev builds are published only when the repo has a Developer ID certificate in its
secrets. See [docs/channels.md](docs/channels.md) and [docs/signing.md](docs/signing.md).

## If something's off

| Problem | Fix |
| --- | --- |
| Holding the key does nothing (macOS) | On Home, click **Open Settings** and follow the guide. If Silas already looks enabled, **Reset permission** clears its old entry and restarts Silas. Allow access again when macOS asks. |
| Words are typed into the wrong place | Silas types where the dictation started. Click into the field before you hold the key. |
| Nothing is typed into a Wayland app (Linux) | Hyprland and Sway work as they are. On GNOME or KDE, install `ydotool`. |
| The AppImage won't start (Linux) | Install your distro's FUSE 2 package (`libfuse2` or `fuse2`). |

Still stuck? [Open an issue](https://github.com/baney75/silas/issues/new) with your OS and
what you saw.

## Uninstall

Your dictionary, history and voice model are kept, so a reinstall picks up where you left off.

```sh
curl -fsSL https://raw.githubusercontent.com/baney75/silas/main/install.sh | sh -s -- --uninstall
```

```powershell
& ([scriptblock]::Create((irm https://raw.githubusercontent.com/baney75/silas/main/install.ps1))) -Uninstall
```

To erase everything, also delete the `Silas` folder (your data) and any `com.baney.silas`
folders (window and web caches) in `~/Library/Application Support` and `~/Library/Caches`
(macOS), `%APPDATA%` and `%LOCALAPPDATA%` (Windows) or `~/.local/share` and `~/.cache` (Linux).

## Build from source

```sh
bun install
bunx tauri dev                      # run
bun test && (cd core/voice && cargo test) && (cd src-tauri && cargo test --lib)  # tests
bunx tauri build                    # package
```

The voice engine lives in `core/voice` (the `polycarp-voice` crate); the Tauri app in `src-tauri`
uses it by path, so this repo builds on its own.

The default speech engine, transcribe.cpp, builds from source, so every platform needs CMake and a C++
compiler (Xcode's command line tools on macOS, Visual Studio's C++ tools on Windows).

Linux needs `cmake g++ libwebkit2gtk-4.1-dev libappindicator3-dev librsvg2-dev libasound2-dev libudev-dev libxdo-dev`,
plus `libgtk-layer-shell0` at run time for the overlay on Wayland.

## Privacy

Audio never leaves the computer. Silas listens only while the key is held (or hands-free
is on), and keeps history and the dictionary as JSON in its app-data folder.

Silas sends nothing about you unless you tap **Send** under **Share results**. Then it posts the
report it showed you: the device type (like `macos/apple-m5/10`), processor, core count, memory,
Mac model, OS version, Silas version, the benchmark set, and per model the speed, word error rate,
wait and clip count. Never audio, dictated text, your name or an account. The
[report service](registry/service/README.md) checks the report and stores only those fields and
the day (UTC). It never stores your IP address, browser or app headers; to limit each sender to
20 reports a day it keeps a keyed hash of the address under a key that changes daily, and deletes
it after 48 hours. Every stored report is open data under
[CC0](https://creativecommons.org/publicdomain/zero/1.0/) through the Silas report service's
public `/v1/reports.jsonl` feed.

To recommend a model, Silas reads the device registry from GitHub and the shared results for your
device type from the report service. Those requests carry your device type and nothing else.

## Credits

Speech engines through [transcribe.cpp](https://github.com/handy-computer/transcribe.cpp) (MIT) and
[transcribe-rs](https://github.com/cjpais/transcribe-rs) (MIT, vendored with a decoder fix), keys
through [handy-keys](https://github.com/handy-computer/handy-keys) (MIT); all three come from the
[Handy](https://github.com/cjpais/Handy) project. The speech models are
NVIDIA's Parakeet, Canary and Canary-Qwen ([CC-BY-4.0](https://creativecommons.org/licenses/by/4.0/)),
OpenAI's Whisper ([MIT](https://opensource.org/license/mit)), Moonshine AI's Moonshine
([MIT](https://opensource.org/license/mit)), the Qwen team's (Alibaba) Qwen3-ASR and Cohere's Cohere
Transcribe ([Apache-2.0](https://www.apache.org/licenses/LICENSE-2.0)); Silas downloads them as
quantized GGUF conversions by [handy-computer](https://huggingface.co/handy-computer) (Cohere as an int4
ONNX conversion by [cstr](https://huggingface.co/cstr/cohere-transcribe-onnx-int4)), unchanged otherwise. The benchmark
clips come from [LibriSpeech](https://www.openslr.org/12) (CC BY 4.0; Panayotov et al., ICASSP 2015),
[EdAcc](https://groups.inf.ed.ac.uk/edacc/) (CC BY-SA 4.0; Sanabria et al., ICASSP 2023),
[DEMAND](https://zenodo.org/records/1227121) and [FSD50K](https://zenodo.org/records/4060432) noise, and
speech synthesized for Silas; [the full list](core/voice/bench/LICENSES.md). The
common-word list comes from [FrequencyWords](https://github.com/hermitdave/FrequencyWords)
(CC-BY-SA-4.0 content).

MIT licensed. © 2026 Donovan Baney.
