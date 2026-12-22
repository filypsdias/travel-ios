---
name: verify
description: Check a Tripola iPhone change with TravelKit tests, the repo's scripts and CI screenshots. Use before calling an iPhone change done.
---

# Verify an iPhone change

1. Run the TravelKit tests for what you changed, then all of them once at the end (`./scripts-linux-swift.sh test`, or
   `swift test` in `Packages/TravelKit`). Read the "Executed … tests" line: the Linux script exits 0 even when tests fail.
2. Run `python3 scripts/check-privacy-manifest.py`, and `python3 .claude/skills/translate/check_catalog.py` if text changed.
3. For a visible change, cover it in a UI test that attaches a screenshot, in English and in German, the longest language. Reuse a class that CI
   already runs if one fits; otherwise add the new class to `.github/workflows/ios.yml`.
4. Push the branch and open the PR. The quick run starts by itself. Check it once with `gh pr checks`; if it's still
   running, say so and give the link instead of waiting in a loop. The `full-ci` label also records every language and
   demo video (about 50 minutes), so keep it for big releases.
5. When it finishes, download the `walkthrough` artifact (`gh run download <run-id> -n walkthrough`) and look at the
   screenshots of the screens you changed. A green test doesn't show clipped or overlapping text.

On a Mac you can skip the wait: `xcodegen generate`, then build and run with `-demo` in the launch arguments.

Report what passed, which screenshots you looked at, and what only a real phone can show (Face ID, pushes, VoiceOver,
swipe feel).
