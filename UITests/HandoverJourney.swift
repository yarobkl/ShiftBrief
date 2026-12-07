import XCTest

final class HandoverJourney: XCTestCase {
    @MainActor
    func testStandardBriefRequiresReviewToShare() {
        let app = XCUIApplication()
        app.launchEnvironment["CARNET_UI_TEST_DATA"] = UUID().uuidString
        app.launchArguments += ["--handover-local-only"]
        app.launch()
        XCTAssertTrue(app.navigationBars["Aujourd’hui"].waitForExistence(timeout: 20))

        XCUIDevice.shared.press(.home)
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let icon = springboard.icons["ShiftBrief"]
        for _ in 0..<4 {
            if icon.exists && icon.isHittable { break }
            springboard.swipeLeft()
        }
        XCTAssertTrue(icon.isHittable, "ShiftBrief should be visible on a Home Screen page.")
        if icon.isHittable {
            let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            screenshot.name = "ShiftBrief-écran-accueil-iPhone18Pro"
            screenshot.lifetime = .keepAlways
            add(screenshot)
            icon.tap()
        } else {
            app.activate()
        }

        app.tabBars.buttons["Équipe"].tap()
        app.staticTexts["Planning"].tap()
        XCTAssertTrue(app.navigationBars["Planning"].waitForExistence(timeout: 10))
        app.buttons["Ajouter un créneau"].tap()
        let date = DateFormatter()
        date.locale = Locale(identifier: "fr_FR")
        date.calendar = Calendar(identifier: .gregorian)
        date.dateFormat = "dd/MM/yyyy"
        for (placeholder, value) in [
            ("Nom", "Lina QA"), ("Rayon (facultatif)", "BOF"),
            ("Date : JJ/MM/AAAA", date.string(from: Date())),
            ("Début : HH:MM", "06:00"), ("Fin : HH:MM", "14:00")
        ] {
            let field = app.textFields[placeholder]
            if !field.isHittable { app.swipeUp() }
            XCTAssertTrue(field.waitForExistence(timeout: 8))
            field.tap()
            field.typeText(value)
        }
        let save = app.navigationBars.buttons["Enregistrer les créneaux"]
        XCTAssertTrue(save.isEnabled)
        save.tap()

        let brief = app.buttons["Préparer le brief de relève"]
        XCTAssertTrue(brief.waitForExistence(timeout: 10))
        brief.tap()
        XCTAssertTrue(app.navigationBars["Brief de relève"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "Lina QA")).firstMatch.exists)
        XCTAssertFalse(app.buttons["Prioriser avec Apple Intelligence"].exists)
        XCTAssertFalse(app.buttons["Partager le brief"].exists)
        let before = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        before.name = "ShiftBrief-brief-avant-validation"
        before.lifetime = .keepAlways
        add(before)
        let validate = app.buttons["Valider le brief"]
        if !validate.isHittable { app.swipeUp() }
        XCTAssertTrue(validate.isHittable)
        validate.tap()
        XCTAssertTrue(app.buttons["Partager le brief"].waitForExistence(timeout: 8))
        let after = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        after.name = "ShiftBrief-brief-après-validation"
        after.lifetime = .keepAlways
        add(after)
    }
}
