import XCTest

/// Forgot password from the sign-in screen, in English and Brazilian Portuguese: the empty sheet,
/// an email typed in, and the confirmation. The server's reply is mocked (-mockAuth). Screenshots in forgot-screenshots.
final class ForgotPasswordTests: XCTestCase {
    var app: XCUIApplication!
    var lang = ""

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    func shot(_ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot())
        a.name = "\(lang)-\(name)"
        a.lifetime = .keepAlways
        add(a)
    }

    func pause(_ s: Double = 1.2) { Thread.sleep(forTimeInterval: s) }

    func flow(_ language: String, _ locale: String) {
        lang = language
        app.launchArguments = ["-intro", "-mockAuth", "-AppleLanguages", "(\(language))", "-AppleLocale", locale]
        app.launch()
        XCTAssertTrue(app.buttons["introNext"].waitForExistence(timeout: 15), "No intro")
        XCTAssertTrue(app.images["wordmark"].exists, "Hidden-jet wordmark in the intro header")
        shot("0-intro")
        for _ in 0..<3 { app.buttons["introNext"].tap(); pause() }
        XCTAssertTrue(app.buttons["introSignIn"].waitForExistence(timeout: 8), "No Sign in on the last page")
        app.buttons["introSignIn"].tap()
        XCTAssertTrue(app.buttons["forgotPassword"].waitForExistence(timeout: 8), "No Forgot password?")
        pause(); shot("1-sign-in")
        app.buttons["forgotPassword"].tap()

        let email = app.textFields["forgotEmail"]
        XCTAssertTrue(email.waitForExistence(timeout: 8), "No Forgot password sheet")
        pause(); shot("2-sheet")
        XCTAssertFalse(app.buttons["sendForgot"].isEnabled, "Send link should wait for an email")

        email.tap(); app.typeText("alex@example.com")
        pause(); shot("3-filled")
        XCTAssertTrue(app.buttons["sendForgot"].isEnabled)
        app.buttons["sendForgot"].tap()

        XCTAssertTrue(app.descendants(matching: .any)["forgotSent"].waitForExistence(timeout: 10), "No confirmation")
        XCTAssertFalse(app.buttons["sendForgot"].exists)
        pause(); shot("4-sent")
        app.buttons["cancelForgot"].tap()
        XCTAssertTrue(app.buttons["forgotPassword"].waitForExistence(timeout: 5), "Sheet didn't close")
        app.terminate()
    }

    func testEnglish() { flow("en", "en_US") }
    func testPortugueseBrazil() { flow("pt-BR", "pt_BR") }
}
