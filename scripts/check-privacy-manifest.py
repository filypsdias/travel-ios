#!/usr/bin/env python3
"""Checks App/Resources/PrivacyInfo.xcprivacy against the code (Apple rejects uploads that use a
required-reason API without declaring it). With --app <Travel.app>, also checks the built app carries it.
Exit 1 on any problem."""
import plistlib, re, sys, pathlib

ROOT = pathlib.Path(__file__).resolve().parent.parent
MANIFEST = ROOT / "App/Resources/PrivacyInfo.xcprivacy"
# Required-reason API categories and the Swift patterns that use them.
PATTERNS = {
    "NSPrivacyAccessedAPICategoryUserDefaults": r"\bUserDefaults\b|@AppStorage|NSUbiquitousKeyValueStore",
    "NSPrivacyAccessedAPICategoryFileTimestamp": r"\.(creationDate|modificationDate)\b|contentModificationDateKey|creationDateKey|attributesOfItem\(|\bstat\(|\bgetattrlist\(",
    "NSPrivacyAccessedAPICategorySystemBootTime": r"systemUptime|mach_absolute_time|clock_gettime\(\s*CLOCK_(MONOTONIC|UPTIME)",
    "NSPrivacyAccessedAPICategoryDiskSpace": r"volumeAvailableCapacity|systemFreeSize|systemSize\b|statfs\(|NSFileSystemFreeSize",
    "NSPrivacyAccessedAPICategoryActiveKeyboards": r"activeInputModes",
}

def main():
    errors = []
    m = plistlib.loads(MANIFEST.read_bytes())
    if m.get("NSPrivacyTracking") is not False:
        errors.append("NSPrivacyTracking must be false (Tripola doesn't track)")
    declared = {}
    for e in m.get("NSPrivacyAccessedAPITypes", []):
        reasons = e.get("NSPrivacyAccessedAPITypeReasons") or []
        if not reasons:
            errors.append(f"{e.get('NSPrivacyAccessedAPIType')} has no reason")
        declared[e.get("NSPrivacyAccessedAPIType")] = reasons
    for d in m.get("NSPrivacyCollectedDataTypes", []):
        for k in ("NSPrivacyCollectedDataType", "NSPrivacyCollectedDataTypeLinked", "NSPrivacyCollectedDataTypeTracking", "NSPrivacyCollectedDataTypePurposes"):
            if k not in d:
                errors.append(f"collected data entry {d.get('NSPrivacyCollectedDataType')} misses {k}")

    sources = [p for d in ("App/Sources", "Packages/TravelKit/Sources") for p in (ROOT / d).rglob("*.swift")]
    used = {}
    for p in sources:
        text = p.read_text(encoding="utf-8")
        for cat, rx in PATTERNS.items():
            if re.search(rx, text):
                used.setdefault(cat, []).append(str(p.relative_to(ROOT)))
    for cat, files in used.items():
        if cat not in declared:
            errors.append(f"{cat} is used ({', '.join(files[:3])}) but not declared in PrivacyInfo.xcprivacy")
    for cat in declared:
        if cat not in used:
            print(f"note: {cat} is declared but no code matches it any more")

    if "--app" in sys.argv:
        app = pathlib.Path(sys.argv[sys.argv.index("--app") + 1])
        built = app / "PrivacyInfo.xcprivacy"
        if not built.is_file():
            errors.append(f"{built} is missing from the built app")
        elif plistlib.loads(built.read_bytes()) != m:
            errors.append("the built app's PrivacyInfo.xcprivacy differs from the source file")
        else:
            print(f"built app carries PrivacyInfo.xcprivacy ({app.name})")

    print("used:", {k: len(v) for k, v in used.items()}, "declared:", sorted(declared))
    for e in errors:
        print("error:", e)
    sys.exit(1 if errors else 0)

main()
