import SwiftUI

struct NotebookEntry: Identifiable, Codable, Equatable {
    enum Kind: String, CaseIterable, Codable {
        case task = "Tâche", note = "Note rapide", interview = "Entretien individuel"
    }
    var id = UUID()
    var kind: Kind = .task
    var title = ""
    var detail = ""
    var period = "Aujourd’hui"
    var done = false
}

struct PersonalNotebook: View {
    var fixture: Bool
    var shareNote: (() -> Void)? = nil
    @State private var entries: [NotebookEntry] = []
    @State private var editor: NotebookEntry?
    @State private var error: String?
    @State private var failedLoad = false
    @AppStorage("managerDisplayName") private var displayName = ""

    var body: some View {
        List {
            Section {
                Label("Sur cet iPhone", systemImage: "lock")
            } footer: { Text("Les tâches et entretiens restent privés. Une note peut être partagée volontairement.") }
            Section("Mes tâches") {
                let tasks = entries.filter { $0.kind == .task }
                if tasks.isEmpty { Text("Aucune tâche personnelle.").foregroundStyle(.secondary) }
                ForEach(tasks) { entry in
                    HStack {
                        Button {
                            var updated = entry
                            updated.done.toggle()
                            _ = save(updated)
                        } label: {
                            Image(systemName: entry.done ? "checkmark.circle.fill" : "circle")
                        }.buttonStyle(.borderless)
                            .accessibilityLabel(entry.done ? "Réouvrir la tâche" : "Terminer la tâche")
                        Button { editor = entry } label: { row(entry, subtitle: entry.period) }.buttonStyle(.plain)
                    }
                    .swipeActions { Button("Supprimer", role: .destructive) { remove(entry) } }
                }
            }
            Section("Mes notes") {
                if let shareNote { Button("Partager une note", systemImage: "square.and.arrow.up", action: shareNote) }
                ForEach(entries.filter { $0.kind != .task }) { entry in
                    Button { editor = entry } label: { row(entry, subtitle: entry.kind.rawValue) }
                        .buttonStyle(.plain)
                        .swipeActions { Button("Supprimer", role: .destructive) { remove(entry) } }
                }
                if !entries.contains(where: { $0.kind != .task }) {
                    Text("Aucune note personnelle.").foregroundStyle(.secondary)
                }
            }
            if !fixture {
                Section("Profil local") {
                    TextField("Nom affiché dans l’historique", text: $displayName).textContentType(.name)
                }
            }
            if let error { Section { Text(error).foregroundStyle(.red) } }
        }
        .navigationTitle("Mon carnet")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Nouvelle tâche", systemImage: "checklist") { editor = NotebookEntry(kind: .task) }
                    Button("Note rapide", systemImage: "note.text") { editor = NotebookEntry(kind: .note) }
                    Button("Préparer un entretien", systemImage: "person.crop.rectangle") { editor = NotebookEntry(kind: .interview) }
                } label: { Label("Ajouter", systemImage: "plus") }.disabled(failedLoad)
            }
        }
        .onAppear {
            do {
                entries = try CarnetDisk.load([NotebookEntry].self, "notebook") ?? (fixture ? [
                    NotebookEntry(kind: .task, title: "Préparer mon point d’équipe", period: "Cette semaine"),
                    NotebookEntry(kind: .task, title: "Relire mon plan de formation", period: "Ce mois-ci"),
                    NotebookEntry(kind: .interview, title: "Préparer mon prochain 1:1", detail: "Questions et points à revoir")
                ] : [])
            } catch {
                failedLoad = true
                self.error = "Le carnet n’a pas pu être lu. Les données existantes ne seront pas écrasées."
            }
        }
        .sheet(item: $editor) { entry in NotebookEdit(draft: entry, save: save) }
    }

    private func row(_ entry: NotebookEntry, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(entry.title).strikethrough(entry.done)
            Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
    private func remove(_ entry: NotebookEntry) {
        _ = persist(entries.filter { $0.id != entry.id })
    }
    private func save(_ entry: NotebookEntry) -> Bool {
        var next = entries
        if let i = next.firstIndex(where: { $0.id == entry.id }) { next[i] = entry }
        else { next.append(entry) }
        guard !failedLoad else { return false }
        do {
            if !fixture { next = try CarnetDisk.upsert(entry, "notebook") }
            entries = next
            return true
        } catch { self.error = "Enregistrement impossible."; return false }
    }
    private func persist(_ next: [NotebookEntry]) -> Bool {
        guard !failedLoad else { return false }
        do {
            if !fixture { try CarnetDisk.save(next, "notebook") }
            entries = next
            return true
        } catch { self.error = "Enregistrement impossible."; return false }
    }
}

struct NotebookEdit: View {
    @Environment(\.dismiss) private var dismiss
    @State var draft: NotebookEntry
    var save: (NotebookEntry) async -> Bool
    @State private var saving = false
    @State private var error = false
    var body: some View {
        NavigationStack {
            Form {
                TextField(draft.kind == .interview ? "Collaborateur ou titre" : "Titre", text: $draft.title)
                if draft.kind == .task {
                    Picker("Période", selection: $draft.period) {
                        ForEach(["Aujourd’hui", "Cette semaine", "Ce mois-ci"], id: \.self) { Text($0) }
                    }
                }
                if draft.kind == .interview {
                    Section {
                        TextEditor(text: $draft.detail).frame(minHeight: 140).accessibilityLabel("Points à aborder et actions à suivre")
                    } header: { Text("Points à aborder et actions à suivre") }
                } else {
                    TextField("Détails", text: $draft.detail, axis: .vertical).lineLimit(4...12)
                }
                if error { Text("Enregistrement impossible.").foregroundStyle(.red) }
            }
            .navigationTitle(draft.kind.rawValue)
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
