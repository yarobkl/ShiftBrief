import XCTest

final class NativeJourneys: XCTestCase {
    @MainActor
    func testPersonalTaskAndManualSchedulePersistAcrossRelaunch() {
        let app = XCUIApplication()
        let run = UUID().uuidString
        app.launchEnvironment["CARNET_UI_TEST_DATA"] = run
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
        for (placeholder, value) in [("Nom", "Lina QA"), ("Date : JJ/MM/AAAA", "15/12/2026"), ("Début : HH:MM", "06:00"), ("Fin : HH:MM", "14:00")] {
            let field = app.textFields[placeholder]
            if !field.isHittable { app.swipeUp() }
            XCTAssertTrue(field.waitForExistence(timeout: 5))
            field.tap(); field.typeText(value)
        }
        let save = app.navigationBars.buttons["Enregistrer les créneaux"]
        XCTAssertTrue(save.isEnabled)
        save.tap()
        XCTAssertTrue(app.staticTexts["Lina QA"].waitForExistence(timeout: 5))

        app.terminate()
        app.launch()
        app.tabBars.buttons["Équipe"].tap()
        app.staticTexts["Planning"].tap()
        XCTAssertTrue(app.staticTexts["Lina QA"].waitForExistence(timeout: 5))
        app.tabBars.buttons["Mon carnet"].tap()
        XCTAssertTrue(app.staticTexts["Faire le point terrain"].waitForExistence(timeout: 5))
    }
}

extension NativeJourneys {
    @MainActor
    func testTruckConfirmationAndAgendaSurviveRelaunch() {
        let app = launchIsolated()
        app.navigationBars.buttons["Activité"].tap()
        XCTAssertTrue(app.navigationBars["Activité"].waitForExistence(timeout: 8))
        app.navigationBars.buttons["Fermer"].tap()
        openTeam("Livraisons", app)
        XCTAssertTrue(app.staticTexts["Aucun camion enregistré."].exists)
        app.navigationBars.buttons["Ajouter un camion"].tap()
        let addTruck = app.navigationBars["Camion attendu"].buttons["Ajouter"]
        XCTAssertTrue(addTruck.waitForExistence(timeout: 8))
        XCTAssertFalse(addTruck.isEnabled)
        let label = app.textFields["Libellé, ex. C1"]
        guard label.waitForExistence(timeout: 10) else { return XCTFail("Le libellé du camion est absent.") }
        guard enterTruckLabel("C7 QA", in: label, app: app) else { return }
        guard addTruck.isEnabled else { return XCTFail("Le camion saisi ne peut pas être enregistré.") }
        addTruck.tap()
        let truck = app.buttons["truck-arrival-C7 QA"]
        guard truck.waitForExistence(timeout: 10) else { return XCTFail("Camion à confirmer absent des livraisons.") }
        truck.tap()
        let confirm = app.navigationBars["Confirmer l’arrivée"].buttons["Valider"]
        guard confirm.waitForExistence(timeout: 10) else { return XCTFail("La fiche de confirmation n’a pas été présentée après l’ouverture du camion.") }
        XCTAssertFalse(confirm.isEnabled)
        let author = app.textFields["Validé par"]
        XCTAssertTrue(author.waitForExistence(timeout: 8))
        if (author.value as? String) != "Validé par", let current = author.value as? String, !current.isEmpty {
            author.tap()
            author.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count))
        }
        fill("Validé par", "Lina QA", app)
        let bof = app.buttons["arrival-department-BOF"]
        if !bof.isHittable { app.swipeUp() }
        XCTAssertTrue(bof.waitForExistence(timeout: 8))
        bof.tap()
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: confirm)
        guard XCTWaiter.wait(for: [ready], timeout: 8) == .completed else {
            return XCTFail("La validation est restée désactivée après saisie et sélection du rayon.")
        }
        confirm.tap()
        let confirmation = app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH %@", "Validé par Lina QA")).firstMatch
        XCTAssertTrue(confirmation.waitForExistence(timeout: 8))
        backFrom("Livraisons", app)

        openTeam("Dates clés", app)
        app.navigationBars.buttons["Nouvelle échéance"].tap()
        fill("Titre", "Vérifier inventaire QA", app)
        app.navigationBars["Date clé"].buttons["Enregistrer"].tap()
        XCTAssertTrue(app.staticTexts["Vérifier inventaire QA"].waitForExistence(timeout: 8))
        backFrom("Dates clés", app)
        openTeam("Événements", app)
        app.navigationBars.buttons["Nouvel événement"].tap()
        fill("Titre", "Installation QA", app)
        fill("Lieu", "Entrée fictive", app)
        app.navigationBars["Événement"].buttons["Enregistrer"].tap()
        XCTAssertTrue(app.staticTexts["Installation QA"].waitForExistence(timeout: 8))

        app.terminate()
        app.launch()
        openTeam("Événements", app)
        XCTAssertTrue(app.staticTexts["Installation QA"].waitForExistence(timeout: 8))
        backFrom("Événements", app)
        openTeam("Dates clés", app)
        XCTAssertTrue(app.staticTexts["Vérifier inventaire QA"].waitForExistence(timeout: 8))
        backFrom("Dates clés", app)
        openTeam("Livraisons", app)
        XCTAssertTrue(confirmation.waitForExistence(timeout: 8))
    }

    @MainActor
    func testRoundCreatesBothExportPreviewsWithoutSharing() {
        let app = launchIsolated()
        openTeam("Rondes terrain", app)
        app.navigationBars.buttons["Enregistrer une ronde"].tap()
        let save = app.navigationBars["Ronde terrain"].buttons["Enregistrer"]
        XCTAssertTrue(save.waitForExistence(timeout: 8))
        XCTAssertFalse(save.isEnabled)
        for (field, value) in [("Rayon", "BOF QA"), ("N° de bac", "0042"), ("Adresse / emplacement", "0913-306"), ("Action", "Nettoyage QA"), ("Effectué par", "Lina QA"), ("Saisi par", "Lina QA")] {
            let input = app.textFields[field]
            if !input.isHittable { app.swipeUp() }
            if field == "Saisi par", let current = input.value as? String, current != field, !current.isEmpty {
                input.tap()
                input.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count))
            }
            fill(field, value, app)
        }
        XCTAssertTrue(save.isEnabled)
        save.tap()
        XCTAssertTrue(app.staticTexts["Bac 0042"].waitForExistence(timeout: 8))
        app.staticTexts["Exporter en Excel ou PDF"].tap()
        XCTAssertTrue(app.navigationBars["Exporter"].waitForExistence(timeout: 8))
        for (label, file) in [("Excel (.xlsx)", "ShiftBrief-Rondes.xlsx"), ("Rapport PDF", "ShiftBrief-Rondes.pdf")] {
            let action = app.buttons[label]
            XCTAssertTrue(action.waitForExistence(timeout: 8))
            XCTAssertTrue(action.isEnabled)
            action.tap()
            XCTAssertTrue(app.staticTexts[file].waitForExistence(timeout: 8))
            app.navigationBars["Rapport prêt"].buttons["Fermer"].tap()
            XCTAssertTrue(app.navigationBars["Exporter"].waitForExistence(timeout: 8))
        }
        app.terminate()
        app.launch()
        openTeam("Rondes terrain", app)
        XCTAssertTrue(app.staticTexts["Bac 0042"].waitForExistence(timeout: 8))
    }

    @MainActor
    func testNotebookKeepsPrivateNotesAndInterviewSeparateFromTeam() {
        let app = launchIsolated()
        app.tabBars.buttons["Mon carnet"].tap()
        let launcher = app.navigationBars["Mon carnet"].buttons["Ajouter"]
        XCTAssertTrue(launcher.waitForExistence(timeout: 8))
        for (action, field, title) in [("Note rapide", "Titre", "Note privée QA"), ("Préparer un entretien", "Collaborateur ou titre", "Entretien privé QA")] {
            launcher.tap()
            app.buttons[action].tap()
            fill(field, title, app)
            app.navigationBars.buttons["Enregistrer"].tap()
            XCTAssertTrue(app.staticTexts[title].waitForExistence(timeout: 8))
        }
        app.tabBars.buttons["Équipe"].tap()
        XCTAssertFalse(app.staticTexts["Note privée QA"].exists)
        XCTAssertFalse(app.staticTexts["Entretien privé QA"].exists)
        app.terminate()
        app.launch()
        app.tabBars.buttons["Mon carnet"].tap()
        XCTAssertTrue(app.staticTexts["Note privée QA"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["Entretien privé QA"].exists)
    }

    @MainActor
    private func launchIsolated() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["CARNET_UI_TEST_DATA"] = UUID().uuidString
        app.launch()
        XCTAssertTrue(app.navigationBars["Aujourd’hui"].waitForExistence(timeout: 10))
        return app
    }

    @MainActor
    private func openTeam(_ screen: String, _ app: XCUIApplication) {
        if !app.navigationBars["Équipe"].exists { app.tabBars.buttons["Équipe"].tap() }
        XCTAssertTrue(app.navigationBars["Équipe"].waitForExistence(timeout: 8))
        let row = app.staticTexts[screen]
        if !row.isHittable { app.swipeUp() }
        XCTAssertTrue(row.waitForExistence(timeout: 8))
        row.tap()
        XCTAssertTrue(app.navigationBars[screen].waitForExistence(timeout: 8))
    }

    @MainActor
    private func backFrom(_ screen: String, _ app: XCUIApplication) {
        let button = app.navigationBars[screen].buttons.firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 8))
        button.tap()
        XCTAssertTrue(app.navigationBars["Équipe"].waitForExistence(timeout: 8))
    }

    @MainActor
    private func enterTruckLabel(_ text: String, in field: XCUIElement, app: XCUIApplication) -> Bool {
        let keyboard = app.keyboards.firstMatch
        // Tap the editable text, not the midpoint of the full-width SwiftUI row.
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.13, dy: 0.5)).tap()
        if !keyboard.waitForExistence(timeout: 4) {
            field.coordinate(withNormalizedOffset: CGVector(dx: 0.07, dy: 0.5)).tap()
        }
        guard keyboard.waitForExistence(timeout: 7) else {
            XCTFail("Le clavier n’est pas apparu après le toucher du libellé.")
            return false
        }
        app.typeText(text)
        let entered = field.value as? String == text
        XCTAssertTrue(entered, "Le libellé saisi doit être visible avant l’enregistrement.")
        return entered
    }

    @MainActor
    private func fill(_ title: String, _ value: String, _ app: XCUIApplication) {
        let field = app.textFields[title]
        XCTAssertTrue(field.waitForExistence(timeout: 8))
        field.tap()
        field.typeText(value)
    }
}
