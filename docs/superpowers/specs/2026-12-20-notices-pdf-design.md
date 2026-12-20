# Notices PDF 1.4.0 — PC et téléphone (conception courte)

Validé par l'utilisateur le 20 décembre 2026 (« Lancer les notices »).

## Intention
Refaire proprement le tutoriel PDF, avec une notice à part pour le téléphone.
Lecteurs : agents de la gare de Reims qui découvrent l'outil, pas des
informaticiens. Les images doivent montrer exactement ce qu'ils verront dans
la version 1.4.0 (nouvel habillage), avec des repères numérotés.

## Les deux documents
1. `docs/Notice_Logi_Reims.pdf` (PC, même nom qu'avant, refaite entièrement) :
   charger le programme ; départs et cause réelle des retards ; saisies au clic
   droit ; les trois alarmes (départ, convergence, voie V) et l'acquittement ;
   convergences ; occupation des voies (changer de voie, annuler, réutilisation
   du matériel) ; comparaison Carto Tchoo ; réglages (destinations, colonnes,
   gare UIC) ; mises à jour ; que faire en cas de panne réseau ; fiche mémo.
2. `docs/Notice_Logi_Reims_Android.pdf` (nouvelle) : installer l'appli
   (autoriser l'installation) ; charger le programme ; les quatre onglets et la
   fiche d'un train ; les alarmes et ACQUITTER ; « Garder actif » et « Fin de
   service » ; réglages pour des alarmes fiables (batterie « Non restreinte »,
   alarmes à l'heure exacte) ; mises à jour.
Les deux PDF sont joints à la publication GitHub ; `LISEZ-MOI-ANDROID.txt`
reste court et renvoie au PDF.

## Approches
- A. Captures réelles du logiciel (PC sous écran virtuel, téléphone par
  l'aperçu web à la taille d'un téléphone), repères numérotés ajoutés par
  script, mise en page HTML → PDF. **Retenue** : images fidèles, refaisables
  à chaque version.
- B. Maquettes dessinées : plus jolies mais fausses dès que l'interface bouge.
- C. Document Word : pas de chaîne refaisable, rendu variable.

## Décisions
- Une seule journée de démonstration pour les deux notices : le 2 décembre
  2026 (relevé Carto Tchoo réel enregistré). Le programme de démonstration
  reçoit les colonnes Evo Voie, Matériel, Réutilisation, Voie et Divers pour
  montrer la réutilisation du matériel, une mise en place depuis le garage, une
  durée estimée, un chevauchement et une arrivée sur la voie V.
- Habillage de la charte 1.4.0 : bleu nuit, jaune signal, fond gris clair,
  police Barlow (libre, déjà dans l'appli). Repères numérotés en jaune signal
  cerclé de bleu nuit (visibles sur fond clair comme sur le bandeau bleu nuit).
- Les écrans Android du système (installation, batterie) ne peuvent pas être
  capturés ici : étapes écrites pas à pas, avec les libellés exacts d'Android.
- Rien de TrainTracker (version abandonnée).

## Laissé au constructeur
Ordre exact des pages, choix des captures secondaires, textes des légendes.
