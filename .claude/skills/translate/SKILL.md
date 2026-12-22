---
name: translate
description: Add or change text in the Tripola iPhone app in all 10 languages. Use whenever a change adds, edits or removes a string shown to people.
---

# Change app text

`App/Resources/Localizable.xcstrings` is the source of truth. `i18n/keys.json` and `i18n/tr/` are an older, partial copy,
so `scripts/i18n.py build` would remove every string that was added only to the catalog. Don't run it on that file.

1. Edit the catalog with a short Python script (load the JSON, change the entries, write it back). Keep its formatting
   (2-space indent, non-ASCII characters as they are) and the key order, so the diff shows only your strings.
2. The key is the English text exactly as in Swift, with `%@` and `%lld` for values. Add pt-BR, pt-PT, es-419, es-ES, fr,
   de, it, ja and zh-Hans, each with `"state": "translated"`.
3. If the text has a count, add plural variations, including English.
4. Write what a native speaker would expect on that screen. pt-BR and pt-PT differ, and so do es-419 and es-ES. Use a
   neutral voice that doesn't assume the reader's gender or family.
5. Permission prompts (camera, Face ID) are in `InfoPlist.xcstrings`; their English text is in `project.yml`.
6. Run `python3 .claude/skills/translate/check_catalog.py`, and read the diff to confirm only your strings changed.
