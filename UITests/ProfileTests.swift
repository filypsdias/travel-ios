import XCTest

/// The profile (19 Dec 2026), in English and German, with screenshots in profile-screenshots: the profile with its
/// numbers, the picture sheet, the avatar picker, the profile wearing the new avatar, Edit profile, and notifications and
/// trips showing people's pictures.
final class ProfileTests: XCTestCase {
    var app: XCUIApplication!
    var lang = ""

    override func setUp() {
        continueAfterFailure = true
        app = XCUIApplication()
    }

    func shot(_ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot())
        a.name = "\(lang)-\(name)"
        a.lifetime = .keepAlways
        add(a)
    }

    func pause(_ s: Double = 1.2) { Thread.sleep(forTimeInterval: s) }

    func tapWhenReady(_ e: XCUIElement, timeout: Double = 8) -> Bool {
        guard e.waitForExistence(timeout: timeout) else { return false }
        e.tap(); return true
    }

    func run(_ language: String, _ locale: String, title: String, pictureTitle: String, avatarTitle: String, editTitle: String) {
        lang = language
        app.launchArguments = ["-demo", "-cameraDenied", "-AppleLanguages", "(\(language))", "-AppleLocale", locale]
        app.launch()
        XCTAssertTrue(app.buttons["trip-1"].waitForExistence(timeout: 15), "Trips wallet")
        pause(1.5)
        shot("00-trips")

        // The profile: picture, name, home city and member since, the three numbers, About you and Account.
        XCTAssertTrue(tapWhenReady(app.buttons["accountMenu"]), "Account menu")
        XCTAssertTrue(tapWhenReady(app.buttons["openProfile"]), "Profile in the menu")
        XCTAssertTrue(app.buttons["profileEdit"].waitForExistence(timeout: 8), "Profile")
        XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 3), "Title \(title)")
        XCTAssertTrue(app.otherElements["profileStats"].exists || app.staticTexts["profileStats"].exists, "Travel numbers")
        pause(1.5)
        shot("01-profile")

        // Profile picture sheet.
        XCTAssertTrue(tapWhenReady(app.buttons["profilePicture"]), "Picture button")
        XCTAssertTrue(app.buttons["pictureAvatar"].waitForExistence(timeout: 5), "Pick an avatar")
        XCTAssertTrue(app.navigationBars[pictureTitle].exists, "Title \(pictureTitle)")
        XCTAssertTrue(app.buttons["pictureInitials"].exists, "Use my initials")
        pause(1)
        shot("02-picture-sheet")

        // A refused camera says how to allow it and leaves the picture alone.
        XCTAssertTrue(tapWhenReady(app.buttons["pictureCamera"]), "Take photo")
        XCTAssertTrue(app.buttons["cameraSettings"].waitForExistence(timeout: 5), "Open Settings after a refused camera")
        pause(1)
        shot("02b-camera-denied")

        // Avatar picker: pick another face and colour, then Done.
        XCTAssertTrue(tapWhenReady(app.buttons["pictureAvatar"]), "Open avatars")
        XCTAssertTrue(app.buttons["avatar-a05"].waitForExistence(timeout: 5), "Avatar grid")
        XCTAssertTrue(app.navigationBars[avatarTitle].exists, "Title \(avatarTitle)")
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'avatar-a'")).count, 18, "18 avatars")
        app.buttons["avatar-a05"].tap()
        XCTAssertTrue(tapWhenReady(app.buttons["bg-dcd6ff"]), "Background colour")
        pause(1)
        shot("03-avatar-picker")
        XCTAssertTrue(tapWhenReady(app.buttons["avatarDone"]), "Done")
        XCTAssertTrue(app.buttons["profileEdit"].waitForExistence(timeout: 8), "Back on the profile")
        pause(2)
        shot("04-profile-avatar")

        // The menu's help entry, and the initials preview, which can be cancelled.
        XCTAssertTrue(app.buttons["profileChangePicture"].exists, "Change picture is a visible action")
        XCTAssertTrue(tapWhenReady(app.buttons["profileChangePicture"]), "Change picture")
        XCTAssertTrue(tapWhenReady(app.buttons["pictureInitials"]), "Remove and use initials")
        XCTAssertTrue(app.buttons["pictureRemove"].waitForExistence(timeout: 5), "Preview before removing")
        pause(1)
        shot("04b-initials-preview")
        XCTAssertTrue(tapWhenReady(app.buttons["initialsCancel"]), "Cancel")
        XCTAssertTrue(tapWhenReady(app.buttons["pictureCancel"]), "Close the sheet")

        // Edit profile.
        XCTAssertTrue(tapWhenReady(app.buttons["profileEdit"]), "Edit")
        XCTAssertTrue(app.buttons["profileSave"].waitForExistence(timeout: 5), "Save")
        XCTAssertTrue(app.navigationBars[editTitle].exists, "Title \(editTitle)")
        XCTAssertEqual(app.textFields["editAirport"].value as? String, "BSB", "Home airport")
        pause(1)
        shot("05-edit")
        let name = app.textFields["editName"]
        if name.waitForExistence(timeout: 3) {
            name.tap()
            name.typeText(" Silva")
            XCTAssertTrue(tapWhenReady(app.buttons["profileSave"]), "Save")
            XCTAssertTrue(app.staticTexts["Alex Silva"].waitForExistence(timeout: 5), "The new name on the profile")
            pause(1)
            shot("06-profile-saved")
        } else {
            XCTFail("Name field")
            _ = tapWhenReady(app.buttons["editCancel"])
        }
        // Deleting from Edit profile and from Settings opens the same confirmation, with the export offered.
        XCTAssertTrue(tapWhenReady(app.buttons["profileEdit"]), "Edit again")
        for _ in 0..<4 where !app.buttons["deleteAccount"].exists { app.swipeUp(); pause(0.5) }
        XCTAssertTrue(tapWhenReady(app.buttons["deleteAccount"]), "Delete account in Edit profile")
        XCTAssertTrue(app.buttons["deleteExport"].waitForExistence(timeout: 5), "Export offered first")
        pause(1)
        shot("06b-delete-from-profile")
        XCTAssertTrue(tapWhenReady(app.buttons["cancelDelete"]), "Cancel")
        XCTAssertTrue(tapWhenReady(app.buttons["editCancel"]), "Close edit")
        XCTAssertTrue(tapWhenReady(app.buttons["closeProfile"]), "Back to trips")
        pause(1.5)
        XCTAssertTrue(tapWhenReady(app.buttons["accountMenu"]), "Account menu")
        pause(1)
        shot("06c-menu")
        XCTAssertTrue(tapWhenReady(app.buttons["openAccount"]), "Settings and data")
        for _ in 0..<5 where !app.buttons["deleteAccount"].exists { app.swipeUp(); pause(0.5) }
        XCTAssertTrue(tapWhenReady(app.buttons["deleteAccount"]), "Delete account in Settings")
        XCTAssertTrue(app.buttons["deleteExport"].waitForExistence(timeout: 5), "Export offered first")
        XCTAssertTrue(tapWhenReady(app.buttons["cancelDelete"]), "Cancel")
        XCTAssertTrue(tapWhenReady(app.buttons["closeAccount"]), "Close settings")
        pause(1)
        // The account button wears the avatar; notifications show who did it.
        shot("07-trips-avatar")
        XCTAssertTrue(tapWhenReady(app.buttons["openInbox"]), "Bell")
        XCTAssertTrue(app.descendants(matching: .any)["inboxRow"].firstMatch.waitForExistence(timeout: 8), "Notifications")
        pause(1.5)
        shot("08-inbox")

        // The Trip tab's People & access row.
        app.terminate()
        app.launch()
        XCTAssertTrue(tapWhenReady(app.buttons["trip-1"]), "Pull out a pass")
        XCTAssertTrue(tapWhenReady(app.buttons["openTrip"]), "Open the trip")
        XCTAssertTrue(app.staticTexts["tripTitle"].waitForExistence(timeout: 15), "Trip")
        app.tabBars.buttons.element(boundBy: 4).tap()
        XCTAssertTrue(app.buttons["trip-People"].waitForExistence(timeout: 8), "People & access row")
        pause(1)
        shot("06d-trip-people")
    }

    func testProfileEnglish() {
        run("en", "en_US", title: "Profile", pictureTitle: "Profile picture", avatarTitle: "Pick an avatar", editTitle: "Edit profile")
    }

    func testProfileGerman() {
        run("de", "de_DE", title: "Profil", pictureTitle: "Profilbild", avatarTitle: "Avatar wählen", editTitle: "Profil bearbeiten")
    }
}
