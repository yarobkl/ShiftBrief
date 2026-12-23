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
    func testOpenMeetingEditorFromTodayAndTeam() {
        let app = XCUIApplication()
        app.launchEnvironment["CARNET_UI_TEST_DATA"] = UUID().uuidString
        app.launch()
        let today = app.navigationBars["Aujourd’hui"]
        XCTAssertTrue(today.waitForExistence(timeout: 10))
        today.buttons["today.addMenu"].tap()
        app.buttons["Compte rendu / CODIR"].tap()
        let editor = app.navigationBars["Compte rendu"]
        XCTAssertTrue(editor.waitForExistence(timeout: 7))
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "ShiftBrief - Compte rendu"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        editor.buttons["Annuler"].tap()
        app.tabBars.buttons["Équipe"].tap()
        XCTAssertTrue(app.staticTexts["Planning"].waitForExistence(timeout: 5))
        let meetings = app.staticTexts["Réunions"]
        // On compact iPhones the extra coordination rows can be below the fold.
        for _ in 0..<4 {
            if meetings.exists && meetings.isHittable { break }
            app.swipeUp()
        }
        XCTAssertTrue(meetings.waitForExistence(timeout: 5))
        XCTAssertTrue(meetings.isHittable)
        meetings.tap()
        XCTAssertTrue(app.navigationBars["Réunions"].waitForExistence(timeout: 5))
    }
}

extension NativeJourneys {
    @MainActor
    func testTodayQuickEntryPersistsAndStaysPrivate() {
        let app = XCUIApplication()
        let run = UUID().uuidString
        app.launchEnvironment["CARNET_UI_TEST_DATA"] = run
        app.launch()
        let today = app.navigationBars["Aujourd’hui"]
        XCTAssertTrue(today.waitForExistence(timeout: 20))
        let quick = app.buttons["today.quickAdd"]
        XCTAssertTrue(quick.waitForExistence(timeout: 5))
        XCTAssertTrue(quick.isHittable, "L’ajout doit être visible sans ouvrir Équipe")
        XCTAssertTrue(app.descendants(matching: .any)["today.localMode"].firstMatch.exists)
        let join = app.buttons["today.joinTeam"]
        XCTAssertTrue(join.waitForExistence(timeout: 5))
        XCTAssertTrue(join.isHittable, "Le partage doit être accessible sans aller dans les menus")
        let opening = XCTAttachment(screenshot: app.screenshot())
        opening.name = "ShiftBrief - Accueil local première ouverture"
        opening.lifetime = .keepAlways; add(opening)
        quick.tap()
        app.buttons["Tâche personnelle"].tap()
        let title = app.textFields["Titre"]
        XCTAssertTrue(title.waitForExistence(timeout: 8))
        title.tap(); title.typeText("Faire le point terrain QA")
        app.navigationBars.buttons["Enregistrer"].tap()
        XCTAssertTrue(today.waitForExistence(timeout: 8))
        let home = XCTAttachment(screenshot: app.screenshot())
        home.name = "ShiftBrief - Aujourd’hui et ajout direct"
        home.lifetime = .keepAlways
        add(home)
        app.tabBars.buttons["Équipe"].tap()
        XCTAssertFalse(app.staticTexts["Faire le point terrain QA"].exists)
        app.tabBars.buttons["Mon carnet"].tap()
        XCTAssertTrue(app.staticTexts["Faire le point terrain QA"].waitForExistence(timeout: 8))
        app.terminate()
        app.launch()
        app.tabBars.buttons["Mon carnet"].tap()
        XCTAssertTrue(app.staticTexts["Faire le point terrain QA"].waitForExistence(timeout: 8))
    }
}

extension NativeJourneys {
    @MainActor
    func testCollaborativeScreensWithIsolatedFixture() {
        let app = XCUIApplication()
        app.launchArguments += ["--collaboration-fixture"]
        app.launchEnvironment["CARNET_UI_TEST_DATA"] = UUID().uuidString
        app.launch()
        XCTAssertTrue(app.navigationBars["Aujourd’hui"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["Équipe fictive"].waitForExistence(timeout: 8))
        let quick = app.buttons["team.today.quickAdd"]
        XCTAssertTrue(quick.waitForExistence(timeout: 5))
        XCTAssertTrue(quick.isHittable, "L’ajout doit être accessible dès l’accueil")
        let opening = XCTAttachment(screenshot: app.screenshot())
        opening.name = "ShiftBrief - Accueil groupe première ouverture"
        opening.lifetime = .keepAlways; add(opening)
        quick.tap()
        let announcement = app.buttons["Information"]
        XCTAssertTrue(announcement.waitForExistence(timeout: 5))
        announcement.tap()
        XCTAssertTrue(app.navigationBars["Information"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Équipe fictive"].exists)
        app.navigationBars.buttons["Fermer"].tap()
        XCTAssertTrue(app.navigationBars["Aujourd’hui"].waitForExistence(timeout: 5))
        let action=app.staticTexts["Contrôle rayon fictif"]
        XCTAssertTrue(action.waitForExistence(timeout: 5))
        if !action.isHittable { app.swipeUp() }
        XCTAssertTrue(action.isHittable)
        action.tap()
        let done=app.buttons["Fait"]
        if !done.isHittable { app.swipeUp() }
        XCTAssertTrue(done.waitForExistence(timeout: 8))
        done.tap()
        XCTAssertTrue(app.navigationBars["Aujourd’hui"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.staticTexts["Contrôle rayon fictif"].exists)
        let handover = app.staticTexts["Relève fictive"]
        for _ in 0..<3 { if handover.isHittable { break }; app.swipeUp() }
        XCTAssertTrue(handover.exists)
        let attachment=XCTAttachment(screenshot:app.screenshot());attachment.name="ShiftBrief - Relève fictive et action traitée";attachment.lifetime = .keepAlways; add(attachment)
        app.navigationBars.buttons["team.spaces"].tap()
        let codir=app.buttons["CODIR fictif"]
        XCTAssertTrue(codir.waitForExistence(timeout: 10))
        for _ in 0..<3 { if codir.isHittable { break }; app.swipeUp() }
        XCTAssertTrue(codir.isHittable); codir.tap()
        XCTAssertTrue(app.staticTexts["CODIR fictif"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["Relève fictive"].exists)
        let info = app.staticTexts["Information CODIR fictive"]
        for _ in 0..<3 { if info.isHittable { break }; app.swipeUp() }
        XCTAssertTrue(info.exists)
        let codirShot=XCTAttachment(screenshot:app.screenshot());codirShot.name="ShiftBrief - Espace CODIR fictif distinct";codirShot.lifetime = .keepAlways;add(codirShot)
    }
}


extension NativeJourneys {
    @MainActor
    func testFixtureCatalogueShowsExactReferencesAndWarning() {
        let app = XCUIApplication()
        app.launchArguments += ["--collaboration-fixture"]
        app.launchEnvironment["CARNET_UI_TEST_DATA"] = UUID().uuidString
        app.launch()
        XCTAssertTrue(app.navigationBars["Aujourd’hui"].waitForExistence(timeout:20))
        app.tabBars.buttons["Équipe"].tap()
        let link = app.staticTexts["Catalogue"]
        for _ in 0..<6 {
            if link.exists && link.isHittable { break }
            app.swipeUp()
        }
        XCTAssertTrue(link.waitForExistence(timeout:5)); XCTAssertTrue(link.isHittable)
        link.tap()
        XCTAssertTrue(app.navigationBars["Catalogue"].waitForExistence(timeout:8))
        let row = app.staticTexts["Produit fictif A"]
        XCTAssertTrue(row.waitForExistence(timeout:5)); row.tap()
        XCTAssertTrue(app.navigationBars["Fiche article"].waitForExistence(timeout:8))
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format:"label CONTAINS %@", "0000123")).firstMatch.exists)
        XCTAssertTrue(app.staticTexts["12345670"].exists)
        XCTAssertTrue(app.buttons["Afficher après vérification"].exists)
        let image=XCTAttachment(screenshot:app.screenshot()); image.name="ShiftBrief - Fiche catalogue fictive non confirmée"; image.lifetime = .keepAlways; add(image)
    }
}


extension NativeJourneys {
    @MainActor
    func testNewManagerCanEnterEntireNameAndAddFromHome() {
        let app = XCUIApplication()
        app.launchArguments += ["--collaboration-fixture", "--new-manager-fixture"]
        app.launchEnvironment["CARNET_UI_TEST_DATA"] = UUID().uuidString
        app.launch()
        XCTAssertTrue(app.navigationBars["Aujourd’hui"].waitForExistence(timeout: 20))
        let field = app.textFields["Votre prénom"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertTrue(field.isHittable)
        XCTAssertFalse(app.buttons["team.today.quickAdd"].exists)
        let continueButton = app.buttons["team.profile.confirm"]
        XCTAssertTrue(continueButton.exists)
        XCTAssertFalse(continueButton.isEnabled)
        field.tap(); field.typeText("Camille")
        XCTAssertTrue(field.exists, "Le champ ne doit pas disparaître à la première lettre")
        XCTAssertEqual(field.value as? String, "Camille")
        XCTAssertTrue(continueButton.isEnabled)
        if !continueButton.isHittable { app.swipeUp() }
        continueButton.tap()
        let quick = app.buttons["team.today.quickAdd"]
        XCTAssertTrue(quick.waitForExistence(timeout: 8))
        if !quick.isHittable { app.swipeDown() }
        XCTAssertTrue(quick.isHittable)
        quick.tap()
        app.buttons["Information"].tap()
        XCTAssertTrue(app.navigationBars["Information"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Équipe fictive"].exists)
    }
}

extension NativeJourneys {
    @MainActor
    func testSpacesEntryOffersSeparateCreateAndJoin() {
        let app = XCUIApplication()
        app.launchArguments += ["--collaboration-fixture"]
        app.launchEnvironment["CARNET_UI_TEST_DATA"] = UUID().uuidString
        app.launch()
        XCTAssertTrue(app.navigationBars["Aujourd’hui"].waitForExistence(timeout: 20))
        app.navigationBars.buttons["team.spaces"].tap()
        let create = app.buttons["spaces.create"]
        let join = app.buttons["spaces.join"]
        XCTAssertTrue(create.waitForExistence(timeout: 8))
        XCTAssertTrue(create.isHittable)
        XCTAssertTrue(join.isHittable)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "ShiftBrief - Choix créer ou rejoindre"
        shot.lifetime = .keepAlways; add(shot)
        create.tap()
        let createNav = app.navigationBars["Créer une équipe"]
        XCTAssertTrue(createNav.waitForExistence(timeout: 8))
        let field = app.textFields["Nom de l’espace"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        let submit = app.descendants(matching: .any)["spaces.submitCreate"].firstMatch
        for _ in 0..<4 { if submit.exists { break }; app.swipeUp() }
        XCTAssertTrue(submit.waitForExistence(timeout: 5))
        XCTAssertFalse(submit.isEnabled, "Une création vide ne doit jamais être possible")
        let createShot = XCTAttachment(screenshot: app.screenshot())
        createShot.name = "ShiftBrief - Formulaire de création privée"
        createShot.lifetime = .keepAlways; add(createShot)
        let back = createNav.buttons.matching(NSPredicate(format: "label == %@ OR label == %@ OR label == %@", "Vos espaces", "Back", "Retour")).firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        back.tap()
        XCTAssertTrue(app.navigationBars["Vos espaces"].waitForExistence(timeout: 8))
        XCTAssertTrue(join.waitForExistence(timeout: 5))
        join.tap()
        XCTAssertTrue(app.navigationBars["Rejoindre une équipe"].waitForExistence(timeout: 8))
        let help = app.descendants(matching: .any)["spaces.joinHelp"].firstMatch
        XCTAssertTrue(help.waitForExistence(timeout: 5))
        XCTAssertFalse(field.exists)
        let joinShot = XCTAttachment(screenshot: app.screenshot())
        joinShot.name = "ShiftBrief - Accès par invitation privée"
        joinShot.lifetime = .keepAlways; add(joinShot)
        // No real iCloud creation or invitation is performed in this test.
    }
}
