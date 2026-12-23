import SwiftUI
import UIKit

enum Screen: String, Hashable {
    case team, planning, deliveries, rounds, export, dates, events, notebook, meetings, newMeeting, newShift, scanPlanning
}
enum WorkTab: Hashable { case today, team, notebook }

private enum QuickCreate: String, Identifiable {
    case meeting, delivery, round, deadline, event, task, note
    var id: String { rawValue }
}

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
        ? UIColor(red: 0.78, green: 0.66, blue: 0.89, alpha: 1)
        : UIColor(red: 0.44, green: 0.31, blue: 0.53, alpha: 1)
})

// Gentle, adaptive color and a small native illustration, shared by the entry screens.
// The illustration never receives focus or takes space away from an operational action.
enum HomeTheme {
    static let accent = carnetAccent
    static let badge = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.34, green: 0.23, blue: 0.43, alpha: 1)
            : UIColor(red: 0.44, green: 0.31, blue: 0.53, alpha: 1)
    })
    static let card = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.17, green: 0.13, blue: 0.22, alpha: 1)
            : UIColor(red: 0.93, green: 0.90, blue: 0.96, alpha: 1)
    })
    static let detail = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.23, green: 0.19, blue: 0.29, alpha: 1)
            : UIColor(red: 0.97, green: 0.95, blue: 0.98, alpha: 1)
    })
}

struct HomeIllustration: View {
    let symbol: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var entered = false

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            Circle()
                .fill(carnetAccent.opacity(0.12))
                .overlay {
                    Circle().strokeBorder(carnetAccent.opacity(0.14), lineWidth: 1)
                }
                .frame(width: 56, height: 56)
            Image(systemName: symbol)
                .font(.system(size: 25, weight: .medium))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(carnetAccent)
                .frame(width: 56, height: 56)
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 19, weight: .semibold))
                .symbolRenderingMode(.palette)
                .foregroundStyle(.white, HomeTheme.badge)
                .padding(3)
                .background(HomeTheme.card, in: Circle())
                .offset(x: 2, y: 1)
        }
        .frame(width: 60, height: 60)
        .scaleEffect(reduceMotion || entered ? 1 : 0.90)
        .opacity(reduceMotion || entered ? 1 : 0.70)
        .onAppear {
            guard !entered else { return }
            if reduceMotion { entered = true }
            else { withAnimation(.spring(response: 0.38, dampingFraction: 0.78)) { entered = true } }
        }
        .accessibilityHidden(true)
    }
}

struct HomeQuickAddLabel: View {
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "plus.circle.fill")
                .font(.title2)
                .accessibilityHidden(true)
            Text("Ajouter une information").font(.headline)
            Spacer(minLength: 4)
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
        }
        .foregroundStyle(HomeTheme.accent)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

@main
struct CarnetApp: App {
    @UIApplicationDelegateAdaptor(ShiftBriefAppDelegate.self) private var appDelegate
    @StateObject private var group = TeamCloud.shared
    var body: some Scene {
        WindowGroup { ShiftBriefLaunch().environmentObject(group).tint(carnetAccent).environment(\.locale, Locale(identifier: "fr_FR")) }
    }
}

/// Plays once per window launch, over the live home screen. Never waits for network or storage.
private struct ShiftBriefLaunch: View {
    @EnvironmentObject private var group: TeamCloud
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @State private var entered = false
    @State private var revealingHome = false
    @State private var finished = false

    var body: some View {
        Group {
            if let ref = group.active { TeamWorkbench(reference: ref).id(ref.id) }
            else { Workbench() }
        }
            .overlay {
                if !finished && !reduceMotion {
                    launchArtwork
                        .opacity(revealingHome ? 0 : 1)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .task {
                guard !finished else { return }
                guard !reduceMotion else { finished = true; return }
                do {
                    try await Task.sleep(for: .milliseconds(55))
                    withAnimation(.easeOut(duration: 0.26)) { entered = true }
                    try await Task.sleep(for: .milliseconds(350))
                    withAnimation(.easeInOut(duration: 0.28)) { revealingHome = true }
                    try await Task.sleep(for: .milliseconds(295))
                    finished = true
                } catch {
                    // Ignore cancellation when the window is removed.
                }
            }
    }

    private var launchArtwork: some View {
        ZStack {
            // Use the system grouped background in both appearances.
            Color(uiColor: .systemGroupedBackground)
                .ignoresSafeArea()

            VStack(spacing: 16) {
                ZStack {
                    RoundedRectangle(cornerRadius: 25, style: .continuous)
                        .fill(Color(red: 0.34, green: 0.23, blue: 0.43))
                    RoundedRectangle(cornerRadius: 25, style: .continuous)
                        .strokeBorder(.white.opacity(0.13), lineWidth: 1)
                    Text(verbatim: "SB")
                        .font(.system(size: 36, weight: .semibold))
                        .tracking(-1.5)
                        .foregroundStyle(Color(red: 0.97, green: 0.94, blue: 0.99))
                }
                .frame(width: 92, height: 92)
                .shadow(color: .black.opacity(colorScheme == .dark ? 0.28 : 0.13),
                        radius: 16, x: 0, y: 7)
                .scaleEffect(revealingHome ? 1.05 : (entered ? 1 : 0.9))
                .opacity(entered ? 1 : 0.7)

                Text(verbatim: "ShiftBrief")
                    .font(.title2.weight(.semibold))
                    .tracking(-0.4)
                    .foregroundStyle(.primary)
                    .offset(y: entered ? 0 : 5)
                    .opacity(entered ? 1 : 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct Workbench: View {
    @EnvironmentObject private var group: TeamCloud
    @State private var showTeamSetup = false
    @State private var tab: WorkTab = .today
    @State private var teamPath: [Screen] = []
    @State private var todayPath: [Screen] = []
    @State private var showActivity = false
    @State private var editDelivery = false
    @State private var addTruck = false
    @State private var trucks: [Truck] = []
    @State private var selectedTruck: UUID?
    @State private var deliveryFailure: String?
    @State private var localReadFailed = false
    @AppStorage("managerDisplayName") private var displayName = ""
    @State private var todaysAgenda: [AgendaEntry] = []
    @State private var todaysPlanning: [ShiftLine] = []
    @State private var updates: [String] = []
    @State private var meetingActions: [MeetingPoint] = []
    @State private var meetingDates: [MeetingPoint] = []
    @State private var deadlines: [AgendaEntry] = []
    @State private var openRounds: [RoundRow] = []
    @State private var personalTasks: [NotebookEntry] = []
    @State private var quickCreate: QuickCreate?
    @State private var quickFailure: String?
    @State private var readWarning = false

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
        readWarning = false
        do {
            todaysAgenda = try CarnetDisk.load([AgendaEntry].self, "events") ?? []
            deadlines = try CarnetDisk.load([AgendaEntry].self, "deadlines") ?? []
            openRounds = (try CarnetDisk.load([RoundRow].self, "rounds") ?? []).filter { $0.checkedAt == nil || $0.status != "Conforme" }
            let meetings = try CarnetDisk.load([MeetingReport].self, "meetings") ?? []
            meetingActions = MeetingReport.published(meetings, kinds: [.action]).filter { !$0.done }
            meetingDates = MeetingReport.published(meetings, kinds: [.deadline, .event]).filter { !$0.done }
            personalTasks = (try CarnetDisk.load([NotebookEntry].self, "notebook") ?? [])
                .filter { $0.kind == .task && !$0.done && $0.period == "Aujourd’hui" }
            let planning = try CarnetDisk.load(PlanningEditor.PlanningFile.self, "planning")
            todaysPlanning = planning?.shifts ?? []
            updates = planning?.history ?? []
        } catch { readWarning = true }
    }

    private func saveTrucks(_ next: [Truck]) -> Bool {
        guard !localReadFailed else { return false }
        do {
            if !fixture { try CarnetDisk.save(next, "trucks") }
            trucks = next; return true
        } catch { deliveryFailure = "Enregistrement impossible."; return false }
    }

    private func saveEntry<T: Codable & Identifiable>(_ value: T, to key: String) -> Bool {
        guard !fixture else { return true }
        do {
            _ = try CarnetDisk.upsert(value, key)
            refresh()
            return true
        } catch {
            return false
        }
    }

    private func finishMeetingAction(_ point: MeetingPoint) {
        do {
            var reports = try CarnetDisk.load([MeetingReport].self, "meetings") ?? []
            guard let reportIndex = reports.firstIndex(where: { $0.points.contains { $0.id == point.id } }),
                  let pointIndex = reports[reportIndex].points.firstIndex(where: { $0.id == point.id && $0.approved }) else { return }
            reports[reportIndex].points[pointIndex].done = true
            try CarnetDisk.save(reports, "meetings")
            refresh()
        } catch { quickFailure = "La mise à jour n’a pas été enregistrée." }
    }

    @ViewBuilder private var quickActions: some View {
        Section("Travail · sur cet iPhone") {
            Button("Compte rendu / CODIR", systemImage: "text.document") { quickCreate = .meeting }
            Button("Livraison attendue", systemImage: "truck.box") { quickCreate = .delivery }
            Button("Ronde terrain", systemImage: "checklist") { quickCreate = .round }
            Button("Date clé", systemImage: "calendar.badge.clock") { quickCreate = .deadline }
            Button("Événement", systemImage: "calendar.badge.plus") { quickCreate = .event }
            Button("Créneau de planning", systemImage: "person.badge.clock") { todayPath.append(.newShift) }
            Button("Scanner un planning", systemImage: "doc.viewfinder") { todayPath.append(.scanPlanning) }
        }
        Section("Sur cet iPhone") {
            Button("Tâche personnelle", systemImage: "checkmark.circle") { quickCreate = .task }
            Button("Note rapide", systemImage: "note.text") { quickCreate = .note }
        }
    }

    @ViewBuilder private func quickEditor(_ item: QuickCreate) -> some View {
        switch item {
        case .meeting:
            MeetingEditor(report: MeetingReport()) { saveEntry($0, to: "meetings") }
        case .delivery:
            NewTruckSheet { truck in
                guard !localReadFailed, !trucks.contains(where: {
                    $0.label.caseInsensitiveCompare(truck.label) == .orderedSame &&
                    Calendar.current.isDate($0.expected, inSameDayAs: truck.expected)
                }) else { return false }
                return saveTrucks(trucks + [truck])
            }
        case .round:
            RoundEdit(draft: RoundRow(), profile: displayName) { saveEntry($0, to: "rounds") }
        case .deadline:
            AgendaEdit(draft: AgendaEntry(), isEvent: false) { saveEntry($0, to: "deadlines") }
        case .event:
            AgendaEdit(draft: AgendaEntry(), isEvent: true) { saveEntry($0, to: "events") }
        case .task, .note:
            NotebookEdit(draft: NotebookEntry(kind: item == .task ? .task : .note)) {
                saveEntry($0, to: "notebook")
            }
        }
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
        .sheet(isPresented: $showTeamSetup) { TeamSetup() }
        .sheet(item: $quickCreate, onDismiss: refresh, content: quickEditor)
        .alert("Enregistrement", isPresented: Binding(get: { quickFailure != nil }, set: { if !$0 { quickFailure = nil } })) {
            Button("OK") { quickFailure = nil }
        } message: { Text(quickFailure ?? "") }
        .sheet(isPresented: $editDelivery) {
            if let id = selectedTruck, let truck = trucks.first(where: { $0.id == id }) {
                ArrivalSheet(truck: truck, editingFixture: fixture, profile: displayName) { time, departments, author in
                    guard let index = trucks.firstIndex(where: { $0.id == id }) else { return false }
                    var next = trucks
                    next[index].arrived = time
                    next[index].confirmed = .now
                    next[index].confirmedBy = author
                    next[index].departments = departments
                    return saveTrucks(next)
                }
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
            tab = .team; teamPath = [.deliveries]; selectedTruck = trucks.last?.id
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.75) { editDelivery = true }
            return
        }
        if let page = Screen(rawValue: route) {
            tab = .team
            teamPath = page == .export ? [.rounds, .export] : [page]
        }
    }

    private var today: some View {
        let calendar = Calendar.current
        let now = Date.now
        let todayDate = now.formatted(.dateTime.day(.twoDigits).month(.twoDigits).year().locale(Locale(identifier: "fr_FR")))
        let cover = todaysPlanning.filter { $0.status == "À couvrir" && $0.day == todayDate }
        let todayTrucks = trucks.filter { fixture || calendar.isDateInToday($0.expected) }
        let waiting = todayTrucks.filter { $0.arrived == nil }
        return List {
            Section {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .center, spacing: 10) {
                        VStack(alignment: .leading, spacing: 6) {
                            if !fixture {
                                Label("Sur cet iPhone · non partagé", systemImage: "lock")
                                    .font(.caption.weight(.medium)).foregroundStyle(.secondary)
                                    .accessibilityIdentifier("today.localMode")
                            }
                            Text(now.formatted(.dateTime.weekday(.wide).day().month(.wide).year().locale(Locale(identifier: "fr_FR"))))
                                .font(.subheadline.weight(.medium)).foregroundStyle(.primary)
                        }
                        Spacer(minLength: 0)
                        HomeIllustration(symbol: "calendar.badge.clock")
                    }
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 12) {
                            summaryMetric("À reprendre", value: cover.count + meetingActions.count + openRounds.count + personalTasks.count, icon: "checklist")
                            summaryMetric("Camions attendus", value: waiting.count, icon: "truck.box")
                        }
                        VStack(alignment: .leading, spacing: 8) {
                            summaryMetric("À reprendre", value: cover.count + meetingActions.count + openRounds.count + personalTasks.count, icon: "checklist")
                            summaryMetric("Camions attendus", value: waiting.count, icon: "truck.box")
                        }
                    }
                }
                .padding(.vertical, 6)
                .listRowBackground(HomeTheme.card)
                Menu {
                    quickActions
                } label: {
                    HomeQuickAddLabel()
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("today.quickAdd")
                if !fixture {
                    Button { showTeamSetup = true } label: {
                        Label("Créer ou rejoindre une équipe", systemImage: "person.2.badge.plus")
                            .font(.subheadline.weight(.medium))
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityIdentifier("today.joinTeam")
                }
            }
            Section("Actions rapides") {
                Button { quickCreate = .meeting } label: {
                    line("Compte rendu / CODIR", "Importer, relire et valider les suites", "text.document")
                }
                destinationRow(.planning, "Planning et relève", "Scanner ou modifier les créneaux", "calendar")
                if readWarning { Label("Certaines données n’ont pas pu être lues.", systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
            }
            Section("À reprendre") {
                if fixture {
                    destinationRow(.rounds, "Vérifier la ronde Surgelés", "Samir · Avant 14 h", "checklist")
                    destinationRow(.planning, "Couvrir le BOF", "Remplacement à prévoir", "person.badge.clock")
                } else {
                    ForEach(cover) { shift in
                        destinationRow(.planning, "Créneau à couvrir", "\(shift.name) · \(shift.start)–\(shift.end)", "person.badge.clock")
                    }
                    if cover.isEmpty && meetingActions.isEmpty && openRounds.isEmpty {
                        Text(personalTasks.isEmpty ? "Aucune action à reprendre." : "Aucune action d’équipe à reprendre.").foregroundStyle(.secondary)
                    }
                }
                ForEach(Array(openRounds.prefix(3))) { row in
                    destinationRow(.rounds, row.action, [row.area, row.location, row.status].filter { !$0.isEmpty }.joined(separator: " · "), "checklist")
                }
                ForEach(meetingActions) { point in
                    NavigationLink(value: Screen.meetings) { MeetingPointRow(point: point) }
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button("Terminée", systemImage: "checkmark") { finishMeetingAction(point) }.tint(.green)
                        }
                }
            }
            Section("Livraisons du jour") {
                if todayTrucks.isEmpty { Text("Aucune livraison prévue aujourd’hui.").foregroundStyle(.secondary) }
                ForEach(todayTrucks) { truck in
                    if truck.arrived == nil {
                        Button { selectedTruck = truck.id; editDelivery = true } label: { truckRow(truck) }
                            .buttonStyle(.plain)
                            .accessibilityHint("Confirmer directement l’arrivée")
                    } else { truckRow(truck) }
                }
                if let deliveryFailure { Text(deliveryFailure).foregroundStyle(.red) }
                Button("Ajouter un camion", systemImage: "plus") { quickCreate = .delivery }
            }
            Section("Dates et événements") {
                let agenda = (todaysAgenda + deadlines).filter { $0.date >= calendar.startOfDay(for: now) }.sorted { $0.date < $1.date }
                let points = meetingDates.filter { ($0.date ?? .distantPast) >= calendar.startOfDay(for: now) }
                    .sorted { ($0.date ?? .distantFuture) < ($1.date ?? .distantFuture) }
                ForEach(Array(agenda.prefix(3))) { entry in
                    destinationRow(deadlines.contains(where: { $0.id == entry.id }) ? .dates : .events,
                                   entry.title, entry.date.formatted(date: .abbreviated, time: .shortened), "calendar")
                }
                ForEach(Array(points.prefix(3))) { point in
                    NavigationLink(value: point.kind == .deadline ? Screen.dates : Screen.events) { MeetingPointRow(point: point) }
                }
                if agenda.isEmpty && points.isEmpty { Text("Aucune date à venir.").foregroundStyle(.secondary) }
            }
            Section("Mon carnet · privé") {
                ForEach(personalTasks) { task in
                    HStack {
                        Button {
                            var updated = task; updated.done = true
                            _ = saveEntry(updated, to: "notebook")
                        } label: { Image(systemName: "circle") }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Terminer la tâche personnelle")
                        Text(task.title)
                    }
                }
                Button("Nouvelle tâche personnelle", systemImage: "plus") { quickCreate = .task }
                Button("Note rapide", systemImage: "note.text") { quickCreate = .note }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Aujourd’hui")
        .onAppear(perform: refresh)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Activité", systemImage: "bell") { showActivity = true }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu { quickActions } label: { Label("Ajouter", systemImage: "plus") }
                    .accessibilityIdentifier("today.addMenu")
            }
        }
    }

    private func summaryMetric(_ title: String, value: Int, icon: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Label(title, systemImage: icon).font(.caption.weight(.medium)).foregroundStyle(.secondary)
            Text(value.formatted()).font(.title2.weight(.semibold)).monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(HomeTheme.detail, in: RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .combine)
    }

    private var team: some View {
        List {
            Section {
                line(fixture ? "Halle Démo" : "Espace équipe", fixture ? "Équipe privée · Accès sur invitation" : "Données sur cet iPhone · Partage non activé", "lock.shield")
                if !fixture { Button("Créer ou rejoindre une équipe", systemImage: "person.2.badge.plus") { showTeamSetup = true } }
            }
            Section("Coordination") {
                NavigationLink { ManagerGuideView() } label: { Label("Guide du manager", systemImage: "book") }
                destinationRow(.planning, "Planning", "Affectations et changements", "calendar")
                destinationRow(.dates, "Dates clés", "Échéances et responsables", "clock")
                destinationRow(.events, "Événements", "Agenda de la halle", "calendar.badge.clock")
                destinationRow(.meetings, "Réunions", "Comptes rendus et décisions", "text.document")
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
        case .meetings: MeetingsView(fixture: fixture)
        case .newMeeting: MeetingsView(fixture: fixture, openComposer: true)
        case .newShift: PlanningEditor(fixture: fixture, openComposer: true)
        case .scanPlanning: PlanningEditor(fixture: fixture, openScanner: true)
        }
    }

    private var planning: some View { PlanningEditor(fixture: fixture) }

    private var deliveries: some View {
        List {
            Section("En attente") {
                ForEach(trucks.filter { $0.arrived == nil }) { truck in
                    Button {
                        selectedTruck = truck.id
                        editDelivery = true
                    } label: { truckRow(truck) }
                    .buttonStyle(.plain)
                }
                if trucks.allSatisfy({ $0.arrived != nil }) {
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
    var confirm: (Date, [String], String) async -> Bool
    @State private var saving = false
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
                        Toggle(item, isOn: Binding(get: { departments.contains(item) }, set: { on in
                            if on { departments.insert(item) } else { departments.remove(item) }
                        }))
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
                        guard !saving else { return }; saving = true
                        Task { @MainActor in
                            defer { saving = false }
                            if await confirm(arrival, choices.filter { departments.contains($0) }, author.trimmingCharacters(in: .whitespaces)) { dismiss() } else { error = true }
                        }
                    }
                    .disabled(saving || departments.isEmpty || author.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .onAppear { departments = Set(truck.departments); author = editingFixture ? "Sarah" : profile; arrival = editingFixture ? demoTime(8, 12) : .now }
    }
}


struct NewTruckSheet: View {
    @Environment(\.dismiss) private var dismiss
    var save: (Truck) async -> Bool
    @State private var saving = false
    @State private var truckID = UUID()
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
                        guard !saving else { return }; saving = true
                        let truck = Truck(id: truckID, label: label.trimmingCharacters(in: .whitespacesAndNewlines), departments: [], expected: expected)
                        Task { @MainActor in
                            defer { saving = false }
                            if await save(truck) { dismiss() } else { error = true }
                        }
                    }.disabled(saving || label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}
