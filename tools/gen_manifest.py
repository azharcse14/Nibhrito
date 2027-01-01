#!/usr/bin/env python3
"""Developer tool: regenerate App/models.json from Hugging Face.

Usage: python3 tools/gen_manifest.py
Pins each repository's current commit. Uses no token and fails if a file needs one.
"""
import gzip
import hashlib
import json
import pathlib
import urllib.parse
import urllib.request

ASR = "TelegramMessenger/TinyASR"
MODELS = [
    dict(id="asr-bn", type="asr", title="বাংলা ভয়েস", repo=ASR, path="models/bn.tzf.gz", ram=3),
    # Silero VAD is MIT even though the repository that hosts it is Apache-2.0.
    dict(id="vad", type="vad", title="কথা শনাক্তকরণ", repo=ASR, path="models/silero_vad.onnx.gz", ram=3, license="MIT"),
    dict(id="llm-mid", type="llm", title="Qwen 2.5 (1.5B)", repo="litert-community/Qwen2.5-1.5B-Instruct",
         path="Qwen2.5-1.5B-Instruct_multi-prefill-seq_q8_ekv4096.litertlm", ram=6),
    dict(id="llm-best", type="llm", title="Gemma 4 E2B", repo="litert-community/gemma-4-E2B-it-litert-lm",
         path="gemma-4-E2B-it.litertlm", ram=8),
]
LICENSES = {"apache-2.0": "Apache-2.0", "mit": "MIT"}


def fetch(url, **headers):
    return urllib.request.urlopen(urllib.request.Request(url, headers=headers), timeout=60)


def entry(m):
    info = json.load(fetch(f"https://huggingface.co/api/models/{m['repo']}"))
    if info.get("gated") or info.get("private"):
        raise SystemExit(f"{m['repo']} needs a login")
    commit = info["sha"]
    folder = str(pathlib.PurePosixPath(m["path"]).parent)
    tree = f"https://huggingface.co/api/models/{m['repo']}/tree/{commit}" + ("" if folder == "." else f"/{folder}")
    file = next((f for f in json.load(fetch(tree)) if f["path"] == m["path"]), None)
    if not file or "lfs" not in file:
        raise SystemExit(f"{m['path']} is missing or has no LFS hash")
    url = f"https://huggingface.co/{m['repo']}/resolve/{commit}/{urllib.parse.quote(m['path'])}"
    fetch(url, Range="bytes=0-0").close()  # raises on 401/403

    result = dict(id=m["id"], type=m["type"], title=m["title"], url=url, mirrorUrl=None, compressed=None,
                  sizeBytes=file["size"], unpackedBytes=None, sha256=file["lfs"]["oid"], minRamGB=m["ram"],
                  license=m.get("license") or LICENSES[info["cardData"]["license"]])
    if m["path"].endswith(".gz"):
        data = fetch(url).read()
        if hashlib.sha256(data).hexdigest() != result["sha256"]:
            raise SystemExit(f"{m['path']} does not match its published hash")
        result.update(compressed="gzip", unpackedBytes=len(gzip.decompress(data)))
    return result


out = pathlib.Path(__file__).resolve().parent.parent / "App" / "models.json"
out.write_text(json.dumps({"schema": 1, "models": [entry(m) for m in MODELS]}, ensure_ascii=False, indent=2) + "\n")
print(f"wrote {out}")
