#!/usr/bin/env python3
"""Checks the String Catalogs: every string has all 9 translations, with the same %@ / %lld values as the English key."""
import json, pathlib, re, sys

LANGS = ["pt-BR", "pt-PT", "es-419", "es-ES", "fr", "de", "it", "ja", "zh-Hans"]
SPEC = re.compile(r"%(?:\d+\$)?(?:lld|ld|d|@|\.\d+f|f|lf)")
ROOT = pathlib.Path(__file__).resolve().parents[3] / "App/Resources"

def specs(s):
    return sorted(re.sub(r"\d+\$", "", m) for m in SPEC.findall(s))

problems = 0
def problem(*a):
    global problems
    problems += 1
    print(*a)

for name in ["Localizable", "InfoPlist"]:
    strings = json.loads((ROOT / f"{name}.xcstrings").read_text())["strings"]
    for key, entry in strings.items():
        if entry.get("shouldTranslate") is False:
            continue
        for lang in LANGS:
            loc = entry.get("localizations", {}).get(lang)
            if not loc:
                problem(f"{name} {lang}: missing {key!r}")
                continue
            unit = loc.get("stringUnit")
            if unit:
                if not unit.get("value"):
                    problem(f"{name} {lang}: empty {key!r}")
                elif "%#@" in re.sub(r"\d+\$", "", unit["value"]):
                    continue  # plural substitutions carry their own values
                elif name == "Localizable" and specs(unit["value"]) != specs(key):
                    problem(f"{name} {lang}: values differ for {key!r}: {unit['value']!r}")
    print(f"{name}: {len(strings)} strings")
print("problems:", problems)
sys.exit(1 if problems else 0)
