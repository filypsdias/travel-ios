# Review instructions

The worst failures here are private data or secrets in this public repository, one account's data showing under
another, lost edits, and a crash at launch. Those are always Important.

- A claim about behavior needs a file and line as evidence.
- If a bug is part of a pattern, name the other places too.
- For decoding changes, check that answers from an older or newer server still decode.
- For sign-out and account switching, check that the offline cache, notifications and drafts are cleared.
- For new text, check that all 10 languages are really translated, not left in English.
- For a new UI test class, check that `.github/workflows/ios.yml` runs it.
- For workflow changes, check that no secret can reach a log or a pull request from a fork.
- Skip generated files and images.
- Style and naming are nits. Report five at most.
