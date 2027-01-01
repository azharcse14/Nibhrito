#!/usr/bin/env python3
"""Developer tool: fail if Bangla text in the app's Swift code has no String Catalog entry."""
import json, pathlib, re, sys

root = pathlib.Path(__file__).resolve().parent.parent
keys = set(json.loads((root / "App/Localizable.xcstrings").read_text())["strings"])
missing = set()
# Not interface text: word lists and the model's instructions.
skip = {"DistressCheck.swift", "BanglaText.swift", "DiaryQuestion.swift", "Asker.swift"}
for file in [*root.glob("App/*.swift"), *root.glob("Features/**/*.swift"), *root.glob("Intents/*.swift")]:
    if file.name in skip:
        continue
    for line in file.read_text().splitlines():
        if line.strip().startswith(("//", '{"summary"')) or '.contains("' in line or "applicationName" in line:
            continue
        # Innermost parentheses first, until every \(...) has become a placeholder.
        while (flat := re.sub(r"(?<!\\)\([^()]*\)", "", line) if r"\(" in line else line) != line and re.search(r"\\\([^()]*\(", line):
            line = flat
        line = re.sub(r"\\\([^()]*\)", "%@", line)
        for verbatim, text in re.findall(r'(verbatim: )?"((?:[^"\\]|\\.)*)"', line):
            if not verbatim and re.search("[\u0980-\u09ff]", text) and text not in keys:
                missing.add(text)
print("\n".join(sorted(missing)) or "ok")
sys.exit(bool(missing))
