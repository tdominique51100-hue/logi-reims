# Occupation des voies : réutilisation du matériel et mises en place

Conception validée avec l'utilisateur le 20 décembre 2026 (photo de la feuille
du dimanche 20 décembre 2026 comme référence).

## Pourquoi

Le tableau d'occupation ne dessine aujourd'hui qu'une barre par ligne Excel qui a
une arrivée ET un départ ; un terminus ou une origine Reims n'est qu'un trait sans
durée. Or la feuille réelle dit ce que devient le matériel : il reste à quai et
repart sous un autre numéro, ou il arrive d'un garage par une manœuvre à une heure
donnée. Le but : voir la vraie occupation de chaque voie et les vrais chevauchements.

## La feuille (colonnes repérées par leur titre, pas par leur lettre)

`Marche | Arrivée | Départ | Voie | Origine | Terminus | Evo Voie | Matériel (2 cases :
nombre, type) | Réutilisation (2 cases : texte, heure) | Voie (de la réutilisation) | Divers`

- **Evo Voie** : `SP` (arrivée : reste à quai), `EP` (départ : déjà à quai),
  `de GRIL`, `de 27B`, `de 21B`, `de 23B à Raccoder`, `X`, `Z`… (départ : vient d'un
  garage par manœuvre), `T PASS` (tête de passage, repart), `Q SP` (la queue reste
  à quai pour être accrochée plus tard à un autre train).
- **Réutilisation** : `pr 839256` + `09:41:00` sur une arrivée (repart en 839256 à
  09:41) ; `du 839608` + `08:35:00` sur un départ (matériel arrivé en 839608 à
  08:35) ; `du GR9855` + `07:33:00` (manœuvre à quai à 07:33) ; parfois sans
  préfixe (`2721` + `11h38`, `2738` + `13h15`). Heures `hh:mm:ss` ou `11h38`.
- Les lettres H et L citées par l'utilisateur ne correspondent pas à la photo
  (colonnes masquées possibles) : d'où le repérage par titre.

## Règles (PC et Android, identiques)

1. **Matériel qui reste à quai** : l'arrivée SP « pr Y · t » et le départ EP « du X · t' »
   du même matériel forment **une seule barre**, de l'arrivée de X au départ de Y,
   étiquetée « X → Y ». Le départ EP ne crée pas de deuxième barre.
2. **Mise en place depuis un garage** (`de GRIL`, `de 27B`…) : barre de l'heure de la
   réutilisation (« du GR9855 · 07:33 ») jusqu'au départ, repère « de GRIL ». Sans
   heure : départ − 10 min (estimation).
3. **Arrivée qui part au garage** (arrivée ni SP ni T PASS) : barre de l'arrivée
   jusqu'à l'heure de la réutilisation si elle est écrite, sinon arrivée + 10 min
   (l'utilisateur : « dégare dans les 5-10 min max ») ; repère « vers garage ».
4. **T PASS / Q SP** : deux barres qui commencent à la même arrivée : la tête jusqu'à
   son départ (2721 à 11:38), la queue jusqu'au départ du train auquel elle sera
   accrochée (2738 à 13:15).
5. **Pas d'alerte de chevauchement entre parties d'un même train** : deux barres
   qui ont la même arrivée (même train, même heure) ou le même départ (même train,
   même heure, matériels accrochés) ne sont pas en conflit. Tout autre recouvrement
   sur la même voie reste signalé en rouge.
6. **Voies hors A à G** (ex. `V`) : nouvelle ligne en bas du tableau, dans l'ordre
   d'apparition après G. Les convergences restent limitées à A–G.
7. **Détail d'un train** : matériel (« 1 · X76500 ») et colonne Divers en plus.
8. **Saisies manuelles** (voie modifiée, annulation) : une barre qui réunit deux
   lignes Excel porte leurs deux clés. Depuis l'onglet Voies, un changement de voie
   ou une annulation s'écrit sur les deux clés ; une saisie faite dans l'onglet
   Départs sur l'une des deux vaut pour toute la barre (voie : celle du départ en
   priorité). La barre est annulée si toutes ses lignes le sont ; sinon le détail
   précise « départ annulé » ou « arrivée annulée ».
9. **Fichier sans ces colonnes** (ex. programme de démonstration) : comportement
   actuel inchangé (barre arrivée → départ, traits pour le reste).

## Approches envisagées

- **Repérage par titre de colonne** (retenu) : marche même avec des colonnes masquées
  ou décalées, comme les six colonnes déjà lues.
- Lettres de colonnes réglables (H, L) : fragile, la photo montre que les lettres
  annoncées ne correspondent pas ; demanderait un réglage de plus à l'utilisateur.
- Déduire les liaisons par les numéros seuls (sans lire Réutilisation) : impossible
  pour les manœuvres de garage (GR9855, CB9715) et les heures de mise en place.

## Hors périmètre

- Les convergences continuent d'utiliser les voies du programme.
- Durée de 10 min non réglable pour l'instant.
- La date « Journée du dimanche 20 décembre 2026 » écrite en texte n'est pas lue
  (seules les cellules de type date le sont) : à vérifier séparément si besoin.

## Laissé au constructeur

- Si la voie de la réutilisation diffère de celle de la ligne, chaque ligne garde sa
  propre barre sur sa voie (pas de fusion), avec la mention dans le détail.
- Liaison arrivée ↔ départ : numéro (préfixe « pr »/« du » retiré) et heure
  concordants (écart ≤ 1 min) ; à défaut de concordance, chaque ligne dessine sa
  propre barre à partir de sa réutilisation.
- Fichier d'essai reproduisant la feuille du 20 décembre (tests PC et Android) ;
  résultats attendus produits par le PC, comparés par l'appli.
