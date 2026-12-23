import SwiftUI
import FoundationModels

struct ManagerGuideArticle: Identifiable {
    let id: String
    let topic: String
    let title: String
    let example: String
    let rule: String
    let steps: [String]
    let avoid: String
    let article: String
    let url: URL
    var searchText: String { [title, topic, example, rule, article, steps.joined(separator: " ")].joined(separator: " ") }
    static let verified = "23 décembre 2026"
    static let library: [Self] = [
        .init(id: "pause", topic: "Organisation du travail", title: "Organiser les pauses", example: "Une équipe travaille de 5 h à 13 h. Le rayon doit rester couvert sans supprimer les pauses.",
              rule: "Pour un salarié adulte, une pause continue d’au moins vingt minutes doit être organisée lorsque le travail de la journée atteint six heures. L’accord applicable peut prévoir un temps supérieur. Les jeunes travailleurs bénéficient de protections particulières.",
              steps: ["Prévoir les pauses dans le planning avant la prise de poste.", "Échelonner les départs et prévoir un relais pour maintenir le service.", "Vérifier la convention collective, les accords et la situation des mineurs ou apprentis avec les RH.", "Si imprévu, réorganiser la couverture sans supprimer la pause obligatoire."],
              avoid: "Repousser indéfiniment une pause à cause d’une livraison ou d’un afflux de clients.", article: "Code du travail L3121-16 et L3121-17", url: URL(string:"https://www.legifrance.gouv.fr/codes/id/LEGISCTA000033020449")!),
        .init(id: "repos", topic: "Organisation du travail", title: "Repos entre deux postes", example: "Une personne ferme le magasin, puis doit participer à l’ouverture du lendemain.",
              rule: "Le repos quotidien ordinaire est d’au moins onze heures d’affilée. Des exceptions légales ou conventionnelles précisément encadrées existent ; un besoin de service ne constitue pas à lui seul une dérogation.",
              steps: ["Comparer l’heure réelle de fin et celle de reprise prévue.", "Chercher un relais ou déplacer le créneau si le repos est insuffisant.", "Avant toute exception, vérifier le cadre applicable avec les RH."],
              avoid: "Supposer qu’un salarié volontaire permet d’écarter les règles de repos.", article: "Code du travail L3131-1", url: URL(string:"https://www.legifrance.gouv.fr/codes/article_lc/LEGIARTI000033020918/")!),
        .init(id:"syndicat",topic:"Relations sociales",title:"Respecter les droits syndicaux",example:"Un représentant du personnel informe le manager qu’il doit utiliser des heures de délégation.",
              rule:"L’activité syndicale et l’appartenance à un syndicat ne doivent pas influencer les décisions d’affectation, de travail, d’accès à la formation, de rémunération ou de discipline. Les modalités applicables au mandat sont à vérifier, pas à inventer.",
              steps:["Écouter la demande sans jugement.", "Prévoir le relais opérationnel nécessaire et consulter le référent RH si le cadre du mandat n’est pas clair.", "Ne partager que les informations nécessaires à l’organisation, jamais l’appartenance syndicale dans le groupe."],
              avoid:"Retirer une opportunité, modifier les horaires ou sanctionner une personne en raison de son activité syndicale.",article:"Code du travail L2141-5",url:URL(string:"https://www.legifrance.gouv.fr/codes/article_lc/LEGIARTI000035653309/")!),
        .init(id:"discrimination",topic:"Relations sociales",title:"Décider sans discrimination",example:"Vous devez choisir un équipier pour une formation ou une nouvelle responsabilité.",
              rule:"Les décisions professionnelles ne doivent pas reposer sur un motif discriminatoire protégé par la loi, par exemple l’origine, le sexe, la grossesse, l’état de santé, le handicap, la religion ou l’activité syndicale.",
              steps:["Définir des critères directement liés à la mission.", "Appliquer les mêmes critères à toutes les personnes concernées.", "Éviter de demander ou conserver des informations personnelles qui ne sont pas nécessaires.", "En cas de doute, consulter les RH avant toute décision."],
              avoid:"Confondre une appréciation personnelle avec une compétence professionnelle observable.",article:"Code du travail L1132-1",url:URL(string:"https://www.legifrance.gouv.fr/codes/article_lc/LEGIARTI000038590044/")!),
        .init(id:"harcelement",topic:"Relations sociales",title:"Réagir à un signalement",example:"Un équipier signale des humiliations répétées ou une dégradation de ses conditions de travail.",
              rule:"Le harcèlement moral vise notamment des agissements répétés susceptibles de porter atteinte aux droits, à la dignité, à la santé ou à l’avenir professionnel. Le manager ne doit ni banaliser le signalement ni se substituer à une enquête.",
              steps:["Écouter et prendre le signalement au sérieux.", "Recueillir les faits utiles avec discrétion et prévenir les interlocuteurs habilités.", "Protéger l’auteur du signalement des représailles et éviter sa diffusion dans le fil collectif.", "En cas de danger immédiat, appliquer le dispositif d’urgence."],
              avoid:"Demander à la personne de régler seule le problème ou diffuser son témoignage à toute l’équipe.",article:"Code du travail L1152-1 et suivants",url:URL(string:"https://www.legifrance.gouv.fr/codes/article_lc/LEGIARTI000006900818/")!),
        .init(id:"discipline",topic:"Relations sociales",title:"Recadrer sans dépasser son rôle",example:"Un équipier ne respecte pas une consigne de rangement.",
              rule:"Il faut distinguer le rappel oral d’une règle et une sanction disciplinaire. Les sanctions pécuniaires sont interdites ; les mesures disciplinaires relèvent d’un pouvoir et d’une procédure définis.",
              steps:["Vérifier les faits et entendre la personne à l’écart du groupe.", "Expliquer la consigne et le résultat attendu, sans humiliation.", "Si une sanction est envisagée, transmettre les éléments factuels à la personne habilitée et aux RH.", "Respecter les règles de confidentialité ; ne pas constituer de dossier disciplinaire dans ShiftBrief."],
              avoid:"Imposer une amende, menacer publiquement ou inventer sa propre sanction.",article:"Code du travail L1331-1, L1331-2, L1332-1 et suivants",url:URL(string:"https://www.legifrance.gouv.fr/codes/id/LEGISCTA000006160717")!),
        .init(id:"securite",topic:"Sécurité et terrain",title:"Réagir à un danger",example:"Un chariot est en panne dans une allée où circulent des clients.",
              rule:"L’employeur est tenu d’organiser la prévention et les moyens adaptés pour protéger la santé et la sécurité au travail. La responsabilité opérationnelle du manager consiste à appliquer les consignes et escalader le risque.",
              steps:["Sécuriser la zone sans vous exposer.", "Prévenir le service habilité et suivre la procédure de l’établissement.", "Prévenir les collègues concernés avec une information opérationnelle minimale.", "Vérifier la résolution avant la remise en service selon les consignes."],
              avoid:"Utiliser un équipement dangereux pour gagner du temps ou considérer un message dans ShiftBrief comme un dispositif officiel de sécurité.",article:"Code du travail L4121-1",url:URL(string:"https://www.legifrance.gouv.fr/codes/article_lc/LEGIARTI000035640828/")!)
    ]
}
struct ManagerGuideView: View {
    @State private var search = ""
    var body: some View {
        List {
            Section { Text("Repères pratiques pour managers en France. Consultez aussi les accords et procédures qui vous sont applicables.").font(.footnote).foregroundStyle(.secondary) }
            ForEach(["Organisation du travail","Relations sociales","Sécurité et terrain"], id: \.self) { topic in
                let articles = ManagerGuideArticle.library.filter { $0.topic == topic && (search.isEmpty || $0.searchText.localizedCaseInsensitiveContains(search)) }
                if !articles.isEmpty {
                    Section(topic) {
                        ForEach(articles) { article in NavigationLink(article.title) { ManagerGuideDetail(article: article) } }
                    }
                }
            }
            Section {
                Link("Identifier ma convention collective (IDCC)", destination: URL(string:"https://code.travail.gouv.fr/outils/convention-collective")!)
                Text("Le cadre de branche et les accords d’entreprise peuvent compléter ces fiches. Aucun IDCC n’est attribué automatiquement.").font(.footnote).foregroundStyle(.secondary)
            }
        }.navigationTitle("Guide du manager").searchable(text: $search, prompt: "Pause, repos, sécurité…")
    }
}
private struct ManagerGuideDetail: View {
    let article: ManagerGuideArticle
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Text(article.title).font(.largeTitle.weight(.semibold))
                Group { Text("Situation de terrain").font(.headline); Text(article.example) }
                Group { Text("La règle").font(.headline); Text(article.rule) }
                Text("Les bons réflexes").font(.headline)
                ForEach(Array(article.steps.enumerated()), id: \.offset) { index, step in
                    HStack(alignment: .top, spacing: 12) { Text(String(index+1)).font(.headline).foregroundStyle(.tint); Text(step) }
                }
                Group { Text("À éviter").font(.headline); Text(article.avoid) }
                Divider()
                Text("Vérifié avec les textes publics le " + ManagerGuideArticle.verified).font(.caption).foregroundStyle(.secondary)
                Link(article.article, destination: article.url)
                Text("Information générale, pas de conseil juridique personnalisé. En cas de situation complexe, rapprochez-vous des RH ou d’un professionnel du droit.").font(.footnote).foregroundStyle(.secondary)
            }.padding()
        }.navigationBarTitleDisplayMode(.inline)
    }
}
