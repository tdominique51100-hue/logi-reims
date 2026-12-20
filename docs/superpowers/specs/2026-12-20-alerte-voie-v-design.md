# Version 1.4.0 (avec la refonte graphique) : alerte voie V et vraie cause du retard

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
