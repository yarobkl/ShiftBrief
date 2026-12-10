import SwiftUI
import UIKit

enum Screen: String, Hashable {
    case team, planning, deliveries, rounds, export, dates, events, notebook
}
enum WorkTab: Hashable { case today, team, notebook }

struct Truck: Identifiable, Codable {
    var id = UUID()
    var label: String
    var departments: [String]
    var expected: Date
    var arrived: Date? = nil
    var confirmed: Date? = nil
    var confirmedBy: String? = nil
}
private func demoTime(_ hour: Int, _ minute: Int) -> Date {
    Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 7, hour: hour, minute: minute)) ?? .now
}
private let carnetAccent = Color(uiColor: UIColor { traits in
    traits.userInterfaceStyle == .dark
        ? UIColor(red: 0.48, green: 0.78, blue: 0.91, alpha: 1)
        : UIColor(red: 0.13, green: 0.32, blue: 0.43, alpha: 1)
})

@main
struct CarnetApp: App {
    var body: some Scene {
        WindowGroup { Workbench().tint(carnetAccent).environment(\.locale, Locale(identifier: "fr_FR")) }
    }
}

struct Workbench: View {
    @State private var tab: WorkTab = .today
    @State private var teamPath: [Screen] = []
    @State private var todayPath: [Screen] = []
    @State private var showActivity = false
    @State private var addTruck = false
    @State private var trucks: [Truck] = []
    @State private var arrivalDraft: Truck?
    @State private var deliveryFailure: String?
    @State private var localReadFailed = false
    @AppStorage("managerDisplayName") private var displayName = ""
    @State private var todaysAgenda: [AgendaEntry] = []
    @State private var todaysPlanning: [ShiftLine] = []
    @State private var updates: [String] = []

    private func refresh() {
        guard !fixture else {
            if trucks.isEmpty {
                trucks = [
                    Truck(label: "C1", departments: ["BOF", "Charcuterie"], expected: demoTime(6, 30), arrived: demoTime(6, 42), confirmed: demoTime(6, 49), confirmedBy: "Sarah"),
                    Truck(label: "T2", departments: ["Marée"], expected: demoTime(8, 0))
                ]
            }
            return
        }
        do {
            trucks = try CarnetDisk.load([Truck].self, "trucks") ?? []
            localReadFailed = false
        } catch { localReadFailed = true; deliveryFailure = "Le fichier des livraisons ne peut pas être lu." }
        todaysAgenda = (try? CarnetDisk.load([AgendaEntry].self, "events")) ?? []
        let planning = try? CarnetDisk.load(PlanningEditor.PlanningFile.self, "planning")
        todaysPlanning = planning?.shifts ?? []
        updates = planning?.history ?? []
    }

    private func saveTrucks(_ next: [Truck]) -> Bool {
        guard !localReadFailed else { return false }
        do {
            if !fixture { try CarnetDisk.save(next, "trucks") }
            trucks = next; return true
        } catch { deliveryFailure = "Enregistrement impossible."; return false }
    }

    var body: some View {
        TabView(selection: $tab) {
            Tab("Aujourd’hui", systemImage: "sun.max", value: .today) {
                NavigationStack(path: $todayPath) {
                    today.navigationDestination(for: Screen.self, destination: destination)
                }
            }
            Tab("Équipe", systemImage: "person.2", value: .team) {
                NavigationStack(path: $teamPath) {
                    team.navigationDestination(for: Screen.self, destination: destination)
                }
            }
            Tab("Mon carnet", systemImage: "book.closed", value: .notebook) {
                NavigationStack { notebook }
            }
        }
        .sheet(item: $arrivalDraft) { truck in
            ArrivalSheet(truck: truck, editingFixture: fixture, profile: displayName) { time, departments, author in
                guard let index = trucks.firstIndex(where: { $0.id == truck.id && $0.arrived == nil }) else { return false }
                var next = trucks
                next[index].arrived = time
                next[index].confirmed = .now
                next[index].confirmedBy = author
                next[index].departments = departments
                return saveTrucks(next)
            }
        }
        .sheet(isPresented: $showActivity) {
            NavigationStack {
                List {
                    Section("Ce matin") {
                        if fixture {
                            line("Planning mis à jour", "Sarah · 7 h 05 · BOF", "calendar.badge.clock")
                            line("Livraison confirmée", "C1 · Sarah · 6 h 49", "truck.box")
                        } else {
                            ForEach(Array(updates.prefix(25).enumerated()), id: \.offset) { _, update in
                                Label(update, systemImage: "calendar.badge.clock")
                            }
                            if updates.isEmpty { Text("Aucun changement de planning.").foregroundStyle(.secondary) }
                        }
                    }
                }
                .navigationTitle("Activité")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fermer") { showActivity = false } } }
            }
            .presentationDetents([.medium, .large])
        }
        .onAppear { refresh(); openCaptureRoute() }
        .onChange(of: tab) { _, _ in refresh() }
        .onChange(of: teamPath) { _, _ in refresh() }
        .onChange(of: todayPath) { _, _ in refresh() }
    }

    private func openCaptureRoute() {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "--screen"), args.indices.contains(i+1) else { return }
        let route = args[i+1]
        if route == "notebook" { tab = .notebook; return }
        if route == "team" { tab = .team; return }
        if route == "arrival" {
            tab = .team; teamPath = [.deliveries]
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.75) {
                arrivalDraft = trucks.last(where: { $0.arrived == nil })
            }
            return
        }
        if let page = Screen(rawValue: route) {
            tab = .team
            teamPath = page == .export ? [.rounds, .export] : [page]
        }
    }

    private var today: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 9) {
                    Label("PASSATION DU MATIN", systemImage: "arrow.left.arrow.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text("Ce qui a changé")
                        .font(.title2.weight(.semibold))
                }
                .padding(.vertical, 4)
                .accessibilityElement(children: .combine)
            } header: {
                Text(fixture ? "Halle Démo · lundi 7 décembre" : Date.now.formatted(date: .complete, time: .omitted))
            }
            Section("À reprendre") {
                if fixture {
                    destinationRow(.rounds, "Vérifier la ronde Surgelés", "Samir · Avant 14 h", "checklist")
                    destinationRow(.planning, "Couvrir le BOF", "Remplacement à prévoir", "person.badge.clock")
                } else {
                    let today = Date.now.formatted(.dateTime.day(.twoDigits).month(.twoDigits).year().locale(Locale(identifier: "fr_FR")))
                    let cover = todaysPlanning.filter { $0.status == "À couvrir" && $0.day == today }
                    ForEach(cover) { shift in
                        destinationRow(.planning, "Créneau à couvrir", "\(shift.name) · \(shift.start)–\(shift.end)", "person.badge.clock")
                    }
                    if cover.isEmpty { Text("Aucun créneau à couvrir aujourd’hui.").foregroundStyle(.secondary) }
                }
            }
            Section("Livraisons") {
                if trucks.isEmpty { Text("Aucune livraison enregistrée.").foregroundStyle(.secondary) }
                ForEach(trucks.filter { fixture || Calendar.current.isDateInToday($0.expected) }) { truck in
                    NavigationLink(value: Screen.deliveries) { truckRow(truck) }
                }
            }
            Section("Prochain événement") {
                if fixture {
                    destinationRow(.events, "Installation du meuble festif", "24 décembre · 7 h · Entrée de la halle", "calendar")
                } else if let event = todaysAgenda.filter({ $0.date >= .now }).min(by: { $0.date < $1.date }) {
                    destinationRow(.events, event.title, event.date.formatted(date: .abbreviated, time: .shortened), "calendar")
                } else { Text("Aucun événement à venir.").foregroundStyle(.secondary) }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Aujourd’hui")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Activité", systemImage: "bell") { showActivity = true }
            }
        }
    }

    private var team: some View {
        List {
            Section {
                line(fixture ? "Halle Démo" : "Espace équipe", fixture ? "Équipe privée · Accès sur invitation" : "Données sur cet iPhone · Partage non activé", "lock.shield")
            }
            Section("Coordination") {
                destinationRow(.planning, "Planning", "Affectations et changements", "calendar")
                destinationRow(.dates, "Dates clés", "Échéances et responsables", "clock")
                destinationRow(.events, "Événements", "Agenda de la halle", "calendar.badge.clock")
            }
            Section("Terrain") {
                destinationRow(.rounds, "Rondes terrain", "Contrôles, nettoyage et vérifications", "checklist")
                destinationRow(.deliveries, "Livraisons", "Camions attendus et arrivées confirmées", "truck.box")
            }
        }
        .navigationTitle("Équipe")
    }

    private var fixture: Bool {
        ProcessInfo.processInfo.arguments.contains("--screen")
    }
    private var notebook: some View { PersonalNotebook(fixture: fixture) }

    @ViewBuilder private func destination(_ screen: Screen) -> some View {
        switch screen {
        case .team: team
        case .planning: planning
        case .deliveries: deliveries
        case .rounds: rounds
        case .export: export
        case .dates: dates
        case .events: events
        case .notebook: notebook
        }
    }

    private var planning: some View { PlanningEditor(fixture: fixture) }

    private var deliveries: some View {
        List {
            Section("En attente") {
                ForEach(trucks.filter { $0.arrived == nil }) { truck in
                    Button {
                        arrivalDraft = truck
                    } label: {
                        truckRow(truck)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("truck-arrival-\(truck.label)")
                }
                if localReadFailed {
                    Text("Les livraisons ne sont pas disponibles.").foregroundStyle(.secondary)
                } else if trucks.isEmpty {
                    Text("Aucun camion enregistré.").foregroundStyle(.secondary)
                } else if trucks.allSatisfy({ $0.arrived != nil }) {
                    Text("Toutes les arrivées sont confirmées.").foregroundStyle(.secondary)
                }
            }
            Section("Arrivées confirmées") {
                ForEach(trucks.filter { $0.arrived != nil }) { truckRow($0) }
                if let deliveryFailure { Text(deliveryFailure).foregroundStyle(.red) }
            }
        }
        .navigationTitle("Livraisons")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Ajouter un camion", systemImage: "plus") { addTruck = true }
                    .disabled(localReadFailed)
            }
        }
        .sheet(isPresented: $addTruck) {
            NewTruckSheet { newTruck in
                guard !trucks.contains(where: {
                    $0.label.caseInsensitiveCompare(newTruck.label) == .orderedSame && Calendar.current.isDate($0.expected, inSameDayAs: newTruck.expected)
                }) else { return false }
                return saveTrucks(trucks + [newTruck])
            }
        }
    }

    private var rounds: some View { RoundsScreen(fixture: fixture) }
    private var export: some View { ReportScreen(rows: fixture ? RoundsScreen.example : []) }
    private var dates: some View { AgendaScreen(isEvent: false, fixture: fixture) }
    private var events: some View { AgendaScreen(isEvent: true, fixture: fixture) }

    private func truckRow(_ truck: Truck) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: truck.arrived == nil ? "truck.box" : "checkmark.circle.fill")
                .foregroundStyle(truck.arrived == nil ? carnetAccent : Color.green)
                .frame(width: 23)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(truck.label).font(.body.weight(.medium))
                if let time = truck.arrived {
                    Text("Arrivé à \(time.formatted(date: .omitted, time: .shortened))").font(.subheadline)
                } else {
                    Text("Attendu · \(truck.expected.formatted(date: .omitted, time: .shortened))").font(.subheadline)
                }
                if !truck.departments.isEmpty {
                    Text(truck.departments.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                }
                if let stamp = truck.confirmed {
                    Text("Validé par \(truck.confirmedBy ?? "—") à \(stamp.formatted(date: .omitted, time: .shortened))")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }.padding(.vertical, 3)
    }

    private func destinationRow(_ screen: Screen, _ title: String, _ detail: String, _ icon: String) -> some View {
        NavigationLink(value: screen) { line(title, detail, icon) }
    }
    private func line(_ title: String, _ detail: String, _ icon: String) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.body.weight(.medium))
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
            }
        } icon: {
            Image(systemName: icon).foregroundStyle(carnetAccent).accessibilityHidden(true)
        }
        .padding(.vertical, 4)
    }
}

struct ArrivalSheet: View {
    @Environment(\.dismiss) private var dismiss
    var truck: Truck
    var editingFixture: Bool
    var profile: String
    var confirm: (Date, [String], String) -> Bool
    @State private var arrival = Date.now
    @State private var author = ""
    @State private var error = false
    @State private var departments: Set<String> = []
    private let choices = ["BOF", "Charcuterie", "Marée", "Surgelés"]

    var body: some View {
        NavigationStack {
            Form {
                Section("Camion") {
                    LabeledContent("Libellé", value: truck.label)
                    DatePicker("Arrivé le", selection: $arrival)
                    TextField("Validé par", text: $author)
                }
                Section("Rayons concernés") {
                    ForEach(choices, id: \.self) { item in
                        Button {
                            if !departments.insert(item).inserted { departments.remove(item) }
                        } label: {
                            HStack {
                                Text(item).foregroundStyle(.primary)
                                Spacer()
                                if departments.contains(item) {
                                    Image(systemName: "checkmark").foregroundStyle(.tint)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(departments.contains(item) ? .isSelected : [])
                        .accessibilityIdentifier("arrival-department-\(item)")
                    }
                }
                if error { Text("Enregistrement impossible.").foregroundStyle(.red) }
                Section {
                    Text("L’heure d’arrivée et l’heure de validation sont enregistrées séparément.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Confirmer l’arrivée")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Valider") {
                        if confirm(arrival, choices.filter { departments.contains($0) }, author.trimmingCharacters(in: .whitespaces)) { dismiss() } else { error = true }
                    }
                    .disabled(departments.isEmpty || author.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .onAppear { departments = Set(truck.departments); author = editingFixture ? "Sarah" : profile; arrival = editingFixture ? demoTime(8, 12) : .now }
    }
}


private struct NewTruckSheet: View {
    @Environment(\.dismiss) private var dismiss
    var save: (Truck) -> Bool
    @State private var label = ""
    @State private var expected = Date.now
    @State private var error = false
    var body: some View {
        NavigationStack {
            Form {
                TextField("Libellé, ex. C1", text: $label)
                DatePicker("Attendu le", selection: $expected)
                if error { Text("Ce libellé existe déjà ce jour-là ou l’enregistrement a échoué.").foregroundStyle(.red) }
            }
            .navigationTitle("Camion attendu")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Ajouter") {
                        if save(Truck(label: label.trimmingCharacters(in: .whitespacesAndNewlines), departments: [], expected: expected)) { dismiss() } else { error = true }
                    }.disabled(label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}
