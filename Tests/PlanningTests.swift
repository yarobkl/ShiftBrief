import XCTest
@testable import CarnetPrototype

final class PlanningTests: XCTestCase {
    func testReadsIndependentRowsWithoutTransposingNames() {
        let review = ScanReview.parse([
            "Sarah   07/12/2026   6 h 20  –  13 h",
            "Lina    08/12/2026   07:00   14:15",
            "Samir   [illisible]   09/12/2026  08:00  15:00"
        ])
        XCTAssertEqual(review.shifts.map(\.name), ["Sarah", "Lina"])
        XCTAssertEqual(review.shifts.map(\.day), ["07/12/2026", "08/12/2026"])
        XCTAssertEqual(review.shifts.map(\.start), ["06:20", "07:00"])
        XCTAssertEqual(review.shifts.map(\.end), ["13:00", "14:15"])
        XCTAssertEqual(review.unresolved.count, 1)
    }
    func testMissingAndMultipleDatesAreNotReconstructed() {
        let scan = ScanReview.parse(["Sarah 6h – 13h", "Lina 07/12/2026 08/12/2026 07:00 14:00", "Samir 31/02/2026 06:00 15:00"])
        XCTAssertTrue(scan.shifts.isEmpty)
        XCTAssertEqual(scan.unresolved.count, 3)
    }
    func testManualOvernightShiftAndInvalidValues() {
        XCTAssertTrue(ShiftLine(name: "Samir", day: "07/12/2026", start: "23:00", end: "06:00").valid)
        XCTAssertFalse(ShiftLine(name: "Samir", day: "07/12/2026", start: "24:00", end: "06:00").valid)
        XCTAssertFalse(ShiftLine(name: "Samir", day: "07/12/2026", start: "06:00", end: "06:00").valid)
    }
    func testNotebookRoundTripRemainsSeparateFromPlanning() throws {
        let suffix = UUID().uuidString
        let notebook = "test-notes-" + suffix
        let planning = "test-plans-" + suffix
        defer { for name in [notebook, planning] { if let url = try? CarnetDisk.url(name) { try? FileManager.default.removeItem(at: url) } } }
        let notes = [NotebookEntry(kind: .interview, title: "Synthèse privée", detail: "Suivi de la formation")]
        let plans = PlanningEditor.PlanningFile(shifts: [ShiftLine(name: "Lina", day: "08/12/2026", start: "07:00", end: "14:00")], history: [])
        try CarnetDisk.save(notes, notebook)
        try CarnetDisk.save(plans, planning)
        XCTAssertEqual(try CarnetDisk.load([NotebookEntry].self, notebook), notes)
        XCTAssertEqual(try CarnetDisk.load(PlanningEditor.PlanningFile.self, planning)?.shifts, plans.shifts)
        let planBytes = try Data(contentsOf: CarnetDisk.url(planning))
        XCTAssertFalse(String(decoding: planBytes, as: UTF8.self).contains("Synthèse privée"))
    }
}

extension PlanningTests {
    func testExportFieldsAndDateFilter() throws {
        let date = try XCTUnwrap(Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 7, hour: 10)))
        let row = RoundRow(bin: "0042", location: "0913-306", area: "BOF", action: "Vérifier < A & B", performedBy: "Lina", loggedBy: "Sarah", performedAt: date, loggedAt: date)
        XCTAssertEqual(RoundReports.filter([row], start: date, end: date, area: "BOF"), [row])
        XCTAssertTrue(RoundReports.filter([row], start: date, end: date, area: "Surgelés").isEmpty)
        let xlsx = RoundReports.xlsx([row])
        XCTAssertEqual(Array(xlsx.prefix(4)), [0x50, 0x4B, 0x03, 0x04])
        let package = String(decoding: xlsx, as: UTF8.self)
        XCTAssertTrue(package.contains("0042"))
        XCTAssertTrue(package.contains("0913-306"))
        XCTAssertTrue(package.contains("A1:K2"))
        XCTAssertTrue(package.contains("Vérifier &lt; A &amp; B"))
        XCTAssertEqual(String(decoding: RoundReports.pdf([row]).prefix(4), as: UTF8.self), "%PDF")
    }
}

extension PlanningTests {
    func testMeetingProposalsRemainDraftAndSeparate() throws {
        let calendar = Calendar(identifier: .gregorian)
        let anchor = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 22)))
        let source = """
        Opération Heineken le 20 janvier
        Inventaires avant le 23 janvier
        Valider le circuit
        Les Essentiels restent permanents
        Objectif de CA fictif : 45 000 €
        """
        var report = MeetingReport(points: MeetingReport.propose(source, reference: anchor))
        XCTAssertEqual(report.points.map(\.kind), [.event, .deadline, .action, .decision])
        XCTAssertTrue(report.points.allSatisfy { !$0.approved && $0.owner.isEmpty })
        let date = try XCTUnwrap(report.points.first?.date)
        XCTAssertEqual(calendar.component(.year, from: date), 2027)
        XCTAssertEqual(calendar.component(.day, from: date), 20)
        XCTAssertTrue(MeetingReport.published([report], kinds: [.event, .deadline, .action]).isEmpty)
        report.points[1].approved = true
        XCTAssertEqual(MeetingReport.published([report], kinds: [.deadline]).map(\.id), [report.points[1].id])
        XCTAssertTrue(MeetingReport.published([report], kinds: [.event]).isEmpty)
        XCTAssertFalse(report.points.contains { $0.text.contains("45 000") })
        XCTAssertTrue(MeetingReport.isOperationalText("Préparer 5 références avant le 23 janvier"))
        XCTAssertNil(MeetingReport.propose("Point le 31 février", reference: anchor).first?.date)
    }
}

extension PlanningTests {
    @MainActor
    func testMeetingUpsertPreservesOtherReports() throws {
        let key = "test-meetings-" + UUID().uuidString
        defer { if let url = try? CarnetDisk.url(key) { try? FileManager.default.removeItem(at: url) } }
        var first = MeetingReport(title: "Point terrain A")
        let second = MeetingReport(title: "Point terrain B")
        _ = try CarnetDisk.upsert(first, key)
        _ = try CarnetDisk.upsert(second, key)
        first.title = "Point terrain A mis à jour"
        let reports = try CarnetDisk.upsert(first, key)
        XCTAssertEqual(reports.count, 2)
        XCTAssertEqual(reports.first { $0.id == first.id }?.title, first.title)
        XCTAssertEqual(reports.first { $0.id == second.id }?.title, second.title)
    }
}

extension PlanningTests {
    func testSharedRecordsRejectPersonalTasksAndFinancialText() throws {
        XCTAssertThrowsError(try TeamPayload.encode(NotebookEntry(kind: .task, title: "Privé"), kind: .note))
        XCTAssertThrowsError(try TeamPayload.encode(NotebookEntry(kind: .interview, title: "Entretien"), kind: .meeting))
        XCTAssertNoThrow(try TeamPayload.encode(NotebookEntry(kind: .note, title: "Rangement du rayon"), kind: .note))
        let operation = SharedOperation(title: "CA : 100 euros", author: "Test")
        XCTAssertThrowsError(try TeamPayload.encode(operation, kind: .operation))
    }
    func testSharedPassationCountsAndHistory() throws {
        var entry = SharedOperation(kind: .handover, title: "Réception fictive", department: "Frais", author: "Test A", received: 12, processed: 8, returned: 1)
        XCTAssertEqual(entry.remaining, 3)
        XCTAssertTrue(entry.isShareable)
        entry.record(.done, by: "Test B", at: Date(timeIntervalSince1970: 100))
        XCTAssertEqual(entry.status, .done)
        XCTAssertEqual(entry.history.first?.name, "Test B")
        entry.acknowledge(by: "Test C"); entry.acknowledge(by: "Test C")
        XCTAssertEqual(entry.acknowledgements, ["Test C"])
        entry.processed = 13
        XCTAssertFalse(entry.isShareable)
    }
    func testAvailabilityAndPhotoExpiration() {
        let start = Date(timeIntervalSince1970: 100)
        var availability = SharedOperation(kind: .availability, title: "Disponibilité", author: "Test", created: start, availabilityUntil: start.addingTimeInterval(3600))
        XCTAssertTrue(availability.isAvailable(at: start))
        XCTAssertFalse(availability.isAvailable(at: start.addingTimeInterval(3600)))
        availability.status = .done
        XCTAssertFalse(availability.isAvailable(at: start))
        let picture = SharedOperation(title: "Signalement fictif", author: "Test", created: start, photo: Data([1]), photoExpiry: start.addingTimeInterval(7*86400))
        XCTAssertNotNil(picture.visiblePhoto(at: start))
        XCTAssertNil(picture.visiblePhoto(at: start.addingTimeInterval(7*86400)))
    }
}

extension PlanningTests {
    func testCatalogueLeadingZeroAndDuplicateReference() throws {
        let source = "Article A\t0000123\tFruits\t12345670\nArticle B\t0000123\tLégumes\t12345670"
        let articles = try CatalogSnapshot.parseTSV(source)
        XCTAssertEqual(articles.count, 2)
        XCTAssertEqual(articles.map(\.reference), ["0000123","0000123"])
        XCTAssertTrue(articles.allSatisfy { $0.confirmation.contains("non confirmé") })
        XCTAssertNil(articles[0].modulesForScan())
        XCTAssertEqual(articles[0].modulesForScan(labelVerifiedLocally:true)?.count, 67)
        let confirmed = try XCTUnwrap(try CatalogSnapshot.parseTSV("Article C\t0000042\tFruits\t12345670\tConfirmé par l’étiquette").first)
        XCTAssertEqual(confirmed.modulesForScan()?.count,67)
        let invalid = try XCTUnwrap(try CatalogSnapshot.parseTSV("Article D\t0000043\tFruits\t12345671\tConfirmé par l’étiquette").first)
        XCTAssertNil(invalid.modulesForScan(labelVerifiedLocally:true))
        let prior = CatalogSnapshot(articles:articles)
        XCTAssertTrue(CatalogSnapshot(articles:Array(articles.reversed())).difference(from:prior).identical)
        let delta = CatalogSnapshot(articles:[articles[0],confirmed]).difference(from:prior)
        XCTAssertEqual(delta.added,1)
        XCTAssertEqual(delta.removed,1)
        XCTAssertEqual(EAN8.modules("12345670")?.count, 67)
        XCTAssertNil(EAN8.modules("12345671"))
        XCTAssertThrowsError(try CatalogSnapshot.parseTSV("Article\t001\tFruits\t123"))
    }
}

extension PlanningTests {
    func testTableHeaderDoesNotTransposeShifts() {
        let grid = [
            ["Nom","22/12/2026","23/12/2026"],
            ["Test A","05:00 - 12:50","12:00 - 20:00"],
            ["Test B","Repos","06:00 - 14:00"],
            ["Test C","06:00 - 14:00"]
        ]
        let result = PlanningOCR.parseTable(grid)
        XCTAssertEqual(result.shifts.map(\.name), ["Test A","Test A","Test B"])
        XCTAssertEqual(result.shifts.map(\.day), ["22/12/2026","23/12/2026","23/12/2026"])
        XCTAssertEqual(result.shifts.map(\.start), ["05:00","12:00","06:00"])
        XCTAssertEqual(result.unresolved.count, 2)
    }
}

extension PlanningTests {
    func testRitualOccurrenceIsStableAndPerDay() throws {
        let c = Calendar(identifier:.gregorian)
        let day = try XCTUnwrap(c.date(from:DateComponents(year:2026,month:12,day:23)))
        let ritual = RitualTemplate(title:"Contrôle",department:"Rayon fictif",author:"Test",hour:9,minute:0,weekdays:[1,2,3,4,5,6,7])
        let first = try XCTUnwrap(ritual.occurrence(on:day,calendar:c))
        let second = try XCTUnwrap(ritual.occurrence(on:day.addingTimeInterval(3600),calendar:c))
        XCTAssertEqual(first.id,second.id)
        XCTAssertNotEqual(first.id,ritual.occurrence(on:day.addingTimeInterval(86400),calendar:c)?.id)
        XCTAssertEqual(c.component(.hour,from:try XCTUnwrap(first.due)),9)
    }
}

extension PlanningTests {
    func testManagerTrainingConfirmationUpdatesOnlySelectedPerson() {
        var formation=SharedOperation(kind:.training,title:"Formation fictive",author:"Manager test")
        let a=SharedOperation.TrainingMember(name:"Test A"),b=SharedOperation.TrainingMember(name:"Test B")
        formation.trainees=[a,b]
        XCTAssertTrue(formation.isShareable)
        formation.confirmTraining(a.id,by:"Manager test")
        XCTAssertEqual(formation.completedTrainingCount,1)
        XCTAssertEqual(formation.status,.pending)
        formation.confirmTraining(b.id,by:"Manager test")
        XCTAssertEqual(formation.completedTrainingCount,2)
        XCTAssertEqual(formation.status,.done)
    }
}

extension PlanningTests {
    func testNativeWordImportReadsMainDocumentOnly() throws {
        let data = try XCTUnwrap(Data(base64Encoded: "UEsDBBQAAAAIAPh5l125ILyAjQAAANgAAAARAAAAd29yZC9kb2N1bWVudC54bWxtj8EKAjEMRH+l7AeYxYOHsu43ePJeu+ka2DYljdT9e1tBBPHyhmEyDJmqXdg/IiY1z7ilYut5uKtmC1D8HaMrB86YWhZYotNmZYXKsmRhj6VQWuMGx3E8QXSUhnmq9sbL3jV3SIfOF6a2oSjSrkwgrxQm6EmnvJl/S1cUCoRiNjTidk5/GvDZg+8v8wtQSwECFAMUAAAACAD4eZdduSC8gI0AAADYAAAAEQAAAAAAAAAAAAAAgAEAAAAAd29yZC9kb2N1bWVudC54bWxQSwUGAAAAAAEAAQA/AAAAvAAAAAAA"))
        let text = try WordImport.text(data)
        XCTAssertTrue(text.contains("Point terrain fictif"))
        XCTAssertTrue(text.contains("Verifier le rayon"))
        XCTAssertThrowsError(try WordImport.text(Data([1,2,3])))
    }
}
