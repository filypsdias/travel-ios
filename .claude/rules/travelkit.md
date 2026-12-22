---
paths:
  - "Packages/TravelKit/**"
---

# TravelKit

- It also builds on Linux, so no UIKit, SwiftUI or other Apple-only frameworks without `#if canImport`.
- Put logic here rather than in a view: these tests run in seconds on any machine, UI tests need a Mac.
- Test decoding with JSON shaped like the server's real answer, including one from before the new field existed.
