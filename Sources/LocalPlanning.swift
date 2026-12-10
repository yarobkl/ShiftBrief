import Foundation
import SwiftUI
import PhotosUI
import Vision
import VisionKit
import ImageIO

enum CarnetDisk {
    private static var storageFolder: String {
        #if DEBUG
        if let run = ProcessInfo.processInfo.environment["CARNET_UI_TEST_DATA"],
           UUID(uuidString: run) != nil { return "CarnetUI-" + run }
        #endif
        return "CarnetLocal"
    }
    static func url(_ name: String) throws -> URL {
        var folder = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true).appendingPathComponent(storageFolder, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
        return folder.appendingPathComponent(name + ".json")
    }
    static func load<T: Codable>(_ type: T.Type, _ name: String) throws -> T? {
        let path = try url(name)
        guard FileManager.default.fileExists(atPath: path.path) else { return nil }
        return try JSONDecoder().decode(type, from: Data(contentsOf: path))
    }
    static func save<T: Codable>(_ value: T, _ name: String) throws {
        try JSONEncoder().encode(value).write(to: url(name), options: [.atomic, .completeFileProtection])
    }
}

struct ShiftLine: Identifiable, Codable, Equatable {
    var id = UUID()
    var name = ""
    var day = ""
    var start = ""
    var end = ""
    var status = "Prévu"
    var department = ""
    var valid: Bool {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanDay = day.trimmingCharacters(in: .whitespacesAndNewlines)
        return !cleanName.isEmpty && Self.date(cleanDay) && Self.time(start) && Self.time(end) && start != end
    }

    static func date(_ s: String) -> Bool {
        guard s.range(of: #"^\d{2}/\d{2}/\d{4}$"#, options: .regularExpression) != nil else { return false }
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "fr_FR")
        parser.calendar = Calendar(identifier: .gregorian)
        parser.dateFormat = "dd/MM/yyyy"
        parser.isLenient = false
        return parser.date(from: s).map { parser.string(from: $0) == s } ?? false
    }

    static func time(_ s: String) -> Bool {
        s.range(of: #"^(?:[01]\d|2[0-3]):[0-5]\d$"#, options: .regularExpression) != nil
    }
}

struct ScanReview {
    var shifts: [ShiftLine] = []
    var unresolved: [String] = []

    static func parse(_ rawLines: [String]) -> ScanReview {
        var result = ScanReview()
        for raw in rawLines {
            let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }
            if line.contains("[illisible]") { result.unresolved.append(line); continue }
            let matches = line.ranges(#"(?<!\d)([01]?\d|2[0-3])(?:\s*h\s*(?:[0-5]\d)?|:[0-5]\d)(?!\d)"#)
            let dates = line.ranges(#"(?<!\d)\d{2}/\d{2}/\d{4}(?!\d)"#)
            guard matches.count == 2, dates.count == 1 else { result.unresolved.append(line); continue }
            let name = line[..<min(dates[0].lowerBound, matches[0].lowerBound)].trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "|;–-")))
            func normalized(_ range: Range<String.Index>) -> String {
                let v = line[range].replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "h", with: ":")
                let p = v.split(separator: ":", omittingEmptySubsequences: false)
                guard p.count == 2, let hour = Int(p[0]) else { return "" }
                return String(format: "%02d", hour) + ":" + (p[1].isEmpty ? "00" : String(p[1]))
            }
            let row = ShiftLine(name: name, day: String(line[dates[0]]), start: normalized(matches[0]), end: normalized(matches[1]))
            if row.valid { result.shifts.append(row) } else { result.unresolved.append(line) }
        }
        return result
    }
}
private extension String {
    func ranges(_ pattern: String) -> [Range<String.Index>] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        return regex.matches(in: self, range: NSRange(startIndex..., in: self)).compactMap { Range($0.range, in: self) }
    }
}

enum PlanningScanError: Error {
    case emptyDocument, tooManyPages, unreadableImage
}

enum PlanningOCR {
    static let maxPages = 12
    static func read(_ images: [Data]) async throws -> ScanReview {
        guard !images.isEmpty else { throw PlanningScanError.emptyDocument }
        guard images.count <= maxPages else { throw PlanningScanError.tooManyPages }
        return try await Task.detached(priority: .userInitiated) {
            var lines: [String] = []
            for bytes in images {
                let request = VNRecognizeTextRequest()
                request.recognitionLevel = .accurate
                request.recognitionLanguages = ["fr-FR", "en-US"]
                request.usesLanguageCorrection = false
                guard let source = CGImageSourceCreateWithData(bytes as CFData, nil) else {
                    throw PlanningScanError.unreadableImage
                }
                // Bound memory use without discarding the orientation of a photo taken on its side.
                let thumbnailOptions: [CFString: Any] = [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: 3600,
                    kCGImageSourceShouldCacheImmediately: true
                ]
                guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions as CFDictionary) else {
                    throw PlanningScanError.unreadableImage
                }
                try VNImageRequestHandler(cgImage: image, orientation: .up, options: [:]).perform([request])
                let boxes = (request.results ?? []).sorted { $0.boundingBox.midY > $1.boundingBox.midY }
                var bands: [[VNRecognizedTextObservation]] = []
                for box in boxes {
                    if let anchor = bands.last?.first,
                       abs(anchor.boundingBox.midY - box.boundingBox.midY) < min(anchor.boundingBox.height, box.boundingBox.height) * 0.42 {
                        bands[bands.count - 1].append(box)
                    } else { bands.append([box]) }
                }
                lines += bands.map { band in
                    band.sorted { $0.boundingBox.minX < $1.boundingBox.minX }.map {
                        guard let best = $0.topCandidates(1).first, best.confidence >= 0.42 else { return "[illisible]" }
                        return best.string
                    }.joined(separator: "  ")
                }
            }
            return ScanReview.parse(lines)
        }.value
    }
}

struct PlanningEditor: View {
    @State private var shifts: [ShiftLine] = []
    @State private var history: [String] = []
    @State private var changes: [ShiftChange] = []
    @State private var showHandover = false
    @State private var review: ScanReview?
    @State private var camera = false
    @State private var pendingCameraResult: Result<[Data], Error>?
    @State private var recognizedFeedback = 0
    @State private var savedFeedback = 0
    @State private var photo: PhotosPickerItem?
    @State private var busy = false
    @State private var error: String?
    @State private var blocked = false
    @State private var changedShift: ShiftLine?
    @AppStorage("managerDisplayName") private var displayName = ""
    private let fixture: Bool
    init(fixture: Bool) { self.fixture = fixture }
    struct PlanningFile: Codable {
        var shifts: [ShiftLine]
        var history: [String]
        var changes: [ShiftChange]? = nil
    }

    var body: some View {
        List {
            Section {
                if VNDocumentCameraViewController.isSupported {
                    Button("Scanner un planning", systemImage: "doc.viewfinder") {
                        pendingCameraResult = nil
                        camera = true
                    }.disabled(busy || blocked)
                }
                PhotosPicker(selection: $photo, matching: .images) {
                    Label("Importer la photo d’un planning", systemImage: "photo")
                }.disabled(busy || blocked)
                Button("Ajouter un créneau", systemImage: "plus") {
                    review = ScanReview(shifts: [ShiftLine()])
                }.disabled(busy || blocked)
                Button("Préparer le brief de relève", systemImage: "list.bullet.clipboard") {
                    showHandover = true
                }.disabled(busy || blocked)
                if busy { ProgressView("Lecture du planning…") }
            } footer: {
                Text("Lecture sur l’iPhone. Aucun créneau n’est ajouté sans relecture. Ce planning est local tant que le partage iCloud n’est pas activé.")
            }
            let coverage = shifts.filter { $0.status == "À couvrir" }
            if !coverage.isEmpty {
                Section("À prévoir") { ForEach(coverage, content: shiftRow) }
            }
            Section("Présences prévues") {
                if shifts.isEmpty { Text("Aucun créneau enregistré.").foregroundStyle(.secondary) }
                ForEach(shifts.filter { $0.status != "À couvrir" }, content: shiftRow)
            }
            if !history.isEmpty {
                Section("Historique des changements") { ForEach(Array(history.enumerated()), id: \.offset) { _, item in Text(item) } }
            }
            if let error { Section { Text(error).foregroundStyle(.red) } }
        }
        .navigationTitle("Planning")
        .onAppear(perform: load)
        .onChange(of: photo) { _, item in
            guard let item else { return }
            busy = true
            error = nil
            Task {
                defer { busy = false; photo = nil }
                do {
                    guard let data = try await item.loadTransferable(type: Data.self) else { throw PlanningScanError.unreadableImage }
                    await scan([data])
                } catch { self.error = "Impossible d’ouvrir cette photo. Essaie une autre photo ou ajoute le créneau à la main." }
            }
        }
        .fullScreenCover(isPresented: $camera, onDismiss: resumeCameraScan) {
            PlanningCamera { result in
                pendingCameraResult = result
                camera = false
            }.ignoresSafeArea()
        }
        .sensoryFeedback(.success, trigger: recognizedFeedback)
        .sensoryFeedback(.success, trigger: savedFeedback)
        .sheet(isPresented: Binding(get: { review != nil }, set: { if !$0 { review = nil } })) {
            if let review {
                ShiftReviewScreen(review: review, commitLabel: "Enregistrer les créneaux", save: append)
            }
        }
        .sheet(isPresented: $showHandover) {
            HandoverScreen(shifts: shifts, changes: changes)
        }
        .sheet(item: $changedShift) { existing in
            ShiftReviewScreen(review: ScanReview(shifts: [existing]), commitLabel: "Enregistrer la modification", editing: true) { rows in
                guard let row = rows.first, let i = shifts.firstIndex(where: { $0.id == row.id }) else { return false }
                guard shifts[i] != row else { return true }
                let change = ShiftChange(before: shifts[i], after: row)
                var updated = shifts
                updated[i] = row
                return persist(updated, historyItem: "Créneau modifié : \(row.name) · \(row.status)", change: change)
            }
        }
    }

    private func resumeCameraScan() {
        let result = pendingCameraResult
        pendingCameraResult = nil
        switch result {
        case .success(let pages):
            busy = true
            error = nil
            Task {
                defer { busy = false }
                await scan(pages)
            }
        case .failure(let failure):
            if let scanError = failure as? PlanningScanError, case .tooManyPages = scanError {
                error = "Scanne jusqu’à 12 pages à la fois, puis ajoute le reste séparément."
            } else {
                error = "Le scan a échoué. Essaie une photo ou la saisie manuelle."
            }
        case nil:
            break
        }
    }

    private func scan(_ images: [Data]) async {
        do {
            let result = try await PlanningOCR.read(images)
            if result.shifts.isEmpty {
                guard !result.unresolved.isEmpty else {
                    error = "Aucun texte repéré. Reprends la photo ou ajoute le créneau à la main."
                    return
                }
                review = ScanReview(shifts: [ShiftLine()], unresolved: result.unresolved)
            } else {
                review = result
                recognizedFeedback += 1
            }
        } catch {
            self.error = "Impossible de lire ce document. Tu peux toujours saisir le planning à la main."
        }
    }
    private func load() {
        do {
            if let file = try CarnetDisk.load(PlanningFile.self, "planning") {
                shifts = file.shifts; history = file.history; changes = file.changes ?? []
            } else if fixture {
                shifts = [
                    ShiftLine(name: "Remplacement BOF", day: "07/12/2026", start: "06:00", end: "13:00", status: "À couvrir"),
                    ShiftLine(name: "Samir", day: "07/12/2026", start: "06:00", end: "13:00", department: "Charcuterie"),
                    ShiftLine(name: "Lina", day: "07/12/2026", start: "07:00", end: "14:00", department: "Marée")
                ]
                history = ["Sarah a signalé un créneau à couvrir · 7 h 05"]
            }
        } catch { blocked = true; self.error = "Le planning local n’a pas pu être lu. Les données existantes ne seront pas écrasées." }
    }
    private func shiftRow(_ shift: ShiftLine) -> some View {
        Button {
            if !blocked { changedShift = shift }
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(shift.name).fontWeight(.medium)
                Text([shift.day, "\(shift.start)–\(shift.end)", shift.department, shift.status].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.subheadline).foregroundStyle(.secondary)
            }
        }.buttonStyle(.plain)
    }
    private func append(_ rows: [ShiftLine]) -> Bool {
        var keys = Set(shifts.map(Self.identity))
        var additions: [ShiftLine] = []
        for row in rows where keys.insert(Self.identity(row)).inserted { additions.append(row) }
        guard !additions.isEmpty else { return false }
        return persist(shifts + additions, historyItem: "\(additions.count) créneau(x) ajouté(s)")
    }
    static func identity(_ row: ShiftLine) -> String {
        [row.name.trimmingCharacters(in: .whitespacesAndNewlines).folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "fr_FR")), row.day, row.start, row.end].joined(separator: "\u{1F}")
    }
    private func persist(_ list: [ShiftLine], historyItem: String, change: ShiftChange? = nil) -> Bool {
        guard !blocked else { return false }
        let stamp = Date.now.formatted(date: .numeric, time: .shortened)
        let author = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        let log = ["\(historyItem) · \(author.isEmpty ? "Sur cet iPhone" : author) · \(stamp)"] + history
        let updatedChanges = change.map { [$0] + changes } ?? changes
        do {
            if !fixture { try CarnetDisk.save(PlanningFile(shifts: list, history: log, changes: updatedChanges), "planning") }
            shifts = list; history = log; changes = updatedChanges
            savedFeedback += 1
            return true
        } catch { self.error = "L’enregistrement a échoué. Le brouillon n’a pas été fermé."; return false }
    }
}

private struct ShiftReviewScreen: View {
    @Environment(\.dismiss) private var dismiss
    @State var review: ScanReview
    var commitLabel: String
    var editing = false
    var save: ([ShiftLine]) -> Bool
    @State private var error = false
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("Vérifie les noms, dates et horaires. Aucun brouillon n’est ajouté automatiquement.")
                        .font(.footnote)
                }
                ForEach($review.shifts) { $shift in
                    Section("Créneau") {
                        TextField("Nom", text: $shift.name)
                        TextField("Rayon (facultatif)", text: $shift.department)
                        TextField("Date : JJ/MM/AAAA", text: $shift.day).keyboardType(.numbersAndPunctuation)
                        TextField("Début : HH:MM", text: $shift.start).keyboardType(.numbersAndPunctuation)
                        TextField("Fin : HH:MM", text: $shift.end).keyboardType(.numbersAndPunctuation)
                        Picker("Statut", selection: $shift.status) {
                            ForEach(["Prévu", "Présent", "À couvrir"], id: \.self) { Text($0) }
                        }
                        if !editing {
                            Button("Retirer ce créneau", role: .destructive) {
                                let id = shift.id
                                review.shifts.removeAll { $0.id == id }
                            }
                        }
                    }
                }
                if !editing {
                    Button("Ajouter une ligne", systemImage: "plus") { review.shifts.append(ShiftLine()) }
                }
                if !review.unresolved.isEmpty {
                    Section("Lignes non importées : à vérifier") {
                        ForEach(Array(review.unresolved.enumerated()), id: \.offset) { _, line in Text(line).font(.footnote) }
                    }
                }
                if error { Text("Aucun changement enregistré : doublon ou enregistrement indisponible.").foregroundStyle(.red) }
            }
            .navigationTitle("Relire le planning")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Enregistrer") {
                        if save(review.shifts) { dismiss() } else { error = true }
                    }
                    .accessibilityLabel(commitLabel)
                    .disabled(review.shifts.isEmpty || !review.shifts.allSatisfy(\.valid))
                }
            }
        }
    }
}

private struct PlanningCamera: UIViewControllerRepresentable {
    var completion: (Result<[Data], Error>?) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(owner: self) }
    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let camera = VNDocumentCameraViewController()
        camera.delegate = context.coordinator
        return camera
    }
    func updateUIViewController(_ uiViewController: VNDocumentCameraViewController, context: Context) {}
    class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let owner: PlanningCamera
        init(owner: PlanningCamera) { self.owner = owner }
        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) { owner.completion(nil) }
        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: Error) { owner.completion(.failure(error)) }
        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            guard scan.pageCount > 0 else {
                owner.completion(.failure(PlanningScanError.emptyDocument))
                return
            }
            guard scan.pageCount <= PlanningOCR.maxPages else {
                owner.completion(.failure(PlanningScanError.tooManyPages))
                return
            }
            var pages: [Data] = []
            for index in 0..<scan.pageCount {
                let bytes = autoreleasepool { scan.imageOfPage(at: index).jpegData(compressionQuality: 0.9) }
                guard let bytes else {
                    owner.completion(.failure(PlanningScanError.unreadableImage))
                    return
                }
                pages.append(bytes)
            }
            owner.completion(.success(pages))
        }
    }
}
