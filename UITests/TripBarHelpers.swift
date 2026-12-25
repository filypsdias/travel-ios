import XCTest

/// The trip's tabs, in the system's tab bar, in order: Today, Plan, AI, Money, Lists.
/// Trip is a button at the top of each tab and opens over them.
extension XCUIApplication {
    /// Opens an airport or place field, searches by name and takes a result: "airport-BSB", "placeTyped".
    @discardableResult func pickPlace(_ field: String, _ words: String, _ result: String) -> Bool {
        guard buttons[field].waitForExistence(timeout: 5) else { return false }
        buttons[field].tap()
        let search = textFields["placeSearch"]
        guard search.waitForExistence(timeout: 5) else { return false }
        search.tap(); search.typeText(words)
        guard buttons[result].waitForExistence(timeout: 5) else { return false }
        buttons[result].tap()
        return search.waitForNonExistence(timeout: 5)
    }

    var tripTabs: XCUIElementQuery { tabBars.buttons }
    var tripButton: XCUIElement { buttons["tripButton"].firstMatch }

    /// Something in a list that may be further down: the list only builds its rows once they're near the screen. Stops with
    /// it clear of the tab bar, where a tap would go to the bar.
    @discardableResult
    func scrollDown(to e: XCUIElement, swipes: Int = 6) -> Bool {
        for _ in 0..<swipes where !(e.exists && e.isHittable && e.frame.maxY < frame.height * 0.86) {
            swipeUp(velocity: .slow)
            Thread.sleep(forTimeInterval: 0.4)
        }
        return e.exists
    }

    /// Unfolds a section (Packing tools, AI suggestions, Done…) unless it's open already.
    @discardableResult
    func unfold(_ id: String) -> Bool {
        let row = buttons[id].firstMatch
        _ = row.waitForExistence(timeout: 5)
        guard scrollDown(to: row) else { return false }
        if ["Collapsed", "Eingeklappt", "Recolhido", "Réduit"].contains(row.value as? String ?? "") { row.tap(); Thread.sleep(forTimeInterval: 0.8) }
        return true
    }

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
