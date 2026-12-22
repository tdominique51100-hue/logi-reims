# Version 1.5.0 : onglet Dévoiement, convergences qui suivent les voies modifiées

## Pourquoi

Après un retard, un train peut se retrouver sur une voie déjà prise. Il faut
alors dévoyer d'autres trains, ou le train en retard lui-même. Aujourd'hui,
l'agent fait ce calcul de tête : rien ne montre quels trains sont touchés, ni
si la nouvelle voie crée une convergence. Le but est de décider vite, sur le
moment, avec le moins de changements de voie possible.

## Décidé par l'utilisateur

- Un nouvel onglet **Dévoiement**.
- Il traite deux cas :
  1. le train en retard est encore à quai quand le train suivant arrive sur sa voie ;
  2. le train en retard arrive sur une voie déjà prise par un autre train.
- **Toutes les voies A à G conviennent, et V aussi.** Il n'y a pas de limite
  de longueur ni de côté.
- Le bouton « Proposer » fait une **recherche complète** : il garantit le
  minimum de changements.
- **Les convergences et leurs alarmes suivent les voies modifiées**, sur PC
  comme sur le téléphone.

## Objectifs

- Montrer, retards compris, chaque voie occupée par deux trains à la fois.
- Proposer la solution qui règle ces problèmes avec le moins de trains
  déplacés, sans créer de convergence.
- Permettre d'essayer un changement à la main et d'en voir l'effet avant de
  l'appliquer.
- Appliquer en un clic. Le changement devient une voie modifiée, comme dans les
  onglets Départs et Voies, et il est visible partout.
- Avoir les mêmes règles et les mêmes propositions sur PC et sur téléphone.

## Hors sujet

- L'onglet Voies garde les heures du programme : il ne montre pas les retards.
- L'onglet Convergences garde aussi les heures du programme : ses alarmes ne
  sont pas décalées par les retards.
- Aucune contrainte de longueur ou d'accès des voies.
- Pas d'historique des dévoiements, pas d'envoi de la proposition à quelqu'un.
- Aucune nouvelle bibliothèque.

## À éviter absolument

- Proposer de déplacer un train déjà à quai.
- Appliquer un changement sans un clic de l'agent.
- Un calcul qui fige l'écran : la proposition doit arriver en moins d'une
  seconde sur le PC.
- Que le PC et le téléphone donnent des propositions différentes pour les
  mêmes données.

## Approches envisagées

1. **Recherche complète (choisie par l'utilisateur).** On essaie toutes les
   solutions à 1 changement, puis à 2, puis à 3, parmi les trains proches du
   problème. On garde la meilleure au plus petit nombre de changements.
   - Avantage : le minimum de changements est garanti.
   - Coût : il faut bien limiter les trains essayés pour rester instantané.
2. **Correction pas à pas.** On règle chaque problème l'un après l'autre, en
   mettant le train sur la première voie libre.
   - Avantage : c'est simple.
   - Inconvénient : un dévoiement peut en provoquer un autre, et le minimum
     n'est pas garanti. Écartée.
3. **Outil de calcul externe (solveur).** Écartée : c'est une nouvelle
   dépendance, lourde pour un si petit problème, et impossible à reprendre
   telle quelle sur le téléphone.

## Règles de calcul (identiques sur PC et téléphone)

### Retards

- Le retard d'un train est le même que dans l'onglet Départs : le plus grand
  entre le retard automatique, trouvé par son numéro, et le retard saisi à la
  main sur sa ligne Excel.
- L'onglet Dévoiement permet aussi de saisir un retard pour une arrivée. Il va
  dans les mêmes saisies du jour, rangé sous la clé de la ligne Excel.
- Un retard négatif (avance) compte pour 0.

### Heures réelles d'occupation

On part des barres de l'onglet Voies : matériel suivi, voies modifiées et
trains annulés compris.
- **Arrivée** (s'il y en a une dans la barre) : elle est décalée du retard du
  train qui arrive.
- **Départ** (s'il y en a un dans la barre) : il est décalé du retard du train
  qui part.
- **Mise en place depuis un garage** (début d'une barre sans arrivée) : elle ne
  bouge pas.
- **Départ au garage ou réutilisation** (fin d'une barre sans départ) : décalé
  du retard de l'arrivée.
- **Durée minimale.** Si la fin réelle tombe avant « début réel + durée
  minimale », la fin devient « début réel + durée minimale ». La durée
  minimale est la plus petite des deux valeurs : la durée prévue de la barre,
  ou 10 minutes (MATERIAL_DEFAULT_MIN).
  - Exemple : un train arrive 20 min en retard, après son heure de départ
    prévue. On compte qu'il reste au moins le temps prévu, 10 min au plus.
- **Passage de minuit** : même règle que l'onglet Voies.

### Maintenant, trains figés et trains passés

- **Si le programme est celui du jour :**
  - une barre dont le début réel est passé est **à quai**, donc **figée** :
    elle n'est jamais déplacée ;
  - une barre dont la fin réelle est passée est **passée**, donc ignorée.
- **Sinon :** aucun train n'est figé ni passé.
- L'heure est injectable, pour les tests.

### Problèmes

- Un **problème** est une **voie occupée** : deux barres sur la même voie qui
  se chevauchent en heures réelles.
  - On applique la même règle que l'onglet Voies : deux parties d'un même
    train ne sont pas en conflit, les trains annulés sont ignorés, et un repère
    compte s'il tombe pendant un séjour.
  - Au moins une des deux barres ne doit pas être passée.
  - Cela vaut sur toutes les voies, V comprise.
- Texte d'un problème, par exemple :
  « 10:20 · Voie C occupée · 839653 (+20 min) arrive, 12345 est à quai
  jusqu'à 10:40 ».
  - Le train nommé en premier est celui qui arrive le plus tard en heure réelle.
- **Les convergences ne sont pas des problèmes.** Le programme en a
  normalement, et l'onglet Convergences s'en occupe.
  - L'onglet Dévoiement les calcule avec les heures réelles et les voies
    retenues, avec la même règle que l'onglet Convergences : matrices P et I,
    zones opposées et écart réglé.
  - Il s'en sert pour juger un changement : un changement **crée une
    convergence** quand une paire arrivée/départ apparaît alors qu'elle
    n'existait pas avant.
  - Une paire se reconnaît à ses deux trains et à leurs heures. Si une paire
    qui existait déjà reste en convergence sur d'autres voies, elle n'est pas
    « créée ».

### Un « train » pour le déplacement

- Les barres d'un même train bougent ensemble et comptent pour **un seul
  changement** : tête et queue à la même arrivée, ou matériels accrochés au
  même départ (même groupe d'arrivée ou de départ, de proche en proche).
- Un train est **déplaçable** s'il n'est ni annulé, ni passé, ni figé.
- Il peut aller sur A à G ou sur V, sauf sur sa voie actuelle.

### La recherche (bouton « Proposer »)

- **Point de départ** : les voies retenues actuelles, programme et saisies.
- **Trains essayés** : les trains déplaçables qui sont dans un problème, plus
  les trains déplaçables dont l'occupation réelle chevauche dans le temps celle
  d'un train en problème, sur n'importe quelle voie.
- **Groupes** : les problèmes dont les trains essayés se recoupent sont traités
  ensemble. Les autres sont traités à part.
  - Les groupes sont résolus dans l'ordre des heures, et chacun tient compte
    des changements choisis pour les groupes précédents.
  - On n'affiche qu'**une seule proposition**, qui réunit la solution de
    chaque groupe, avec **un seul bouton Appliquer**.
  - Le plafond de 3 changements vaut pour chaque groupe.
- **Ordre** : pour chaque groupe, toutes les solutions à 1 changement, puis à
  2, puis à 3.
- **Une solution est valable** si elle vérifie les trois points suivants :
  - il ne reste aucune voie occupée parmi les problèmes du groupe ;
  - elle ne crée aucune voie occupée ailleurs ;
  - elle ne crée aucune convergence.
- **Départage**, dans l'ordre, entre solutions valables au même nombre de
  changements :
  1. le moins de trains envoyés sur V, pour éviter une ouverture manuelle ;
  2. de préférence, on déplace un train en retard plutôt qu'un train à
     l'heure : les voyageurs d'un train à l'heure ont déjà eu l'annonce de sa
     voie (choix de Claude) ;
  3. le moins de convergences au total ;
  4. sinon un ordre fixe (heure, numéro de train, lettre de voie), pour que le
     PC et le téléphone donnent la même réponse.
- **Aucune solution valable en 3 changements au plus** : on montre la
  meilleure trouvée, avec le moins de problèmes restants puis le moins de
  changements, titrée « Solution partielle : il reste N problème(s) ».
  - Si rien n'améliore la situation : « Aucune voie libre trouvée pour ce
    problème ».
- La proposition est calculée au clic.
  - Si les retards ou les voies changent ensuite, elle est marquée « Les
    données ont changé : cliquez à nouveau sur Proposer » et son bouton
    Appliquer est désactivé.

### Appliquer

- « Appliquer » écrit la nouvelle voie sur toutes les lignes Excel de chaque
  train déplacé, comme dans l'onglet Voies.
  - Remettre un train sur sa voie du programme efface la saisie.
- Tout est ensuite recalculé : colonne Voie des départs, onglet Voies,
  convergences et leurs alarmes, alarmes voie V.
- Message : « Dévoiement appliqué : 839653 voie E ».
- Comme les autres saisies, elles sont effacées au changement de jour.

## Écran PC : onglet « Dévoiement »

Il se place après « Occupation des voies ».

```
┌ Dévoiement ──────────────────────────────────────────────────────┐
│ PROBLÈMES À VENIR (retards compris)     2 voies occupées [Proposer]│
│ ● 10:20 Voie C occupée · 839653 (+20 min) arrive, 12345 à quai   │
│         jusqu'à 10:40                                             │
│ ● 11:05 Voie V occupée · 17543 (+12 min) encore à quai, 839661    │
│         arrive à 11:02                                            │
├───────────────────────────────────────────────────────────────────┤
│ PROPOSITION                                                       │
│ 1 changement · 839653 : voie C → E · aucune convergence créée     │
│                                                       [Appliquer] │
├───────────────────────────────────────────────────────────────────┤
│ TRAINS À VENIR                     (clic : essayer une autre voie) │
│ 10:20  839653  C  +20 min  Champ. TGV → Reims                     │
│ 10:22  2716    F           Reims → Paris Est                      │
│ …                                                                 │
└───────────────────────────────────────────────────────────────────┘
```

- **Problèmes** : il n'y a pas de problème tant que la liste est vide (« Aucune
  voie occupée à venir »). Un clic sur un problème ouvre la fiche du train qui
  arrive le plus tard.
- **Trains à venir** : trains non passés, dans l'ordre de l'heure réelle, avec
  leur voie retenue (marque ⇄ si elle est modifiée) et leur retard.
- **Fiche d'un train** (ouverte au clic) :
  - le panneau de la voie et le numéro du train ;
  - un champ « Retard (minutes) » ;
  - des boutons de voie A à G et V. La voie retenue est en bleu nuit, et le
    bouton « Programme (voie X) » remet la voie du programme ;
  - une ligne d'effet, mise à jour à chaque choix et calculée avec le retard
    du champ, par exemple
    « Voie E : règle 1 problème · ne crée aucune voie occupée · ne crée aucune
    convergence ». Ce qui est créé s'affiche en rouge ;
  - les boutons « Appliquer », qui enregistre le retard et la voie, et
    « Fermer ».
  - Pour un train figé, la voie n'est pas modifiable : « Train à quai : voie
    non modifiable ».
- Charte graphique de la 1.4.0 : panneaux de voie, couleurs, petites
  capitales.
- La barre de défilement verticale ne s'affiche que si elle est utile.

## Écran téléphone : onglet « Dévoiement »

- C'est un 5ᵉ onglet dans la barre du bas, après « Voies ».
- On y retrouve les trois mêmes blocs, les uns sous les autres : problèmes,
  proposition avec Appliquer, trains à venir.
- Toucher un train ouvre une fiche comme celle de l'onglet Voies : panneau de
  voie, retard, boutons A à G et V, Programme, ligne d'effet, Appliquer.
- L'onglet doit rester lisible sur un petit écran (320 × 568) avec une grande
  police (× 1,3).

## Convergences qui suivent les voies modifiées (PC et téléphone)

- L'onglet Convergences et ses alarmes utilisent la **voie retenue** de chaque
  ligne Excel : la voie saisie si elle se lit, sinon celle du programme. Ce
  sont les mêmes saisies que Départs, Voies et Dévoiement.
- **Les trains annulés ne donnent plus de convergence** (choix de Claude : un
  train annulé n'a pas d'itinéraire).
- **Les heures restent celles du programme.**
- **Les convergences restent limitées aux voies A à G :**
  - un train passé de V à C entre dans les convergences ;
  - un train passé de C à V en sort.
- **Recalcul** au chargement et après chaque saisie de voie ou d'annulation.
- **Une alarme ne dépend plus de la place de la paire dans la liste.** Elle se
  reconnaît au train d'arrivée, à son heure et à sa voie, et au train de
  départ, à son heure et à sa voie :
  - une alarme déjà acquittée ne sonne pas une 2ᵉ fois parce que la liste a
    été recalculée ;
  - une paire dont une voie a changé est une nouvelle paire : elle sonne si
    elle est due.
- Sur le téléphone, les alarmes déjà programmées sont replanifiées.
- Dans la liste, une voie modifiée porte la marque ⇄ (choix de Claude).

## Voie V dans l'onglet Voies (PC et téléphone)

- Une voie saisie « V » place maintenant le train sur la ligne V du tableau.
  Aujourd'hui, il reste dessiné sur sa voie du programme avec une simple
  mention.
- Une autre saisie qui n'est pas une voie (par exemple « 12 ») garde le
  comportement actuel.
- Partout où l'on choisit une voie avec des boutons (fiche Voies, fiche
  Départs du téléphone), on ajoute le bouton V (choix de Claude).

## Version et notices

- Version **1.5.0** : APP_VERSION sur PC, `1.5.0+8` sur le téléphone.
- Les deux notices PDF reçoivent :
  - une partie « Dévoiement », avec ses captures ;
  - une phrase dans la partie Convergences : les convergences suivent les
    voies modifiées.
- Elles suivent la chaîne habituelle (docs/notice/LISEZ-MOI.md).

## Tests attendus

- **PC (pytest)** et **téléphone (flutter test)**, avec les mêmes exemples des
  deux côtés :
  - les heures réelles : décalage de l'arrivée et du départ, mise en place
    fixe, durée minimale, passage de minuit ;
  - les deux cas de voie occupée, sur V comprise ;
  - le train à quai figé et le train passé ignoré ;
  - la recherche :
    - 1 changement trouvé avant 2 ;
    - solution sans V préférée ;
    - train en retard préféré ;
    - refus d'une solution qui crée une convergence ;
    - solution partielle ;
    - groupes séparés ;
  - les convergences avec les voies saisies : passage de V vers C, de C vers V,
    train annulé ;
  - l'alarme qui ne sonne pas deux fois après un recalcul ;
  - la voie V dessinée sur la ligne V.
- **Écrans du téléphone** :
  - l'onglet affiche le problème ;
  - Proposer puis Appliquer écrit la saisie ;
  - la fiche montre l'effet d'un choix de voie ;
  - petit écran avec grande police.
- Un test de durée : un programme réel complet (`notice_demo.xlsx`) avec trois
  retards répond en moins d'une seconde sur le PC.

## Laissé au constructeur

- Le découpage du code en fonctions, et où il se place (logi_convergences.py,
  nouveaux fichiers dans `mobile/lib/logique/` et `mobile/lib/ecrans/`).
- Comment rendre la recherche rapide, pourvu que le résultat reste celui de
  la recherche complète : même nombre minimal de changements, même départage.
  - Une piste : toute solution doit déplacer l'un des deux trains de chaque
    voie occupée qui reste, ou de chaque convergence créée. On peut donc
    choisir un problème restant, essayer chacun de ses deux trains sur
    chaque autre voie, et recommencer jusqu'à 3 changements.
  - On garde toutes les solutions valables au plus petit nombre de
    changements, puis on applique le départage.
  - Un train garé longtemps chevauche beaucoup d'autres trains. Essayer
    toutes les combinaisons serait alors trop lent.
- Les widgets précis sur PC, dans le style déjà utilisé par l'onglet Voies.
- La formulation exacte des messages, dans l'esprit des exemples ci-dessus.
