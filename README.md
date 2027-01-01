<p align="center"><img src="docs/media/banner.svg" alt="নিভৃত (Nibhrito): a quiet hut by the water under a crescent moon, and a voice turning into writing" width="100%"></p>

<p align="center">
<a href="#what-it-does">What it does</a> ·
<a href="#gallery">Gallery</a> ·
<a href="#run">Run</a> ·
<a href="#models">Models</a> ·
<a href="#privacy">Privacy</a> ·
<a href="#development">Development</a> ·
<a href="#credits">Credits</a>
</p>

**নিভৃত (Nibhrito)** is a private voice diary for iPhone, in Bangla. Speak or type about your day. The app turns speech into text, asks you one gentle question, and answers questions about what you wrote before. All of it happens on the phone.

<p align="center"><img src="docs/media/demo.webp" alt="Writing an entry, getting a summary and a question, then asking the diary about it" width="300"></p>

<p align="center"><sub>Recorded in the simulator with Gemma 4 E2B. The wait while the model loads is cut out.</sub></p>

> **Status:** version 1 is built and passes its tests in the simulator. It has not been tested on an iPhone yet. See [Before release](DECISIONS.md#before-release).

## What it does

Click a feature to see it.

<details open>
<summary><b>A question after every entry</b></summary>
<br>

Your entry is saved first. Then the language model writes a short summary and one open question. Tap `উত্তর দিন` to add your answer to the same entry. Without a language model, the question comes from a built-in list.

<img src="docs/media/reflect.webp" alt="Saving an entry and getting a summary and a question" width="300">

</details>

<details>
<summary><b>Ask your diary</b></summary>
<br>

Ask things like `গত মাসে চাকরি নিয়ে কী বলেছিলাম?`. The app finds matching entries by date and words, and answers from those only. The entries are always listed below the answer, so you can check it. If nothing matches, it says so and does not guess.

<img src="docs/media/askclip.webp" alt="Asking the diary a question and getting an answer with its source" width="300">

</details>

<details>
<summary><b>Speak instead of typing</b></summary>
<br>

Tap the microphone and your words appear as you talk. Recordings are not kept. You can correct the text before saving.

</details>

<details>
<summary><b>Start from the Action button</b></summary>
<br>

"Start a diary entry" appears in the Shortcuts app. Assign it to the Action button to open the app and start talking. If the diary is locked, it waits until you unlock it.

</details>

<details>
<summary><b>Look back, lock and export</b></summary>
<br>

Browse by month, search, and filter by mood. Face ID or your passcode locks the diary. Export everything as Markdown or JSON, or delete it all.

</details>

<details>
<summary><b>When an entry sounds like a crisis</b></summary>
<br>

If an entry mentions self-harm or suicide, the language model never sees it. The app shows a fixed message that asks you to contact someone you trust or an emergency service. The check looks for known phrases, so it can miss things. Nibhrito is not a substitute for professional care.

</details>

## Gallery

Click a picture to see it full size.

<table>
<tr><td width="33%" align="center"><a href="docs/media/today.jpg"><img src="docs/media/today.jpg" alt="Today, with a summary and a question"></a><br>Today</td><td width="33%" align="center"><a href="docs/media/ask.jpg"><img src="docs/media/ask.jpg" alt="An answer with its source entry"></a><br>Ask</td><td width="33%" align="center"><a href="docs/media/timeline.jpg"><img src="docs/media/timeline.jpg" alt="Entries by month"></a><br>Timeline</td></tr>
<tr><td width="33%" align="center"><a href="docs/media/settings.jpg"><img src="docs/media/settings.jpg" alt="Settings with the lock and models"></a><br>Settings</td><td width="33%" align="center"><a href="docs/media/dark.jpg"><img src="docs/media/dark.jpg" alt="Setup in dark mode"></a><br>Setup, dark mode</td><td width="33%" align="center"><a href="docs/media/large.jpg"><img src="docs/media/large.jpg" alt="Today at the largest text size"></a><br>Largest text size</td></tr>
</table>

## Run

You need an Apple silicon Mac with Xcode 27. The app runs on iOS 17 or later.

```sh
git clone https://github.com/azharcse14/Nibhrito.git
cd Nibhrito
export GIT_LFS_SKIP_SMUDGE=1   # skips large files the app does not use
xcodebuild -resolvePackageDependencies -project Nibhrito.xcodeproj -scheme Nibhrito
open Nibhrito.xcodeproj
```

The first package download is over 1 GB, so it can take many minutes.

To run on an iPhone, choose your team in Xcode under Signing & Capabilities.

## Models

The app works as a typed diary with no downloads. Models are optional. You can download them in the app or import them from a file.

| Model | For | Size | Phone memory |
|---|---|---|---|
| TinyASR Bangla | Turning speech into text | 35.8 MB | 3 GB |
| Silero VAD | Noticing when you speak | 1.9 MB | 3 GB |
| Gemma 4 E2B | Summaries, questions and answers | 2.48 GB | 8 GB |
| Qwen 2.5 1.5B | The same, on phones with less memory | 1.6 GB | 6 GB |

Gemma gave good Bangla in our tests. Qwen often did not, and the app then falls back to built-in questions and the matching entries.

## Privacy

- No account, server, analytics or ads.
- The internet is used only to download models.
- Entries are encrypted by iOS while the phone is locked, and are left out of iCloud backups. Export them before changing phones.

## Development

```sh
# App tests
xcodebuild test -project Nibhrito.xcodeproj -scheme Nibhrito \
  -destination 'platform=iOS Simulator,name=<simulator>'

# VoiceCore tests
cd Packages/VoiceCore
xcodebuild test -scheme VoiceCore -destination 'platform=iOS Simulator,name=<simulator>'
```

<details>
<summary><b>Tests that need real models or the network</b></summary>
<br>

These are skipped unless you set a variable.

| Variable | What it runs |
|---|---|
| `TEST_RUNNER_ASR_DIR` | Live recognition. A folder with `bn.tzf`, `silero_vad.onnx` and `speech.wav` |
| `TEST_RUNNER_LLM_PATH` | Real summaries and answers. A `.litertlm` file |
| `TEST_RUNNER_LLM=1` | The whole flow on screen. Needs a language model installed in the simulator app |
| `TEST_RUNNER_NETWORK=1` | A real download that survives closing the app. Needs a fresh install |

</details>

- `App/`: the app itself, navigation, lock and texts in Bangla and English.
- `Features/`: the screens: diary, reflection, ask, setup and settings.
- `Intents/`: the shortcut.
- `Packages/VoiceCore/`: models, speech and replies, usable without the app.
- `tools/`: `gen_manifest.py` refreshes the model list, `check_strings.py` finds untranslated text.
- [`SPEC.md`](SPEC.md) is the plan, and [`DECISIONS.md`](DECISIONS.md) explains what was checked and changed.

## Credits

- [TinyASR](https://github.com/dkaraush/tinyasr) and [TinyASRSwift](https://github.com/cayde-6/TinyASRSwift), Apache 2.0
- [LiteRT-LM](https://github.com/google-ai-edge/LiteRT-LM), Apache 2.0
- [Silero VAD](https://github.com/snakers4/silero-vad), MIT
- [Gemma 4 E2B](https://huggingface.co/litert-community/gemma-4-E2B-it-litert-lm) and [Qwen 2.5 1.5B](https://huggingface.co/litert-community/Qwen2.5-1.5B-Instruct), Apache 2.0
