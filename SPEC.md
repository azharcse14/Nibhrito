# Nibhrito (নিভৃত): Build Spec

Native iOS private voice diary. The user speaks; the app transcribes on device, writes a short summary with one reflective question, and answers questions about past entries. Diary content never leaves the phone.

## 0. Rules for the coding agent
1. Work milestone by milestone (section 10). Commit after each passes.
2. Items marked VERIFY are unconfirmed. Read the package's current README/source first. Never invent an API.
3. No backend, login, analytics, or crash reporting. Network is used only to download models.
4. The diary must be fully usable with no LLM installed.
5. Record deviations in `DECISIONS.md`.
6. Speech and LLM performance need a physical iPhone. List what the owner must test. Ask the owner for signing details.

## 1. Stack
- Swift, SwiftUI, Swift Concurrency, Observation, SwiftData
- iOS 17+, iPhone only, bundle id `com.nibhrito.app`
- LLM: Swift package https://github.com/google-ai-edge/LiteRT-LM, product `LiteRTLM`. The Swift API is an early preview: pin an exact version and isolate it behind a protocol. VERIFY minimum iOS.
- ASR: TinyASR (Apache 2.0)
  - Package: https://github.com/cayde-6/TinyASRSwift (Apache 2.0). VERIFY the current version and API.
  - Fallback: build https://github.com/dkaraush/tinyasr as an XCFramework using `--features c-api` and wrap `include/tinyasr.h`.
- Add the increased memory limit entitlement (`com.apple.developer.kernel.increased-memory-limit`).

## 2. Structure
```
App/                 SwiftUI app, navigation
Packages/VoiceCore/  local Swift package, reusable
  ModelStore/  SpeechEngine/  ReplyEngine/  VoiceSession/
Features/Diary/  Features/Ask/  Features/Setup/  Features/Settings/
Intents/
```
`VoiceCore` must not import app code.

## 3. Core contracts
```swift
enum SpeechEvent: Sendable { case partial(String), final(String) }
protocol SpeechEngine: Sendable {
  func load(model: URL, vad: URL, language: String) async throws
  func listen() -> AsyncThrowingStream<SpeechEvent, Error>
  func stop() async
  func unload() async
}

struct ReplyConfig: Sendable { var system: String; var temperature: Double; var topK: Int; var topP: Double }
protocol ReplyEngine: Sendable {
  func load(model: URL) async throws
  func generate(_ prompt: String, config: ReplyConfig) -> AsyncThrowingStream<String, Error>
  func unload() async
}

enum ModelState: Sendable {
  case notInstalled, verifying
  case downloading(received: Int64, total: Int64)
  case installed(URL)
  case failed(String)
}
protocol ModelStore: Sendable {
  var catalog: [ModelSpec] { get }
  func state(_ id: String) -> AsyncStream<ModelState>
  func recommended() -> ModelSpec?
  func download(_ id: String, wifiOnly: Bool) async throws
  func cancel(_ id: String) async
  func delete(_ id: String) async throws
  func importFile(_ id: String, from: URL) async throws
}
```
VoiceSession states: `idle -> listening -> transcribed -> reflecting -> done`, plus `failed`. All can be cancelled.

### Engine notes
- Use AVAudioEngine and convert to 16 kHz mono float. Handle interruptions and route changes.
- TinyASR takes one language per recognition. Use `bn`.
- LiteRT-LM:
```swift
let engine = Engine(engineConfig: try EngineConfig(modelPath: path, backend: .gpu, cacheDir: NSTemporaryDirectory()))
try await engine.initialize()
let conversation = try await engine.createConversation(with: ConversationConfig(
  systemMessage: Message(system),
  samplerConfig: try SamplerConfig(topK: 40, topP: 0.95, temperature: 0.7)))
for try await chunk in conversation.sendMessageStream(Message(prompt)) { /* chunk.toString */ }
```
- Fall back from `.gpu` to `.cpu()`. VERIFY how to cancel generation.
- Stop generation when the app enters the background. Unload on a memory warning.

## 4. Models
Bundle `models.json`:
```json
{
  "schema": 1,
  "models": [{
    "id": "asr-bn", "type": "asr", "title": "বাংলা ভয়েস",
    "url": "https://huggingface.co/<repo>/resolve/<commit>/<path>",
    "mirrorUrl": null, "compressed": "gzip",
    "sizeBytes": 0, "sha256": "", "minRamGB": 3, "license": "Apache-2.0"
  }]
}
```

| id | Hugging Face repo | File | Approx. size | Min RAM |
|---|---|---|---|---|
| asr-bn | TelegramMessenger/TinyASR | Bengali pack in `models/`, `.tzf.gz` (VERIFY name) | 34 MiB | 3 GB |
| vad | TelegramMessenger/TinyASR | `models/silero_vad.onnx.gz` | small | 3 GB |
| llm-mid | litert-community/Qwen2.5-1.5B-Instruct | q8 `.litertlm` with ekv4096 (VERIFY name) | 1.6 GB | 6 GB |
| llm-best | litert-community/gemma-4-E2B-it-litert-lm | `gemma-4-E2B-it.litertlm` | 2.6 GB | 8 GB |

Prefer `llm-best` when the device allows, because Bangla writing quality matters here. RAM limits are starting guesses. `ProcessInfo.physicalMemory` reports slightly below the nominal size, so compare with tolerance.

Write `tools/gen_manifest.py` (developer only): read the Hugging Face API tree, pin the commit, fill size and SHA-256 from LFS metadata, and fail if a file needs login. Never ship a token.

### Download behaviour
1. Show name, size, free space, and license. Start only after the user agrees. Cellular is off by default.
2. Use a background URLSession with resume data. Reconnect to running tasks at launch.
3. Check free space: 1.2x file size, plus the unpacked size for gzip.
4. Verify SHA-256 by streaming, decompress if gzip, then move atomically to `Application Support/Models`.
5. Exclude models from iCloud backup.
6. Download ASR and VAD first. Diary writing works while the LLM downloads.
7. On failure try `mirrorUrl`, then offer retry or file import.

## 5. Data and privacy
```
Entry: id, createdAt, editedAt?, transcript, summary?, question?, mood?, tags[]
```
- SwiftData store with `NSFileProtectionComplete` and CloudKit disabled. Handle the store being unavailable while the device is locked.
- Face ID lock is on by default with passcode fallback. Lock after 1 minute in the background.
- Cover the screen in the app switcher.
- Do not keep audio. Never log diary text.
- The user picks mood manually; the LLM never infers it.

## 6. LLM behaviour

### 6.1 Reflection (after saving)
```
তুমি একজন শান্ত, মনোযোগী শ্রোতা। ব্যবহারকারীর ডায়েরির লেখা পড়ে শুধু এই JSON দাও:
{"summary":"সর্বোচ্চ ২ বাক্য","question":"একটি খোলা প্রশ্ন","tags":["সর্বোচ্চ ৩টি"]}
নিয়ম: লেখায় যা নেই তা যোগ করবে না। উপদেশ, রোগ নির্ণয় বা বিচার করবে না। সহজ বাংলায় লেখো।
```
Temperature 0.5. Retry once on invalid JSON, then fall back. Fallback with no LLM: a random question from 20 bundled Bangla prompts, no summary. Save the transcript before calling the LLM so nothing is lost.

### 6.2 Ask the diary
1. Parse time words in code: আজ, গতকাল, গত সপ্তাহে, গত মাসে, month names.
2. Extract keywords: remove Bangla stop words, strip common suffixes (-এর, -কে, -তে, -টা, -গুলো, -রা).
3. Score entries by keyword matches in transcript, summary, and tags, with a small recency boost. Take the top 5.
4. Zero matches: reply `এ বিষয়ে কোনো লেখা পাইনি।` without calling the LLM.
5. Otherwise send dated excerpts within the token budget:
```
শুধু নিচের লেখাগুলো থেকে উত্তর দাও। উত্তর না থাকলে বলো "লেখায় পাইনি"। প্রতিটি তথ্যের সঙ্গে তারিখ উল্লেখ করো।
```
6. Show the source entries as tappable cards below every answer. With no LLM, show the cards only.

Keep retrieval behind a `DiaryRetriever` protocol so embeddings can replace it later.

### 6.3 Distress handling
- Before any LLM call, check the text for clear signs of self-harm or suicidal intent, in Bangla and romanized Bangla. Prefer false positives.
- On a match, skip the LLM and show a fixed card: `আপনি যা লিখেছেন, তা খুব কষ্টের। এখন একা থাকবেন না। বিশ্বাস করেন এমন কাউকে ফোন করুন, বা কাছের জরুরি সেবায় যোগাযোগ করুন।`
- Include a support contact slot that the owner fills in with a verified local number before release. Do not invent one.
- The entry is still saved normally. Settings must state that the app is not a substitute for professional care.

## 7. Screens
1. **Welcome and setup:** privacy promise, Face ID, model choice, button `এখন নয়`.
2. **Today:** one mic button, live transcript, then summary and question. `উত্তর দিন` appends to the same entry.
3. **Timeline:** by month, search, mood filter, edit, delete with confirmation.
4. **Ask:** question by voice or text, streamed answer, source cards.
5. **Settings:** models, import model, lock, export (Markdown or JSON through the share sheet), delete everything.

Calm and low contrast decoration, but text must meet WCAG AA. Support Dynamic Type, VoiceOver, and dark mode. Use a String Catalog with Bangla as base and English as second.

**App Intent:** "Start a diary entry" opens the app and begins listening after unlock. Expose it to Shortcuts and the Action button.

## 8. Permissions
- `NSMicrophoneUsageDescription`: `আপনার কথা লেখায় রূপ দিতে মাইক্রোফোন লাগে। অডিও ফোনের বাইরে যায় না।`
- `NSFaceIDUsageDescription`: `আপনার ডায়েরি লক রাখতে Face ID ব্যবহার হয়।`
- If the microphone is denied, typing still works.
- Add a privacy manifest declaring no data collection.

## 9. Tests
Use fakes for both engines. Unit test: manifest decoding, hash verification, time-word parsing, suffix stripping, retrieval ranking, JSON parsing, state machine, distress check.

| Case | Expected |
|---|---|
| "গত মাসে চাকরি নিয়ে কী বলেছিলাম?" | Last month range, keyword চাকরি |
| Question with no matching entry | Fixed not-found text, LLM not called |
| LLM returns broken JSON twice | Entry saved, bundled question shown |
| Distress phrase in an entry | Fixed card, LLM not called |
| App killed while reflecting | Transcript still present |

## 10. Milestones
| # | Build | Accept when |
|---|---|---|
| M0 | Project, VoiceCore package, VERIFY items resolved | Builds for a device target |
| M1 | Typed diary, timeline, lock, export | Works with no models; data tests pass |
| M2 | ModelStore and setup | Background download resumes; wrong hash is rejected |
| M3 | SpeechEngine | Live Bangla text on iPhone in airplane mode |
| M4 | Reflection and distress handling | JSON flow and every fallback work |
| M5 | Ask the diary | Answers always show sources; no-match never calls the LLM |
| M6 | App Intent, accessibility, polish | Archive builds; full offline flow works |

Out of scope for v1: iCloud sync, iPad, Apple Watch, photos, TTS, embeddings.
