# ShiftBrief — bêta locale

Application iPhone native SwiftUI, iOS 26 ou plus récent. Aucun envoi TestFlight ni aucune publication n’est déclenché par GitHub Actions.

## Ouvrir dans Xcode
1. Cloner le dépôt public `yarobkl/ShiftBrief`.
2. Ouvrir la branche `setup/xcode-cloud` ; le projet Xcode y est déjà inclus.
3. Ouvrir `ShiftBrief.xcodeproj` et choisir le schéma `ShiftBrief`.
4. Pour tester sur un iPhone, choisir son équipe dans Signing & Capabilities. Pour TestFlight, vérifier son identifiant d’app et le profil de signature avant de configurer Xcode Cloud dans Xcode.

## Ce que couvre cette branche
- Planning local : saisie, modification, historique et import par photo/caméra. Vision lit le texte localement. Les lignes ne sont importées que si elles contiennent un nom, une date complète et deux heures dans la même ligne ; les autres restent à relire. Le brouillon ne remplace jamais le planning sans validation. Cela ne couvre pas encore les grilles hebdomadaires complexes ou Apple Intelligence.
- Carnet personnel local : tâches, notes et entretiens. Données séparées des fichiers de l’équipe, sauvegarde automatique de l’appareil exclue pour le dossier de données de ShiftBrief.
- Rondes, livraisons, dates et événements enregistrés sur l’iPhone. Rapports de rondes manuels XLSX et PDF par période et rayon.
- Le partage réel iCloud, les invitations et les alertes envoyées à un autre responsable ne sont pas activés. Les libellés de la démo et ses données fictives restent réservés au parcours de capture.

## Contrôle
GitHub Actions doit compiler et exécuter les vérifications sur simulateur iPhone 18 Pro, puis produire un enregistrement du parcours UI. La caméra physique, les exports dans Excel et la signature TestFlight nécessitent une validation distincte. La production de vues, l’exécution des tests et la publication sont des étapes indépendantes.

### Brief de relève

Dans **Équipe → Planning → Préparer le brief de relève**, choisis une date. Le brief distingue les créneaux à couvrir, les changements et l’équipe prévue. Pour signaler une absence, passe le créneau en **À couvrir** sans en saisir le motif. Le brief respecte la date et montre l’horaire du planning sans suggérer un remplaçant. Les faits restent sur l’iPhone ; le bouton de partage n’apparaît qu’après validation.

Si Apple Intelligence est disponible et que le brief contient 2 à 40 entrées, la priorisation facultative réorganise les entrées à l’intérieur de leurs sections. Le modèle Apple ne voit que des identifiants temporaires, des horaires et des types d’entrée, sans noms, rayons, photos ni notes. L’app ne reprend aucune phrase du modèle et rejette tout résultat qui invente, omet ou duplique une entrée. Le brief standard reste disponible sans Apple Intelligence.

### Première archive cloud

Utiliser la branche `setup/xcode-cloud`, `ShiftBrief.xcodeproj` et le schéma partagé `ShiftBrief`. Identifiant prévu : `fr.yaroconsulting.shiftbrief`. Le projet peut être ouvert dans Xcode 15 ; la compilation demande Xcode 26 ou plus récent. La première archive doit rester sans distribution.
