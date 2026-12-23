import Foundation

/// A shared operational record, not a personnel or sales-performance record.
struct SharedOperation: Codable, Identifiable, Equatable {
    enum Kind: String, Codable, CaseIterable {
        case action = "Action", ritual = "Rituel", handover = "Passation", announcement = "Information", message = "Discussion", training = "Formation", campaign = "Campagne", availability = "Disponibilité", scanHelp = "Aide à la lecture"
        var icon: String {
            switch self {
            case .action: return "checkmark.circle"
            case .ritual: return "clock.badge.checkmark"
            case .handover: return "arrow.left.arrow.right"
            case .announcement: return "megaphone"
            case .message: return "bubble.left"
            case .training: return "graduationcap"
            case .campaign: return "calendar.badge.clock"
            case .availability: return "person.crop.circle.badge.checkmark"
            case .scanHelp: return "document.viewfinder"
            }
        }
        var actionable: Bool { [.action, .ritual, .training, .campaign, .scanHelp].contains(self) }
    }
    enum Status: String, Codable, CaseIterable {
        case pending = "À traiter", handling = "Pris en charge", done = "Fait", review = "À revoir"
    }
    struct Change: Codable, Equatable, Identifiable {
        var id = UUID()
        var name: String
        var text: String
        var date = Date.now
    }
    var id = UUID()
    var kind: Kind = .action
    var title = ""
    var detail = ""
    var department = ""
    var author = ""
    var created = Date.now
    var due: Date?
    var status: Status = .pending
    var history: [Change] = []
    var acknowledgements: [String] = []
    var received: Int = 0
    var processed: Int = 0
    var returned: Int = 0
    var photo: Data?
    var photoExpiry: Date?
    var availabilityUntil: Date?
    struct TrainingMember: Codable, Equatable, Identifiable {
        var id = UUID()
        var name: String
        var completed = false
        var completedBy: String?
    }
    var trainees: [TrainingMember]? = nil
    var requiredTrainingCount: Int { trainees?.count ?? 0 }
    var completedTrainingCount: Int { trainees?.filter(\.completed).count ?? 0 }
    mutating func confirmTraining(_ member: UUID, by manager: String) {
        guard kind == .training, let index = trainees?.firstIndex(where: { $0.id == member }), trainees?[index].completed == false else { return }
        trainees?[index].completed = true
        trainees?[index].completedBy = manager
        if let name = trainees?[index].name { history.append(Change(name: manager, text: name + " : formation réalisée")) }
        if requiredTrainingCount > 0 && requiredTrainingCount == completedTrainingCount { status = .done }
    }

    var remaining: Int { max(0, received - processed - returned) }
    var isShareable: Bool {
        guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !author.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              [title, detail, department, author].allSatisfy(MeetingReport.isOperationalText),
              history.allSatisfy({ MeetingReport.isOperationalText($0.name) && MeetingReport.isOperationalText($0.text) }),
              acknowledgements.allSatisfy(MeetingReport.isOperationalText),
              received >= 0, processed >= 0, returned >= 0,
              processed <= received, returned <= received - processed,
              (photo?.count ?? 0) <= 135_000 else { return false }
        if kind == .training {
            guard let trainees, !trainees.isEmpty, trainees.count <= 100,
                  trainees.allSatisfy({ !$0.name.isEmpty && MeetingReport.isOperationalText($0.name) && MeetingReport.isOperationalText($0.completedBy ?? "") }) else { return false }
        } else if trainees != nil { return false }
        if photo != nil { guard let expiry = photoExpiry, expiry <= created.addingTimeInterval(7 * 86400) else { return false } }
        if kind == .availability { return availabilityUntil != nil && photo == nil }
        return true
    }
    func visiblePhoto(at date: Date = .now) -> Data? {
        guard let expiry = photoExpiry, date < expiry else { return nil }
        return photo
    }
    func isAvailable(at date: Date = .now) -> Bool {
        kind == .availability && status != .done && availabilityUntil.map { date < $0 } == true
    }
    mutating func record(_ status: Status, by name: String, at date: Date = .now) {
        self.status = status
        history.append(Change(name: name, text: status.rawValue, date: date))
    }
    mutating func acknowledge(by name: String) {
        guard !acknowledgements.contains(name) else { return }
        acknowledgements.append(name)
    }
}
