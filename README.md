# Logi Reims

Aide à l'exploitation pour la gare de Reims : départs à surveiller, alertes de
convergence sur plusieurs écrans, retards en direct (SNCF Live + Carto Tchoo)
et comparaison du programme Excel avec carto.tchoo.net.

## Récupérer l'EXE Windows
L'EXE portable (un seul fichier, sans installation ni droits administrateur)
est fabriqué automatiquement par GitHub Actions à chaque modification :
onglet **Actions** → « Logi Reims EXE » → dernière exécution → rubrique
**Artifacts** → `Logi_Reims_Complet_Portable`.

## Mode d'emploi
Notice illustrée : `docs/Notice_Logi_Reims.pdf` (PC) et
`docs/Notice_Logi_Reims_Android.pdf` (téléphone), jointes à chaque version
publiée. Voir aussi `LISEZ-MOI-SOURCE.txt` et l'aide intégrée au logiciel
(touche F1). Refaire les notices : `docs/notice/LISEZ-MOI.md`.

## Appli Android
Dossier `mobile/` (Flutter). L'APK est fabriqué par « Logi Reims Android »
(onglet **Actions**), voir `docs/Notice_Logi_Reims_Android.pdf` et, en
résumé, `mobile/LISEZ-MOI-ANDROID.txt`.

## Publier une nouvelle version (mises à jour automatiques)
Logi Reims PC et Android consultent au démarrage la dernière version publiée
sur la page **Releases** du dépôt et proposent de la télécharger.

1. Augmenter le numéro de version, le même partout : `APP_VERSION` dans
   `logi_convergences.py`, `version:` dans `mobile/pubspec.yaml` (et le
   nombre après le `+`, qui doit toujours augmenter) et `mobile/lib/version.dart`.
   Les tests vérifient que les trois sont identiques.
2. Fusionner ces modifications dans `main`.
3. Onglet **Actions** → « Publier une version » → **Run workflow** (branche
   `main`), en écrivant si besoin les nouveautés. Le workflow fabrique les deux
   EXE et l'APK puis crée la page `vX.Y.Z` avec ces fichiers.
