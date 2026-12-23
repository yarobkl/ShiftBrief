import Foundation
import CoreLocation
import UserNotifications
import SwiftUI
import UIKit

@MainActor final class ServiceMode: NSObject, ObservableObject, CLLocationManagerDelegate {
    static let shared = ServiceMode()
    static let arrivalCategory = "shiftbrief.arrival"
    static let affirm = "shiftbrief.confirm-arrival"
    static let later = "shiftbrief.not-now"
    static let prefix = "shiftbrief.ritual."
    private let manager = CLLocationManager()
    @Published var prompt = ""
    @Published var error: String?
    @Published private(set) var enService = UserDefaults.standard.bool(forKey: "ServiceMode.enabled")
    @Published private(set) var configured = UserDefaults.standard.bool(forKey: "ServiceMode.geofence")
    @Published private(set) var until: Date?
    var group: TeamReference? { UserDefaults.standard.data(forKey: "ServiceMode.audience").flatMap { try? JSONDecoder().decode(TeamReference.self, from: $0) } }
    private var publishingPresence = false
    private var removingPresence = false
    private struct Presence: Codable {
        let reference: TeamReference
        let id: UUID
    }
    private var presence: Presence? {
        get { UserDefaults.standard.data(forKey: "ServiceMode.presence").flatMap { try? JSONDecoder().decode(Presence.self, from: $0) } }
        set { UserDefaults.standard.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: "ServiceMode.presence") }
    }
    private var name: String { UserDefaults.standard.string(forKey: "managerDisplayName") ?? "" }
    private var department: String { UserDefaults.standard.string(forKey: "ServiceMode.department") ?? "" }
    private override init() {
        super.init()
        manager.delegate = self
        let yes = UNNotificationAction(identifier: Self.affirm, title: "Signaler mon arrivée", options: [])
        let no = UNNotificationAction(identifier: Self.later, title: "Pas maintenant", options: [])
        UNUserNotificationCenter.current().setNotificationCategories([UNNotificationCategory(identifier: Self.arrivalCategory, actions: [yes,no], intentIdentifiers: [])])
    }

    func requestNotifications() async {
        do { if try await !UNUserNotificationCenter.current().requestAuthorization(options: [.alert,.badge,.sound]) { error = "Les notifications sont désactivées dans Réglages." } }
        catch { self.error = "Les notifications ne sont pas disponibles." }
    }
    func configure(address: String, radius: Double, group: TeamReference, department: String, durationHours: Int) async {
        guard !address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !department.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { error = "Indiquez le magasin et votre secteur."; return }
        guard !name.isEmpty else { error = "Indiquez votre prénom dans votre profil."; return }
        guard CLLocationManager.isMonitoringAvailable(for: CLCircularRegion.self) else { error = "La détection n’est pas disponible sur cet appareil."; return }
        await requestNotifications()
        do {
            // Address is resolved only on this device. No position or geofence sent to CloudKit.
            let placemarks = try await CLGeocoder().geocodeAddressString(address)
            guard let coordinate = placemarks.first?.location?.coordinate else { error = "Adresse introuvable."; return }
            for region in manager.monitoredRegions where region.identifier == "shiftbrief.workplace" { manager.stopMonitoring(for: region) }
            let region = CLCircularRegion(center: coordinate, radius: min(max(radius, 100), manager.maximumRegionMonitoringDistance), identifier: "shiftbrief.workplace")
            region.notifyOnEntry = true; region.notifyOnExit = true
            UserDefaults.standard.set(try JSONEncoder().encode(group), forKey: "ServiceMode.audience")
            UserDefaults.standard.set(department, forKey: "ServiceMode.department")
            UserDefaults.standard.set(durationHours, forKey: "ServiceMode.duration")
            UserDefaults.standard.set(true, forKey: "ServiceMode.geofence")
            configured = true
            if manager.authorizationStatus != .authorizedAlways { manager.requestAlwaysAuthorization() }
            manager.startMonitoring(for: region)
            error = nil
        } catch { self.error = "Adresse ou service de localisation indisponible." }
    }
    func disableDetection() {
        for region in manager.monitoredRegions where region.identifier == "shiftbrief.workplace" { manager.stopMonitoring(for: region) }
        configured = false
        UserDefaults.standard.set(false, forKey: "ServiceMode.geofence")
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [Self.arrivalCategory])
    }
    func startLocally(hours: Int) {
        enService = true; until = Date.now.addingTimeInterval(Double(hours)*3600)
        UserDefaults.standard.set(true, forKey: "ServiceMode.enabled")
        UserDefaults.standard.set(until, forKey: "ServiceMode.until")
    }
    func isOnDuty(at date: Date = .now) -> Bool {
        guard enService, let end = UserDefaults.standard.object(forKey: "ServiceMode.until") as? Date else { return false }
        return end > date
    }
    func stopLocally() async {
        enService = false; until = nil
        UserDefaults.standard.set(false, forKey: "ServiceMode.enabled")
        UserDefaults.standard.removeObject(forKey: "ServiceMode.until")
        await clearRituals()
        await removePresenceIfStopped()
    }
    func removePresenceIfStopped() async {
        guard !publishingPresence, !removingPresence, !isOnDuty(), let pending = presence else { return }
        removingPresence = true; defer { removingPresence = false }
        if await TeamCloud.shared.removeOwnAvailability(pending.id, from: pending.reference) {
            if presence?.id == pending.id { presence = nil }
        } else { error = "Votre statut sera retiré dès que la connexion revient, ou à son expiration." }
    }
    func resetAccount() async {
        presence = nil
        disableDetection()
        await stopLocally()
    }
    func publishAvailability(reference target: TeamReference, sector: String, hours: Int) async {
        guard !name.isEmpty, !sector.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            error = "Indiquez votre prénom et secteur."; return
        }
        guard !publishingPresence, !removingPresence else { return }
        publishingPresence = true; defer { publishingPresence = false }
        await requestNotifications()
        let cloud = TeamCloud.shared
        guard cloud.active == target else { error = "Ouvrez l’espace choisi pour signaler votre disponibilité."; return }
        await cloud.refresh()
        guard cloud.ready && cloud.writable else { error = "Disponibilité non partagée : connexion iCloud indisponible."; return }
        if let old = presence {
            guard await cloud.removeOwnAvailability(old.id, from: old.reference) else { error = "Retrait du statut précédent en attente. Réessayez."; return }
            presence = nil
        }
        guard cloud.active == target, cloud.ready, cloud.writable else { return }
        let length = max(1,min(12,hours))
        startLocally(hours: length)
        let value = SharedOperation(kind: .availability, title: "Disponibilité", department: sector, author: name, availabilityUntil: Date.now.addingTimeInterval(Double(length)*3600))
        presence = Presence(reference: target, id: value.id)
        if !(await cloud.save(value, kind: .operation, in: target)) { error = "Disponibilité non confirmée. Réessayez depuis l’équipe." }
        else { error = nil }
        if !isOnDuty() { publishingPresence = false; await removePresenceIfStopped() }
    }
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        if configured && [.denied,.restricted].contains(manager.authorizationStatus) { error = "Autorisation de localisation refusée. Utilisez le mode manuel." }
    }
    func locationManager(_ manager: CLLocationManager, didEnterRegion region: CLRegion) {
        guard configured, region.identifier == "shiftbrief.workplace", !name.isEmpty, group != nil else { return }
        let content = UNMutableNotificationContent()
        content.title = "Bonjour " + name + " !"
        content.body = "Vous êtes près de votre magasin. Souhaitez-vous informer vos collègues que vous prenez votre poste ?"
        content.categoryIdentifier = Self.arrivalCategory
        content.interruptionLevel = .active
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: Self.arrivalCategory, content: content, trigger: nil))
    }
    func locationManager(_ manager: CLLocationManager, didExitRegion region: CLRegion) {
        guard region.identifier == "shiftbrief.workplace" else { return }
        Task { await stopLocally() }
    }
    func handle(_ action: String) async {
        guard action == Self.affirm, configured, let target = group else { return }
        let hours = max(1,min(12,UserDefaults.standard.integer(forKey: "ServiceMode.duration")))
        await publishAvailability(reference: target, sector: department, hours: hours)
    }
    func notifyChanges(previous: [TeamItem], current: [TeamItem]) async {
        guard isOnDuty() else { return }
        let preference = UserDefaults.standard.string(forKey:"ServiceMode.news") ?? "Essentiel"
        let volunteer = UserDefaults.standard.bool(forKey:"ServiceMode.scanVolunteer")
        guard preference != "Silence" else { return }
        let old = Dictionary(uniqueKeysWithValues:previous.map {($0.id,$0)})
        for item in current where item.kind == .operation {
            guard let value=item.value(SharedOperation.self), value.author != name,
                  value.kind != .availability else {continue}
            if value.kind == .scanHelp && (!volunteer || !PlanningIntelligence.available) { continue }
            if preference == "Essentiel" && !value.kind.actionable && value.kind != .handover {continue}
            let prior = old[item.id]?.value(SharedOperation.self)
            guard prior == nil || prior?.status != value.status else {continue}
            let info = UNMutableNotificationContent()
            info.title = value.kind == .scanHelp ? "Une relecture est demandée" : "Votre équipe a une mise à jour"
            info.body = "Ouvrez ShiftBrief pour consulter l’information."
            // Generic lock-screen previews; never include coworker names or photos.
            try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier:"shiftbrief.news."+item.id,content:info,trigger:nil))
        }
    }
    func clearRituals() async {
        let center = UNUserNotificationCenter.current()
        let old = await center.pendingNotificationRequests().filter { $0.identifier.hasPrefix(Self.prefix) }.map(\.identifier)
        center.removePendingNotificationRequests(withIdentifiers: old)
    }
    func reconcile(_ items: [TeamItem]) async {
        let center = UNUserNotificationCenter.current()
        let previous = await center.pendingNotificationRequests().filter { $0.identifier.hasPrefix(Self.prefix) }
        let now = Date.now
        guard isOnDuty(at: now), let until = UserDefaults.standard.object(forKey: "ServiceMode.until") as? Date else {
            center.removePendingNotificationRequests(withIdentifiers: previous.map(\.identifier)); return
        }
        var desired: [String: Date] = [:]
        for item in items where item.kind == .operation {
            guard let v = item.value(SharedOperation.self), v.kind.actionable, v.status != .done, let due = v.due else { continue }
            for (index,date) in [due,due.addingTimeInterval(90*60)].enumerated() where date > now && date < until {
                desired[Self.prefix + item.id + "." + String(index)] = date
            }
        }
        center.removePendingNotificationRequests(withIdentifiers: previous.filter { desired[$0.identifier] == nil }.map(\.identifier))
        for (id,date) in desired {
            if let old = previous.first(where: { $0.identifier == id }), let trigger = old.trigger as? UNCalendarNotificationTrigger,
               let next = trigger.nextTriggerDate(), abs(next.timeIntervalSince(date)) < 60 { continue }
            let content = UNMutableNotificationContent()
            content.title = "Une action reste à vérifier"
            content.body = "Ouvrez ShiftBrief pour consulter les priorités de votre équipe."
            let dt = Calendar.current.dateComponents([.year,.month,.day,.hour,.minute,.second], from: date)
            try? await center.add(UNNotificationRequest(identifier:id,content:content,trigger:UNCalendarNotificationTrigger(dateMatching:dt,repeats:false)))
        }
    }
}

struct ServiceModeView: View {
    @StateObject private var mode = ServiceMode.shared
    @EnvironmentObject private var cloud: TeamCloud
    let reference: TeamReference
    @State private var address = ""
    @State private var department = ""
    @State private var radius = 200.0
    @State private var hours = 8
    @AppStorage("ServiceMode.news") private var news = "Essentiel"
    @AppStorage("ServiceMode.scanVolunteer") private var scanVolunteer = false
    var body: some View {
        Form {
            Section("Votre service") {
                Stepper("Durée : \(hours) h", value: $hours, in: 1...12)
                Picker("Informations",selection:$news){ForEach(["Essentiel","Tout","Silence"],id:\.self){Text($0)}}
                if PlanningIntelligence.available { Toggle("Recevoir les demandes de relecture",isOn:$scanVolunteer) }
                if mode.isOnDuty() { Button("Terminer mon service", role: .destructive) { Task { await mode.stopLocally() } } }
                else { Button("Activer les rappels de ce poste") { Task { await mode.requestNotifications(); mode.startLocally(hours: hours); await mode.reconcile(cloud.items) } } }
                TextField("Votre secteur", text: $department)
                Button("Signaler ma disponibilité", systemImage: "person.crop.circle.badge.checkmark") {
                    Task { await mode.publishAvailability(reference:reference, sector:department, hours:hours) }
                }.disabled(!cloud.writable || department.trimmingCharacters(in:.whitespaces).isEmpty)
                Text("Aucun pointage. Les rappels concernent les actions ouvertes et s’arrêtent à la fin du service.").font(.footnote)
            }
            Section("Suggérer mon arrivée") {
                LabeledContent("Espace destinataire", value: cloud.name)
                TextField("Adresse du magasin", text: $address).textContentType(.fullStreetAddress)
                Slider(value: $radius, in: 100...500, step: 50)
                LabeledContent("Périmètre", value: "\(Int(radius)) m")
                Button("Activer la suggestion", systemImage: "location.circle") { Task { await mode.configure(address: address, radius: radius, group: reference, department: department, durationHours: hours) } }
                if mode.configured { Button("Désactiver la suggestion", role: .destructive) { mode.disableDetection() } }
                Text("L’adresse sert à détecter une proximité locale. Votre position exacte et les déplacements ne sont pas publiés. Le statut envoyé est volontaire et ne mesure pas votre temps de travail.").font(.footnote)
            }
            if let error = mode.error { Text(error).font(.footnote).foregroundStyle(.secondary) }
        }.navigationTitle("Mode en service")
    }
}
