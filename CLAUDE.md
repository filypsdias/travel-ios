# Tripola for iPhone

Users see "Tripola"; the repo, Xcode project, target and `TravelKit` keep the older name `travel` on purpose. The bundle
ID is `com.filypsdias.tripola`.

This repository is public. Keep server details, personal data, test account passwords and private links out of code,
comments, commits, PRs and CI logs.

## Checks

```sh
cd Packages/TravelKit && swift test               # core tests, macOS or Linux
./scripts-linux-swift.sh test --filter AmountTests   # same package where Swift is in ~/.local/swift; drop --filter for all
python3 scripts/check-privacy-manifest.py         # after using a new system API
python3 .claude/skills/translate/check_catalog.py # after changing any text
```

The app target only builds on macOS. On Linux, CI is the first real compile of `App/` and `UITests/`, and a quick run
takes at least 14 minutes, so reread SwiftUI changes for type and API errors before pushing. See the `verify` skill.

## What the code doesn't show

- **The server is a separate private repo (`travel`).** An app build stays on phones for months, so decode new fields as
  optional, and don't ship a screen that needs a route the live server doesn't have yet.
- **Tripola is for anyone, not one family.** Don't hardcode a person, home country, currency or time zone.
- **Every feature ships in all 10 languages.** Use the `translate` skill; don't run `scripts/i18n.py build` (it drops
  strings that were added straight to the catalog).
- **CI lists UI tests by class.** A new class in `UITests/` runs in quick CI only after you add a step for it in
  `.github/workflows/ios.yml`, plus a `-skip-testing` entry in the walkthrough step.
- **`Travel.xcodeproj` and `App/Info.plist` come from `project.yml`.** Change that file instead.
- **Simulator tests stay on `macos-26`** while TestFlight builds use `xcode-27` (actions/runner-images#15553).
- **The wordmark is finished artwork** (`Wordmark.imageset`, shown by `Wordmark(height:)`). Don't redraw it or imitate it
  with a font.

## Working here

- Do what was asked. List other problems you notice at the end instead of fixing them in the same PR.
- Work on a branch and open a PR. Merging and TestFlight or App Store uploads wait for an explicit request.
- A comment explains why, or a limit the code can't show. When a change makes a nearby comment or README section
  wrong, fix it in the same commit.
