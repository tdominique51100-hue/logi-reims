# Corrections 1.4.1 — fiche de conception (courte)

Validée par l'utilisateur le 20 décembre 2026 (« Oui » à la proposition en cinq points).

## Intention
Corriger les cinq petits défauts laissés de côté à la relecture de la 1.4.0, puis publier
une version corrective 1.4.1 (PC et Android) pour que les agents les reçoivent par la mise
à jour automatique.

## Objectifs
1. **Pluriel des compteurs** (téléphone, onglet Comparaison) : « 1 concordant », « 1 écart »,
   « 1 alerte » ; pluriel à partir de 2 ; « 0 » au singulier (usage français). Le PC affiche
   ses nombres à part de libellés fixes : rien à changer.
2. **Code inutile « Supprimé »** (téléphone, `gare_en_direct.dart`) : Carto Tchoo ne signale
   jamais une suppression ; le champ `supprime` (toujours faux) et ses branches sont retirés.
   Les trains supprimés se signalent toujours avec « Annuler le train ».
3. **Fiche de correction d'un départ** (téléphone, onglet Départs) : même habillage que la
   fiche d'un train de l'onglet Voies — panneau de voie et numéro en gros, ligne
   « terminus · prévu à HH:MM », intitulés en petites capitales (« RETARD MANUEL (MINUTES) »,
   « VOIE MODIFIÉE »), boutons de voie de la fiche Voies (« Programme » puis A à G),
   « Enregistrer » bleu nuit, « Annuler le train » / « Rétablir le train » à contour rouge,
   « Voir la gare sur Carto Tchoo » en lien. Mêmes mots qu'avant (la notice les cite) ;
   même comportement.
4. **Onglet des voies** (PC) : quand la fenêtre est trop basse pour toutes les voies, une
   barre de défilement verticale apparaît (et seulement alors) ; elle fait défiler ensemble
   les panneaux de voie et la frise. La molette garde son rôle (heures).
5. **Fenêtre « Destinations et colonnes Excel »** (PC) : sa hauteur est limitée à l'écran
   (moins une marge pour la barre des tâches) ; les boutons, placés en bas, restent visibles.

Et : version **1.4.1** partout (PC, `pubspec.yaml` 1.4.1+7, `version.dart`) ; la notice
Android est refaite pour les écrans changés (fiche de correction, compteurs) ; numéros de
version des notices à jour.

## Non-objectifs
Aucune autre évolution ; pas de changement de comportement des saisies, des alarmes ni de
la comparaison.

## Contraintes
Textes en français ; tests pour les points 1, 2 et 5 (calcul de hauteur) ; build, tests,
analyse et format verts sur PC et téléphone.

## Approches
- Fiche de correction : (A) reprendre les éléments de la fiche Voies (choisi : cohérence,
  style déjà validé) ; (B) un nouveau dessin propre à la fiche — écarté, rien à gagner.
- Défilement des voies : (A) barre qui n'apparaît que si nécessaire (choisi : l'écran normal
  ne change pas) ; (B) barre toujours visible — écartée, elle encombre et changerait les
  captures ; (C) réduire la hauteur des lignes — écartée, moins lisible.

## Laissé au constructeur
Détails de mise en page de la fiche, nom des fonctions utilitaires.
