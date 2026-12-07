import XCTest
@testable import CarnetPrototype

final class HandoverTests: XCTestCase {
    let day = "07/12/2026"

    func testCoverageAndChangesUseOnlyValidatedScheduleFacts() {
        let old = ShiftLine(name: "Lina", day: day, start: "06:00", end: "14:00", department: "Marée")
        var new = old
        new.start = "07:00"
        let cover = ShiftLine(name: "Samir", day: day, start: "06:00", end: "14:00", status: "À couvrir", department: "BOF")
        let unrelated = ShiftLine(name: "Sara", day: "08/12/2026", start: "08:00", end: "15:00")
        let invalid = ShiftLine(name: "Brouillon", day: day, start: "08:00")
        let facts = HandoverBrief.facts(day: day, shifts: [new, unrelated, invalid, cover],
                                       changes: [ShiftChange(before: old, after: new)])
        XCTAssertEqual(facts.map(\.kind), [.coverage, .change])
        XCTAssertEqual(facts[0].text, "06:00–14:00 · BOF · Remplacement à prévoir")
        XCTAssertFalse(facts[0].text.contains("Samir"))
        XCTAssertTrue(facts[1].text.contains("ancien horaire : 06:00–14:00"))
    }

    func testModelCannotDropDuplicateInventOrHideCoverage() throws {
        let rows = [
            ShiftLine(name: "Lina", day: day, start: "06:00", end: "14:00", status: "À couvrir"),
            ShiftLine(name: "Samir", day: day, start: "07:00", end: "15:00", status: "À couvrir"),
            ShiftLine(name: "Eva", day: day, start: "08:00", end: "15:00")
        ]
        let facts = HandoverBrief.facts(day: day, shifts: rows, changes: [])
        let ids = facts.map(\.id)
        XCTAssertNil(HandoverBrief.prioritized(facts, proposedIDs: [ids[0], ids[1]]))
        XCTAssertNil(HandoverBrief.prioritized(facts, proposedIDs: [ids[0], ids[0], ids[2]]))
        XCTAssertNil(HandoverBrief.prioritized(facts, proposedIDs: [ids[0], ids[1], 999]))
        let result = try XCTUnwrap(HandoverBrief.prioritized(facts, proposedIDs: [ids[2], ids[1], ids[0]]))
        XCTAssertEqual(result, [facts[1], facts[0], facts[2]])
    }

    func testMovedAndOvernightShiftsAndLegacyPlanning() throws {
        let old = ShiftLine(name: "Lina", day: day, start: "22:00", end: "06:00")
        var new = old
        new.day = "08/12/2026"
        let changes = [ShiftChange(before: old, after: new)]
        let former = HandoverBrief.facts(day: day, shifts: [new], changes: changes)
        XCTAssertEqual(former.first?.text, "Créneau 22:00–06:00 (lendemain) déplacé au 08/12/2026 · 22:00–06:00 (lendemain)")
        XCTAssertEqual(HandoverBrief.facts(day: new.day, shifts: [new], changes: changes).first?.kind, .change)
        let legacy = Data(#"{"shifts":[],"history":["historique existant"]}"#.utf8)
        let decoded = try JSONDecoder().decode(PlanningEditor.PlanningFile.self, from: legacy)
        XCTAssertEqual(decoded.history, ["historique existant"])
        XCTAssertNil(decoded.changes)
    }
}
