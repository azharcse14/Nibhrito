# Decisions

Results of the VERIFY items in `SPEC.md`, and every deviation from it. Checked on 2027-01-01.

## VERIFY results

### 1. LiteRT-LM: minimum iOS, version, API
- Pinned to exactly `0.21.0` (released 2026-12-17). Product `LiteRTLM`.
- Minimum is iOS 15.0, stated in `Package.swift` and in the device binary's load command. Our iOS 17 target is fine.
- The calls in the spec compile against this tag (`UpstreamAPITests.swift`). Notes:
  - `SamplerConfig` takes `Float`, so convert from `ReplyConfig`'s `Double`.
  - The last stream chunk has no content, only `finishReason`.
  - `sendMessageStream` has a `maxOutputTokens` argument. Use it.
  - `EngineConfig` has `maxNumTokens` for the context size.
- The framework is dynamic and arm64 only. An Intel Mac simulator will not work.
- The `main` branch already differs from `0.21.0` in `swift/`. Read the tag, not `main`.

### 2. LiteRT-LM: cancelling generation
- Call `conversation.cancel()`, then `conversation.close()`.
- Dropping or cancelling the Swift stream does **not** stop native generation: `0.21.0` sets no `onTermination` handler. `ReplyEngine` must call `cancel()` itself.
- A cancelled conversation is dead (`isAlive == false`). Create one conversation per `generate` call.
- `close()` blocks until the native callbacks finish. Keep it off the main actor.

### 3. TinyASRSwift: version and API
- Pinned to exactly `0.3.0` (released 2026-12-30). Product `TinyASR`, minimum iOS 15.
- API: `Model(asrURL:vadURL:threads:)`, `makeStreamingRecognizer(language:)`, `push([Float])`, `finish()`. Input is 16 kHz mono float in [-1, 1].
- Calls block. Run them on a user-initiated queue, never on the main actor.
- Events: `commit` appends final words, `partial` replaces the provisional text (`open` + `tail`), `eou` gives an end-of-turn score, `replace` only occurs with the optional paragraph model.
- `push` throws on any sample outside [-1, 1], so clamp after resampling.
- Smoke test on a Mac with the real `bn` pack and a synthetic Bangla voice (6.8 s, two sentences): correct except `নিয়ে` heard as `নিজে` and `মেঘ` as `মেঘও`. This used the file API. The app's streaming engine gives the same result in the simulator (see M3). Neither was on an iPhone.
- The package says it has not been tested on a physical iPhone. M3 must do that.

**Risk:** the package is days old, has one maintainer, and ships a prebuilt binary. It includes its build script, source commit (`c2e03f2`) and patch, so we can rebuild it. The fallback in the spec is also available: upstream has the `c-api` feature and `include/tinyasr.h`, but no tags or releases, so pin a commit.

### 4. Model files
No file needs a login. All three large files returned partial content for range requests, which resuming needs.

| id | Commit | File | Bytes | SHA-256 (as downloaded) |
|---|---|---|---|---|
| asr-bn | `688bb321efd4609a4ff1378647faba0a6ce4e48e` | `models/bn.tzf.gz` | 35834382 | `acf676cdf33b97072f83224a5af7af105f1a4d86d7e448b6a4afc5d387cba791` |
| vad | same | `models/silero_vad.onnx.gz` | 1936861 | `4f4fd094f7d05a852d037c5c190c91fd2c0b87047f4f788da63ad7322e7fbc13` |
| llm-mid | `60257f9f1d00ca1f24cc5ce3b829b4139be1ca2b` | `Qwen2.5-1.5B-Instruct_multi-prefill-seq_q8_ekv4096.litertlm` | 1597922856 | `c4a9b7289365ab80fe599b844b77ad253eb3c53fb0e5d963d699146a6f01255e` |
| llm-best | `c6a1202a829ddd234650c1adaebfa7215c935c8b` | `gemma-4-E2B-it.litertlm` | 2481831936 | `3bbd6af6e175fec302cf1a0ebbbf13a0dd15a446215e20abec980042d9f27415` |

- Unpacked sizes: `bn.tzf` 40115488 bytes, `silero_vad.onnx` 2204103 bytes.
- Hashes for `asr-bn` and `vad` were confirmed by downloading. The LLM values are Hugging Face metadata; those files were not downloaded.
- `gu-bn-pa-si-or-as.tzf.gz` also covers Bangla. We use `bn.tzf.gz`, the dedicated pack.
- Published Bangla word error rate is 14.4% (FLEURS) and 9.9% (Common Voice 17). Users will need to edit transcripts.
- `gemma-4-E2B-it.litertlm` is now 2.48 GB, not 2.6 GB. Its card reports 1450 MB of memory on an iPhone 17 Pro GPU.
- Licenses: the three repositories are tagged Apache-2.0. Silero VAD itself is MIT (per TinyASRSwift), so its manifest entry should say MIT.

## Still open

1. **Increased memory limit on a free Apple team.** Apple's capability table lists only "Increased *Debugging* Memory Limit" (paid programs only), not the entitlement we use. Only a signed build can settle it. If signing fails, remove `CODE_SIGN_ENTITLEMENTS`; the LLM may then be killed for memory on some phones.
2. **Network code in LiteRT-LM.** Its binary imports socket functions, and the package has a `ModelSync` downloader. We must not call `ModelSync`. Confirm with an App Privacy Report on a phone that no traffic occurs.
3. **Qwen 2.5 1.5B may not be good enough for Bangla.** See M4. Decide whether to keep offering it.
4. **Background download speed.** In the simulator a background session moved about 100 KB/s in total, while a default session fetched both speech files within seconds. Task priority made no difference. Apple's forum answers say background transfers are often slower and that the simulator is a poor place to test them, so this must be measured on a phone. At that rate the large model would take about 7 hours. If a phone is slow too, use a default session while the app is open and hand over to the background session when it leaves the screen.

## Deviations and choices

- The repository held an unrelated Flutter demo. It was removed at the owner's request and remains in git history.
- `VoiceCore` is one Swift module with four folders, not four modules. A module and a protocol both named `ModelStore` would clash.
- Bangla is the project's development region from the start, since changing it later is awkward.
- `Features/` and `Intents/` are added when they get their first file. Permission texts arrive with the features that need them.

### M1
- **The diary is excluded from iCloud and computer backups.** The spec asks this only for models, but also says diary content never leaves the phone. The cost: a lost or replaced phone loses the diary unless the user exported it. Settings says so. To change it, remove `isExcludedFromBackup` in `DiaryStore.open()`.
- File protection is set on the diary folder, so SQLite's side files inherit it. This needs no extra entitlement. The simulator does not enforce it.
- If the phone has no passcode, the lock opens without a check. Refusing would lock the owner out permanently.
- The lock and the app switcher cover are a separate window, because a SwiftUI overlay does not cover sheets.
- Unsaved text on the Today screen is kept in a protected draft file when the app goes to the background.
- "Delete everything" removes the rows, but SQLite may keep old bytes in its encrypted file until it reuses them.
- The welcome screen comes with model setup in M2. The mic button comes in M3.
- Contrast of system secondary and destructive text is not yet checked against WCAG AA. That is part of M6.

### M2
- `models.json` has an extra field, `unpackedBytes`. Section 4 asks for a free-space check on the unpacked size, and the schema had no field for it.
- Installed files carry part of their hash in the name. When the manifest pins a new model version, the old file is removed at launch and the model shows as not installed.
- `download` returns once the transfer has started. The outcome arrives through `state`. `ModelState.failed` carries a `ModelStoreError` code, which the app turns into text.
- Stopping a download keeps its resume data. Changing the Wi-Fi setting starts over, because the system stores that choice in the resume data.
- "Wi-Fi only" also blocks personal hotspots, since iOS counts them as expensive networks.
- Speech files start first and get high priority, but they do not block the language model download. Strict ordering would need the app to be awake to start the second one.
- No mirrors exist yet, so `mirrorUrl` is null everywhere. The fallback itself is tested.
- A model that looks too large for the phone shows a warning but can still be downloaded, because the RAM limits are guesses.
- The lock applies only after setup. Before that there is no diary, and the user has not chosen a lock.
- Import accepts the exact file from the manifest URL, still compressed for the speech files.
- The privacy manifest was added now, because disk space and UserDefaults need declared reasons.

### M3
- Each `SpeechEvent` carries the whole text heard so far, not only the new words. TinyASR may still change its provisional words, so the receiver can simply replace its copy. The first, empty `partial` means the microphone is live.
- Speech goes into the same editable draft as typing, and the user saves it. About one word in seven is wrong in published tests, so saving unseen text would be a poor default.
- Spoken text is added after text already in the draft.
- An interruption, such as a call, ends listening normally and keeps the text. Going to the background stops listening at once; text already shown is kept, and words still being recognized are lost.
- A changed audio route restarts the microphone with the new format. Recognition continues in the same sentence.
- The speech model stays loaded between entries (about 120 MB, per upstream) and is released on a memory warning.
- The real microphone, interruptions and route changes have not been run. They need a phone. Everything after the microphone is tested in the simulator with the real `bn` model and a synthetic voice.

### M4
- **Real models were run** in the simulator on a Mac, with the exact prompt from the spec:
  - Gemma 4 E2B gave valid JSON, faithful summaries and sensible questions for three of three short entries, in 2 to 3 seconds each.
  - Qwen 2.5 1.5B copied the prompt's placeholders once, repeated the summary as the question once, and returned no JSON once. The parser now rejects all three, so most Qwen users would see a bundled question instead.
  - Speed and memory on a phone are unknown.
- Each request gets a random seed. LiteRT-LM's default seed is fixed, so the retry would have repeated the same broken reply.
- Very long entries are cut to their first and last 1200 characters for the model. The entry itself is never cut.
- Leaving the app or a memory warning stops the reflection. The entry then offers a button to get a question.
- Editing an entry's text removes its summary, question and tags, because they described the old text. Answering the question does not.
- The distress check also decides what to show when an old entry is opened. Nothing about it is stored.
- **Distress phrases need a professional's review before release.** The list over-matches on purpose, but it cannot catch indirect wording or words the speech model misheard.
- **Release blocker:** `SupportContact.verified` in `ReflectionSection.swift` is empty. The owner must add a verified local number.

### M5
- **Prompt layout was chosen by testing** Gemma 4 E2B with three questions, four times each. The system prompt is the spec's. With the entries first and the question last, it wrongly said "not found" for the spec's own example every time. With the question first, all 12 answers were right, so the app uses that.
- Answers can still be wrong. The screen says so, and the source entries stay below every answer.
- কাল and পরশু always mean the past. A month without a year means its latest occurrence. Weeks start on the day set in the phone's region.
- Word endings are removed from questions and entries alike, and two words match if any shortened forms are equal. This sometimes finds an unrelated entry, which then shows as a source.
- Entries that sound like self-harm appear as sources but are never sent to the model. A question that does gets the fixed support message.
- A question with a period but no other words returns the newest entries of that period, at most five.
- Reflection and Ask share one loaded model. Two would not fit in memory.
- **Qwen 2.5 1.5B failed here too.** Of three questions with an answer in the diary, it said "not found" for two and returned nothing for one. `realModelAnswers` therefore fails with that model. The source entries still appear.

### M6
- **Shortcut:** "Start a diary entry" appears in Shortcuts by itself and can be chosen for the Action button. Listening starts only when the app is active and unlocked. A request that is still waiting when the app goes to the background is dropped, so the microphone cannot start at some later unlock. Nothing starts behind an open sheet, because closing it could lose an unsaved edit.
- Siri does not understand Bangla, so its spoken phrases are only useful in English. The Shortcuts app and the Action button do not depend on that.
- **Colours:** the system's secondary text and red fall below WCAG AA on light backgrounds, so the app uses its own. Apple's accessibility audit runs on every main screen in light and dark. It ignores text seen through a translucent bar, and disabled buttons.
- The audit's Dynamic Type check is not used, because it also flags system bars and rows that do scale. `testLargestText` takes screenshots at the largest size instead. At those sizes the setup buttons move to the end of the page.
- **Archive:** an unsigned archive builds. Signing it needs the owner's team.
- **Full flow:** write, summary and question, ask, and sources ran in the simulator with the real Gemma model. The only networking code in the app is the model download. Airplane mode on a real iPhone is still untested.
- The app icon was drawn for this project. Replace `App/Assets.xcassets/AppIcon.appiconset/icon.png` to change it.

## Before release
1. Choose a signing team, and check that it allows the increased memory limit.
2. Add a verified local number to `SupportContact.verified`.
3. Have a mental health professional review the distress phrases.
4. Decide whether to keep Qwen 2.5 1.5B.
5. On an iPhone, test: speaking in airplane mode, phone calls and headphones during recording, Face ID, the Action button, VoiceOver, model download speed, and Gemma's speed and memory use.
