#!/usr/bin/env python3
"""Localization helper for the String Catalog.

  i18n.py keys <en.xliff> <out keys.json>       list the exported English keys
  i18n.py build <keys.json> <tr dir> <xcstrings>  write Localizable.xcstrings from tr/<lang>.json
  i18n.py check <keys.json> <tr dir>             report missing keys and format-specifier mismatches

The catalog in App/Resources now has strings that keys.json and tr/ don't, so `build` onto it would drop them.
Edit the catalog directly instead (.claude/skills/translate).

A translation is a string, or for one-number keys {"one": ..., "other": ...} (also "zero", "few", "many").
"""
import json, re, sys, os
import xml.etree.ElementTree as ET

LANGS = ["pt-BR", "pt-PT", "es-419", "es-ES", "fr", "de", "it", "ja", "zh-Hans"]
SPEC = re.compile(r"%(?:\d+\$)?(?:lld|ld|d|@|f|\.\d+f|lf)")

def specs(s):
    return sorted(re.sub(r"\d+\$", "", m) for m in SPEC.findall(s))

def plural_ok(key):
    return len([m for m in SPEC.findall(key) if m.endswith("d")]) == 1

def keys(xliff, out):
    ns = {"x": "urn:oasis:names:tc:xliff:document:1.2"}
    root = ET.parse(xliff).getroot()
    res = {}
    for f in root.findall("x:file", ns):
        orig = f.get("original", "")
        table = "InfoPlist" if "InfoPlist" in orig else "Localizable"
        for u in f.iter("{urn:oasis:names:tc:xliff:document:1.2}trans-unit"):
            src = u.find("x:source", ns).text or ""
            note = u.find("x:note", ns)
            res.setdefault(table, {})[u.get("id")] = {"source": src, "note": (note.text if note is not None else "") or ""}
    json.dump(res, open(out, "w"), ensure_ascii=False, indent=1)
    print({t: len(v) for t, v in res.items()})

def unit(v):
    return {"stringUnit": {"state": "translated", "value": v}}

def loc(v, key):
    if isinstance(v, dict) and plural_ok(key):
        return {"variations": {"plural": {k: unit(x) for k, x in v.items()}}}
    if isinstance(v, dict):
        v = v.get("other") or next(iter(v.values()))
    return unit(v)

def build(keysf, trdir, out, table="Localizable"):
    ks = json.load(open(keysf))[table]
    tr = {l: json.load(open(f"{trdir}/{l}.json")) for l in LANGS if os.path.exists(f"{trdir}/{l}.json")}
    en = json.load(open(f"{trdir}/en.json")) if os.path.exists(f"{trdir}/en.json") else {}
    strings = {}
    for k in sorted(ks):
        e = {}
        if ks[k]["note"]: e["comment"] = ks[k]["note"]
        locs = {}
        if k in en: locs["en"] = loc(en[k], k)
        for l, t in tr.items():
            if k in t and t[k] not in (None, ""): locs[l] = loc(t[k], k)
        if locs: e["localizations"] = locs
        strings[k] = e
    json.dump({"sourceLanguage": "en", "strings": strings, "version": "1.0"}, open(out, "w"), ensure_ascii=False, indent=2, sort_keys=True)
    print(out, len(strings), "keys")

def check(keysf, trdir, table="Localizable"):
    ks = json.load(open(keysf))[table]
    bad = 0
    for l in LANGS:
        p = f"{trdir}/{l}.json"
        t = json.load(open(p)) if os.path.exists(p) else {}
        miss = [k for k in ks if k not in t]
        for k, v in t.items():
            if k not in ks: continue
            for x in (v.values() if isinstance(v, dict) else [v]):
                want = specs(ks[k]["source"])
                got = specs(x)
                # A plural "one" form may drop its number ("1 night" → "one night").
                if got != want and not (isinstance(v, dict) and x is not v.get("other") and set(got) <= set(want)):
                    bad += 1; print(f"{l}: specifiers differ for {k!r}: {x!r}")
        if miss: bad += len(miss); print(f"{l}: {len(miss)} missing, e.g. {miss[:5]}")
    print("problems:", bad)
    return bad

if __name__ == "__main__":
    cmd = sys.argv[1]
    if cmd == "keys": keys(sys.argv[2], sys.argv[3])
    elif cmd == "build": build(sys.argv[2], sys.argv[3], sys.argv[4], *(sys.argv[5:6]))
    elif cmd == "check": sys.exit(1 if check(sys.argv[2], sys.argv[3], *(sys.argv[4:5])) else 0)
