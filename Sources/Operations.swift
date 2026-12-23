import SwiftUI

struct AgendaEntry: Identifiable, Codable, Equatable {
    var id = UUID()
    var title = ""
    var date = Date.now
    var whereText = ""
    var owner = ""
}
struct AgendaScreen: View {
    var isEvent: Bool
    var fixture: Bool
    @State private var entries: [AgendaEntry] = []
    @State private var meetingPoints: [MeetingPoint] = []
    @State private var draft: AgendaEntry?
    @State private var error: String?
    @State private var blocked = false
    private var key: String { isEvent ? "events" : "deadlines" }
    private var title: String { isEvent ? "Événements" : "Dates clés" }

    var body: some View {
        List {
            Section(isEvent ? "Agenda" : "Échéances") {
                if entries.isEmpty { Text("Rien de programmé.").foregroundStyle(.secondary) }
                ForEach(entries.sorted { $0.date < $1.date }) { entry in
                    Button { if !blocked { draft = entry } } label: {
                        Label {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(entry.title)
                                Text([entry.date.formatted(date: .abbreviated, time: .shortened), entry.whereText, entry.owner].filter { !$0.isEmpty }.joined(separator: " · "))
                                    .font(.subheadline).foregroundStyle(.secondary)
                            }.padding(.vertical, 3)
                        } icon: { Image(systemName: isEvent ? "calendar.badge.clock" : "clock").foregroundStyle(.tint) }
                    }.buttonStyle(.plain)
                }
            }
            if !meetingPoints.isEmpty {
                Section("Issu des réunions") {
                    ForEach(meetingPoints) { MeetingPointRow(point: $0) }
                }
            }
            if let error { Text(error).foregroundStyle(.red) }
        }
        .navigationTitle(title)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(isEvent ? "Nouvel événement" : "Nouvelle échéance", systemImage: "plus") {
                    draft = AgendaEntry()
                }.disabled(blocked)
            }
        }
        .onAppear {
            do {
                entries = try CarnetDisk.load([AgendaEntry].self, key) ?? (fixture ? [
                    AgendaEntry(title: isEvent ? "Installation du meuble festif" : "Confirmer le planning des fêtes", whereText: isEvent ? "Entrée" : "", owner: "Lina")
                ] : [])
            } catch { blocked = true; self.error = "Lecture impossible. Les informations existantes sont conservées." }
        }
        .onAppear {
            guard !fixture else { return }
            let reports = (try? CarnetDisk.load([MeetingReport].self, "meetings")) ?? []
            meetingPoints = MeetingReport.published(reports, kinds: [isEvent ? .event : .deadline])
                .filter { $0.date != nil }.sorted { ($0.date ?? .distantFuture) < ($1.date ?? .distantFuture) }
        }
        .sheet(item: $draft) { entry in
            AgendaEdit(draft: entry, isEvent: isEvent) { updated in
                var next = entries
                if let i = next.firstIndex(where: { $0.id == updated.id }) { next[i] = updated } else { next.append(updated) }
                do {
                    if !fixture { next = try CarnetDisk.upsert(updated, key) }
                    entries = next; return true
                } catch { self.error = "Enregistrement impossible."; return false }
            }
        }
    }
}
struct AgendaEdit: View {
    @Environment(\.dismiss) private var dismiss
    @State var draft: AgendaEntry
    var isEvent: Bool
    var save: (AgendaEntry) async -> Bool
    @State private var saving = false
    @State private var error = false
    var body: some View {
        NavigationStack {
            Form {
                TextField("Titre", text: $draft.title)
                DatePicker("Date et heure", selection: $draft.date)
                if isEvent { TextField("Lieu", text: $draft.whereText) }
                TextField("Référent", text: $draft.owner)
                if error { Text("Enregistrement impossible.").foregroundStyle(.red) }
            }
            .navigationTitle(isEvent ? "Événement" : "Date clé")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Enregistrer") { guard !saving else { return }; saving = true
                        Task { @MainActor in defer { saving = false }; if await save(draft) { dismiss() } else { error = true } } }
                        .disabled(saving || draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}

struct RoundsScreen: View {
    var fixture: Bool
    @State private var rows: [RoundRow] = []
    @State private var draft: RoundRow?
    @State private var error: String?
    @State private var blocked = false
    @AppStorage("managerDisplayName") private var displayName = ""
    var body: some View {
        List {
            Section("Bacs et emplacements") {
                if rows.isEmpty { Text("Aucune ronde enregistrée.").foregroundStyle(.secondary) }
                ForEach(rows) { row in
                    Button { if !blocked { draft = row } } label: {
                        Label {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Bac \(row.bin)").fontWeight(.medium)
                                Text("Adresse \(row.location) · \(row.area)")
                                Text("\(row.action) · \(row.status)")
                            }.font(.subheadline)
                        } icon: {
                            Image(systemName: row.checkedAt != nil ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(row.checkedAt != nil ? Color.green : Color.secondary)
                        }.padding(.vertical, 3)
                    }.buttonStyle(.plain)
                }
            }
            Section {
                NavigationLink { ReportScreen(rows: rows) } label: {
                    Label("Exporter en Excel ou PDF", systemImage: "square.and.arrow.up")
                }.disabled(rows.isEmpty)
            }
            if let error { Text(error).foregroundStyle(.red) }
        }
        .navigationTitle("Rondes terrain")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Enregistrer une ronde", systemImage: "plus") { draft = RoundRow() }.disabled(blocked)
            }
        }
        .onAppear {
            do {
                rows = try CarnetDisk.load([RoundRow].self, "rounds") ?? (fixture ? Self.example : [])
            } catch { blocked = true; self.error = "Lecture impossible. Les rondes ne seront pas écrasées." }
        }
        .sheet(item: $draft) { row in
            RoundEdit(draft: row, profile: displayName) { update in
                var next = rows
                if let i = next.firstIndex(where: { $0.id == update.id }) { next[i] = update }
                else { next.append(update) }
                do {
                    if !fixture { next = try CarnetDisk.upsert(update, "rounds") }
                    rows = next; return true
                } catch { self.error = "Enregistrement impossible."; return false }
            }
        }
    }
    static let example = (12...15).map { number in
        RoundRow(bin: "B\(number)", location: "0913-\(number + 294)", area: "Surgelés", action: "Nettoyage", performedBy: "Matthieu", loggedBy: "Sarah", checkedBy: number == 12 ? nil : "Samir", checkedAt: number == 12 ? nil : .now, status: number == 12 ? "À vérifier" : "Conforme")
    }
}
struct RoundEdit: View {
    @Environment(\.dismiss) private var dismiss
    @State var draft: RoundRow
    var profile: String
    var save: (RoundRow) async -> Bool
    @State private var saving = false
    @State private var error = false
    @State private var addVerification = false
    @State private var verifier = ""
    var body: some View {
        NavigationStack {
            Form {
                Section("Intervention") {
                    TextField("Rayon", text: $draft.area)
                    TextField("N° de bac", text: $draft.bin)
                    TextField("Adresse / emplacement", text: $draft.location)
                    TextField("Action", text: $draft.action)
                    DatePicker("Effectué le", selection: $draft.performedAt)
                }
                Section("Traçabilité") {
                    TextField("Effectué par", text: $draft.performedBy)
                    TextField("Saisi par", text: $draft.loggedBy)
                    Picker("Statut", selection: $draft.status) {
                        ForEach(["À vérifier", "Conforme", "À corriger"], id: \.self) { Text($0) }
                    }
                    if let person = draft.checkedBy, let time = draft.checkedAt {
                        LabeledContent("Vérifié par", value: person)
                        LabeledContent("Vérifié le", value: time.formatted())
                    } else {
                        Toggle("Signer la vérification", isOn: $addVerification)
                        if addVerification { TextField("Vérifié par", text: $verifier) }
                    }
                }
                if error { Text("Enregistrement impossible.").foregroundStyle(.red) }
            }
            .navigationTitle("Ronde terrain")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                if draft.loggedBy.isEmpty { draft.loggedBy = profile }
                verifier = profile
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Enregistrer") {
                        if addVerification {
                            draft.checkedAt = .now
                            draft.checkedBy = verifier.trimmingCharacters(in: .whitespaces)
                        }
                        guard !saving else { return }; saving = true
                        Task { @MainActor in defer { saving = false }; if await save(draft) { dismiss() } else { error = true } }
                    }
                    .disabled(saving || [draft.bin, draft.location, draft.area, draft.action, draft.performedBy, draft.loggedBy].contains { $0.trimmingCharacters(in: .whitespaces).isEmpty } || (addVerification && verifier.trimmingCharacters(in: .whitespaces).isEmpty))
                }
            }
        }
    }
}

struct ReportScreen: View {
    var rows: [RoundRow]
    @State private var start = Date.now
    @State private var end = Date.now
    @State private var area = ""
    @State private var selection: Exported?
    @State private var error = false
    private struct Exported: Identifiable { let id = UUID(); let file: URL }
    private var filtered: [RoundRow] { RoundReports.filter(rows, start: start, end: end, area: area) }

    var body: some View {
        Form {
            Section("Sélection") {
                DatePicker("Du", selection: $start, displayedComponents: .date)
                DatePicker("Au", selection: $end, displayedComponents: .date)
                Picker("Rayon", selection: $area) {
                    Text("Tous les rayons").tag("")
                    ForEach(Set(rows.map(\.area)).sorted(), id: \.self) { Text($0).tag($0) }
                }
            }
            Section {
                Button("Excel (.xlsx)", systemImage: "tablecells") { create(excel: true) }.disabled(filtered.isEmpty)
                Button("Rapport PDF", systemImage: "doc.richtext") { create(excel: false) }.disabled(filtered.isEmpty)
            } header: {
                Text("Formats")
            } footer: {
                Text(filtered.isEmpty ? "Aucune ronde à exporter pour cette sélection." : "\(filtered.count) intervention(s). Aucun envoi automatique.")
            }
            if error { Text("Le fichier n’a pas pu être généré.").foregroundStyle(.red) }
        }
        .navigationTitle("Exporter")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $selection) { export in
            NavigationStack {
                VStack(spacing: 18) {
                    Label(export.file.lastPathComponent, systemImage: "doc")
                    ShareLink(item: export.file) { Label("Enregistrer ou partager", systemImage: "square.and.arrow.up") }
                        .buttonStyle(.borderedProminent)
                }
                .padding()
                .navigationTitle("Rapport prêt")
                .navigationBarTitleDisplayMode(.inline)
            }.presentationDetents([.medium])
        }
    }
    private func create(excel: Bool) {
        do {
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
            let url = folder.appendingPathComponent(excel ? "ShiftBrief-Rondes.xlsx" : "ShiftBrief-Rondes.pdf")
            try (excel ? RoundReports.xlsx(filtered) : RoundReports.pdf(filtered)).write(to: url, options: [.atomic, .completeFileProtection])
            selection = Exported(file: url)
        } catch { self.error = true }
    }
}
