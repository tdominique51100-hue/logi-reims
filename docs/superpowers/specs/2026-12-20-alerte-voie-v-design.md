# Version 1.4.0 (avec la refonte graphique) : alerte voie V, vraie cause du retard, fin de la version TrainTracker24, nouveau tuto PDF

Les deux dernières parties (« Fin de la version TrainTracker24 » et
« Nouveau tuto PDF ») sont en bas du document.

## Pourquoi

- **Voie V** : pour un train qui arrive sur la voie V, l'itinéraire doit être
  ouvert à la main. Rien ne le rappelle aujourd'hui : le train n'apparaît que
  dans le graphique des voies. Il faut une alarme.
- **Origine du retard** : l'agent veut lire la raison du retard, pas le nom
  de la source. Aujourd'hui, la colonne affiche « Carto Tchoo · cause », souvent
  coupée après « Carto Tchoo ».

## Règle voie V (décidée par l'utilisateur)

Une ligne du programme qui a une heure dans la colonne **Arrivée** et **V**
dans la colonne **Voie** déclenche une alerte, quelle que soit la provenance
(Champagne-Ardenne TGV, Épernay, Lunéville ou une autre). La voie V n'a pas
de convergence : les convergences restent limitées aux voies A à G.

Exemple réel (feuille du 20/12/2026) : `839653 · arrivée 08:52 · voie V ·
CHAMP. TGV → REIMS · SP · matériel 1 Z27500 · pr 720594 09:37 V`. L'alerte
sonne à 08:47.

## Choix faits pour l'utilisateur (à corriger s'il le faut)

- **Quand** : de 5 minutes avant l'arrivée prévue jusqu'à l'heure d'arrivée,
  comme les convergences. Heure du programme : les retards ne la décalent pas.
  Seulement le jour du programme.
- **Saisies à la main** : la voie saisie compte. Un train déplacé vers V
  déclenche l'alerte ; un train sorti de V, ou annulé, n'en déclenche pas.
- **Une seule alerte par train et par heure** : les deux lignes d'un même
  train (tête et queue) n'en donnent qu'une.
- **Texte** (PC et téléphone) :
  - titre : « ITINÉRAIRE MANUEL · VOIE V » ;
  - message : « Train 839653 arrive voie V à 08:52 · provenance CHAMP. TGV »,
    puis « Réutilisation : 720594 à 09:37 » quand la feuille la donne, puis
    « Ouvrir l'itinéraire manuellement vers la voie V. Alerte basée sur le
    programme : vérifier l'IHM selon la consigne en vigueur. »
- **PC** : une troisième catégorie d'alarme, avec sa propre couleur (bleue) et
  son propre bouton d'acquittement. Le son, la touche Espace et la touche
  d'acquittement fonctionnent comme pour les autres alarmes. Elle s'affiche au
  milieu de chaque écran (les alertes Départ restent en haut, les convergences
  en bas).
- **Téléphone** : une notification programmée à l'heure de l'alerte, comme
  les autres, avec le même texte.
- **Cause du retard** (PC : colonne « Origine du retard » et alarme Départ ;
  téléphone : pastille du retard) : la cause d'abord, la source entre
  parenthèses, par exemple « Réutilisation d'un train (Carto Tchoo) ». Sans
  cause connue : « Carto Tchoo » comme aujourd'hui. « SNCF Live » et « Saisie
  manuelle » ne changent pas.
- Aide (section 5 « Alarmes ») mise à jour sur le PC et le téléphone.
  Pas de version à part : ces deux changements sortent dans la 1.4.0, avec
  la refonte graphique.

## Façons de faire envisagées

1. **Partir des lignes d'occupation des voies** (retenu). Elles sont déjà
   lues, toutes voies comprises, avec l'heure d'arrivée, la provenance, la
   réutilisation et la clé des saisies (voie modifiée, annulation).
2. Élargir la liste des arrivées aux voies hors A–G. Écarté : cette liste
   alimente les convergences, où la voie V ne doit pas entrer.

## Hors champ

Départs depuis la voie V (l'alerte « Départ dans 5 minutes » existante ne
change pas), mises en place sans heure d'arrivée, autres voies hors A–G,
décalage de l'alerte par les retards.

## Vérification

- PC : une fonction pure qui renvoie les alertes voie V d'une liste de lignes
  et des saisies, testée sur l'exemple 839653 (alerte de 08:47 à 08:52), un
  train déplacé vers V, un train sorti de V, un train annulé, une ligne V sans
  arrivée, et une tête et une queue du même train.
- Téléphone : les mêmes cas, et la même liste d'alertes que le PC sur la
  feuille d'essai.
- Cause du retard : tests sur le texte d'origine, avec et sans cause.

## Fin de la version TrainTracker24 (demandée par l'utilisateur)

Pourquoi : TrainTracker24 a fermé son interface et interdit l'accès
automatisé sans accord écrit (déjà constaté pour l'appli téléphone en 1.1.1).
La version PC TrainTracker ne peut plus marcher. Il ne reste qu'une version
PC : « Complet » (Carto Tchoo).

- Plus d'EXE « Logi_Reims_TrainTracker_Portable.exe » ni de notice
  TrainTracker dans la publication.
- Le code TrainTracker24 est retiré du logiciel PC : lecture du site, choix de
  la source, lanceur `logi_traintracker.py`, ses tests, la vérification réseau
  de la fabrication, les outils de la notice TrainTracker. Le logiciel n'a plus
  qu'une source en direct : Carto Tchoo.
- Le constat « Supprimé » de la comparaison venait seulement de TrainTracker24
  (Carto Tchoo ne publie pas les suppressions) : il disparaît. Les annulations
  saisies à la main ne changent pas.
- Le nom « Logi_Reims_Complet_Portable.exe » ne change pas : la vérification
  des mises à jour des postes actuels trouve toujours le lien direct.
- Postes qui ont la version TrainTracker 1.3.0 : elle annoncera la 1.4.0 ;
  comme son fichier n'existe plus, le bouton ouvre la page de la publication
  (comportement actuel, déjà testé). Les notes de version disent de prendre
  « Logi_Reims_Complet_Portable.exe ». Les réglages sont gardés : les deux
  versions utilisent le même dossier (`%LOCALAPPDATA%\LogiReims`).
- LISEZ-MOI, README, aide du logiciel et notes de version ne parlent plus que
  d'une version PC.

Vérification : tests PC verts après le retrait ; un test vérifie que le
fichier de mise à jour est celui de la version Complet ; la fabrication ne
produit plus qu'un EXE ; la publication ne contient plus de fichier
TrainTracker.

## Nouveau tuto PDF (demandé par l'utilisateur)

Constat sur le tuto actuel (`docs/Notice_Logi_Reims.pdf`, 27 pages, fait le
2 décembre pour la première version) :
- il ne montre ni l'onglet « Occupation des voies » (1.2.0), ni la
  vérification des mises à jour (1.2.0), ni la réutilisation du matériel
  (1.3.0), ni l'appli téléphone ;
- avec la refonte 1.4.0, toutes ses captures seront fausses, et il ne parle
  pas de l'alerte voie V ;
- plusieurs pages sont à moitié vides et les captures sont petites.

Décidé :
- deux tutos (celui de TrainTracker disparaît) : un pour le PC, un à part
  pour le téléphone (choix de l'utilisateur) ;
- chacun refait entièrement à partir de captures de la 1.4.0 au nouveau
  look, avec la même démonstration
  figée (2 décembre 2026, 8 h 30, programme et relevé Carto Tchoo d'essai) ;
- même habillage que le logiciel (bleu nuit, jaune signal, mêmes polices) ;
- toutes les fonctions de la 1.4.0 ;
- fait en dernier, une fois la refonte codée.

Tuto du PC (proposé, à confirmer) :
- plan : couverture ; « Logi Reims en une page » ; installer et mettre à
  jour ; prise de poste pas à pas ; un chapitre par onglet (Départs,
  Convergences, Occupation des voies, Comparaison Carto Tchoo) ; corriger un
  train ; les trois alarmes (départ, convergence, voie V) ; réglages ;
  dépannage ; raccourcis ; fiche mémo d'une page à imprimer ;
- une grande capture annotée par page, un sujet par page, pas de page à
  moitié vide.

Tuto du téléphone (proposé, à confirmer) :
- installer l'APK (autoriser l'installation depuis « Fichiers »), mettre à
  jour ; charger le programme Excel du jour ; un chapitre par onglet
  (Départs, Convergences, Voies, Comparaison) ; corriger un train ; les
  alarmes (départ, convergence, voie V) et l'autorisation des
  notifications ; réglages ; dépannage ; fiche mémo d'une page ;
- captures de l'appli elle-même, à la taille d'un téléphone, même
  démonstration que le PC ;
- format A4 comme le PC, pour pouvoir l'imprimer.

Noms des fichiers (mon choix) : `Notice_Logi_Reims.pdf` pour le PC (nom
inchangé) et `Notice_Logi_Reims_Android.pdf` pour le téléphone. Les deux
sont joints à la publication ; `LISEZ-MOI-ANDROID.txt` reste, en court, et
renvoie au tuto du téléphone.
