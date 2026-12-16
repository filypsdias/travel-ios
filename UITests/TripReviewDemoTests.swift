import XCTest

/// The end-of-trip review: a past trip's boarding pass → Review, then down the page. Screenshots only (review-screenshots in CI).
final class TripReviewDemoTests: XCTestCase {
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

    func testTripReview() throws {
        app.launchArguments = ["-demo"]
        app.launch()
        let pass = app.buttons["trip-7"]
        XCTAssertTrue(pass.waitForExistence(timeout: 15), "The past trip's pass in the wallet")
        for _ in 0..<6 where !pass.isHittable { app.swipeUp(); pause(0.6) }
        pause(1)
        pass.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
        let review = app.buttons["passReview"]
        XCTAssertTrue(review.waitForExistence(timeout: 6), "Review on the past trip's pass")
        pause(1.5); shot("r01-pass")
        review.tap()

        XCTAssertTrue(app.staticTexts["reviewSummary"].waitForExistence(timeout: 10), "The review opens with its summary")
        pause(2.5); shot("r02-top")
        for i in 3...9 {
            app.swipeUp(velocity: .slow)
            pause(1.4); shot(String(format: "r%02d-scroll", i))
        }

        // Regenerate (the demo keeps the words but counts the version down).
        for _ in 0..<10 where !app.buttons["regenerateReview"].isHittable { app.swipeDown(velocity: .fast); pause(0.4) }
        if app.buttons["regenerateReview"].isHittable {
            app.buttons["regenerateReview"].tap()
            pause(0.5); shot("r10-regenerating")
            pause(2)
        }
    }
}
