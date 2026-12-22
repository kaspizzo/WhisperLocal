# WhisperLocal — Developer & Maintainer Documentation

This is the deep-dive doc for anyone building, modifying, or releasing WhisperLocal. For a quick overview, see the [README](../README.md).

## Table of contents

- [Requirements](#requirements)
- [Build from source](#build-from-source)
- [First-launch permissions](#first-launch-permissions)
- [Usage modes](#usage-modes)
- [All settings](#all-settings)
- [Privacy](#privacy)
- [Architecture](#architecture)
- [Project layout](#project-layout)
- [Scripts reference](#scripts-reference)
- [Troubleshooting](#troubleshooting)
- [Notarized releases (maintainers)](#notarized-releases-maintainers)
- [Re-skinning the icon](#re-skinning-the-icon)

## Requirements

- macOS 15 (Sequoia) or later — macOS 26 (Tahoe) recommended for the LLM cleanup
- Apple Silicon (M1+). Tested on M5 Max.
- ~600 MB free disk for the Whisper model (auto-downloaded on first launch)
- Apple Intelligence enabled (System Settings → Apple Intelligence & Siri) for the optional LLM cleanup. The app degrades gracefully if it's unavailable — WhisperLocal inserts the raw transcript.

## Build from source

```bash
git clone https://github.com/kaspizzo/WhisperLocal.git
cd WhisperLocal

# One-time: stable self-signed code-signing cert so macOS TCC permissions
# survive rebuilds (TCC binds permissions to the signing identity).
./Scripts/create-dev-cert.sh

# Build, sign, install into /Applications
./Scripts/install.sh

open /Applications/WhisperLocal.app
```

Alternatively, just run `swift run` to start the app from the project directory without installing — useful during active development.

### Why the dev cert?

Each Swift build produces a binary with a new content hash. macOS TCC (the system that grants Microphone / Accessibility / Input Monitoring permissions) binds entries to a (code requirement, bundle id) pair. With ad-hoc signing (`codesign --sign -`), the code requirement *is* the binary hash — so every rebuild invalidates your TCC grants and you have to re-tick the boxes in System Settings.

A self-signed code-signing certificate gives you a stable code requirement string. Sign the binary with the same cert every time and TCC keeps your permissions across rebuilds. `create-dev-cert.sh` generates the cert via `/usr/bin/openssl` (LibreSSL, since Homebrew's openssl 3.x produces PKCS12 files macOS `security import` can't read) and imports it into your login keychain. Only codesign is explicitly trusted at import. macOS can prompt for approval. The script leaves existing key permissions alone.

## First-launch permissions

When you first open WhisperLocal you'll be asked for three permissions. Grant all three and **quit + reopen the app** so it picks up the new permissions cleanly.

| Permission | Where | Why |
|---|---|---|
| **Microphone** | System prompt | Capture your audio |
| **Accessibility** | System Settings → Privacy & Security → Accessibility | Verify focus and insert text into the original field |
| **Input Monitoring** | System Settings → Privacy & Security → Input Monitoring | Listen for the global hotkey |

The first transcription takes ~2–5 minutes because the Whisper model (~600 MB) downloads from HuggingFace into `~/Library/Application Support/io.github.kaspizzo.WhisperLocal/Models/`. The progress is visible in the floating overlay and under Settings → Whisper model. Later launches reuse the cached model.

## Usage modes

Toggle mode waits up to 20 seconds for the first words. After sustained sound it waits for a six-second pause. A second double tap stops the recording immediately. All modes stop after five minutes including lead-in. The Recording settings allow longer pauses or manual stop.

Before each Whisper decode, `SpeechGate` checks for six active 10 ms frames within a 250 ms interval. Apple Sound Analysis then evaluates overlapping 975 ms windows locally. The first and last windows with speech confidence of at least 0.45 define the region to keep, with a half-second margin. Interior pauses are preserved. When the classifier is unavailable, the level check still applies. These checks reduce false transcriptions of ambient noise. They do not distinguish the speaker from another nearby voice.

Live preview runs one WhisperKit pass at a time on up to ten seconds of recent audio. A new pass starts at most once per second when new activity arrives. The panel only shows the last few lines. Stopping capture cancels the draft and waits for it to finish before decoding the full take. Only the final transcript reaches Apple Intelligence and the original field. Preview text stays out of logs and clears on stop.

The alternative is classic **Push-to-talk**: hold the hotkey while speaking, release to finish. Switch in Settings → Hotkey → Mode.

Tap Control twice within 550 ms to start or stop. Switching to a regular key combo enables push-to-talk.

## All settings

Click the menu bar icon → **Settings…**

| Section | What it controls |
|---|---|
| **Whisper model** | Live status: not started / downloading X% / loading / ready / error |
| **Microphone** | Pick an input device (Built-in, USB, Bluetooth) or follow the system default. Refresh button to rescan. |
| **Language** | Auto-detect / German / English. Auto can mispick on very short utterances — set explicitly if you only speak one. |
| **Hotkey** | Capture a new combo. Mode: Push-to-talk or Toggle. |
| **After recording** | Choose cleanup, summarization or plain transcription with Apple Intelligence off. |
| **Startup** | Launch at login via `SMAppService`. Live status indicator. |
| **Permissions** | Status of Mic / Accessibility / Input Monitoring with one-click "Open Settings" buttons. Polls every second so the state updates as you grant. |
| **Logs** | In-app log viewer — last 500 entries. Color-coded by level. Copy + Clear buttons. |

## Privacy

- **Speech recognition and text processing run locally.** Whisper runs locally via CoreML. The optional LLM cleanup uses Apple's on-device FoundationModels which run in a sandboxed XPC process. Audio is never transmitted.
- The app does not collect analytics or send crash reports.
- **First-launch download:** the Whisper model (~600 MB) and its tokenizer are fetched from `argmaxinc/whisperkit-coreml` and `openai/whisper-large-v3` on HuggingFace and cached in `~/Library/Application Support/io.github.kaspizzo.WhisperLocal/Models/`. The application has no update client. Pull updates from this fork and rebuild locally.
- **Local language model** uses Apple’s Foundation Models framework when available. Both cleanup and summary fall back to the transcript if the German pronoun check detects a different form of address. This is a heuristic.
- **Text insertion** uses the Accessibility API. The app checks the original process, window and field before writing. It offers a manual copy if the target is missing, changes or signals a failure. The result stays in memory for up to 60 seconds, until dismissal or the next take. The clipboard changes only on an explicit copy.
- **Direct insertion** writes AXSelectedText in supported fields. For a known text editor, a definite rejection can trigger typing. Timeouts and ambiguous errors never trigger a second write.
- **Keyboard insertion** sends Unicode events to the captured process, rechecking focus before each batch. Line breaks become spaces. No Return key is sent. macOS does not acknowledge delivery, so an app can ignore input and a focus change can leave a partial draft.
- **Editor detection** uses Accessibility metadata. Word can report the same document as a disabled page or its enclosing scroll area. Codex and Electron apps can require an accessibility request at dictation start. Apple Messages additionally checks the composer identifier and conversation context. Protected fields and secure keyboard input disable automatic insertion.

## Architecture

```
            ┌──────────────────────────────────────────────┐
            │  AppDelegate (LSUIElement = true)            │
            │                                              │
            │  ├── MenuBarController   (dynamic icon)      │
            │  ├── HotKeyManager       (global hotkey)     │
            │  ├── SettingsWindow      (SwiftUI)           │
            │  ├── OverlayWindow       (NSPanel.floating)  │
            │  └── DictationController (state machine)     │
            │      ├── AudioRecorder                       │
            │      ├── WhisperEngine                       │
            │      ├── LLMPostProcessor                    │
            │      └── TextInjector                        │
            └──────────────────────────────────────────────┘
```

| Layer | Component | Responsibility |
|---|---|---|
| Capture | `AudioRecorder` | `AVCaptureSession` delivering 16 kHz mono float32. Selectable input device. Opens only that device, so Bluetooth headphones stay in A2DP while another mic is used. RMS level publisher for the overlay. |
| Hotkey | `HotKeyManager` | `soffes/HotKey` for key combos; global `NSEvent.flagsChanged` monitor for modifier-only push-to-talk. |
| STT | `WhisperEngine` | Actor wrapping `WhisperKit`. Downloads `large-v3-v20240930_626MB` on first use via `WhisperKit.download(progressCallback:)`. |
| Cleanup | `LLMPostProcessor` | `FoundationModels.LanguageModelSession`. 3 s cleanup or 6 s summary timeout. Falls back to the original transcript. |
| Injection | `TextInjector` | Validate the original editor and write AXSelectedText or send process-directed Unicode text. |
| State machine | `DictationController` | `@MainActor` with `Published var state`. Drives overlay phase, owns the silence monitor. |
| UI | `OverlayWindow`, `OverlayView`, `OverlayState` | Borderless `NSPanel` at `.floating` level + non-activating, hosts SwiftUI view that observes the controller. |
| | `MenuBarController` | `NSStatusItem` with SF Symbol that swaps based on dictation state. |
| | `SettingsWindow`, `SettingsView`, sub-views | Standard `NSWindow` wrapping a SwiftUI `Form`. |

### State machine

```
                ┌──────────┐
                │   idle   │◄────────────────────┐
                └────┬─────┘                     │
       hotkey down   │                           │
                     ▼                           │
              ┌────────────┐                     │
              │ recording  │                     │
              └────┬───────┘                     │
       hotkey up   │  (or pause timer)           │
                   ▼                             │
            ┌──────────────┐                     │
            │ transcribing │                     │
            └────┬─────────┘                     │
                 │                               │
       LLM on?   ├── yes ──► post_processing ──┐ │
                 │                              ▼│
                 └── no ──────────────────► injecting
```

Failures briefly show an error while the controller is in the failed state, then return to idle.

## Project layout

```
WhisperLocal/
├── Package.swift
├── Sources/WhisperLocal/
│   ├── App.swift / AppDelegate.swift
│   ├── DictationController.swift
│   ├── Audio/                        # AudioRecorder, AudioDeviceManager, Recording protocol
│   ├── Hotkey/                       # HotKeyManager, HotKeyBinding
│   ├── Inference/                    # WhisperEngine, LLMPostProcessor, ModelStore, Transcribing, ModelStatus
│   ├── Injection/                    # TextInjector, UnicodeInput
│   ├── MenuBar/                      # MenuBarController
│   ├── Overlay/                      # OverlayWindow, OverlayView, OverlayState
│   ├── Permissions/                  # PermissionsManager
│   ├── Settings/                     # SettingsView, HotKeyCaptureView, PermissionsView, LogView, AudioDevicePicker
│   ├── LoginItem.swift               # SMAppService wrapper
│   ├── Logging.swift                 # LogStore + Log helper
│   └── Preferences.swift             # UserDefaults wrapper
├── Resources/
│   ├── Info.plist
│   ├── AppIcon.icns
│   └── WhisperLocal.entitlements
├── Scripts/
│   ├── GenerateIcon.swift            # programmatic icon source
│   ├── generate-icon.sh
│   ├── create-dev-cert.sh
│   ├── make-app-bundle.sh
│   ├── install.sh
│   ├── notarize.sh
│   └── release.sh
└── Tests/WhisperLocalTests/
```

## Scripts reference

| Script | What it does |
|---|---|
| `Scripts/create-dev-cert.sh` | One-time. Creates a self-signed `WhisperLocal Dev` code-signing certificate in your login keychain. Idempotent. |
| `Scripts/make-app-bundle.sh` | Build the release binary, wrap it into `WhisperLocal.app`, write `Contents/PkgInfo`, sign with the configured identity (env override → local dev → Developer ID → ad-hoc). |
| `Scripts/install.sh` | `make-app-bundle.sh` + stop any running instance + copy to `/Applications`. Daily dev workflow. |
| `Scripts/generate-icon.sh` | Render `Resources/AppIcon.icns` from `Scripts/GenerateIcon.swift` (AppKit drawing). |
| `Scripts/notarize.sh` | Submit a built `.app` to Apple's notarization service and staple the ticket. Requires Developer ID signing + a stored credential profile. |
| `Scripts/release.sh vX.Y.Z` | Full release pipeline: bump version → build → sign Developer ID → notarize → staple → zip → tag → push → create GitHub release with notarized zip attached. |

## Troubleshooting

| Symptom | What to check |
|---|---|
| Overlay says "Too short — hold longer" but you held for 5 s | Look in Settings → Logs for `AudioRecorder` entries. Likely wrong input device — pick a specific mic in Settings → Microphone instead of "System default". |
| "No signal from mic — muted elsewhere?" | The take is exact digital silence (`peakLevel=0.0000` in Settings → Logs): the system delivered no microphone signal at all. Seen during a Teams call with the mic muted (every mic read zeros for other apps) and with the built-in mic while the lid is closed. |
| "No speech detected" | The take lacked sustained audio, the classifier found no speech, or Whisper returned nothing. A low `peakLevel` in Settings → Logs means raising the input volume in System Settings → Sound → Input. If the level looks fine, try Settings → Language → German (auto-detect can mispick on short utterances). |
| Transcript comes out in English when you spoke German | Same as above. Set Language to German explicitly. |
| `transcribe failed: CancellationError()` | Fixed in `573ef0b` — silence-monitor self-cancellation. If you're seeing this on master, file an issue. |
| Permissions reset on every rebuild | You're signing ad-hoc. Run `./Scripts/create-dev-cert.sh` once and rebuild. |
| App doesn't launch at login | System Settings → General → Login Items & Extensions → approve `WhisperLocal`. |
| spctl says "rejected (the code is valid but does not seem to be an app)" | Means `Info.plist` is missing `CFBundlePackageType=APPL` and/or `CFBundleExecutable`. Fixed since v0.1.1. |

## Notarized releases (maintainers)

For public releases the app is signed with a Developer ID Application certificate and notarized by Apple so Gatekeeper opens it without warnings.

### One-time setup

1. Apple Developer Program membership ($99/year). Sign up at <https://developer.apple.com/programs/>.
2. Generate a **Developer ID Application** certificate at <https://developer.apple.com/account/resources/certificates/add>:
   - In Keychain Access → Certificate Assistant → "Request a Certificate from a Certificate Authority", choose "Saved to disk"
   - Upload the CSR on the Apple page, choose **Developer ID Application**
   - Download the resulting `.cer` and double-click to import into login keychain
3. Create an **app-specific password** at <https://account.apple.com/account/manage> → Sign-In & Security → App-Specific Passwords. Name it `whisperlocal-notarize`. Save the 16-character password — Apple only shows it once.
4. Look up your **Team ID** at <https://developer.apple.com/account> → Membership (10-character alphanumeric).
5. Store credentials so `notarytool` can run unattended:
   ```bash
   xcrun notarytool store-credentials whisperlocal-notarize \
       --apple-id "you@example.com" \
       --team-id  "ABCDE12345" \
       --password "abcd-efgh-ijkl-mnop"
   ```

### Cutting a release

```bash
./Scripts/release.sh v0.1.1
```

Pipeline:
1. Bumps `CFBundleShortVersionString` in `Info.plist` to `0.1.1`
2. Builds with hardened runtime + Developer ID signature + entitlements + secure timestamp
3. Uploads to Apple's notarization service and waits for verdict (typically 1–5 minutes)
4. Staples the ticket onto `.app/Contents/CodeResources`
5. Zips with `ditto -c -k --keepParent` (the only format Apple's tools handle correctly)
6. Tags `v0.1.1`, pushes the tag, creates a GitHub release with the notarized zip attached

The release notes are auto-generated from a template inside `release.sh` — edit them on the GitHub UI afterwards if you want anything richer.

### Signing identity priority in `make-app-bundle.sh`

1. Explicit `$SIGN_IDENTITY` override
2. Local `WhisperLocal Dev` certificate for development builds
3. Developer ID Application certificate
4. Ad-hoc signing for local builds without a certificate

Local and Developer ID signatures use the hardened runtime and microphone entitlement. A signing error stops the build. The release script skips the local certificate and requires Developer ID signing.

## Re-skinning the icon

The icon is drawn programmatically by `Scripts/GenerateIcon.swift` (AppKit / CoreGraphics). To change it:

1. Edit `Scripts/GenerateIcon.swift`
2. Run `./Scripts/generate-icon.sh` — produces `Resources/AppIcon.icns`
3. Run `./Scripts/install.sh` (or `./Scripts/release.sh vX.Y.Z`) to rebundle

To use a hand-designed icon instead: replace `Resources/AppIcon.icns` directly with a properly-built `.icns` file (use `iconutil -c icns my.iconset`).
