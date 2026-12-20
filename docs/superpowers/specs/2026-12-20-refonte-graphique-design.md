# Refonte graphique 1.4.0 (PC et téléphone)

Maquettes validées par l'utilisateur (« les maquettes c'est ok ») :
https://claude.ai/artifact/My4Khr6oKb4DqFayZpCibv — six planches : PC Départs,
PC Occupation des voies, téléphone Départs, téléphone Voies, téléphone fiche
d'un train, charte. Elles font foi pour l'allure ; ce document dit comment les
transposer.

## Pourquoi

Logi Reims sert au bureau, toute la journée, sur un PC (écran large) et un
téléphone Android. L'utilisateur veut « un nouvel habillage vraiment beau,
comme ce qu'on demande sur un produit très cher », sobre, inspiré de la
signalétique ferroviaire, sans logo ni charte SNCF.

## Façons de faire envisagées (choix de l'utilisateur : A)

- **A. Même organisation, nouvel habillage** (retenue) : mêmes onglets, mêmes
  tableaux, mêmes boutons au même endroit ; seuls couleurs, polices,
  bandeau, barres et pastilles changent. Rien à réapprendre.
- B. Réorganisation complète (tableau de bord) : plus moderne mais tout à
  réapprendre en poste.
- C. Thème sombre de salle de contrôle : écarté (usage de bureau, fond clair).

## Charte (commune PC et téléphone)

| Rôle | Couleur |
|---|---|
| Bleu nuit : bandeaux, panneaux de voie, bouton principal | #0B1F3A |
| Jaune signal : l'heure et le repère « maintenant », toujours sur bleu nuit | #FFC400 |
| Bleu à quai : train présent sur sa voie | #2952A3 |
| Rouge alerte : départ imminent, chevauchement | #B0122C (fond clair #FDECEE, texte #A50E26) |
| Orange retard : retard, départ proche | #9A4D00 / texte #7A3D00 / fond #FFE2BF (ligne #FFF5E8) |
| Gris annulé | #E3E6EA (texte #4B5563) |
| Sarcelle : arrivée seule | #0F766E |
| Violet : départ seul | #6D28D9 |
| Vert source à jour / orange source partielle / rouge source en panne | #2FBF71 / #F5A524 / #F0525F |
| Fond / cartes / bordures | #F2F3F5 / #FFFFFF / #E2E5EA |
| Encre / encre douce | #13171F / #5F6672 |

Police de signalétique : **Bahnschrift** sur le PC (fournie avec Windows 10 et
11 ; à défaut Segoe UI), **Barlow** et **Barlow Semi Condensed** sur le
téléphone (police libre OFL, intégrée à l'appli). Chiffres de même largeur
pour les heures et numéros. Repère « LR » jaune sur bleu nuit à la place de
l'icône dans le bandeau.

## PC (Tkinter)

- Bandeau bleu nuit de 76 px : repère LR, « LOGI REIMS » espacé, sous-titre
  « Gare de Reims · départs, convergences, occupation des voies » ; à droite
  les trois sources (point de couleur, nom, détail) séparées par un filet,
  puis l'heure en jaune et la date.
- Carte blanche des commandes : bouton principal bleu nuit « Ouvrir le
  programme Excel », écart maximal, « Actualiser » (bouton blanc bordé), nom du
  fichier, « Carte Carto Tchoo » à droite.
- Onglets soulignés (texte bleu nuit + trait de 3 px sous l'onglet choisi) au
  lieu des onglets gris.
- Barres d'outils des onglets : boutons légers (texte bleu, fond au survol).
- Compteurs : une seule carte blanche découpée en cases ; étiquette en
  capitales grises, valeur grande (rouge pour les retards, orange pour le
  retard maximal).
- Tableaux : en-têtes en capitales sur gris très clair, lignes de 40 px ;
  couleurs d'état de la charte (imminent : fond #FDECEE texte #A50E26 ; proche
  ou en retard : fond #FFF5E8 texte #8A4500 ; annulé : #F7F8FA texte gris).
- Occupation des voies : axe des heures sur bleu nuit (heures en blanc),
  pastille jaune de l'heure actuelle et trait bleu nuit ; panneaux de voie
  carrés (A à G pleins bleu nuit, autres voies dont V en contour), « ! » rouge
  sur une voie en chevauchement ; barres pleines bleu à quai, bleu pâle déjà
  passé, contour pointillé pour une durée estimée, rouge en chevauchement,
  gris barré si annulé, trait sarcelle / violet pour arrivée ou départ seul.
  Bande du bas « train sélectionné » (voie, numéros, heures, durée à quai,
  origine → destination) mise à jour au clic sur une barre ; clic droit ou
  double-clic inchangés.
- Alarmes : mêmes fenêtres et positions, couleurs de la charte (départ rouge
  #B0122C, voie V bleu à quai #2952A3, convergence orange #9A4D00), police de
  signalétique.
- Fenêtres de dialogue, aide, pied de page : police et couleurs de la charte.

## Téléphone (Flutter)

- Thème : polices Barlow intégrées, couleurs de la charte.
- En-tête bleu nuit : repère LR, « LOGI REIMS », boutons (programme,
  actualiser, réglages, quitter), dessous l'heure en jaune et deux voyants
  (Carto Tchoo, programme).
- Barre du bas : quatre onglets avec indicateur en pilule et pastille rouge
  du nombre d'alertes (Départs, Comparaison) comme aujourd'hui.
- Départs : puces de zone, bande de quatre compteurs, puis une carte par
  départ (heure à gauche, ancienne heure barrée si retard, terminus, numéro,
  pastilles d'état et de retard, panneau de voie à droite).
- Voies : même frise qu'au PC (axe bleu nuit, pastille jaune, panneaux de
  voie, barres) ; bouton « Légende » repliable ; toucher un train ouvre une
  fiche en bas d'écran (voie, numéros, arrivée / départ / durée, origine →
  destination, boutons de voie A à G, « Annuler le train »).
- Convergences, comparaison, réglages, bandeaux (mise à jour, alarme, hors
  service) : couleurs et polices de la charte.

## Hors champ

- Aucune fonction nouvelle ni retirée en dehors de la bande « train
  sélectionné » du PC et de la fiche du téléphone (présentes sur les
  maquettes validées).
- Pas de thème sombre.
- Le tuto PDF est refait après la refonte (document à part).

## Vérification

- Tests PC et téléphone verts ; `flutter analyze` et le format sans remarque.
- Un test vérifie le choix de police du PC (Bahnschrift si présente, sinon
  Segoe UI) et que la charte du PC et celle du téléphone ont les mêmes
  valeurs.
- Captures réelles comparées aux maquettes : PC sous écran virtuel
  1440 × 900 (horloge figée), téléphone par l'aperçu web 390 × 844.
