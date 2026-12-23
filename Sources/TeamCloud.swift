import Foundation
import CloudKit
import SwiftUI
import UIKit
import UserNotifications

// The local notebook is deliberately not a member of this allowlist.
enum TeamKind: String, CaseIterable, Identifiable {
    var id: String { rawValue }
    case truck, shift, meeting, round, deadline, event, note, operation, catalogue
    var title: String {
        switch self {
        case .truck: return "Livraisons"
        case .shift: return "Planning"
        case .meeting: return "Réunions / CODIR"
        case .round: return "Rondes terrain"
        case .deadline: return "Dates clés"
        case .event: return "Événements"
        case .note: return "Notes partagées"
        case .operation: return "Coordination"
        case .catalogue: return "Catalogue"
        }
    }
    var icon: String {
        switch self {
        case .truck: return "truck.box"
        case .shift: return "calendar"
        case .meeting: return "text.document"
        case .round: return "checklist"
        case .deadline: return "clock"
        case .event: return "calendar.badge.clock"
        case .note: return "note.text"
        case .operation: return "checklist"
        case .catalogue: return "barcode.viewfinder"
        }
    }
    func recordName(_ uuid: UUID) -> String { rawValue + "-" + uuid.uuidString.lowercased() }
}

struct TeamReference: Codable, Equatable, Identifiable {
    let zoneName: String
    let ownerName: String
    let owned: Bool
    var title: String? = nil
    var id: String { ownerName + "/" + zoneName }
    static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id && lhs.owned == rhs.owned }
    var zoneID: CKRecordZone.ID { CKRecordZone.ID(zoneName: zoneName, ownerName: ownerName) }
    init(zone: CKRecordZone.ID, owned: Bool) {
        zoneName = zone.zoneName; ownerName = zone.ownerName; self.owned = owned
    }
}
struct TeamItem: Identifiable {
    let record: CKRecord
    let kind: TeamKind
    let payload: Data
    var id: String { record.recordID.recordName }
    init?(record: CKRecord) {
        guard record.recordType == "ShiftBriefItem",
              let label = record["kind"] as? String, let kind = TeamKind(rawValue: label),
              let data = record["payload"] as? Data,
              record.recordID.recordName.hasPrefix(kind.rawValue + "-") else { return nil }
        self.record = record; self.kind = kind; payload = data
    }
    func value<T: Decodable>(_ type: T.Type) -> T? { try? JSONDecoder().decode(type, from: payload) }
}

enum TeamPayload {
    static func encode<T: Encodable>(_ value: T, kind: TeamKind) throws -> Data {
        // This is a second gate, independent of the UI; do not upload private task or interview records.
        if kind == .note {
            guard let note = value as? NotebookEntry, note.kind == .note,
                  MeetingReport.isOperationalText(note.title), MeetingReport.isOperationalText(note.detail)
            else { throw TeamError.privateData }
        } else if value is NotebookEntry { throw TeamError.privateData }
        if kind == .catalogue {
            guard let catalogue = value as? CatalogSnapshot, catalogue.isShareable else { throw TeamError.privateData }
        }
        if kind == .operation {
            guard let item = value as? SharedOperation, item.isShareable else { throw TeamError.privateData }
        }
        if kind == .truck {
            guard let truck = value as? Truck,
                  ([truck.label, truck.confirmedBy ?? ""] + truck.departments).allSatisfy(MeetingReport.isOperationalText) else { throw TeamError.privateData }
        }
        if kind == .round {
            guard let row = value as? RoundRow,
                  [row.bin, row.location, row.area, row.action, row.performedBy, row.loggedBy, row.checkedBy ?? ""].allSatisfy(MeetingReport.isOperationalText) else { throw TeamError.privateData }
        }
        if kind == .deadline || kind == .event {
            guard let entry = value as? AgendaEntry, [entry.title, entry.whereText, entry.owner].allSatisfy(MeetingReport.isOperationalText) else { throw TeamError.privateData }
        }
        if kind == .shift {
            guard let row = value as? ShiftLine, row.valid, [row.name, row.department].allSatisfy(MeetingReport.isOperationalText) else { throw TeamError.privateData }
        }
        if kind == .meeting {
            guard let report = value as? MeetingReport, MeetingReport.isOperationalText(report.title),
                  report.points.allSatisfy({ $0.approved && $0.source.isEmpty &&
                      MeetingReport.isOperationalText($0.text) && MeetingReport.isOperationalText($0.owner) })
            else { throw TeamError.privateData }
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let payload = try encoder.encode(value)
        guard payload.count < 250_000 else { throw TeamError.tooLarge }
        return payload
    }
}
enum TeamError: LocalizedError {
    case notAvailable, notReady, notAllowed, privateData, tooLarge, invalidGroup, conflict
    var errorDescription: String? {
        switch self {
        case .notAvailable: return "Activez iCloud sur cet iPhone pour rejoindre une équipe."
        case .notReady: return "La connexion à l’équipe n’est pas encore vérifiée."
        case .notAllowed: return "Vous n’avez pas le droit de modifier cette équipe."
        case .privateData: return "Seules les informations opérationnelles validées et les notes explicitement partagées sont autorisées."
        case .tooLarge: return "L’information est trop volumineuse pour être partagée."
        case .invalidGroup: return "Cette invitation ne correspond pas à un groupe ShiftBrief."
        case .conflict: return "Un collègue a modifié cette information. Fermez puis rouvrez la version actualisée avant de la modifier."
        }
    }
}

@MainActor final class TeamCloud: ObservableObject {
    static let shared = TeamCloud()
    static let containerID = "iCloud.fr.yaroconsulting.shiftbrief"
    private let selectionKey = "ShiftBrief.Team.Active.v1"
    private let savedKey = "ShiftBrief.Team.References.v1"
    @Published private(set) var active: TeamReference?
    @Published private(set) var known: [TeamReference] = []
    @Published private(set) var items: [TeamItem] = []
    @Published private(set) var name = "Équipe iCloud"
    @Published private(set) var writable = false
    @Published private(set) var ready = false
    @Published private(set) var lastSync: Date?
    @Published private(set) var busy = false
    @Published var error: String?
    @Published var invitation: CKShare?
    private var token: CKServerChangeToken?
    private var cached: [CKRecord.ID: TeamItem] = [:]
    private var epoch = UUID()
    private var refreshing = false
    private var accountObserver: NSObjectProtocol?
    // No CloudKit access at startup unless a user has explicitly selected a group.
    var container: CKContainer { CKContainer(identifier: Self.containerID) }
    private func database(_ ref: TeamReference) -> CKDatabase {
        ref.owned ? container.privateCloudDatabase : container.sharedCloudDatabase
    }

    private init() {
        let defaults = UserDefaults.standard
        known = (defaults.data(forKey: savedKey).flatMap { try? JSONDecoder().decode([TeamReference].self, from: $0) }) ?? []
        active = defaults.data(forKey: selectionKey).flatMap { try? JSONDecoder().decode(TeamReference.self, from: $0) }
        accountObserver = NotificationCenter.default.addObserver(forName: .CKAccountChanged, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                self?.known = []; self?.persistKnown(); self?.activate(nil, force: true)
            }
        }
    }
    private func account() async throws {
        guard try await container.accountStatus() == .available else { throw TeamError.notAvailable }
    }
    private func persistKnown() {
        UserDefaults.standard.set(try? JSONEncoder().encode(known), forKey: savedKey)
    }
    private func remember(_ ref: TeamReference) {
        if !known.contains(ref) { known.append(ref); persistKnown() }
        else if let title = ref.title, let i = known.firstIndex(of: ref) { known[i].title = title; persistKnown() }
    }
    func activate(_ ref: TeamReference?, force: Bool = false) {
        guard force || !busy else { return }
        epoch = UUID()
        active = ref; token = nil; cached = [:]; items = []
        name = "Équipe iCloud"; ready = false; writable = false; lastSync = nil; error = nil
        if let ref { remember(ref); UserDefaults.standard.set(try? JSONEncoder().encode(ref), forKey: selectionKey) }
        else { UserDefaults.standard.removeObject(forKey: selectionKey) }
    }
    func create(_ rawName: String) async {
        let title = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, title.count <= 80, !busy else { return }
        busy = true; defer { busy = false }; error = nil
        do {
            try await account()
            let db = container.privateCloudDatabase
            let zone = try await db.save(CKRecordZone(zoneName: "shiftbrief-" + UUID().uuidString.lowercased()))
            let ref = TeamReference(zone: zone.zoneID, owned: true)
            let root = CKRecord(recordType: "ShiftBriefTeam", recordID: CKRecord.ID(recordName: "team", zoneID: zone.zoneID))
            root["title"] = title as CKRecordValue
            let share = CKShare(recordZoneID: zone.zoneID)
            share[CKShare.SystemFieldKey.title] = title as CKRecordValue
            share.publicPermission = .none
            let result = try await db.modifyRecords(saving: [root, share], deleting: [], savePolicy: .ifServerRecordUnchanged, atomically: true)
            _ = try result.saveResults[root.recordID]?.get()
            guard let saved = try result.saveResults[share.recordID]?.get() as? CKShare else { throw TeamError.notReady }
            busy = false; activate(ref)
            await refresh()
            if ready { invitation = saved }
        } catch { self.error = message(error) }
    }
    func accept(_ metadata: CKShare.Metadata) async {
        guard metadata.containerIdentifier == Self.containerID,
              metadata.share.recordID.zoneID.zoneName.hasPrefix("shiftbrief-") else { error = TeamError.invalidGroup.localizedDescription; return }
        guard !busy else { error = "Réessayez l’invitation après la synchronisation en cours."; return }
        busy = true; defer { busy = false }; error = nil
        do {
            try await account()
            if metadata.participantStatus == .pending {
                let result = try await container.accept([metadata])
                guard let accepted = result[metadata] else { throw TeamError.notReady }
                _ = try accepted.get()
            }
            let ref = TeamReference(zone: metadata.share.recordID.zoneID, owned: false)
            busy = false; activate(ref); await refresh()
        } catch { self.error = message(error) }
    }
    func discover() async {
        guard !busy else { return }
        busy = true; defer { busy = false }; error = nil
        do {
            try await account()
            let owned = try await container.privateCloudDatabase.allRecordZones()
            let shared = try await container.sharedCloudDatabase.allRecordZones()
            for zone in owned where zone.zoneID.zoneName.hasPrefix("shiftbrief-") {
                remember(TeamReference(zone: zone.zoneID, owned: true))
            }
            for zone in shared where zone.zoneID.zoneName.hasPrefix("shiftbrief-") {
                remember(TeamReference(zone: zone.zoneID, owned: false))
            }
        } catch { self.error = message(error) }
    }
    func refresh() async {
        guard let ref = active, !refreshing, !busy else { return }
        let generation = epoch
        refreshing = true; defer { refreshing = false }
        do {
            try await account()
            let db = database(ref)
            let shareID = CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: ref.zoneID)
            guard let share = try await db.record(for: shareID) as? CKShare, share.publicPermission == .none
            else { throw TeamError.invalidGroup }
            let mayWrite = ref.owned || share.currentUserParticipant?.permission == .readWrite
            let root = try await db.record(for: CKRecord.ID(recordName: "team", zoneID: ref.zoneID))
            guard root.recordType == "ShiftBriefTeam", let title = root["title"] as? String else { throw TeamError.invalidGroup }
            var newMap = cached
            var next = token
            repeat {
                let batch = try await db.recordZoneChanges(inZoneWith: ref.zoneID, since: next)
                for (_, change) in batch.modificationResultsByID {
                    let record = try change.get().record
                    if let item = TeamItem(record: record) { newMap[record.recordID] = item }
                }
                for deletion in batch.deletions { newMap.removeValue(forKey: deletion.recordID) }
                next = batch.changeToken
                if !batch.moreComing { break }
            } while true
            guard epoch == generation, active == ref else { return }
            token = next; cached = newMap
            items = newMap.values.sorted { $0.id < $1.id }
            var named = ref; named.title = title; remember(named)
            name = title; ready = true; writable = mayWrite; lastSync = .now; error = nil
            await ServiceMode.shared.reconcile(items)
        } catch {
            guard epoch == generation else { return }
            // Fail closed on any loss of access. Never silently show another group's cache.
            cached = [:]; items = []; token = nil; ready = false; writable = false
            self.error = message(error)
        }
    }
    func manage() async {
        guard let ref = active, ready, !busy else { return }
        do {
            let record = try await database(ref).record(for: CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: ref.zoneID))
            guard let share = record as? CKShare, share.publicPermission == .none else { throw TeamError.invalidGroup }
            invitation = share
        } catch { self.error = message(error) }
    }
    func save<T: Encodable & Identifiable>(_ value: T, kind: TeamKind, original: TeamItem? = nil, in reference: TeamReference) async -> Bool where T.ID == UUID {
        guard active == reference, ready, writable, !busy, kind != .catalogue || reference.owned else { error = TeamError.notReady.localizedDescription; return false }
        while refreshing {
            try? await Task.sleep(for: .milliseconds(100))
            guard active == reference, ready, writable, !busy, !Task.isCancelled else { return false }
        }
        let generation = epoch
        busy = true; defer { busy = false }
        do {
            let encoded = try TeamPayload.encode(value, kind: kind)
            let id = CKRecord.ID(recordName: kind.recordName(value.id), zoneID: reference.zoneID)
            let record: CKRecord
            if let original {
                guard original.record.recordID == id else { throw TeamError.invalidGroup }
                // Encode only server system fields (including change tag); do not mutate the cached record.
                let archiver = NSKeyedArchiver(requiringSecureCoding: true)
                original.record.encodeSystemFields(with: archiver)
                archiver.finishEncoding()
                let reader = try NSKeyedUnarchiver(forReadingFrom: archiver.encodedData)
                reader.requiresSecureCoding = true
                guard let snapshot = CKRecord(coder: reader) else { throw TeamError.conflict }
                reader.finishDecoding(); record = snapshot
            } else {
                record = CKRecord(recordType: "ShiftBriefItem", recordID: id)
            }
            record["kind"] = kind.rawValue as CKRecordValue
            record["payload"] = encoded as CKRecordValue
            let result = try await database(reference).modifyRecords(saving: [record], deleting: [], savePolicy: .ifServerRecordUnchanged, atomically: true)
            guard let saved = try result.saveResults[id]?.get(), let item = TeamItem(record: saved) else { throw TeamError.notReady }
            guard epoch == generation, active == reference else { return false }
            cached[id] = item; items = cached.values.sorted { $0.id < $1.id }; lastSync = .now; error = nil
            await ServiceMode.shared.reconcile(items)
            return true
        } catch {
            if let ck = error as? CKError, ck.code == .serverRecordChanged {
                self.error = TeamError.conflict.localizedDescription
            } else { self.error = message(error) }
            return false
        }
    }
    private func message(_ error: Error) -> String {
        if let e = error as? TeamError { return e.localizedDescription }
        if let e = error as? CKError {
            switch e.code {
            case .notAuthenticated: return TeamError.notAvailable.localizedDescription
            case .permissionFailure, .zoneNotFound, .unknownItem: return "Accès au groupe indisponible ou retiré."
            case .networkFailure, .networkUnavailable, .serviceUnavailable: return "iCloud inaccessible. Réessayez lorsque la connexion revient."
            case .serverRecordChanged: return TeamError.conflict.localizedDescription
            default: return "iCloud : \(e.localizedDescription)"
            }
        }
        return error.localizedDescription
    }
}

// System invitation callback: both a cold scene launch and an already-open window.
final class ShiftBriefSceneDelegate: NSObject, UIWindowSceneDelegate {
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        if let metadata = connectionOptions.cloudKitShareMetadata { open(metadata) }
    }
    func windowScene(_ windowScene: UIWindowScene, userDidAcceptCloudKitShareWith metadata: CKShare.Metadata) { open(metadata) }
    private func open(_ metadata: CKShare.Metadata) {
        Task { @MainActor in await TeamCloud.shared.accept(metadata) }
    }
}
final class ShiftBriefAppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        Task { @MainActor in _ = ServiceMode.shared }
        return true
    }
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler completionHandler: @escaping () -> Void) {
        Task { @MainActor in
            await ServiceMode.shared.handle(response.actionIdentifier)
            completionHandler()
        }
    }
    func application(_ application: UIApplication, configurationForConnecting connectingSceneSession: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let config = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        config.delegateClass = ShiftBriefSceneDelegate.self
        return config
    }
    func application(_ application: UIApplication, userDidAcceptCloudKitShareWith metadata: CKShare.Metadata) {
        Task { @MainActor in await TeamCloud.shared.accept(metadata) }
    }
}

struct TeamShareSheet: UIViewControllerRepresentable {
    let share: CKShare
    let container: CKContainer
    let title: String
    var completion: (String?) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIViewController(context: Context) -> UICloudSharingController {
        let controller = UICloudSharingController(share: share, container: container)
        controller.availablePermissions = [.allowPrivate, .allowReadOnly, .allowReadWrite]
        controller.delegate = context.coordinator
        return controller
    }
    func updateUIViewController(_ controller: UICloudSharingController, context: Context) {}
    final class Coordinator: NSObject, UICloudSharingControllerDelegate {
        let parent: TeamShareSheet
        init(_ parent: TeamShareSheet) { self.parent = parent }
        func itemTitle(for csc: UICloudSharingController) -> String? { parent.title }
        func cloudSharingController(_ csc: UICloudSharingController, failedToSaveShareWithError error: Error) { parent.completion(error.localizedDescription) }
        func cloudSharingControllerDidSaveShare(_ csc: UICloudSharingController) { parent.completion(nil) }
        func cloudSharingControllerDidStopSharing(_ csc: UICloudSharingController) { parent.completion(nil) }
    }
}
