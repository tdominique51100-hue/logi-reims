# Refonte graphique 1.4.0 — plan de réalisation

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Nouvel habillage du PC et du téléphone d'après les maquettes validées, sans changer l'organisation ni les fonctions.

**Architecture:** Une charte unique (couleurs + police) déclarée une fois de chaque côté : constantes `C_*` et `CHARTE` dans `logi_convergences.py`, constantes `c*` dans `mobile/lib/ecrans/commun.dart` ; un test vérifie qu'elles sont identiques. Le PC choisit sa police au démarrage (`pick_ui_font`). Chaque écran est ensuite réhabillé en s'appuyant sur ces constantes.

**Tech Stack:** Python 3 / Tkinter (ttk « clam », Canvas) / pytest ; Flutter 3.47.9 / Material 3 / flutter_test ; polices Barlow (OFL) dans `mobile/assets/polices/`.

**Spec:** `docs/superpowers/specs/2026-12-20-refonte-graphique-design.md` ; maquettes https://claude.ai/artifact/My4Khr6oKb4DqFayZpCibv.

## Global Constraints

- Mêmes onglets, mêmes boutons, mêmes textes d'action, mêmes raccourcis : seuls couleurs, polices, formes et espacements changent (sauf la bande « train sélectionné » du PC, qui reprend le texte d'information déjà affiché).
- Couleurs et police : celles de la spec, jamais d'autres teintes « au jugé ».
- Aucun logo ni élément de charte SNCF ; repère « LR » jaune sur bleu nuit.
- Contrôle PC : `$PY -m pytest -q tests`, `$PY -m pyflakes logi_convergences.py tests`.
- Contrôle téléphone (dans `mobile/`) : `flutter analyze`, `dart format --output none --set-exit-if-changed lib test tool`, `TZ=Europe/Paris flutter test`.
- Contrôle visuel : PC sous Xvfb 1440 × 900 (faketime) ; téléphone par l'aperçu web (`tool/apercu.dart`) en 390 × 844, comparés aux maquettes.
- Commit en français par tâche, avec les deux lignes de fin habituelles, puis push.

## Review Focus

1. Lisibilité : contraste du texte ≥ 4,5:1 sur chaque fond de ligne (imminent, proche, annulé) et sur le bandeau.
2. Poste sans Bahnschrift (Windows ancien) : repli sur Segoe UI sans erreur.
3. Fenêtre PC réduite (1280 × 720) : le bandeau et les compteurs ne poussent pas le tableau hors de l'écran ; aucun bouton coupé.
4. Téléphone petit écran (360 × 640) et grande police système : en-tête et cartes de départ sans débordement.
5. Tests d'écran du téléphone : les textes cherchés existent toujours.

---

### Task 1: PC — charte et police

**Files:** Modify `logi_convergences.py` (palette, `pick_ui_font`, `_configure_style`, toutes les polices « Segoe UI » écrites en dur) ; Test `tests/test_charte.py` (nouveau).

- [ ] Test d'abord : `pick_ui_font(["Arial", "Bahnschrift"]) == "Bahnschrift"`, `pick_ui_font(["Arial"]) == "Segoe UI"` ; `lc.CHARTE` contient les douze couleurs de la spec avec leurs valeurs. Lancer : échec attendu.
- [ ] Palette : nouvelles valeurs des `C_*` (bleu nuit, fond, encre…), nouvelles constantes (jaune signal, bleu à quai, sarcelle, violet, orange retard et fonds clairs) ; `CHARTE` les regroupe.
- [ ] `pick_ui_font(families)` ; `App` fixe le module `UI_FONT` au démarrage ; chaque police « Segoe UI » devient `UI_FONT` (styles ttk, Canvas, dialogues, aide, alarmes).
- [ ] `_configure_style` : boutons principal (bleu nuit), secondaire (blanc bordé), léger (texte bleu), cartes à bord #E2E5EA, tableaux (en-têtes capitales, lignes 40 px), cases à cocher, listes.
- [ ] Tests PC verts ; commit « PC : charte graphique et police de signalétique » ; push.

### Task 2: PC — bandeau, commandes et onglets

**Files:** Modify `logi_convergences.py` (`_build_ui`, `_status_pill`, `_set_pill`).

- [ ] Bandeau bleu nuit 76 px : repère LR (Canvas), titre espacé, sous-titre, sources séparées par des filets (point, nom, détail), horloge jaune + date.
- [ ] Carte des commandes selon la maquette.
- [ ] Onglets soulignés : barre d'onglets dessinée (étiquettes + trait de 3 px), `ttk.Notebook` sans onglets visibles ; F-touches et sélection inchangées.
- [ ] Capture Xvfb comparée à la maquette ; tests verts ; commit « PC : bandeau, commandes et onglets » ; push.

### Task 3: PC — Départs, Convergences, Comparaison

**Files:** Modify `logi_convergences.py` (`_build_departures_tab`, `_build_convergence_tab`, `_build_compare_tab`, `_stat_card`, `_status_line`, couleurs des étiquettes de lignes).

- [ ] Barres d'outils avec boutons légers ; état « Actualisé à … » à droite quand la place le permet (sinon sous la barre comme aujourd'hui).
- [ ] Compteurs : une carte découpée en cases (étiquette capitales grise, valeur grande colorée).
- [ ] Couleurs des lignes : imminent #FDECEE/#A50E26, proche et retard #FFF5E8/#8A4500, annulé #F7F8FA/#6B7280, convergence et comparaison avec les mêmes teintes.
- [ ] Capture Xvfb des trois onglets ; tests verts ; commit « PC : onglets Départs, Convergences et Comparaison » ; push.

### Task 4: PC — Occupation des voies

**Files:** Modify `logi_convergences.py` (`_build_tracks_tab`, `_render_tracks`, `_draw_track_now`, `_show_track_item`).

- [ ] Axe bleu nuit (heures blanches), trait « maintenant » bleu nuit + pastille jaune de l'heure ; panneaux de voie carrés (pleins A à G, contour sinon) avec « ! » rouge si chevauchement.
- [ ] Barres : à quai bleu plein texte blanc, déjà passé bleu pâle, estimée pointillée, chevauchement rouge, annulé gris barré, arrivée/départ seul en trait sarcelle/violet ; légende reprise.
- [ ] Bande « train sélectionné » sous la frise : texte d'information actuel mis en forme (panneau de voie + texte).
- [ ] Capture Xvfb (programme du 20/12, faketime 10:20) ; tests verts ; commit « PC : occupation des voies au nouveau style » ; push.

### Task 5: PC — alarmes, dialogues, aide

**Files:** Modify `logi_convergences.py` (`ALARM_COLORS`, `_create_alarm_popup`, dialogues, `_open_user_manual`, fenêtre de mise à jour).

- [ ] Test d'abord : `ALARM_COLORS` prend les couleurs de la charte (départ #B0122C, voie V #2952A3, convergence #9A4D00). Échec attendu, puis changement.
- [ ] Police et couleurs de la charte dans les fenêtres secondaires.
- [ ] Capture des trois alarmes ; tests verts ; commit « PC : alarmes et fenêtres au nouveau style » ; push.

### Task 6: Téléphone — polices, charte, thème

**Files:** Create `mobile/assets/polices/` (Barlow 400/500/600/700, Barlow Semi Condensed 500/600/700, OFL.txt) ; Modify `mobile/pubspec.yaml`, `mobile/lib/ecrans/commun.dart`, `mobile/lib/main.dart` (ThemeData) ; Test `tests/test_charte.py` (parité PC ↔ téléphone).

- [ ] Test d'abord (PC) : les couleurs `c*` de `commun.dart` égalent `CHARTE`. Échec attendu.
- [ ] Polices téléchargées depuis le dépôt google/fonts (licence OFL jointe), déclarées dans `pubspec.yaml`.
- [ ] Constantes de couleur et styles de texte (`texteSignal` chiffres tabulaires) dans `commun.dart` ; thème Material (police Barlow, couleurs, cartes, puces, barre du bas).
- [ ] Tests verts (PC et téléphone) ; commit « Appli Android : charte graphique et polices » ; push.

### Task 7: Téléphone — en-tête, barre du bas, bandeaux

**Files:** Modify `mobile/lib/main.dart`.

- [ ] En-tête bleu nuit (repère LR, titre, boutons avec libellés d'accessibilité inchangés), ligne horloge jaune + voyants.
- [ ] Barre du bas en pilule avec pastilles rouges (badges existants).
- [ ] Bandeaux mise à jour / hors service / alarme aux couleurs de la charte.
- [ ] Tests verts ; aperçu web vérifié ; commit « Appli Android : en-tête et navigation » ; push.

### Task 8: Téléphone — Départs

**Files:** Modify `mobile/lib/ecrans/departs.dart`.

- [ ] Puces de zone, bande de quatre compteurs, cartes de départ (heure, ancienne heure barrée, terminus, numéro, pastilles, panneau de voie).
- [ ] Tests verts ; aperçu web comparé à la maquette ; commit « Appli Android : écran Départs » ; push.

### Task 9: Téléphone — Voies

**Files:** Modify `mobile/lib/ecrans/voies.dart`.

- [ ] Frise (axe bleu nuit, pastille jaune, panneaux de voie, barres de la charte), légende repliable, fiche du train en bas d'écran (boutons de voie A à G, « Annuler le train »).
- [ ] Tests verts ; aperçu web ; commit « Appli Android : écran Voies » ; push.

### Task 10: Téléphone — Convergences, Comparaison, Réglages

**Files:** Modify `mobile/lib/ecrans/convergences.dart`, `comparaison.dart`, `reglages.dart`, `commun.dart`.

- [ ] Couleurs, pastilles et polices de la charte.
- [ ] Tests verts ; aperçu web des trois écrans ; commit « Appli Android : autres écrans au nouveau style » ; push.
