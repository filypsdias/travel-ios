import XCTest

/// The trip draws its own bar, so its tabs are found by identifier, in order: Today, Plan, AI, Money, Lists.
/// Trip is a button at the top of each tab and opens over them.
extension XCUIApplication {
    var tripTabs: XCUIElementQuery { buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'tripTab-'")) }
    var tripButton: XCUIElement { buttons["tripButton"].firstMatch }

    /// Back out of Trip, however deep in it, so the bar can be tapped again.
    func leaveTripHome() {
        for _ in 0..<4 {
            if tripTabs.firstMatch.exists && tripTabs.firstMatch.isHittable { return }
            let close = buttons["closeTripHome"]
            if close.exists { close.tap() } else if navigationBars.buttons.firstMatch.exists { navigationBars.buttons.firstMatch.tap() } else { return }
            _ = tripTabs.firstMatch.waitForExistence(timeout: 2)
        }
    }
}
