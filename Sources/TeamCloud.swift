import Foundation
import CloudKit
import SwiftUI
import UIKit
import UserNotifications

// The local notebook is deliberately not a member of this allowlist.
enum TeamKind: String, CaseIterable, Identifiable {
    var id: String { rawValue }
    case truck, shift, meeting, round, deadline, event, note, operation, catalogue, ritualTemplate, planningBatch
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
        case .ritualTemplate: return "Rituels"
        case .planningBatch: return "Plannings validés"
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
        case .ritualTemplate: return "clock.badge.checkmark"
        case .planningBatch: return "calendar"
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
        if kind == .planningBatch {
            guard let batch = value as? SharedPlanningBatch, batch.isShareable else { throw TeamError.privateData }
        }
        if kind == .ritualTemplate {
            guard let template = value as? RitualTemplate, template.isShareable else { throw TeamError.privateData }
        }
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
    private let pendingCreationKey = "ShiftBrief.Team.PendingCreation.v1"
    private struct PendingCreation: Codable {
        let account: String
        let title: String
        let zoneName: String
    }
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
    private var subscribedScopes = Set<Bool>()
    private var accountObserver: NSObjectProtocol?
    #if DEBUG
    private var demoRecords: [String: [CKRecord.ID:TeamItem]] = [:]
    private var demo: Bool { ProcessInfo.processInfo.arguments.contains("--collaboration-fixture") }
    private func seedDemo() {
        var team = TeamReference(zone: CKRecordZone.ID(zoneName:"shiftbrief-demo-team",ownerName:CKCurrentUserDefaultName),owned:true)
        team.title = "Équipe fictive"
        var codir = TeamReference(zone: CKRecordZone.ID(zoneName:"shiftbrief-demo-codir",ownerName:CKCurrentUserDefaultName),owned:true)
        codir.title = "CODIR fictif"
        known = [team,codir]
        let example = SharedOperation(kind:.action,title:"Contrôle rayon fictif",department:"Rayon test",author:"Test A")
        let handover = SharedOperation(kind:.handover,title:"Relève fictive",department:"Rayon test",author:"Test B",received:12,processed:8)
        let announcement = SharedOperation(kind:.announcement,title:"Information CODIR fictive",author:"Test C")
        for (ref,values) in [(team,[example,handover]),(codir,[announcement])] {
            for value in values {
                let r = CKRecord(recordType:"ShiftBriefItem",recordID:CKRecord.ID(recordName:TeamKind.operation.recordName(value.id),zoneID:ref.zoneID))
                r["kind"] = TeamKind.operation.rawValue as CKRecordValue
                if let data = try? JSONEncoder().encode(value) { r["payload"] = data as CKRecordValue }
                if let item = TeamItem(record:r) { demoRecords[ref.id,default:[:]][r.recordID]=item }
            }
        }
        // Exclusively synthetic records for the debug fixture; never shipped into a real workspace.
        if let articles = try? CatalogSnapshot.parseTSV("Produit fictif A\t0000123\tFamille test\t12345670\nProduit fictif B\t0000123\tFamille test\t12345670") {
            let value = CatalogSnapshot(articles:articles)
            let r = CKRecord(recordType:"ShiftBriefItem",recordID:CKRecord.ID(recordName:TeamKind.catalogue.recordName(value.id),zoneID:team.zoneID))
            r["kind"] = TeamKind.catalogue.rawValue as CKRecordValue
            if let data = try? JSONEncoder().encode(value) { r["payload"] = data as CKRecordValue }
            if let item = TeamItem(record:r) { demoRecords[team.id,default:[:]][r.recordID]=item }
        }
        active = team; loadDemo(team)
    }
    private func loadDemo(_ ref: TeamReference) {
        cached=demoRecords[ref.id] ?? [:]; items=cached.values.sorted{$0.id<$1.id}; name=ref.title ?? "Groupe fictif"; ready=true; writable=true; lastSync = .now
    }
    #endif
    // No CloudKit access at startup unless a user has explicitly selected a group.
    var container: CKContainer { CKContainer(identifier: Self.containerID) }
    private func database(_ ref: TeamReference) -> CKDatabase {
        ref.owned ? container.privateCloudDatabase : container.sharedCloudDatabase
    }

    private init() {
        #if DEBUG
        if demo { seedDemo(); return }
        #endif
        let defaults = UserDefaults.standard
        known = (defaults.data(forKey: savedKey).flatMap { try? JSONDecoder().decode([TeamReference].self, from: $0) }) ?? []
        active = defaults.data(forKey: selectionKey).flatMap { try? JSONDecoder().decode(TeamReference.self, from: $0) }
        accountObserver = NotificationCenter.default.addObserver(forName: .CKAccountChanged, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                self?.known = []; self?.subscribedScopes = []; UserDefaults.standard.removeObject(forKey: self?.pendingCreationKey ?? "ShiftBrief.Team.PendingCreation.v1"); self?.persistKnown(); self?.activate(nil, force: true); await ServiceMode.shared.resetAccount()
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
        #if DEBUG
        if demo {
            active=ref; items=[]; cached=[:]; ready=false; writable=false
            if let ref {loadDemo(ref)}
            return
        }
        #endif
        epoch = UUID()
        active = ref; token = nil; cached = [:]; items = []
        name = "Équipe iCloud"; ready = false; writable = false; lastSync = nil; error = nil
        if let ref { remember(ref); UserDefaults.standard.set(try? JSONEncoder().encode(ref), forKey: selectionKey) }
        else { UserDefaults.standard.removeObject(forKey: selectionKey) }
    }
    func create(_ rawName: String) async {
        #if DEBUG
        if demo { error = "Création réelle désactivée pendant ce test."; return }
        #endif
        let title = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, title.count <= 80, !busy else { return }
        busy = true; defer { busy = false }; error = nil
        var stage = "Connexion"
        do {
            try await account()
            let accountID = try await container.userRecordID()
            let creationEpoch = epoch
            let db = container.privateCloudDatabase
            let defaults = UserDefaults.standard
            let previous = defaults.data(forKey: pendingCreationKey).flatMap {
                try? JSONDecoder().decode(PendingCreation.self, from: $0)
            }
            // Reuse an unfinished zone for the same account and title, including after relaunch.
            let pending: PendingCreation
            if let previous, previous.account == accountID.recordName, previous.title == title {
                pending = previous
            } else {
                pending = PendingCreation(account: accountID.recordName, title: title,
                    zoneName: "shiftbrief-" + UUID().uuidString.lowercased())
            }
            defaults.set(try JSONEncoder().encode(pending), forKey: pendingCreationKey)
            stage = "Espace privé"
            let zoneID = CKRecordZone.ID(zoneName: pending.zoneName, ownerName: CKCurrentUserDefaultName)
            let zone: CKRecordZone
            do { zone = try await db.recordZone(for: zoneID) }
            catch let failure as CKError where failure.code == .zoneNotFound || failure.code == .unknownItem {
                zone = try await db.save(CKRecordZone(zoneName: pending.zoneName))
            }
            guard zone.capabilities.contains(.zoneWideSharing) else { throw TeamError.invalidGroup }
            guard epoch == creationEpoch else { throw TeamError.notReady }
            let ref = TeamReference(zone: zone.zoneID, owned: true)
            let rootID = CKRecord.ID(recordName: "team", zoneID: zone.zoneID)
            stage = "Enregistrement du groupe"
            let root: CKRecord
            do { root = try await db.record(for: rootID) }
            catch let failure as CKError where failure.code == .unknownItem {
                let fresh = CKRecord(recordType: "ShiftBriefTeam", recordID: rootID)
                fresh["title"] = title as CKRecordValue
                root = try await db.save(fresh)
            }
            guard root.recordType == "ShiftBriefTeam", root["title"] as? String == title,
                  epoch == creationEpoch else { throw TeamError.invalidGroup }
            // A zone-wide share is a separate record, not a hierarchy rooted at "team".
            // Separate the writes so a share error cannot mask the result of the root save.
            stage = "Invitation iCloud"
            let shareID = CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: zone.zoneID)
            let saved: CKShare
            do {
                guard let existing = try await db.record(for: shareID) as? CKShare else { throw TeamError.invalidGroup }
                saved = existing
            } catch let failure as CKError where failure.code == .unknownItem {
                let share = CKShare(recordZoneID: zone.zoneID)
                share[CKShare.SystemFieldKey.title] = title as CKRecordValue
                share.publicPermission = .none
                guard let created = try await db.save(share) as? CKShare else { throw TeamError.notReady }
                saved = created
            }
            guard saved.publicPermission == .none, epoch == creationEpoch,
                  try await container.userRecordID() == accountID, epoch == creationEpoch else { throw TeamError.invalidGroup }
            defaults.removeObject(forKey: pendingCreationKey)
            busy = false; activate(ref)
            await refresh()
            if ready { invitation = saved }
        } catch { self.error = "\(stage) : \(message(error))" }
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
        #if DEBUG
        if demo { return }
        #endif
        guard !busy else { return }
        busy = true; defer { busy = false }; error = nil
        do {
            try await account()
            let owned = try await container.privateCloudDatabase.allRecordZones()
            let shared = try await container.sharedCloudDatabase.allRecordZones()
            for zone in owned where zone.zoneID.zoneName.hasPrefix("shiftbrief-") && zone.share != nil {
                remember(TeamReference(zone: zone.zoneID, owned: true))
            }
            for zone in shared where zone.zoneID.zoneName.hasPrefix("shiftbrief-") {
                remember(TeamReference(zone: zone.zoneID, owned: false))
            }
        } catch { self.error = message(error) }
    }
    func refresh() async {
        #if DEBUG
        if demo { if let ref=active {loadDemo(ref)}; return }
        #endif
        guard let ref = active, !refreshing, !busy else { return }
        let generation = epoch
        let previous = cached
        let hadVerified = ready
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
            if mayWrite {
                let templates = newMap.values.filter { $0.kind == .ritualTemplate }.compactMap { $0.value(RitualTemplate.self) }
                let occurrences = templates.compactMap { $0.occurrence(on: .now) }
                let missing = occurrences.filter { value in newMap[CKRecord.ID(recordName: TeamKind.operation.recordName(value.id), zoneID: ref.zoneID)] == nil }
                if !missing.isEmpty {
                    let records = try missing.prefix(80).map { value -> CKRecord in
                        let record = CKRecord(recordType:"ShiftBriefItem",recordID:CKRecord.ID(recordName:TeamKind.operation.recordName(value.id),zoneID:ref.zoneID))
                        record["kind"] = TeamKind.operation.rawValue as CKRecordValue
                        record["payload"] = try TeamPayload.encode(value,kind:.operation) as CKRecordValue
                        return record
                    }
                    // If a colleague already created the occurrence, the server refuses overwriting it.
                    if let saved = try? await db.modifyRecords(saving: records, deleting: [], savePolicy: .ifServerRecordUnchanged, atomically: false) {
                        for (key,result) in saved.saveResults {
                            if let record = try? result.get(), let item = TeamItem(record: record) { newMap[key] = item }
                        }
                    }
                }
            }
            guard epoch == generation, active == ref else { return }
            // Best-effort owner cleanup, no artificial guarantee of deletion while all phones are offline.
            if ref.owned {
                var expired: [CKRecord] = []
                for item in newMap.values where item.kind == .operation {
                    guard var value = item.value(SharedOperation.self), value.photo != nil,
                          let expiry = value.photoExpiry, expiry <= Date.now else { continue }
                    value.photo = nil; value.photoExpiry = nil
                    let a = NSKeyedArchiver(requiringSecureCoding: true); item.record.encodeSystemFields(with: a); a.finishEncoding()
                    if let reader = try? NSKeyedUnarchiver(forReadingFrom: a.encodedData), let record = CKRecord(coder: reader),
                       let data = try? TeamPayload.encode(value, kind: .operation) {
                        reader.finishDecoding(); record["kind"] = TeamKind.operation.rawValue as CKRecordValue; record["payload"] = data as CKRecordValue; expired.append(record)
                    }
                }
                if !expired.isEmpty, let deleted = try? await db.modifyRecords(saving: Array(expired.prefix(40)), deleting: [], savePolicy: .ifServerRecordUnchanged, atomically: false) {
                    for (key,result) in deleted.saveResults {
                        if let record = try? result.get(), let item = TeamItem(record: record) { newMap[key] = item }
                    }
                }
            }
            guard epoch == generation, active == ref else { return }
            token = next; cached = newMap
            items = newMap.values.sorted { $0.id < $1.id }
            var named = ref; named.title = title; remember(named)
            name = title; ready = true; writable = mayWrite; lastSync = .now; error = nil
            await ServiceMode.shared.reconcile(items)
            Task { await ServiceMode.shared.removePresenceIfStopped() }
            if hadVerified { await ServiceMode.shared.notifyChanges(previous: Array(previous.values), current: items) }
            UIApplication.shared.registerForRemoteNotifications()
            if !subscribedScopes.contains(ref.owned) {
                let id = ref.owned ? "shiftbrief-private-v1" : "shiftbrief-shared-v1"
                let subscription = CKDatabaseSubscription(subscriptionID: id)
                let info = CKSubscription.NotificationInfo()
                info.shouldSendContentAvailable = true
                subscription.notificationInfo = info
                if (try? await db.save(subscription)) != nil { subscribedScopes.insert(ref.owned) }
            }
        } catch {
            guard epoch == generation else { return }
            // Fail closed on any loss of access. Never silently show another group's cache.
            cached = [:]; items = []; token = nil; ready = false; writable = false
            self.error = message(error)
        }
    }
    func manage() async {
        #if DEBUG
        if demo { error = "Invitation iCloud non disponible dans ce test fictif."; return }
        #endif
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
            #if DEBUG
            if demo {
                let r = CKRecord(recordType:"ShiftBriefItem",recordID:id)
                r["kind"] = kind.rawValue as CKRecordValue; r["payload"] = encoded as CKRecordValue
                guard let item = TeamItem(record:r) else {return false}
                demoRecords[reference.id,default:[:]][id]=item;loadDemo(reference)
                return true
            }
            #endif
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
    /// Only delete the availability record created by this iCloud account for this device's own declaration.
    func removeOwnAvailability(_ uuid: UUID, from reference: TeamReference) async -> Bool {
        let id = CKRecord.ID(recordName: TeamKind.operation.recordName(uuid), zoneID: reference.zoneID)
        #if DEBUG
        if demo { demoRecords[reference.id]?[id] = nil; if active == reference { loadDemo(reference) }; return true }
        #endif
        do {
            try await account()
            let db = database(reference)
            let record = try await db.record(for: id)
            let user = try await container.userRecordID()
            guard let item = TeamItem(record: record), item.value(SharedOperation.self)?.kind == .availability,
                  record.creatorUserRecordID == user else { return false }
            _ = try await db.deleteRecord(withID: id)
            if active == reference { cached[id] = nil; items = cached.values.sorted { $0.id < $1.id } }
            return true
        } catch let error as CKError where error.code == .unknownItem { return true }
        catch { return false }
    }
    private func message(_ error: Error) -> String {
        if let e = error as? TeamError { return e.localizedDescription }
        if let e = error as? CKError {
            switch e.code {
            case .notAuthenticated: return TeamError.notAvailable.localizedDescription
            case .permissionFailure, .zoneNotFound, .unknownItem: return "Accès au groupe indisponible ou retiré."
            case .networkFailure, .networkUnavailable, .serviceUnavailable: return "iCloud inaccessible. Réessayez lorsque la connexion revient."
            case .serverRecordChanged: return TeamError.conflict.localizedDescription
            case .partialFailure:
                let nested = (e.userInfo[CKPartialErrorsByItemIDKey] as? [AnyHashable: Error])?.values
                    .compactMap { $0 as? CKError } ?? []
                if let cause = nested.first(where: { $0.code != .batchRequestFailed && $0.code != .partialFailure }) {
                    return message(cause)
                }
                return "iCloud : enregistrement incomplet (code \(e.code.rawValue))."
            default: return "iCloud : \(e.localizedDescription) (code \(e.code.rawValue))."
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
    func application(_ application: UIApplication, didReceiveRemoteNotification userInfo: [AnyHashable: Any], fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void) {
        guard CKNotification(fromRemoteNotificationDictionary: userInfo) != nil else { completionHandler(.noData); return }
        Task { @MainActor in
            let cloud = TeamCloud.shared
            guard cloud.active != nil else { completionHandler(.noData); return }
            await cloud.refresh()
            completionHandler(cloud.ready ? .newData : .failed)
        }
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
