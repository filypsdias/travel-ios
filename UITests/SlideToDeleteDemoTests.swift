import XCTest

/// Deleting a trip: Trip tab → Trip settings → Delete trip → a half slide that springs back, then a full slide.
/// Recorded on its own in CI (slide.mov).
final class SlideToDeleteDemoTests: XCTestCase {
    var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    func shot(_ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    func pause(_ s: Double = 1.5) { Thread.sleep(forTimeInterval: s) }

    func tapWhenReady(_ e: XCUIElement, timeout: Double = 10) -> Bool {
        guard e.waitForExistence(timeout: timeout) else { return false }
        e.tap(); return true
    }

    /// Press the knob (left end of the track) and drag it to `to` (0…1 across the track).
    func slide(_ track: XCUIElement, to: CGFloat) {
        let knob = track.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5)).withOffset(CGVector(dx: 31, dy: 0))
        let end = track.coordinate(withNormalizedOffset: CGVector(dx: to, dy: 0.5))
        knob.press(forDuration: 0.15, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.4)
    }

    func testSlideToDeleteTrip() throws {
        app.launchArguments = ["-demo"]
        app.launch()
        let pass = app.buttons["trip-1"]
        XCTAssertTrue(pass.waitForExistence(timeout: 15), "Trips wallet")
        pause(1.5); shot("s01-trips")
        pass.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
        XCTAssertTrue(tapWhenReady(app.buttons["openTrip"], timeout: 5), "Open trip")
        XCTAssertTrue(app.staticTexts["tripTitle"].waitForExistence(timeout: 15), "Trip opens")
        pause(1.5)

        let tripTab = app.tabBars.buttons["Trip"]
        if tripTab.waitForExistence(timeout: 5) { tripTab.tap() } else { app.buttons["Trip"].firstMatch.tap() }
        XCTAssertTrue(tapWhenReady(app.buttons["trip-Trip settings"]), "Trip settings at the bottom of the Trip tab")
        let delete = app.buttons["deleteTrip"]
        XCTAssertTrue(delete.waitForExistence(timeout: 8), "Delete trip at the bottom of Trip settings")
        for _ in 0..<6 where !delete.isHittable { app.swipeUp(); pause(0.6) }
        pause(1); shot("s02-delete-button")
        delete.tap()

        let track = app.descendants(matching: .any)["slideToDelete"]
        XCTAssertTrue(track.waitForExistence(timeout: 5), "Delete sheet with the slider")
        pause(2); shot("s03-sheet")

        // Half way, then let go: it springs back and nothing is deleted.
        slide(track, to: 0.55)
        pause(1.5); shot("s04-let-go-early")
        XCTAssertTrue(track.exists, "Still asking after an early release")

        // All the way: the trip is deleted and the wallet comes back without it.
        pause(1)
        slide(track, to: 1.0)
        XCTAssertTrue(app.buttons["trip-8"].waitForExistence(timeout: 10), "Back on the trips wallet")
        pause(2); shot("s05-deleted")
        XCTAssertFalse(app.buttons["trip-1"].exists, "Miami trip is gone")
    }
}
