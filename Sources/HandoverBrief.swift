import Foundation
import FoundationModels
import SwiftUI

struct ShiftChange: Codable, Equatable {
    let before: ShiftLine
    let after: ShiftLine
}

struct HandoverFact: Identifiable, Equatable {
    enum Kind: Int { case coverage, change, presence }
    let id: Int
    let kind: Kind
    let text: String
    let start: String
    let end: String
    let changed: Bool
}

enum HandoverBrief {
    static func day(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "fr_FR")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateFormat = "dd/MM/yyyy"
        return formatter.string(from: date)
    }

    static func facts(day: String, shifts: [ShiftLine], changes: [ShiftChange]) -> [HandoverFact] {
        let latest = Dictionary(changes.map { ($0.after.id, $0) }, uniquingKeysWith: { first, _ in first })
        let rows = shifts.filter { $0.valid && $0.day == day }
            .sorted { ($0.start, $0.end, $0.name) < ($1.start, $1.end, $1.name) }
        let current = rows.map { row -> (HandoverFact.Kind, String, ShiftLine, Bool) in
            let time = hours(row)
            let place = row.department.isEmpty ? "" : " · \(row.department)"
            let previous = latest[row.id]?.before
            if row.status == "À couvrir" {
                return (.coverage, "\(time)\(place) · Remplacement à prévoir", row, previous != nil)
            }
            if let previous, previous != row {
                var differences: [String] = []
                if previous.day != row.day { differences.append("ancien jour : \(previous.day)") }
                if previous.start != row.start || previous.end != row.end { differences.append("ancien horaire : \(hours(previous))") }
                if previous.department != row.department {
                    differences.append(previous.department.isEmpty ? "rayon ajouté" : "ancien rayon : \(previous.department)")
                }
                if previous.status == "À couvrir" { differences.append("couverture signalée comme résolue") }
                if previous.name != row.name { differences.append("affectation modifiée") }
                if previous.status != row.status && previous.status != "À couvrir" { differences.append("statut : \(row.status)") }
                if !differences.isEmpty {
                    return (.change, "\(row.name) · \(time)\(place) · \(differences.joined(separator: " ; "))", row, true)
                }
            }
            return (.presence, "\(row.name) · \(time)\(place)", row, false)
        }
        let knownShifts = Dictionary(shifts.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let moved = changes.filter {
            $0.before.day == day && $0.after.day != day && $0.before.valid && $0.after.valid
                && latest[$0.after.id] == $0 && knownShifts[$0.after.id] == $0.after
        }.sorted { ($0.before.start, $0.before.name) < ($1.before.start, $1.before.name) }
        let movedFacts = moved.map { change -> (HandoverFact.Kind, String, ShiftLine, Bool) in
            (.change, "Créneau \(hours(change.before)) déplacé au \(change.after.day) · \(hours(change.after))", change.before, true)
        }
        return (current + movedFacts).enumerated().map { index, fact in
            HandoverFact(id: index + 1, kind: fact.0, text: fact.1,
                         start: fact.2.start, end: fact.2.end, changed: fact.3)
        }.sorted { ($0.kind.rawValue, $0.start, $0.id) < ($1.kind.rawValue, $1.start, $1.id) }
    }

    static func prioritized(_ facts: [HandoverFact], proposedIDs: [Int]) -> [HandoverFact]? {
        let expected = Set(facts.map(\.id))
        guard expected.count == facts.count, proposedIDs.count == facts.count, Set(proposedIDs) == expected else { return nil }
        let positions = Dictionary(uniqueKeysWithValues: proposedIDs.enumerated().map { ($1, $0) })
        // Reorder only within a section. A model cannot hide a fact or put a presence above coverage.
        return facts.sorted {
            ($0.kind.rawValue, positions[$0.id] ?? .max) < ($1.kind.rawValue, positions[$1.id] ?? .max)
        }
    }

    static func hours(_ row: ShiftLine) -> String {
        "\(row.start)–\(row.end)" + (row.end < row.start ? " (lendemain)" : "")
    }
}

@Generable
private struct HandoverOrder {
    @Guide(description: "All entry IDs exactly once, in priority order, without adding any IDs.")
    var ids: [Int]
}

private enum HandoverIntelligence {
    static var available: Bool {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--handover-local-only") { return false }
        #endif
        return SystemLanguageModel.default.isAvailable
    }

    static func prioritize(_ facts: [HandoverFact]) async throws -> [HandoverFact]? {
        guard available else { return nil }
        // Only IDs, times, status categories and change flags leave the rendering layer.
        // Names, departments, notes and photos are not sent to the model.
        let schedule = facts.map {
            "id=\($0.id); type=\($0.kind.rawValue); start=\($0.start); end=\($0.end); changed=\($0.changed)"
        }.joined(separator: "\n")
        let session = LanguageModelSession(instructions: """
            Rank scheduling entries for a shift handover. Type 0 is an uncovered shift, type 1 is a change,
            and type 2 is a scheduled presence. Put urgent coverage first. Among uncovered shifts,
            favor earlier starts, using duration to break ties. Group related changes by proximity
            of their start times and prioritize changes most relevant to the incoming shift.
            Return every supplied numeric ID exactly once. Never infer facts, reasons or staff.
            """)
        let result = try await session.respond(to: schedule, generating: HandoverOrder.self)
        return HandoverBrief.prioritized(facts, proposedIDs: result.content.ids)
    }
}

struct HandoverScreen: View {
    @Environment(\.dismiss) private var dismiss
    let shifts: [ShiftLine]
    let changes: [ShiftChange]
    @State private var date = Date.now
    @State private var reviewed = false
    @State private var ranked: [HandoverFact]?
    @State private var busy = false
    @State private var message: String?
    @State private var task: Task<Void, Never>?
    private var day: String { HandoverBrief.day(date) }
    private var base: [HandoverFact] { HandoverBrief.facts(day: day, shifts: shifts, changes: changes) }
    private var facts: [HandoverFact] { ranked ?? base }

    var body: some View {
        NavigationStack {
            List {
                DatePicker("Date du brief", selection: $date, displayedComponents: .date)
                if facts.isEmpty {
                    ContentUnavailableView("Rien à transmettre", systemImage: "calendar",
                        description: Text("Choisis un jour avec des créneaux enregistrés."))
                } else {
                    group("À couvrir", kind: .coverage)
                    group("Changements", kind: .change)
                    group("Équipe prévue", kind: .presence)
                    Section {
                        if HandoverIntelligence.available && (2...40).contains(base.count) {
                            Button("Prioriser avec Apple Intelligence", systemImage: "sparkles", action: prioritize)
                                .disabled(busy)
                        }
                        if busy { ProgressView("Préparation du brief…") }
                        if let message { Text(message).font(.footnote).foregroundStyle(.secondary) }
                    } footer: {
                        Text("Le brief est basé sur le planning de cet iPhone. Aucun créneau n’est modifié. Tu choisis si et à qui le transmettre.")
                    }
                    Section {
                        if reviewed {
                            ShareLink(item: shareText) { Label("Partager le brief", systemImage: "square.and.arrow.up") }
                        } else {
                            Button("Valider le brief", systemImage: "checkmark.circle") { reviewed = true }
                                .disabled(busy)
                        }
                    }
                }
            }
            .navigationTitle("Brief de relève")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fermer") { dismiss() } } }
            .onChange(of: day) { _, _ in reset() }
            .onDisappear { task?.cancel() }
        }
    }

    @ViewBuilder private func group(_ title: String, kind: HandoverFact.Kind) -> some View {
        let rows = facts.filter { $0.kind == kind }
        if !rows.isEmpty { Section(title) { ForEach(rows) { Text($0.text) } } }
    }

    private var shareText: String {
        let sections: [(String, HandoverFact.Kind)] = [("À couvrir", .coverage), ("Changements", .change), ("Équipe prévue", .presence)]
        return (["ShiftBrief · Brief de relève · \(day)"] + sections.compactMap { title, kind in
            let rows = facts.filter { $0.kind == kind }
            return rows.isEmpty ? nil : ([title] + rows.map(\.text)).joined(separator: "\n")
        }).joined(separator: "\n\n")
    }

    private func reset() {
        task?.cancel()
        task = nil
        ranked = nil
        reviewed = false
        busy = false
        message = nil
    }

    private func prioritize() {
        reset()
        busy = true
        let input = base
        task = Task {
            let result = try? await HandoverIntelligence.prioritize(input)
            guard !Task.isCancelled else { return }
            ranked = result
            busy = false
            message = result == nil
                ? "Priorisation indisponible. Le brief standard est prêt à relire."
                : "Brief priorisé. Vérifie-le avant de le partager."
        }
    }
}
