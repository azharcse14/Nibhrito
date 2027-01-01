# Nibhrito (নিভৃত)

A private voice diary for iPhone. Speech recognition and the language model run on the phone; diary content never leaves it.

Status: M5 (typed and spoken diary, summary and question, asking the diary, lock, export, model downloads). See `SPEC.md` for the plan and `DECISIONS.md` for verified facts and deviations.

## Build

Needs Xcode 27 on an Apple silicon Mac. The first package fetch is over 1 GB (LiteRT-LM history), so it can take many minutes.

```sh
export GIT_LFS_SKIP_SMUDGE=1   # LiteRT-LM has LFS files we do not need

# Device build without signing
xcodebuild build -project Nibhrito.xcodeproj -scheme Nibhrito \
  -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO

# App tests
xcodebuild test -project Nibhrito.xcodeproj -scheme Nibhrito \
  -destination 'platform=iOS Simulator,name=<simulator>'

# VoiceCore tests
cd Packages/VoiceCore
xcodebuild test -scheme VoiceCore -destination 'platform=iOS Simulator,name=<simulator>'
```

Developer tools:

```sh
python3 tools/gen_manifest.py    # refresh App/models.json from Hugging Face
python3 tools/check_strings.py   # find Bangla text missing from the String Catalog
```

The live recognition test needs a folder with `bn.tzf`, `silero_vad.onnx` and `speech.wav`. Pass it as `TEST_RUNNER_ASR_DIR`.

The real language model test needs `TEST_RUNNER_LLM_PATH` set to a `.litertlm` file.

The setup download test uses the real network and needs a fresh install. Enable it with `TEST_RUNNER_NETWORK=1`.

To run on a phone, choose your team in Xcode under Signing & Capabilities.
