import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct CatalogArticle: Codable, Equatable, Identifiable {
    let title: String
    let reference: String
    let family: String
    let barcode: String
    let confirmation: String
    var id: String { [title, reference, family, barcode].joined(separator: "|") }
    enum Provenance: Equatable { case confirmedLabel, unverified }
    var provenance: Provenance {
        // Exact explicit confirmation, not a substring, checksum, or generated digit pattern.
        confirmation == "Confirmé par l’étiquette" ? .confirmedLabel : .unverified
    }
    func modulesForScan(labelVerifiedLocally: Bool = false) -> [Bool]? {
        guard provenance == .confirmedLabel || labelVerifiedLocally else { return nil }
        return EAN8.modules(barcode)
    }
}
struct CatalogSnapshot: Codable, Identifiable, Equatable {
    var id = UUID()
    var checkedAt = Date.now
    var articles: [CatalogArticle]
    static func parseTSV(_ text: String) throws -> [CatalogArticle] {
        let lines = text.split(whereSeparator: \.isNewline)
        guard !lines.isEmpty, lines.count <= 10_000 else { throw TeamError.tooLarge }
        let rows = try lines.map { line -> CatalogArticle in
            let values = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            guard values.count == 4 || values.count == 5,
                  !values[0].isEmpty, !values[1].isEmpty,
                  values[3].count == 8, values[3].allSatisfy({ $0.isASCII && $0.isNumber }),
                  values.allSatisfy({ $0.count <= 300 }) else { throw TeamError.privateData }
            return CatalogArticle(title: values[0], reference: values[1], family: values[2], barcode: values[3], confirmation: values.count == 5 ? values[4] : "Code calculé : non confirmé par l’étiquette")
        }
        // Keep distinct variants, including shared PLUs; only exact duplicates are invalid.
        guard Set(rows.map(\.id)).count == rows.count else { throw TeamError.invalidGroup }
        return rows
    }
    struct Difference: Equatable {
        let added: Int
        let removed: Int
        let revised: Int
        var identical: Bool { added == 0 && removed == 0 && revised == 0 }
    }
    func difference(from previous: CatalogSnapshot?) -> Difference {
        let old = Dictionary((previous?.articles ?? []).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let new = Dictionary(articles.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return Difference(added: new.keys.filter { old[$0] == nil }.count,
                          removed: old.keys.filter { new[$0] == nil }.count,
                          revised: new.keys.filter { old[$0] != nil && old[$0] != new[$0] }.count)
    }
    var isShareable: Bool {
        !articles.isEmpty && articles.count <= 2_500 &&
        Set(articles.map(\.id)).count == articles.count &&
        articles.allSatisfy { $0.barcode.count == 8 && $0.barcode.allSatisfy { $0.isASCII && $0.isNumber } && !$0.confirmation.isEmpty }
    }
}

// Encode only the presented EAN-8 digits; never generate or repair a reference.
enum EAN8 {
    private static let left = ["0001101","0011001","0010011","0111101","0100011","0110001","0101111","0111011","0110111","0001011"]
    static func valid(_ code: String) -> Bool {
        let digits = code.compactMap(\.wholeNumberValue)
        guard digits.count == 8, code.count == 8, code.allSatisfy({ $0.isASCII && $0.isNumber }) else { return false }
        let sum = digits.prefix(7).enumerated().reduce(0) { $0 + $1.element * ($1.offset.isMultiple(of: 2) ? 3 : 1) }
        return (10 - sum % 10) % 10 == digits[7]
    }
    static func modules(_ code: String) -> [Bool]? {
        guard valid(code) else { return nil }
        let d = code.compactMap(\.wholeNumberValue)
        let a = d.prefix(4).map { left[$0] }.joined()
        let b = d.suffix(4).map { left[$0].map { $0 == "0" ? "1" : "0" }.joined() }.joined()
        return ("101" + a + "01010" + b + "101").map { $0 == "1" }
    }
}

struct PrivateCatalogView: View {
    @EnvironmentObject private var cloud: TeamCloud
    let reference: TeamReference
    @State private var search = ""
    @State private var selection = "Toutes"
    @State private var importing = false
    @State private var pending: CatalogSnapshot?
    @State private var error: String?
    @State private var busy = false
    private var current: (TeamItem, CatalogSnapshot)? {
        cloud.items.filter { $0.kind == .catalogue }.compactMap { item in item.value(CatalogSnapshot.self).map { (item,$0) } }.max { $0.1.checkedAt < $1.1.checkedAt }
    }
    var body: some View {
        List {
            Section {
                if let snapshot = current?.1 {
                    LabeledContent("Dernier import", value: snapshot.checkedAt.formatted(date: .abbreviated, time: .shortened))
                    Text("\(snapshot.articles.count) fiches · consultation privée").font(.caption).foregroundStyle(.secondary)
                } else { Text("Aucun catalogue partagé dans cet espace.") }
                if reference.owned && cloud.writable {
                    Button("Importer un catalogue TSV", systemImage: "square.and.arrow.down") { importing = true }.disabled(busy)
                }
                if let error { Text(error).font(.footnote).foregroundStyle(.red) }
            }
            if let snapshot = current?.1 {
                Section("Familles") {
                    Picker("Famille", selection: $selection) {
                        ForEach(["Toutes"] + Set(snapshot.articles.map { $0.family.components(separatedBy: " · ").first ?? $0.family }).sorted(), id: \.self) { Text($0) }
                    }
                }
                Section("Articles") {
                    ForEach(snapshot.articles.filter { row in
                        (selection == "Toutes" || row.family.hasPrefix(selection)) &&
                        (search.isEmpty || [row.title,row.reference,row.barcode].contains { $0.localizedCaseInsensitiveContains(search) })
                    }) { article in
                        NavigationLink { CatalogDetail(article: article) } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(article.title)
                                Text(article.reference + " · " + article.family).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Catalogue").searchable(text: $search, prompt: "Produit ou code")
        .fileImporter(isPresented: $importing, allowedContentTypes: [.tabSeparatedText, .plainText]) { result in
            do {
                let url = try result.get()
                let accessible = url.startAccessingSecurityScopedResource()
                defer { if accessible { url.stopAccessingSecurityScopedResource() } }
                let text = try String(contentsOf: url, encoding: .utf8)
                var value = CatalogSnapshot(articles: try CatalogSnapshot.parseTSV(text))
                if let current {
                    value.id = current.1.id
                    guard !value.difference(from: current.1).identical else { error = "Ce catalogue est déjà importé à l’identique. Aucune modification."; return }
                }
                pending = value
            } catch { self.error = "Le fichier ne correspond pas au format attendu. Aucun article modifié." }
        }
        .confirmationDialog("Partager uniquement dans \(cloud.name) ?", isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }), titleVisibility: .visible, presenting: pending) { snapshot in
            Button("Confirmer \(snapshot.articles.count) fiches") {
                busy = true; Task { @MainActor in
                    defer { busy = false }
                    if !(await cloud.save(snapshot, kind: .catalogue, original: current?.0, in: reference)) { error = cloud.error }
                }
            }
            Button("Annuler", role: .cancel) {}
        } message: { snapshot in
            let delta = snapshot.difference(from:current?.1)
            Text("\(delta.added) nouvelles fiches ou variantes, \(delta.removed) retirées, \(delta.revised) mentions modifiées. L’import remplace la copie privée uniquement. Vérifiez le périmètre et vos droits de partage. Le catalogue source n’est jamais modifié.")
        }
    }
}
private struct CatalogDetail: View {
    let article: CatalogArticle
    @State private var labelVerified = false
    @State private var showCheck = false
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Text(article.title).font(.title2.weight(.semibold))
                LabeledContent("Référence", value: article.reference).font(.headline)
                Text(article.family).font(.subheadline).foregroundStyle(.secondary)
                if let modules = article.modulesForScan(labelVerifiedLocally: labelVerified) {
                    VStack(spacing: 10) {
                        Canvas { context, size in
                            let width = size.width / CGFloat(modules.count+14)
                            for (i, black) in modules.enumerated() where black {
                                context.fill(Path(CGRect(x: CGFloat(i+7)*width, y: 0, width: width, height: size.height)), with: .color(.black))
                            }
                        }.frame(height: 124).accessibilityHidden(true)
                        Text(article.barcode).font(.title.monospacedDigit()).foregroundStyle(.black)
                    }.padding().background(.white, in: RoundedRectangle(cornerRadius: 16)).accessibilityLabel("EAN-8 " + article.barcode)
                } else {
                    Text(article.barcode).font(.title.monospacedDigit())
                    if EAN8.valid(article.barcode) {
                        Text("Code à vérifier sur l’étiquette du produit. Le format EAN seul ne confirme pas la référence en caisse.").foregroundStyle(.orange)
                        Button("Afficher après vérification", systemImage: "barcode") { showCheck = true }.buttonStyle(.bordered)
                    } else {
                        Text("Clé EAN non valide. Ne pas scanner : vérifiez la fiche source.").foregroundStyle(.orange)
                    }
                }
                Label(article.confirmation, systemImage: "exclamationmark.triangle")
                    .font(.subheadline).foregroundStyle(.secondary)
                Button("Copier la référence", systemImage: "doc.on.doc") { UIPasteboard.general.string = article.reference }
                    .buttonStyle(.bordered)
            }.padding()
        }.navigationTitle("Fiche article").navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Vérifier le code", isPresented:$showCheck, titleVisibility:.visible) {
            Button("J’ai vérifié le code et la variante") { labelVerified = true }
            Button("Annuler", role:.cancel) {}
        } message: {
            Text("Comparez les huit chiffres avec l’étiquette du produit. L’affichage est temporaire, il ne change ni la source ni le statut partagé.")
        }
    }
}
