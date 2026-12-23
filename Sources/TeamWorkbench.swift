import SwiftUI
import PhotosUI
import UIKit

private struct SharePresentation: Identifiable {
    let share: CKShare
    var id: String { share.recordID.recordName }
}
import CloudKit

struct TeamSetup: View {
    @EnvironmentObject private var cloud: TeamCloud
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(alignment: .center, spacing: 10) {
                        VStack(alignment: .leading, spacing: 6) {
                            Label("Espaces privés", systemImage: "lock.shield").font(.headline)
                            Text("Chaque invitation donne accès à un seul espace. Votre carnet reste sur cet iPhone.").font(.footnote).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                        HomeIllustration(symbol: "person.2.fill")
                    }
                    .listRowBackground(HomeTheme.card)
                }
                Section {
                    NavigationLink {
                        TeamCreateForm(onCreated: { dismiss() })
                    } label: {
                        Label("Créer une équipe", systemImage: "plus.circle.fill")
                            .font(.headline)
                            .foregroundStyle(HomeTheme.accent)
                            .frame(minHeight: 44)
                    }
                    .accessibilityIdentifier("spaces.create")
                    .disabled(cloud.busy)
                    NavigationLink {
                        TeamJoinInstructions()
                    } label: {
                        Label("Rejoindre une équipe", systemImage: "link")
                            .font(.headline)
                            .foregroundStyle(HomeTheme.accent)
                            .frame(minHeight: 44)
                    }
                    .accessibilityIdentifier("spaces.join")
                    .disabled(cloud.busy)
                }
                Section("Mes espaces") {
                    Button("Sur cet iPhone", systemImage: "iphone") { cloud.activate(nil); dismiss() }
                    ForEach(cloud.known) { ref in
                        Button {
                            cloud.activate(ref); dismiss()
                        } label: {
                            Label(ref.title ?? (ref.owned ? "Mon groupe" : "Groupe invité"), systemImage: "person.2")
                        }.disabled(cloud.busy)
                    }
                    Button("Retrouver mes invitations iCloud", systemImage: "arrow.clockwise") {
                        Task { await cloud.discover() }
                    }.disabled(cloud.busy)
                }
                if cloud.busy { ProgressView("Connexion iCloud…") }
                if let error = cloud.error { Text(error).font(.footnote).foregroundStyle(.red) }
            }
            .navigationTitle("Vos espaces")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fermer") { dismiss() } } }
        }
        .interactiveDismissDisabled(cloud.busy)
    }
}

/// A dedicated screen avoids moving the invitation action while the manager fills a form.
private struct TeamCreateForm: View {
    @EnvironmentObject private var cloud: TeamCloud
    @State private var name = ""
    @State private var kind = "Équipe métier"
    @State private var consent = false
    let onCreated: () -> Void
    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var title: String { kind + " · " + trimmedName }
    private var canCreate: Bool { !cloud.busy && consent && !trimmedName.isEmpty && title.count <= 80 }

    var body: some View {
        Form {
            Section("Votre espace") {
                Picker("Type", selection: $kind) {
                    ForEach(["Équipe métier", "CODIR élargi", "Collaboration"], id: \.self) { Text($0) }
                }
                TextField("Nom de l’espace", text: $name)
                    .textContentType(.organizationName)
                if title.count > 80 { Text("Le nom est trop long.").font(.footnote).foregroundStyle(.red) }
            }
            Section {
                Toggle("Je confirme un usage autorisé et sans données confidentielles", isOn: $consent)
                Button("Créer le groupe privé", systemImage: "person.2.badge.plus") {
                    guard canCreate else { return }
                    let previousID = cloud.active?.id
                    Task {
                        await cloud.create(title)
                        if cloud.ready && cloud.error == nil && cloud.active?.id != previousID { onCreated() }
                    }
                }
                .accessibilityIdentifier("spaces.submitCreate")
                .disabled(!canCreate)
            } footer: {
                Text("Le groupe est privé. Vous pourrez ensuite inviter les managers autorisés.")
            }
            if cloud.busy { ProgressView("Connexion iCloud…") }
            if let error = cloud.error { Text(error).font(.footnote).foregroundStyle(.red) }
        }
        .navigationTitle("Créer une équipe")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(cloud.busy)
    }
}

private struct TeamJoinInstructions: View {
    @EnvironmentObject private var cloud: TeamCloud

    var body: some View {
        List {
            Section {
                Label("Invitation privée iCloud", systemImage: "link")
                    .font(.headline)
                    .foregroundStyle(HomeTheme.accent)
                Text("Pour rejoindre un groupe, ouvrez son invitation iCloud privée.")
                    .font(.subheadline)
                    .accessibilityIdentifier("spaces.joinHelp")
                Text("Après l’acceptation, votre espace apparaîtra dans Vos espaces.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            .listRowBackground(HomeTheme.card)
            Section {
                Button("Retrouver mes invitations iCloud", systemImage: "arrow.clockwise") {
                    Task { await cloud.discover() }
                }.disabled(cloud.busy)
                if cloud.busy { ProgressView("Connexion iCloud…") }
                if let error = cloud.error { Text(error).font(.footnote).foregroundStyle(.red) }
            }
        }
        .navigationTitle("Rejoindre une équipe")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(cloud.busy)
    }
}

private struct OperationRowData: Identifiable {
    let item: TeamItem
    let value: SharedOperation
    var id: String { item.id }
}
private enum TeamTab: Hashable { case today, team, notebook }
private enum TeamCompose: Identifiable {
    case operation(SharedOperation.Kind), delivery, meeting, shift, scan, round, deadline, event
    var id: String {
        switch self {
        case .operation(let type): return type.rawValue
        case .delivery: return "delivery"
        case .meeting: return "meeting"
        case .shift: return "shift"
        case .scan: return "scan"
        case .round: return "round"
        case .deadline: return "deadline"
        case .event: return "event"
        }
    }
}
private struct TeamSelection: Identifiable {
    let item: TeamItem
    var id: String { item.id }
}

struct TeamWorkbench: View {
    let reference: TeamReference
    @EnvironmentObject private var cloud: TeamCloud
    @Environment(\.scenePhase) private var phase
    @AppStorage("managerDisplayName") private var displayName = ""
    @State private var proposedName = ""
    #if DEBUG
    @State private var fixtureName = ""
    #endif
    @State private var tab: TeamTab = .today
    @State private var showSpaces = false
    @State private var draft: TeamCompose?
    @State private var selection: TeamSelection?
    @State private var share: SharePresentation?
    @State private var notes = false
    @State private var scan = false
    private var operations: [OperationRowData] {
        cloud.items.compactMap { item in item.value(SharedOperation.self).flatMap { item.kind == .operation ? OperationRowData(item: item, value: $0) : nil } }
            .sorted { $0.value.created > $1.value.created }
    }
    private var pending: [OperationRowData] {
        operations.filter { $0.value.kind.actionable && $0.value.status != .done }
            .sorted { lhs, rhs in
                let l = lhs.value.due ?? .distantFuture
                let r = rhs.value.due ?? .distantFuture
                return l == r ? lhs.value.created > rhs.value.created : l < r
            }
    }
    private var awaitingTrucks: [TeamItem] {
        cloud.items.filter { item in
            guard item.kind == .truck, let truck = item.value(Truck.self) else { return false }
            return truck.arrived == nil && truck.expected < (Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: .now)) ?? .distantFuture)
        }.sorted { ($0.value(Truck.self)?.expected ?? .distantFuture) < ($1.value(Truck.self)?.expected ?? .distantFuture) }
    }
    private var isDemo: Bool {
        #if DEBUG
        return ProcessInfo.processInfo.arguments.contains("--collaboration-fixture")
        #else
        return false
        #endif
    }
    private var newManagerFixture: Bool {
        #if DEBUG
        return isDemo && ProcessInfo.processInfo.arguments.contains("--new-manager-fixture")
        #else
        return false
        #endif
    }
    private var effectiveName: String {
        #if DEBUG
        if newManagerFixture { return fixtureName }
        #endif
        return isDemo ? "Test Manager" : displayName
    }
    private var hasProfile: Bool { !effectiveName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private var canConfirmName: Bool {
        let name = proposedName.trimmingCharacters(in: .whitespacesAndNewlines)
        return !name.isEmpty && name.count <= 40 && MeetingReport.isOperationalText(name)
    }
    private func confirmName() {
        guard canConfirmName else { return }
        let name = proposedName.trimmingCharacters(in: .whitespacesAndNewlines)
        #if DEBUG
        if newManagerFixture { fixtureName = name; return }
        #endif
        displayName = name
    }
    var body: some View {
        TabView(selection: $tab) {
            Tab("Aujourd’hui", systemImage: "sun.max", value: .today) {
                NavigationStack { today }
            }
            Tab("Équipe", systemImage: "person.2", value: .team) {
                NavigationStack { team }
            }
            Tab("Mon carnet", systemImage: "book.closed", value: .notebook) {
                NavigationStack {
                    PersonalNotebook(fixture: false, shareNote: cloud.ready && cloud.writable ? { notes = true } : nil)
                }
            }
        }
        .task(id: reference.id) {
            while !Task.isCancelled {
                if phase == .active { await cloud.refresh() }
                try? await Task.sleep(for: .seconds(18))
            }
        }
        .onChange(of: phase) { _, value in
            if value == .active { Task { await cloud.refresh() } }
        }
        .onReceive(cloud.$invitation) { value in
            if let value { share = SharePresentation(share: value) }
        }
        .sheet(isPresented: $showSpaces) { TeamSetup() }
        .sheet(item: $share, onDismiss: { cloud.invitation = nil; Task { await cloud.refresh() } }) { value in
            TeamShareSheet(share: value.share, container: cloud.container, title: cloud.name) { error in
                cloud.error = error; share = nil; cloud.invitation = nil
            }
        }
        .sheet(item: $draft, content: composer)
        .sheet(item: $selection, content: editor)
        .sheet(isPresented: $notes) { SharePersonalNote(reference: reference) }
    }
    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(cloud.name).font(.headline)
            Label(cloud.ready ? (cloud.writable ? "Partage privé" : "Lecture seule") : "Connexion non vérifiée", systemImage: cloud.ready ? "lock.shield" : "icloud.slash")
                .font(.subheadline).foregroundStyle(.secondary)
            if let last = cloud.lastSync {
                Text("Actualisé " + last.formatted(.dateTime.hour().minute().locale(Locale(identifier: "fr_FR")))).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
    private var today: some View {
        List {
            Section {
                HStack(alignment: .center, spacing: 10) {
                    VStack(alignment: .leading, spacing: 5) {
                        header
                        if cloud.ready {
                            Text(Date.now.formatted(.dateTime.weekday(.wide).day().month(.wide).year().locale(Locale(identifier: "fr_FR"))))
                                .font(.caption.weight(.medium)).foregroundStyle(.primary)
                            Text(pending.isEmpty ? "Aucune action à traiter" : "\(pending.count) action\(pending.count == 1 ? "" : "s") à traiter")
                                .font(.headline)
                            if !awaitingTrucks.isEmpty {
                                Text("\(awaitingTrucks.count) camion\(awaitingTrucks.count == 1 ? "" : "s") attendu\(awaitingTrucks.count == 1 ? "" : "s")")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    Spacer(minLength: 0)
                    HomeIllustration(symbol: "checklist")
                }
                .listRowBackground(HomeTheme.card)
                if cloud.ready {
                    if cloud.writable && hasProfile {
                        Menu {
                            composeActions
                        } label: {
                            HomeQuickAddLabel()
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("team.today.quickAdd")
                    }
                }
            }
            if !cloud.ready {
                Section {
                    if cloud.busy { ProgressView() }
                    Text("Vos informations partagées apparaissent dès que la connexion iCloud est vérifiée.")
                        .font(.subheadline).foregroundStyle(.secondary)
                    if let error = cloud.error { Text(error).font(.footnote).foregroundStyle(.secondary) }
                    Button("Actualiser", systemImage: "arrow.clockwise") { Task { await cloud.refresh() } }
                    Button("Utiliser mon carnet privé", systemImage: "iphone") { cloud.activate(nil) }
                }
            } else {
                if cloud.writable && !hasProfile {
                    Section("Pour participer") {
                        TextField("Votre prénom", text: $proposedName)
                            .textContentType(.givenName)
                            .submitLabel(.done)
                            .onSubmit(confirmName)
                        Text("Il sera affiché avec les informations que vous partagez.")
                            .font(.caption).foregroundStyle(.secondary)
                        Button("Continuer") { confirmName() }
                            .disabled(!canConfirmName)
                            .accessibilityIdentifier("team.profile.confirm")
                    }
                }
                Section("À traiter") {
                    if pending.isEmpty && awaitingTrucks.isEmpty {
                        Label("Aucune action en attente", systemImage: "checkmark.circle")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(pending.prefix(3)) { pair in operationRow(pair.item, pair.value) }
                        ForEach(awaitingTrucks.prefix(2)) { truck in awaitingTruckRow(truck) }
                        if pending.count > 3 || awaitingTrucks.count > 2 {
                            NavigationLink {
                                List {
                                    ForEach(pending) { pair in operationRow(pair.item, pair.value) }
                                    ForEach(awaitingTrucks) { truck in awaitingTruckRow(truck) }
                                }
                                .navigationTitle("Actions à traiter")
                            } label: {
                                Label("Voir les \(pending.count + awaitingTrucks.count) actions", systemImage: "list.bullet")
                            }
                        }
                    }
                }
                Section("Passation") {
                    let handovers = operations.filter { $0.value.kind == .handover }
                    if handovers.isEmpty && (!cloud.writable || !hasProfile) { Text("Aucune passation partagée.").foregroundStyle(.secondary) }
                    ForEach(handovers.prefix(2)) { pair in operationRow(pair.item, pair.value) }
                    if cloud.writable && hasProfile {
                        Button("Faire une passation", systemImage: "arrow.left.arrow.right") { draft = .operation(.handover) }
                            .accessibilityIdentifier("team.today.handover")
                    }
                }
                Section("Informations récentes") {
                    let recent = operations.filter { [.message, .announcement].contains($0.value.kind) }
                    if recent.isEmpty { Text("Pas de nouvelle information.").foregroundStyle(.secondary) }
                    ForEach(recent.prefix(3)) { pair in operationRow(pair.item, pair.value) }
                }
            }
        }
        .navigationTitle("Aujourd’hui")
        .toolbar { toolbar }
        .refreshable { await cloud.refresh() }
    }
    private var team: some View {
        List {
            Section { header; Button("Inviter / gérer les accès", systemImage: "person.2.badge.plus") { Task { await cloud.manage() } }.disabled(!cloud.ready) }
            if cloud.ready {
                Section("Managers disponibles") {
                    NavigationLink { ServiceModeView(reference: reference) } label: { Label("Mode en service", systemImage: "bell.badge") }
                    let available = operations.filter { $0.value.isAvailable() }
                    if available.isEmpty { Text("Aucune disponibilité renseignée.").foregroundStyle(.secondary) }
                    ForEach(available) { pair in
                        Label(pair.value.author + " · " + pair.value.department, systemImage: "person.crop.circle.badge.checkmark")
                    }
                    if cloud.writable && hasProfile {
                        NavigationLink { ServiceModeView(reference: reference) } label: { Label("Signaler ma disponibilité", systemImage: "person.crop.circle.badge.plus") }
                    }
                }
                Section("Bilan collectif") {
                    let today = Calendar.current.startOfDay(for: .now)
                    let sevenDays = Calendar.current.date(byAdding:.day,value:-7,to:today) ?? today
                    let week = operations.filter {$0.value.created >= sevenDays && $0.value.kind.actionable}
                    let lastWeekStart = Calendar.current.date(byAdding:.day,value:-14,to:today) ?? today
                    let lastWeek = operations.filter {$0.value.created >= lastWeekStart && $0.value.created < sevenDays && $0.value.kind.actionable}
                    LabeledContent("Actions clôturées, 7 jours",value:String(week.filter{$0.value.status == .done}.count))
                    LabeledContent("7 jours précédents",value:String(lastWeek.filter{$0.value.status == .done}.count))
                    Text("Bilan des actions du groupe uniquement, pas de performance ni de classement individuel.").font(.footnote).foregroundStyle(.secondary)
                }
                Section("Coordination") {
                    NavigationLink { ManagerGuideView() } label: { Label("Guide du manager", systemImage: "book") }
                    ForEach(SharedOperation.Kind.allCases.filter { $0 != .availability }, id: \.self) { kind in
                        NavigationLink {
                            List {
                                ForEach(operations.filter { $0.value.kind == kind }) { pair in operationRow(pair.item, pair.value) }
                                if cloud.writable && hasProfile { Button("Ajouter", systemImage: "plus") { draft = .operation(kind) } }
                            }.navigationTitle(kind.rawValue)
                        } label: { Label(kind.rawValue, systemImage: kind.icon) }
                    }
                    NavigationLink { RitualSettings(reference: reference, profile: effectiveName) } label: { Label("Rituels récurrents", systemImage: "clock.badge.checkmark") }
                    NavigationLink { PrivateCatalogView(reference: reference) } label: { Label("Catalogue", systemImage: "barcode.viewfinder") }
                    ForEach(TeamKind.allCases.filter { $0 != .operation && $0 != .catalogue && $0 != .ritualTemplate }) { kind in
                        NavigationLink {
                            List {
                                ForEach(cloud.items.filter { $0.kind == kind }) { item in
                                    Button { selection = TeamSelection(item: item) } label: { Text(itemLabel(item)) }
                                }
                            }.navigationTitle(kind.title)
                        } label: { Label(kind.title, systemImage: kind.icon) }
                    }
                }
            }
            if let error = cloud.error { Text(error).font(.footnote).foregroundStyle(.red) }
        }
        .navigationTitle("Équipe")
        .toolbar { toolbar }
        .refreshable { await cloud.refresh() }
    }
    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button("Espaces", systemImage: "person.2") { showSpaces = true }.labelStyle(.iconOnly).accessibilityIdentifier("team.spaces")
        }
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                composeActions
            } label: { Label("Ajouter", systemImage: "plus") }
                .disabled(!cloud.ready || !cloud.writable || !hasProfile).accessibilityIdentifier("team.add")
        }
    }
    @ViewBuilder private var composeActions: some View {
        Button("Action / signalement", systemImage: "checkmark.circle") { draft = .operation(.action) }
        Button("Rituel", systemImage: "clock") { draft = .operation(.ritual) }
        Button("Passation", systemImage: "arrow.left.arrow.right") { draft = .operation(.handover) }
        Button("Information", systemImage: "megaphone") { draft = .operation(.announcement) }
        Button("Discussion", systemImage: "bubble.left") { draft = .operation(.message) }
        Button("Formation", systemImage: "graduationcap") { draft = .operation(.training) }
        Button("Campagne", systemImage: "calendar") { draft = .operation(.campaign) }
        Button("Camion", systemImage: "truck.box") { draft = .delivery }
        Button("Compte rendu", systemImage: "text.document") { draft = .meeting }
        Button("Importer le planning", systemImage: "document.viewfinder") { draft = .scan }
        Button("Créneau", systemImage: "calendar") { draft = .shift }
        Button("Ronde", systemImage: "checklist") { draft = .round }
        Button("Date clé", systemImage: "clock") { draft = .deadline }
        Button("Événement", systemImage: "calendar.badge.clock") { draft = .event }
    }
    private func awaitingTruckRow(_ item: TeamItem) -> some View {
        Button { selection = TeamSelection(item: item) } label: {
            if let truck = item.value(Truck.self) {
                Label {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Camion " + truck.label)
                        Text("Arrivée à confirmer · " + truck.expected.formatted(date: .abbreviated, time: .shortened))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                } icon: { Image(systemName: "truck.box") }
            }
        }
        .buttonStyle(.plain)
    }
    private func operationRow(_ item: TeamItem, _ value: SharedOperation) -> some View {
        Button { selection = TeamSelection(item: item) } label: {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: value.kind.icon).foregroundStyle(.tint).frame(width: 24)
                VStack(alignment: .leading, spacing: 4) {
                    Text(value.title).font(.body.weight(.medium))
                    Text([value.department, value.author, value.kind.actionable ? value.status.rawValue : ""].filter { !$0.isEmpty }.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                    if value.kind.actionable, let due = value.due {
                        Text((due < .now ? "En retard · " : "Échéance · ") + due.formatted(date: .abbreviated, time: .shortened))
                            .font(.caption).foregroundStyle(due < .now && value.status != .done ? Color.orange : Color.secondary)
                    }
                    if value.kind == .handover { Text("\(value.received) reçues · \(value.processed) traitées · \(value.remaining) à reprendre").font(.subheadline) }
                }
            }
        }.buttonStyle(.plain)
    }
    private func itemLabel(_ item: TeamItem) -> String {
        switch item.kind {
        case .truck: return item.value(Truck.self)?.label ?? "Camion"
        case .shift: let row = item.value(ShiftLine.self); return [row?.name, row?.day, row?.start, row?.end].compactMap { $0 }.joined(separator: " · ")
        case .meeting: return item.value(MeetingReport.self)?.title ?? "Compte rendu"
        case .round: return item.value(RoundRow.self)?.action ?? "Ronde"
        case .deadline, .event: return item.value(AgendaEntry.self)?.title ?? "Agenda"
        case .note: return item.value(NotebookEntry.self)?.title ?? "Note"
        case .operation: return item.value(SharedOperation.self)?.title ?? "Action"
        case .catalogue: return "Catalogue"
        case .ritualTemplate: return "Rituel"
        case .planningBatch: return item.value(SharedPlanningBatch.self)?.title ?? "Planning"
        }
    }
    @ViewBuilder private func composer(_ compose: TeamCompose) -> some View {
        switch compose {
        case .operation(let kind):
            SharedOperationEditor(value: SharedOperation(kind: kind, author: effectiveName), audience: cloud.name, writable: true, profile: effectiveName) {
                await cloud.save($0, kind: .operation, in: reference)
            }
        case .delivery:
            NewTruckSheet { await cloud.save($0, kind: .truck, in: reference) }
        case .meeting:
            MeetingEditor(report: MeetingReport()) { await cloud.save($0, kind: .meeting, in: reference) }
        case .scan:
            SharedPlanningImport(reference: reference, profile: effectiveName)
        case .shift:
            ShiftReviewScreen(review: ScanReview(shifts: [ShiftLine()]), commitLabel: "Partager le créneau") { rows in
                guard rows.count == 1, let row = rows.first else { return false }
                return await cloud.save(row, kind: .shift, in: reference)
            }
        case .round:
            RoundEdit(draft: RoundRow(), profile: effectiveName) { await cloud.save($0, kind: .round, in: reference) }
        case .deadline, .event:
            let isEvent = compose.id == "event"
            AgendaEdit(draft: AgendaEntry(), isEvent: isEvent) { await cloud.save($0, kind: isEvent ? .event : .deadline, in: reference) }
        }
    }
    @ViewBuilder private func editor(_ selected: TeamSelection) -> some View {
        let item = selected.item
        if item.kind == .planningBatch, let batch = item.value(SharedPlanningBatch.self) {
            NavigationStack { SharedPlanningDetail(batch: batch) }
        } else if item.kind == .operation, let value = item.value(SharedOperation.self), value.kind == .scanHelp,
                  let photo = value.visiblePhoto(), cloud.writable, hasProfile {
            SharedPlanningImport(reference: reference, profile: effectiveName, request: item, incoming: photo)
        } else if let operation = item.value(SharedOperation.self), item.kind == .operation {
            SharedOperationEditor(value: operation, audience: cloud.name, writable: cloud.writable && hasProfile, profile: effectiveName, existing: true) {
                await cloud.save($0, kind: .operation, original: item, in: reference)
            }
        } else if cloud.writable {
            switch item.kind {
            case .truck:
                if let value = item.value(Truck.self) {
                    ArrivalSheet(truck: value, editingFixture: false, profile: effectiveName) { time, departments, author in
                        var updated = value; updated.arrived = time; updated.confirmed = .now; updated.confirmedBy = author; updated.departments = departments
                        return await cloud.save(updated, kind: .truck, original: item, in: reference)
                    }
                }
            case .meeting:
                if let value = item.value(MeetingReport.self) { MeetingEditor(report: value) { await cloud.save($0, kind: .meeting, original: item, in: reference) } }
            case .shift:
                if let value = item.value(ShiftLine.self) {
                    ShiftReviewScreen(review: ScanReview(shifts: [value]), commitLabel: "Modifier le créneau", editing: true) {
                        guard let row = $0.first else { return false }; return await cloud.save(row, kind: .shift, original: item, in: reference)
                    }
                }
            case .round:
                if let value = item.value(RoundRow.self) { RoundEdit(draft: value, profile: effectiveName) { await cloud.save($0, kind: .round, original: item, in: reference) } }
            case .deadline, .event:
                if let value = item.value(AgendaEntry.self) { AgendaEdit(draft: value, isEvent: item.kind == .event) { await cloud.save($0, kind: item.kind, original: item, in: reference) } }
            case .note:
                if let note = item.value(NotebookEntry.self) { NotebookEdit(draft: note) { await cloud.save($0, kind: .note, original: item, in: reference) } }
            case .operation, .catalogue, .ritualTemplate, .planningBatch: EmptyView()
            }
        } else {
            NavigationStack { List { Text(itemLabel(item)); Text("Lecture seule").foregroundStyle(.secondary) }.navigationTitle(item.kind.title) }
        }
    }
}

struct SharedOperationEditor: View {
    @State var value: SharedOperation
    let audience: String
    let writable: Bool
    let profile: String
    var existing = false
    let save: (SharedOperation) async -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var photo: PhotosPickerItem?
    @State private var contact = ""
    @State private var traineeName = ""
    @State private var confirmed = false
    @State private var original: SharedOperation?
    @State private var busy = false
    @State private var failure: String?
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Destinataires", value: audience)
                    if existing { Text("Publié par " + value.author).font(.footnote).foregroundStyle(.secondary) }
                }
                Section("Information") {
                    TextField("Titre", text: $value.title)
                    TextField("Rayon / service", text: $value.department)
                    TextField("Commentaire", text: $value.detail, axis: .vertical)
                    if value.kind.actionable {
                        Toggle("Avec échéance", isOn: Binding(get: { value.due != nil }, set: { value.due = $0 ? .now : nil }))
                        if value.due != nil { DatePicker("Échéance", selection: Binding(get: { value.due ?? .now }, set: { value.due = $0 })) }
                    }
                }.disabled(!writable)
                if value.kind == .training {
                    Section("Équipe concernée") {
                        Text("\(value.completedTrainingCount) / \(value.requiredTrainingCount) formations confirmées")
                            .font(.subheadline)
                        ForEach(value.trainees ?? []) { trainee in
                            HStack {
                                Label(trainee.name, systemImage: trainee.completed ? "checkmark.circle.fill" : "circle")
                                Spacer()
                                if existing && writable && !trainee.completed {
                                    Button("Confirmer"){ value.confirmTraining(trainee.id, by: profile); publish(quick:true) }.buttonStyle(.borderless)
                                }
                            }
                        }
                        if writable && !existing {
                            HStack {
                                TextField("Prénom", text: $traineeName)
                                Button("Ajouter") {
                                    var members=value.trainees ?? []
                                    members.append(.init(name:traineeName.trimmingCharacters(in:.whitespacesAndNewlines)))
                                    value.trainees=members;traineeName=""
                                }.disabled(traineeName.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
                            }
                        }
                        Text("Seul un manager confirme la réalisation. Pas de résultat individuel ni de dossier RH.").font(.footnote).foregroundStyle(.secondary)
                    }
                }
                if value.kind == .handover {
                    Section("Palettes de la journée") {
                        Stepper("Reçues : \(value.received)", value: $value.received, in: 0...1000)
                        Stepper("Traitées : \(value.processed)", value: $value.processed, in: 0...max(0,value.received))
                        Stepper("Retournées : \(value.returned)", value: $value.returned, in: 0...max(0, value.received - value.processed))
                        LabeledContent("À reprendre", value: String(value.remaining))
                    }.disabled(!writable)
                }
                if value.kind == .availability {
                    Section("Disponibilité volontaire") {
                        DatePicker("Jusqu’à", selection: Binding(get: { value.availabilityUntil ?? Date.now.addingTimeInterval(8*3600) }, set: { value.availabilityUntil = $0 }), in: Date.now...)
                        Text("Votre disponibilité sera visible dans cet espace. Aucun horaire d'arrivée ni position GPS n'est partagé.").font(.footnote)
                    }.disabled(!writable)
                } else {
                    Section("Photo facultative") {
                        if let data = value.visiblePhoto(), let image = UIImage(data: data) {
                            Image(uiImage: image).resizable().scaledToFit()
                            if writable { Button("Retirer la photo", role: .destructive) { value.photo = nil; value.photoExpiry = nil } }
                        }
                        if writable {
                            PhotosPicker(selection: $photo, matching: .images) { Label("Choisir une photo", systemImage: "photo") }
                            Text("Vérifiez que la photo ne montre pas de données confidentielles ou de personnes identifiables. Masquée après 7 jours ; suppression définitive à vérifier avant le pilote.").font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                }
                if existing && writable && value.kind.actionable && value.kind != .training {
                    Section("Actions rapides") {
                        Button("Je m’en occupe", systemImage: "hand.raised") { value.record(.handling, by: profile); publish(quick: true) }
                        Button("Fait", systemImage: "checkmark.circle") { value.record(.done, by: profile); publish(quick: true) }
                        Button("À revoir", systemImage: "arrow.uturn.backward") { value.record(.review, by: profile); publish(quick: true) }
                        HStack {
                            TextField("Vu avec… (prénom)", text: $contact)
                            Button("Valider") {
                                value.history.append(.init(name: profile, text: "Vu avec " + contact)); publish(quick: true)
                            }.disabled(contact.trimmingCharacters(in: .whitespaces).isEmpty)
                        }
                    }.disabled(busy)
                }
                if existing {
                    Section("Historique") {
                        ForEach(value.history.reversed()) { event in
                            VStack(alignment: .leading) { Text(event.text); Text(event.name + " · " + event.date.formatted()).font(.caption).foregroundStyle(.secondary) }
                        }
                        if !value.acknowledgements.isEmpty { Text("Pris connaissance : " + value.acknowledgements.joined(separator: ", ")).font(.footnote) }
                        if writable { Button("Pris connaissance", systemImage: "eye") { value.acknowledge(by: profile); publish(quick: true) }.disabled(busy || value.acknowledgements.contains(profile)) }
                    }
                }
                if writable {
                    Section { Toggle("Je valide l’information à partager", isOn: $confirmed) }
                }
                if let failure { Text(failure).foregroundStyle(.red).font(.footnote) }
            }
            .navigationTitle(value.kind.rawValue).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Fermer") { dismiss() } }
                if writable {
                    ToolbarItem(placement: .confirmationAction) { Button(existing ? "Enregistrer" : "Partager") { publish() }.disabled(busy || !confirmed || !value.isShareable) }
                }
            }
            .onAppear {
                if existing && original == nil { original = value }
                if !existing && value.kind == .availability {
                    value.title = "Disponibilité"; value.availabilityUntil = Date.now.addingTimeInterval(8*3600)
                }
            }
            .task(id: photo) {
                guard let photo, let bytes = try? await photo.loadTransferable(type: Data.self), let original = UIImage(data: bytes) else { return }
                let ratio = min(1, 960 / max(original.size.width, original.size.height))
                let size = CGSize(width: original.size.width * ratio, height: original.size.height * ratio)
                let format = UIGraphicsImageRendererFormat(); format.scale = 1
                let scaled = UIGraphicsImageRenderer(size: size, format: format).image { _ in original.draw(in: CGRect(origin: .zero, size: size)) }
                var quality: CGFloat = 0.75
                var encoded = scaled.jpegData(compressionQuality: quality)
                while (encoded?.count ?? 0) > 135_000 && quality > 0.25 { quality -= 0.1; encoded = scaled.jpegData(compressionQuality: quality) }
                guard let encoded, encoded.count <= 135_000 else { failure = "Photo trop volumineuse. Recadrez-la."; return }
                value.photo = encoded; value.photoExpiry = value.created.addingTimeInterval(7*86400)
            }
        }
        .interactiveDismissDisabled(busy)
    }
    private func publish(quick: Bool = false) {
        guard writable, !busy, confirmed || (quick && existing), value.isShareable else { return }
        if quick && !confirmed, let original {
            // Quick status actions must not publish unsaved form edits or a new photo.
            var result = original
            result.status = value.status
            result.history = value.history
            result.acknowledgements = value.acknowledgements
            result.trainees = value.trainees
            value = result
        }
        busy = true
        Task { @MainActor in
            defer { busy = false }
            if await save(value) { dismiss() }
            else { failure = "Enregistrement impossible. Vérifiez la connexion et actualisez le groupe." }
        }
    }
}
private struct SharePersonalNote: View {
    let reference: TeamReference
    @EnvironmentObject private var cloud: TeamCloud
    @Environment(\.dismiss) private var dismiss
    @State private var notes: [NotebookEntry] = []
    @State private var selected: NotebookEntry?
    @State private var error: String?
    @State private var busy = false
    var body: some View {
        NavigationStack {
            List {
                Section { Text("Une copie de la note choisie sera publiée dans \(cloud.name). Votre original restera privé.") }
                ForEach(notes) { note in Button(note.title) { selected = note } }
                if let error { Text(error).foregroundStyle(.red) }
            }
            .navigationTitle("Partager une note")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } } }
            .task {
                do { notes = try CarnetDisk.load([NotebookEntry].self, "notebook")?.filter { $0.kind == .note } ?? [] }
                catch { self.error = "Le carnet n’est pas accessible." }
            }
            .confirmationDialog("Partager cette note avec \(cloud.name) ?", isPresented: Binding(get: { selected != nil }, set: { if !$0 { selected = nil } }), titleVisibility: .visible, presenting: selected) { note in
                Button("Partager une copie") {
                    guard !busy else { return }
                    var copy = note; copy.id = UUID(); busy = true
                    Task { @MainActor in
                        defer { busy = false }
                        if await cloud.save(copy, kind: .note, in: reference) { dismiss() }
                        else { error = "Vérifiez le contenu et l’accès au groupe." }
                    }
                }
                Button("Annuler", role: .cancel) {}
            }
        }
    }
}
