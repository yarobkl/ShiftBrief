import XCTest

final class NativeJourneys: XCTestCase {
    @MainActor
    func testPersonalTaskAndManualSchedulePersistAcrossRelaunch() {
        let app = XCUIApplication()
        let run = UUID().uuidString
        app.launchEnvironment["CARNET_UI_TEST_DATA"] = run
        app.launchArguments += ["--handover-local-only"]
        let date = DateFormatter()
        date.locale = Locale(identifier: "fr_FR")
        date.calendar = Calendar(identifier: .gregorian)
        date.dateFormat = "dd/MM/yyyy"
        app.launch()
        XCTAssertTrue(app.navigationBars["Aujourd’hui"].waitForExistence(timeout: 10))

        app.tabBars.buttons["Mon carnet"].tap()
        XCTAssertTrue(app.navigationBars["Mon carnet"].waitForExistence(timeout: 5))
        app.navigationBars.buttons["Ajouter"].tap()
        app.buttons["Nouvelle tâche"].tap()
        let task = app.textFields["Titre"]
        XCTAssertTrue(task.waitForExistence(timeout: 5))
        task.tap(); task.typeText("Faire le point terrain")
        app.navigationBars.buttons["Enregistrer"].tap()
        XCTAssertTrue(app.staticTexts["Faire le point terrain"].waitForExistence(timeout: 5))

        app.tabBars.buttons["Équipe"].tap()
        app.staticTexts["Planning"].tap()
        XCTAssertTrue(app.navigationBars["Planning"].waitForExistence(timeout: 5))
        app.buttons["Ajouter un créneau"].tap()
        for (placeholder, value) in [("Nom", "Lina QA"), ("Date : JJ/MM/AAAA", date.string(from: Date())), ("Début : HH:MM", "06:00"), ("Fin : HH:MM", "14:00")] {
            let field = app.textFields[placeholder]
            if !field.isHittable { app.swipeUp() }
            XCTAssertTrue(field.waitForExistence(timeout: 5))
            field.tap(); field.typeText(value)
        }
        let save = app.navigationBars.buttons["Enregistrer les créneaux"]
        XCTAssertTrue(save.isEnabled)
        save.tap()
        XCTAssertTrue(app.staticTexts["Lina QA"].waitForExistence(timeout: 5))

        app.buttons["Préparer le brief de relève"].tap()
        XCTAssertTrue(app.navigationBars["Brief de relève"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "Lina QA")).firstMatch.exists)
        XCTAssertFalse(app.buttons["Prioriser avec Apple Intelligence"].exists)
        XCTAssertFalse(app.buttons["Partager le brief"].exists)
        let validate = app.buttons["Valider le brief"]
        if !validate.isHittable { app.swipeUp() }
        XCTAssertTrue(validate.isHittable)
        validate.tap()
        XCTAssertTrue(app.buttons["Partager le brief"].waitForExistence(timeout: 5))
        app.navigationBars.buttons["Fermer"].tap()

        app.terminate()
        app.launch()
        app.tabBars.buttons["Équipe"].tap()
        app.staticTexts["Planning"].tap()
        XCTAssertTrue(app.staticTexts["Lina QA"].waitForExistence(timeout: 5))
        app.tabBars.buttons["Mon carnet"].tap()
        XCTAssertTrue(app.staticTexts["Faire le point terrain"].waitForExistence(timeout: 5))
    }
}
