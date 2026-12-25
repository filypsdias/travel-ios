# Tripola for iPhone

This repository is public: no server details, personal data or private links in code, commits, PRs or CI logs.

- `scripts/check.sh` must pass; its messages say what to do. The app itself only compiles on a Mac, so CI on the PR is its
  first real build. Look at the changed screens in its `walkthrough` artifact: a green test doesn't show cut-off text.
- State read only inside a `.sheet` or `.fullScreenCover` closure can be stale: capture it (`[openAt]`) or put it in the
  presented item.
- The server is a separate repository. Don't ship a screen that needs a route the live server doesn't have yet.
- Work on a branch and open a PR. Merging, TestFlight (`scripts/testflight.sh`) and App Store uploads wait for an explicit
  request.
