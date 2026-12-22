---
paths:
  - "App/**/*.swift"
  - "UITests/**/*.swift"
---

# SwiftUI

- State read only inside a `.sheet` or `.fullScreenCover` closure can be stale. Capture it (`[openAt]`) or carry it in the
  presented item.
- Write `TravelKit.Document`, not `Document`: the iOS 27 SDK has its own type, so the short name fails in TestFlight
  builds only.
- Tap targets are at least 44 pt. Glass effects on a button's background shouldn't be interactive, or they take its taps.
- Check text at German length and in Japanese, in light and dark. Use leading and trailing, not left and right.
- UI tests launch with `-demo` (made-up trip, no network), or `-intro -mockAuth` for signed-out screens. A new
  server call needs an answer in `DemoService`, or the demo, the UI tests and the App Store screenshots break.
