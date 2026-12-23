import Foundation
import CryptoKit
import SwiftUI

struct RitualTemplate: Identifiable, Codable, Equatable {
    var id = UUID()
    var title = ""
    var department = ""
    var author = ""
    var hour: Int = 9
    var minute: Int = 0
    var weekdays: Set<Int> = [2,3,4,5,6,7] // Calendar weekday 1 is Sunday.
    var enabled = true
    var isShareable: Bool {
        !title.isEmpty && !author.isEmpty && !department.isEmpty &&
        [title, department, author].allSatisfy(MeetingReport.isOperationalText) &&
        (0...23).contains(hour) && (0...59).contains(minute) && !weekdays.isEmpty && weekdays.allSatisfy { (1...7).contains($0) }
    }
    func occurrence(on day: Date, calendar: Calendar = .current) -> SharedOperation? {
        guard enabled, isShareable, weekdays.contains(calendar.component(.weekday, from: day)),
              let due = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day) else { return nil }
        // Stable key per template and day; all group members converge on the same record.
        let components = calendar.dateComponents([.year,.month,.day], from: day)
        let key = "\(id.uuidString)-\(components.year ?? 0)-\(components.month ?? 0)-\(components.day ?? 0)"
        let d = Array(SHA256.hash(data: Data(key.utf8)).prefix(16))
        let identifier = UUID(uuid: (d[0],d[1],d[2],d[3],d[4],d[5],d[6],d[7],d[8],d[9],d[10],d[11],d[12],d[13],d[14],d[15]))
        return SharedOperation(id: identifier, kind: .ritual, title: title, department: department, author: author, created: calendar.startOfDay(for: day), due: due)
    }
}
struct RitualSettings: View {
    @EnvironmentObject private var cloud: TeamCloud
    let reference: TeamReference
    let profile: String
    @State private var draft: RitualTemplate?
    @State private var editing: TeamItem?
    private var templates: [TeamItem] { cloud.items.filter { $0.kind == .ritualTemplate } }
    var body: some View {
        List {
            Section {
                Text("Chaque rituel crée une tâche par rayon et par journée. Les mêmes validations sont partagées. Les contrôles officiels restent dans les outils de l’entreprise.").font(.footnote).foregroundStyle(.secondary)
                ForEach(templates) { item in
                    if let template = item.value(RitualTemplate.self) {
                        Button {
                            editing = item; draft = template
                        } label: {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(template.title)
                                Text(template.department + " · " + String(format: "%02d:%02d",template.hour,template.minute) + (template.enabled ? "" : " · Désactivé"))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }.disabled(!cloud.writable)
                    }
                }
            }
            if cloud.writable && !profile.isEmpty {
                Section("Modèles de départ") {
                    Button("Températures du matin") { create("Contrôle des températures (matin)", 9, 0) }
                    Button("Températures du soir") { create("Contrôle des températures (soir)", 17, 0) }
                    Button("Dates limites") { create("Contrôle des dates", 9, 0) }
                    Button("Surstock / hauteurs") { create("Traiter le surstock", 6, 0) }
                    Button("Charte fraîcheur") { create("Charte fraîcheur", 8, 0) }
                    Button("Nettoyage de fin de semaine") {
                        editing = nil; draft = RitualTemplate(title: "Préparer le nettoyage de fin de semaine",author:profile,hour:17,minute:0,weekdays:[5])
                    }
                    Button("Nouveau rituel", systemImage: "plus") { create("",9,0) }
                }
            }
        }.navigationTitle("Rituels d’équipe")
            .sheet(item: $draft, onDismiss: { editing = nil }) { value in
                RitualEdit(value: value, audience: cloud.name) { await cloud.save($0, kind: .ritualTemplate, original: editing, in: reference) }
            }
    }
    private func create(_ title: String, _ hour: Int, _ minute: Int) {
        editing = nil; draft = RitualTemplate(title:title,author:profile,hour:hour,minute:minute)
    }
}
private struct RitualEdit: View {
    @State var value: RitualTemplate
    let audience: String
    let save: (RitualTemplate) async -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var busy = false
    @State private var failure = false
    let weekdays = [(2,"Lundi"),(3,"Mardi"),(4,"Mercredi"),(5,"Jeudi"),(6,"Vendredi"),(7,"Samedi"),(1,"Dimanche")]
    var body: some View {
        NavigationStack {
            Form {
                Section { LabeledContent("Destinataires",value:audience); TextField("Nom du rituel",text:$value.title); TextField("Rayon concerné",text:$value.department) }
                Section("Horaire") {
                    DatePicker("Premier rappel", selection: Binding(get:{
                        Calendar.current.date(bySettingHour:value.hour,minute:value.minute,second:0,of:.now) ?? .now
                    },set:{ value.hour=Calendar.current.component(.hour,from:$0);value.minute=Calendar.current.component(.minute,from:$0)}),displayedComponents:.hourAndMinute)
                    Text("Une relance après 1 h 30 si le contrôle n'est pas confirmé.").font(.footnote)
                    ForEach(weekdays.indices,id: \.self) { i in
                        let day = weekdays[i]
                        Toggle(day.1,isOn:Binding(get:{value.weekdays.contains(day.0)},set:{ selected in
                            if selected { value.weekdays.insert(day.0) } else { value.weekdays.remove(day.0) }
                        }))
                    }
                    Toggle("Actif",isOn:$value.enabled)
                }
                if failure { Text("Enregistrement impossible.").foregroundStyle(.red) }
            }.navigationTitle("Rituel récurrent").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement:.cancellationAction){ Button("Annuler"){dismiss()} }
                    ToolbarItem(placement:.confirmationAction){ Button("Enregistrer"){
                        busy=true;Task{@MainActor in defer{busy=false};if await save(value){dismiss()}else{failure=true}}
                    }.disabled(busy || !value.isShareable) }
                }
        }
    }
}
