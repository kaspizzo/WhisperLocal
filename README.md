<div align="center">

<img src="docs/icon.png" width="128" height="128" alt="WhisperLocal" />

# WhisperLocal

**Tap Control twice and speak. WhisperLocal inserts the transcript into a supported field or offers it for copying.**

[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)
[![Platform: macOS 15+](https://img.shields.io/badge/Platform-macOS%2015%2B-blue.svg)](#requirements)
[![Apple Silicon](https://img.shields.io/badge/Apple%20Silicon-required-black.svg)](#requirements)

Local-first speech-to-text for macOS. **No cloud. No account. No telemetry.**

</div>

---

## Why WhisperLocal?

WhisperLocal checks the focused app, window and editor before and after dictation. It writes directly into supported fields and can type into other editors. If the target changes or the editor reports an error, a small panel offers the result for copying. Only clicking **Kopieren** writes the transcript to your clipboard.

## Highlights

- 🎙 **System-wide dictation** — starts anywhere, with automatic insertion in supported text fields
- ⌨️ **Tap to start, stay silent to stop** — or push-to-talk if you prefer
- 🇩🇪🇬🇧 **German + English** with auto-detection
- 🧠 **Apple Intelligence cleanup** removes "ähm", fixes punctuation (optional)
- 🔒 **Local processing** — speech and text stay on your Mac
- 🎨 **Looks like a Mac app should** — menu bar icon, floating overlay, native settings

## Install

Build this fork from source. Its bundle ID is `io.github.kaspizzo.WhisperLocal`, so macOS asks for its own permissions.

```bash
git clone https://github.com/kaspizzo/WhisperLocal.git
cd WhisperLocal
./Scripts/create-dev-cert.sh    # one-time
./Scripts/install.sh
```

See [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md) for the full guide.

## How to use

1. For automatic insertion, focus a text field first. Tap **Control twice**. Disable macOS Dictation first if it uses the same shortcut.
2. Start speaking within 20 seconds. The floating panel shows recent words as a draft. You can turn it off in **Recording**.
3. Tap Control twice again to finish immediately or pause for six seconds. The panel counts down the last three seconds. Speaking again resets the pause timer.
4. Choose **After recording → Output** to keep the cleaned transcript (default) or get a short summary. The on-device language model runs once after you finish. If unavailable, or if the rewrite changes the detected German form of address, WhisperLocal keeps the original transcript.

Before preview and final transcription, WhisperLocal uses Apple’s on-device Sound Analysis framework to screen out clicks and background noise. If very short German replies such as “Ja” appear in English, select **Language → German**.

In **Recording**, adjust the initial wait and the pause separately. For manual stop, set the initial wait to **Until recording limit** and the pause to **Only stop manually**. All recordings end after five minutes, including the initial wait.

Keep the same field focused until insertion finishes. WhisperLocal uses direct selection replacement when supported. In Word documents, web editors, Apple Messages and other fields without writable selections, it can type Unicode text into the original app. This mode turns line breaks into spaces and never presses Return. In Messages, only the message body is eligible. Secure fields are excluded.

Without a suitable field, click **Kopieren** to copy the result. The panel clears on dismissal, after 60 seconds or when you start another recording. Choose a regular key combination in Settings to use push-to-talk.

Every setting — hotkey, language, microphone, post-processing, autostart — lives in the menu bar icon's **Settings…** window.

The menu shows the installed version. The app does not check for updates. To update, pull changes from this fork and rebuild.

## Privacy

- Whisper runs locally via [WhisperKit](https://github.com/argmaxinc/argmax-oss-swift) (CoreML)
- LLM cleanup uses Apple's on-device [FoundationModels](https://developer.apple.com/documentation/foundationmodels)
- The Whisper model is downloaded once from HuggingFace; everything else stays on your Mac
- No analytics or crash reporting. Diagnostic logs omit transcripts.
- [Read the privacy section in the docs](docs/DEVELOPMENT.md#privacy) for details

## Requirements

- macOS 15 (Sequoia) or later — macOS 26 (Tahoe) recommended
- Apple Silicon (M1 or newer)
- ~600 MB free disk for the Whisper model

## More

- 📖 **[Developer & maintainer docs](docs/DEVELOPMENT.md)** — architecture, all settings, troubleshooting, release process
- 🐛 **[Issues](https://github.com/kaspizzo/WhisperLocal/issues)** — bug reports & ideas welcome
- 📄 **[License](LICENSE)** — MIT

---

<div align="center">

Built with [WhisperKit](https://github.com/argmaxinc/argmax-oss-swift), [OpenAI Whisper](https://github.com/openai/whisper), Apple FoundationModels, and Swift 6.

</div>
