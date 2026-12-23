import SwiftUI
import PhotosUI
import VisionKit
import UIKit

struct SharedPlanningBatch: Identifiable, Codable {
    var id = UUID()
    var title = "Planning validé"
    var author: String
    var rows: [ShiftLine]
    var checkedAt = Date.now
    var sourceRequest: UUID?
    var isShareable: Bool {
        !author.isEmpty && !rows.isEmpty && rows.count <= 250 &&
        rows.allSatisfy { $0.valid && [$0.name,$0.department].allSatisfy(MeetingReport.isOperationalText) } &&
        Set(rows.map(PlanningEditor.identity)).count == rows.count
    }
}
struct SharedPlanningImport: View {
    @EnvironmentObject private var cloud: TeamCloud
    let reference: TeamReference
    let profile: String
    var request: TeamItem? = nil
    var incoming: Data? = nil
    @Environment(\.dismiss) private var dismiss
    @State private var photo: PhotosPickerItem?
    @State private var camera = false
    @State private var image: Data?
    @State private var review: ScanReview?
    @State private var busy = false
    @State private var error: String?
    @State private var askHelp = false
    @State private var privacyConfirmed = false
    var body: some View {
        NavigationStack {
            List {
                Section {
                    LabeledContent("Espace",value:cloud.name)
                    Text("Relisez les cellules avant d’enregistrer. L’information est destinée uniquement aux membres de cet espace.").font(.footnote)
                    if PlanningIntelligence.available { Label("Apple Intelligence disponible",systemImage:"sparkles") } else { Label("Lecture Vision et correction manuelle",systemImage:"text.viewfinder") }
                }
                Section("Importer") {
                    if request == nil {
                        PhotosPicker(selection:$photo,matching:.images){Label("Choisir une photo",systemImage:"photo")}
                        if VNDocumentCameraViewController.isSupported { Button("Scanner un planning",systemImage:"doc.viewfinder"){camera=true} }
                    }
                    if let image, let display = UIImage(data:image) { Image(uiImage:display).resizable().scaledToFit() }
                    if busy { ProgressView("Lecture du document…") }
                    if let error { Text(error).font(.footnote).foregroundStyle(.secondary) }
                    if let image { Button("Relancer la lecture"){Task{await read(image)}}.disabled(busy) }
                }
                if let review {
                    Section("Résultat à valider") {
                        LabeledContent("Créneaux proposés",value:String(review.shifts.count))
                        LabeledContent("Lignes incertaines",value:String(review.unresolved.count))
                        Button("Relire et valider",systemImage:"checklist"){showReview=true}
                        if request == nil && (!review.unresolved.isEmpty || review.shifts.isEmpty) && image != nil {
                            Button("Demander l’aide d’un collègue",systemImage:"person.2.wave.2"){askHelp=true}
                        }
                    }
                }
                Section { Button("Saisir manuellement",systemImage:"square.and.pencil"){review=ScanReview(shifts:[ShiftLine()]);showReview=true} }
            }.navigationTitle("Importer un planning")
                .toolbar { ToolbarItem(placement:.cancellationAction){Button("Fermer"){dismiss()}} }
                .task(id:photo) {
                    if let photo, let bytes = try? await photo.loadTransferable(type:Data.self) { await read(bytes) }
                }
                .task {
                    if let incoming, image == nil { await read(incoming) }
                }
                .fullScreenCover(isPresented:$camera){
                    PlanningCamera { result in camera=false; if case .success(let pages)?=result,let first=pages.first {Task{await read(first)}} }
                }
                .sheet(isPresented:$showReview) {
                    if let review {
                        ShiftReviewScreen(review:review.shifts.isEmpty ? ScanReview(shifts:[ShiftLine()],unresolved:review.unresolved) : review,commitLabel:"Partager le planning validé"){rows in
                            let batch=SharedPlanningBatch(author:profile,rows:rows,sourceRequest:request?.value(SharedOperation.self)?.id)
                            guard batch.isShareable else {return false}
                            let saved=await cloud.save(batch,kind:.planningBatch,in:reference)
                            if saved, let request, var original=request.value(SharedOperation.self) {
                                original.record(.done,by:profile); original.photo=nil; original.photoExpiry=nil
                                _=await cloud.save(original,kind:.operation,original:request,in:reference)
                            }
                            if saved { self.review=nil }
                            return saved
                        }
                    }
                }
                .confirmationDialog("Partager la photo avec \(cloud.name) ?",isPresented:$askHelp,titleVisibility:.visible) {
                    Button("Confirmer et demander une relecture"){Task{await shareHelp()}}
                    Button("Annuler",role:.cancel){}
                } message: {Text("Uniquement si vous êtes autorisé à partager ce planning avec TOUS les membres de cet espace. Les collègues compatibles pourront proposer une lecture.")}
        }
    }
    @State private var showReview=false
    private func read(_ bytes:Data) async {
        guard !busy else{return}; busy=true;defer{busy=false}
        image=bytes;error=nil
        do {
            let raw=try await PlanningOCR.read([bytes]); review=await PlanningIntelligence.assist(raw)
        } catch {review=ScanReview(unresolved:["Document non reconnu"]);self.error="La lecture reste incertaine ; vous pouvez demander une relecture ou saisir le planning."}
    }
    private func shareHelp() async {
        guard let image,let original=UIImage(data:image),cloud.ready,cloud.writable else{return}
        let scale=min(1,1600/max(original.size.width,original.size.height))
        let size=CGSize(width:original.size.width*scale,height:original.size.height*scale)
        let format=UIGraphicsImageRendererFormat(); format.scale=1
        let normalized=UIGraphicsImageRenderer(size:size,format:format).image{_ in original.draw(in:CGRect(origin:.zero,size:size))}
        var quality:CGFloat=0.8; var bytes=normalized.jpegData(compressionQuality:quality)
        while (bytes?.count ?? 0)>135_000 && quality>0.35 {quality-=0.1;bytes=normalized.jpegData(compressionQuality:quality)}
        guard let bytes,bytes.count<=135_000 else {error="Photo trop volumineuse pour une relecture fiable. Recadrez la zone à vérifier.";return}
        let now=Date.now
        let value=SharedOperation(kind:.scanHelp,title:"Relecture d’un planning",detail:"Lecture incertaine. Revoir la photo et publier les créneaux validés.",author:profile,created:now,photo:bytes,photoExpiry:now.addingTimeInterval(7*86400))
        if await cloud.save(value,kind:.operation,in:reference){dismiss()}else{error=cloud.error}
    }
}
struct SharedPlanningDetail: View {
    let batch: SharedPlanningBatch
    var body: some View {
        List {
            Section {Text("Validé par " + batch.author);Text(batch.checkedAt.formatted()).font(.caption).foregroundStyle(.secondary)}
            ForEach(batch.rows){row in
                VStack(alignment:.leading,spacing:4){Text(row.name);Text("\(row.day) · \(row.start)–\(row.end) · \(row.department)").font(.caption).foregroundStyle(.secondary)}
            }
        }.navigationTitle(batch.title)
    }
}
