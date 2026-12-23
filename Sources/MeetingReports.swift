import Foundation
import SwiftUI
import PDFKit
import UniformTypeIdentifiers
import Vision
import VisionKit

enum MeetingKind: String, Codable, CaseIterable, Hashable {
    case decision = "Décision", action = "Action", deadline = "Échéance", event = "Événement"
}

struct MeetingPoint: Identifiable, Codable, Equatable {
    var id = UUID()
    var text = ""
    var source = ""
    var kind: MeetingKind = .action
    var owner = ""
    var date: Date?
    var approved = false
    var done = false
}

struct MeetingReport: Identifiable, Codable {
    var id = UUID()
    var title = "Compte rendu"
    var created = Date.now
    var points: [MeetingPoint] = []

    static func propose(_ source: String, reference: Date = .now) -> [MeetingPoint] {
        let lines = source.replacingOccurrences(of: #"(?<=[.!?])\s+(?=[A-ZÉÀ])"#, with: "\n", options: .regularExpression)
        return lines.split(whereSeparator: { $0.isNewline || $0 == ";" }).compactMap { raw in
            let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty, isOperationalText(line) else { return nil }
            let key = line.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "fr_FR")).lowercased()
            let kind: MeetingKind
            if key.range(of: #"\b(avant le|echeance|date limite|au plus tard)\b"#, options: .regularExpression) != nil { kind = .deadline }
            else if key.range(of: #"\b(one[ -]shot|operation|boost ta zone|rendez-vous|evenement)\b"#, options: .regularExpression) != nil { kind = .event }
            else if key.range(of: #"\b(a faire|reste a|verifier|valider|confirmer|il faut|a caler|relancer|a terminer)\b"#, options: .regularExpression) != nil { kind = .action }
            else { kind = .decision }
            // The suggested date is editable; a point is never approved by the parser.
            return MeetingPoint(text: line, source: line, kind: kind,
                                date: suggestedDate(key, relativeTo: reference))
        }
    }

    static func isOperationalText(_ text: String) -> Bool {
        let normalized = text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "fr_FR")).lowercased()
        let sensitive = #"[%€$]|\b(pour cent|euros?|chiffre d['’]affaires|ca|marges?|demarques?|objectifs?|budgets?|e?bitda|revenus?|salaires?|benefices?)\b"#
        return normalized.range(of: sensitive, options: .regularExpression) == nil
    }

    private static func suggestedDate(_ text: String, relativeTo reference: Date) -> Date? {
        let months = ["janvier", "fevrier", "mars", "avril", "mai", "juin", "juillet", "aout",
                      "septembre", "octobre", "novembre", "decembre"]
        let monthPattern = months.joined(separator: "|")
        let pattern = "\\b(3[01]|[12][0-9]|0?[1-9])(?:er)?\\s+(\(monthPattern))(?:\\s+(20[0-9]{2}))?\\b"
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let matches = regex.matches(in: text, range: NSRange(text.startIndex..., in: text))
        guard matches.count == 1, let match = matches.first,
              let dayRange = Range(match.range(at: 1), in: text), let day = Int(text[dayRange]),
              let monthRange = Range(match.range(at: 2), in: text),
              let index = months.firstIndex(of: String(text[monthRange])) else { return nil }
        let calendar = Calendar(identifier: .gregorian)
        let explicitYear = Range(match.range(at: 3), in: text).flatMap { Int(text[$0]) }
        var year = explicitYear ?? calendar.component(.year, from: reference)
        if explicitYear == nil && calendar.component(.month, from: reference) - (index + 1) > 6 { year += 1 }
        let dateParts = DateComponents(year: year, month: index + 1, day: day)
        guard let date = calendar.date(from: dateParts),
              calendar.component(.day, from: date) == day else { return nil }
        return date
    }

    static func published(_ reports: [MeetingReport], kinds: Set<MeetingKind>) -> [MeetingPoint] {
        reports.flatMap(\.points).filter { $0.approved && kinds.contains($0.kind) }
    }
}

struct MeetingsView: View {
    var fixture: Bool
    var openComposer = false
    @State private var reports: [MeetingReport] = []
    @State private var editor: MeetingReport?
    @State private var blocked = false
    @State private var error: String?
    @State private var loaded = false

    var body: some View {
        List {
            if reports.isEmpty { Text("Aucun compte rendu enregistré.").foregroundStyle(.secondary) }
            ForEach(reports.sorted { $0.created > $1.created }) { report in
                Button {
                    if !blocked { editor = report }
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(report.title).font(.headline)
                        Text("\(report.created.formatted(date: .abbreviated, time: .omitted)) · \(report.points.filter(\.approved).count) points validés")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                }.buttonStyle(.plain)
            }
            if let error { Text(error).foregroundStyle(.red) }
        }
        .navigationTitle("Réunions")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Nouveau compte rendu", systemImage: "plus") { editor = MeetingReport() }.disabled(blocked)
            }
        }
        .onAppear {
            let firstAppearance = !loaded
            loaded = true
            do {
                if !fixture { reports = try CarnetDisk.load([MeetingReport].self, "meetings") ?? [] }
                if openComposer && firstAppearance { editor = MeetingReport() }
            } catch {
                blocked = true
                self.error = "Lecture impossible. Les comptes rendus existants sont conservés."
            }
        }
        .sheet(item: $editor) { draft in
            MeetingEditor(report: draft) { updated in
                var next = reports
                if let i = next.firstIndex(where: { $0.id == updated.id }) { next[i] = updated }
                else { next.append(updated) }
                do {
                    if !fixture { next = try CarnetDisk.upsert(updated, "meetings") }
                    reports = next
                    return true
                } catch { return false }
            }
        }
    }
}

struct MeetingEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State var report: MeetingReport
    var save: (MeetingReport) async -> Bool
    @State private var saving = false
    @State private var input = ""
    @State private var confidentialityChecked = false
    @State private var showImporter = false
    @State private var showScanner = false
    @State private var busy = false
    @State private var error: String?

    private var validTitle: Bool {
        !report.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && MeetingReport.isOperationalText(report.title)
    }
    private var validPoints: Bool {
        report.points.allSatisfy {
            !$0.approved || (MeetingReport.isOperationalText($0.text) && MeetingReport.isOperationalText($0.owner) && !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
                (($0.kind != .deadline && $0.kind != .event) || $0.date != nil))
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Préparer un compte rendu") {
                    TextField("Titre", text: $report.title)
                    TextField("Ajouter une info opérationnelle", text: $input, axis: .vertical)
                    PasteButton(payloadType: String.self) { values in
                        appendSuggestions(values.joined(separator: "\n"))
                    }
                    Button("Importer un PDF, Word, une photo ou un texte", systemImage: "square.and.arrow.down") {
                        showImporter = true
                    }.disabled(busy)
                    if VNDocumentCameraViewController.isSupported {
                        Button("Scanner un document", systemImage: "doc.viewfinder") { showScanner = true }.disabled(busy)
                    }
                    Button("Proposer des points de suivi", systemImage: "list.bullet.rectangle") {
                        appendSuggestions(input)
                        input = ""
                    }.disabled(busy || input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    if busy { ProgressView("Lecture du document…") }
                }
                if !report.points.isEmpty {
                    Section {
                        ForEach($report.points) { $point in
                            DisclosureGroup {
                                Picker("Type", selection: $point.kind) {
                                    ForEach(MeetingKind.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                                }
                                TextField("Information", text: $point.text, axis: .vertical)
                                TextField("Responsable, si connu", text: $point.owner)
                                Toggle("Définir une date", isOn: Binding(
                                    get: { point.date != nil },
                                    set: { point.date = $0 ? Date.now : nil }
                                ))
                                if point.date != nil {
                                    DatePicker("Date", selection: Binding(
                                        get: { point.date ?? .now }, set: { point.date = $0 }
                                    ), displayedComponents: .date)
                                }
                                Toggle("Valider ce point", isOn: $point.approved)
                                if point.approved && point.kind == .action {
                                    Toggle("Action terminée", isOn: $point.done)
                                }
                                if !point.source.isEmpty {
                                    Text(point.source).font(.footnote).foregroundStyle(.secondary)
                                }
                            } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(point.text).lineLimit(3)
                                    Text("\(point.kind.rawValue) · \(point.approved ? "Validé" : "À vérifier")")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }.onDelete { report.points.remove(atOffsets: $0) }
                    } header: {
                        Text("Points à vérifier")
                    } footer: {
                        Text("Seuls les points validés apparaissent dans le suivi sur cet iPhone. Pour une échéance ou un événement, confirmez aussi la date.")
                    }
                }
                Section {
                    Toggle("J’ai retiré les chiffres confidentiels", isOn: $confidentialityChecked)
                } footer: {
                    Text("L’original reste dans son fichier. Seuls les points validés sont enregistrés ; les informations commerciales sensibles ne doivent pas apparaître.")
                }
                if let error { Text(error).foregroundStyle(.red) }
            }
            .navigationTitle("Compte rendu")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Enregistrer") {
                        var reviewed = report
                        reviewed.points = report.points.filter(\.approved).map { point in
                            var point = point
                            point.source = ""
                            return point
                        }
                        guard !saving else { return }; saving = true
                        Task { @MainActor in
                            defer { saving = false }
                            if await save(reviewed) { dismiss() } else { error = "Enregistrement impossible. Vérifiez la connexion ou les changements de l’équipe." }
                        }
                    }.disabled(saving || busy || !validTitle || !validPoints || !confidentialityChecked)
                }
            }
            .onChange(of: report.title) { _, _ in confidentialityChecked = false }
            .onChange(of: report.points) { _, _ in confidentialityChecked = false }
            .fileImporter(isPresented: $showImporter, allowedContentTypes: [.pdf, .plainText, .image, UTType(filenameExtension: "docx") ?? .data]) { result in
                switch result {
                case .success(let url):
                    read { try MeetingImport.read(url) }
                case .failure:
                    error = "Impossible d’ouvrir ce fichier."
                }
            }
            .sheet(isPresented: $showScanner) {
                PlanningCamera { result in
                    showScanner = false
                    switch result {
                    case .success(let images)?: read { try images.map(MeetingImport.ocr).joined(separator: "\n") }
                    case .failure?: error = "La caméra n’a pas pu lire le document."
                    case nil: break
                    }
                }
            }
        }
    }

    private func appendSuggestions(_ text: String) {
        var seen = Set(report.points.map { $0.source.isEmpty ? $0.text : $0.source })
        let candidates = MeetingReport.propose(text, reference: report.created)
            .filter { seen.insert($0.source).inserted }
        if candidates.isEmpty {
            error = "Aucun point opérationnel nouveau et lisible."
        } else {
            report.points += candidates
            confidentialityChecked = false
            error = nil
        }
    }

    private func read(_ perform: @escaping @Sendable () throws -> String) {
        guard !busy else { return }
        busy = true
        error = nil
        Task { @MainActor in
            defer { busy = false }
            do {
                let text = try await Task.detached(priority: .userInitiated) { try perform() }.value
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else {
                    error = "Aucun texte lisible. Essayez de scanner le document ou de coller son texte."
                    return
                }
                appendSuggestions(text)
            } catch {
                self.error = "Lecture impossible. Le texte en cours est conservé."
            }
        }
    }
}

private enum MeetingImport {
    static func read(_ url: URL) throws -> String {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let type = try url.resourceValues(forKeys: [.contentTypeKey]).contentType
            ?? UTType(filenameExtension: url.pathExtension)
        if type?.conforms(to: .pdf) == true {
            guard let doc = PDFDocument(url: url), doc.pageCount <= 40 else {
                throw CocoaError(.fileReadCorruptFile)
            }
            return doc.string ?? ""
        }
        let limit = 20 * 1024 * 1024
        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size <= limit else { throw CocoaError(.fileReadTooLarge) }
        let data = try Data(contentsOf: url)
        if url.pathExtension.lowercased() == "docx" { return try WordImport.text(data) }
        if type?.conforms(to: .image) == true { return try ocr(data) }
        guard let text = String(data: data, encoding: .utf8) else { throw CocoaError(.fileReadInapplicableStringEncoding) }
        return text
    }

    static func ocr(_ data: Data) throws -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["fr-FR"]
        request.usesLanguageCorrection = true
        try VNImageRequestHandler(data: data).perform([request])
        return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
    }
}

struct MeetingPointRow: View {
    var point: MeetingPoint
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(point.text)
            let details = [point.date?.formatted(date: .abbreviated, time: .omitted), point.owner.isEmpty ? nil : point.owner]
                .compactMap { $0 }.joined(separator: " · ")
            if !details.isEmpty { Text(details).font(.subheadline).foregroundStyle(.secondary) }
        }
    }
}
