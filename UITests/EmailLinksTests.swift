import XCTest

/// Sign in with Apple on the sign-in screen, and the email links that open in the app (-openLink, server mocked by
/// -mockAuth): "Confirm your email" confirms, "Choose a new password" asks for one. Screenshots in en and pt-BR.
final class EmailLinksTests: XCTestCase {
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

    func launch(_ language: String, _ locale: String, link: String? = nil, extra: [String] = []) {
        lang = language
        app.launchArguments = ["-intro", "-mockAuth", "-AppleLanguages", "(\(language))", "-AppleLocale", locale] + (link.map { ["-openLink", $0] } ?? []) + extra
        app.launch()
    }

    func testAppleAndGoogleButtonsOnSignIn() {
        for (language, locale) in [("en", "en_US"), ("pt-BR", "pt_BR")] {
            launch(language, locale)
            XCTAssertTrue(app.buttons["introNext"].waitForExistence(timeout: 15), "No intro")
            for _ in 0..<3 { app.buttons["introNext"].tap(); Thread.sleep(forTimeInterval: 1) }
            XCTAssertTrue(app.buttons["introSignIn"].waitForExistence(timeout: 8), "No Sign in on the last page")
            app.buttons["introSignIn"].tap()
            XCTAssertTrue(app.buttons["signInWithApple"].waitForExistence(timeout: 8), "No Sign in with Apple")
            let google = app.buttons["signInWithGoogle"]
            XCTAssertTrue(google.waitForExistence(timeout: 4), "No Sign in with Google")
            XCTAssertEqual(google.label, language == "en" ? "Continue with Google" : "Continuar com o Google")
            XCTAssertGreaterThan(google.frame.minY, app.buttons["signInWithApple"].frame.minY, "Google sits under Apple")
            Thread.sleep(forTimeInterval: 1); shot("apple-sign-in")
            app.terminate()
        }
    }

    func testSkipAndHeaderSignIn() {
        for (language, locale) in [("en", "en_US"), ("de", "de_DE")] {
            launch(language, locale)
            XCTAssertTrue(app.buttons["introHeaderSignIn"].waitForExistence(timeout: 15), "No Sign in on the first page")
            let signUp = app.buttons["introHeaderSignUp"]
            XCTAssertTrue(signUp.exists, "Sign up at the top")
            Thread.sleep(forTimeInterval: 1); shot("intro-sign-in")
            app.buttons["introNext"].tap()
            XCTAssertTrue(app.buttons["introHeaderSignIn"].waitForNonExistence(timeout: 5))
            Thread.sleep(forTimeInterval: 1); shot("intro-sign-up-page-2")
            signUp.tap()
            XCTAssertTrue(app.textFields["regName"].waitForExistence(timeout: 8), "Sign up opens the form")
            app.terminate()
            launch(language, locale)
            XCTAssertTrue(app.buttons["introSkip"].waitForExistence(timeout: 15))
            app.buttons["introSkip"].tap()
            XCTAssertTrue(app.buttons["choiceSignIn"].waitForExistence(timeout: 8), "Skip offers the account choice")
            XCTAssertTrue(app.buttons["choiceCreate"].exists)
            XCTAssertFalse(app.textFields["regName"].exists, "Skip doesn't assume a new account")
            Thread.sleep(forTimeInterval: 1); shot("account-choice")
            app.buttons["choiceBack"].tap()
            XCTAssertTrue(app.buttons["introSkip"].waitForExistence(timeout: 8), "Back to the tour")
            app.buttons["introSkip"].tap()
            XCTAssertTrue(app.buttons["choiceCreate"].waitForExistence(timeout: 8))
            app.buttons["choiceCreate"].tap()
            XCTAssertTrue(app.textFields["regName"].waitForExistence(timeout: 8), "Create account form")
            app.terminate()
            launch(language, locale)
            XCTAssertTrue(app.buttons["introHeaderSignIn"].waitForExistence(timeout: 15))
            app.buttons["introHeaderSignIn"].tap()
            XCTAssertTrue(app.buttons["forgotPassword"].waitForExistence(timeout: 8), "Sign-in form")
            app.terminate()
        }
    }

    func testSignUpClosed() {
        for (language, locale) in [("en", "en_US"), ("de", "de_DE")] {
            launch(language, locale, extra: ["-signupClosed"])
            XCTAssertTrue(app.buttons["introSkip"].waitForExistence(timeout: 15))
            Thread.sleep(forTimeInterval: 2)
            XCTAssertFalse(app.buttons["introHeaderSignUp"].exists, "No Sign up while it's closed")
            app.buttons["introSkip"].tap()
            XCTAssertTrue(app.staticTexts["signupClosed"].waitForExistence(timeout: 8), "Skip goes straight to sign-in")
            XCTAssertFalse(app.buttons["segRegister"].exists, "No registration tab")
            XCTAssertFalse(app.buttons["toRegister"].exists)
            Thread.sleep(forTimeInterval: 1); shot("sign-up-closed")
            app.terminate()
        }
    }

    func testConfirmLink() {
        for (language, locale) in [("en", "en_US"), ("pt-BR", "pt_BR")] {
            launch(language, locale, link: "https://console.tripola.app/verify?token=ui-test")
            XCTAssertTrue(app.descendants(matching: .any)["emailConfirmed"].waitForExistence(timeout: 10), "Not confirmed")
            Thread.sleep(forTimeInterval: 0.8); shot("verify-link")
            app.terminate()
        }
    }

    func testResetLink() {
        for (language, locale) in [("en", "en_US"), ("pt-BR", "pt_BR")] {
            launch(language, locale, link: "https://console.tripola.app/reset?token=ui-test")
            let field = app.secureTextFields["newPassword"]
            XCTAssertTrue(field.waitForExistence(timeout: 10), "No new password field")
            XCTAssertFalse(app.buttons["saveNewPassword"].isEnabled, "Save should wait for 10 characters")
            field.tap(); app.typeText("a-long-new-password")
            XCTAssertTrue(app.buttons["saveNewPassword"].isEnabled)
            Thread.sleep(forTimeInterval: 0.8); shot("reset-link")
            app.terminate()
        }
    }
}
