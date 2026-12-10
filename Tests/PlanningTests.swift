import XCTest
import UIKit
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
    @MainActor
    func testVisionReadsPrintedPlanningAndKeepsIncompleteRowForReview() async throws {
        let page = Self.planningImage([
            "LINA    08/12/2026    07:00    14:15",
            "SARAH    09/12/2026    08:00"
        ])
        let result = try await PlanningOCR.read([page])
        XCTAssertEqual(result.shifts.map { $0.name.uppercased() }, ["LINA"])
        XCTAssertEqual(result.shifts.map(\.day), ["08/12/2026"])
        XCTAssertEqual(result.shifts.map(\.start), ["07:00"])
        XCTAssertEqual(result.shifts.map(\.end), ["14:15"])
        XCTAssertTrue(result.unresolved.contains { $0.uppercased().contains("SARAH") })
    }

    @MainActor
    func testVisionReturnsNoShiftsForBlankImage() async throws {
        let result = try await PlanningOCR.read([Self.planningImage([])])
        XCTAssertTrue(result.shifts.isEmpty)
        XCTAssertTrue(result.unresolved.isEmpty)
    }

    func testVisionRejectsCorruptImageAndPageOverflow() async throws {
        do {
            _ = try await PlanningOCR.read([Data("pas une image".utf8)])
            XCTFail("Une photo corrompue ne doit pas produire de planning.")
        } catch PlanningScanError.unreadableImage { }
        do {
            _ = try await PlanningOCR.read(Array(repeating: Data(), count: PlanningOCR.maxPages + 1))
            XCTFail("Un trop grand nombre de pages ne doit pas être tronqué silencieusement.")
        } catch PlanningScanError.tooManyPages { }
    }

    @MainActor
    private static func planningImage(_ rows: [String]) -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let size = CGSize(width: 1400, height: 620)
        return UIGraphicsImageRenderer(size: size, format: format).pngData { context in
            UIColor.white.setFill()
            context.cgContext.fill(CGRect(origin: .zero, size: size))
            let style: [NSAttributedString.Key: Any] = [
                .font: UIFont.monospacedSystemFont(ofSize: 51, weight: .semibold),
                .foregroundColor: UIColor.black
            ]
            for (index, row) in rows.enumerated() {
                (row as NSString).draw(at: CGPoint(x: 55, y: CGFloat(120 + 125 * index)), withAttributes: style)
            }
        }
    }
}
