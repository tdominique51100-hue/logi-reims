# Notices PDF 1.4.0 — plan d'exécution

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** refaire `docs/Notice_Logi_Reims.pdf` (PC) et créer `docs/Notice_Logi_Reims_Android.pdf`, au nouvel habillage, avec des captures réelles de la 1.4.0.

**Architecture:** un programme de démonstration unique (2 décembre 2026) alimente le PC (sous Xvfb + faketime, `captures.py`) et l'aperçu web du téléphone (`tool/apercu.dart`, capturé par Playwright) ; `annoter.py` pose les repères ; deux pages HTML deviennent deux PDF A4 (`pdf.js`).

**Tech Stack:** Python 3.12 (tkinter, openpyxl, Pillow), Flutter web, Node + Playwright, ImageMagick, faketime, xvfb.

**Spec:** `docs/superpowers/specs/2026-12-20-notices-pdf-design.md`

## Global Constraints
- Textes en français simple, pour des agents qui ne sont pas informaticiens.
- Charte 1.4.0 : bleu nuit #0B1F3A, jaune signal #FFC400, bleu à quai #2952A3, rouge alerte #B0122C, orange retard #9A4D00, fond #F2F3F5, encre #13171F, encre douce #5F6672 ; police Barlow / Barlow Semi Condensed (`mobile/assets/polices`).
- Pas de logo ni de charte SNCF ; rien de TrainTracker.
- Repères : pastille jaune signal à chiffre bleu nuit, cadre jaune cerclé de bleu nuit.
- Chaque chaîne reste refaisable : procédure dans `docs/notice/LISEZ-MOI.md`.
- Aucun changement du logiciel lui-même, sauf les textes d'alarme d'essai de `mobile/tool/apercu.dart` (jamais dans l'APK).

## Review Focus
1. Une capture qui ne correspond plus au texte (bouton renommé, onglet décalé) : chaque libellé cité doit exister dans le logiciel (`grep`).
2. Repère numéroté posé à côté de sa cible : contrôle visuel de chaque image annotée.
3. Page PDF coupée au milieu d'une image ou d'un tableau : contrôle visuel de chaque page.
4. Ancienne information fausse en 1.4.0 (« ＋ Ouvrir », trois onglets, alarme orange en bas…) : relecture complète.
5. PDF Android absent de la publication : `publication.yml` et `appli-android.yml` le citent.

---

### Task 1: Programme de démonstration complet
**Files:** Modify `docs/notice/outils/programme_demo.py` ; Create `tests/test_programme_demo.py`
**Interfaces:** Produces `programme_demo.xlsx` (date 02/12/2026) avec les colonnes Marche, Arrivée, Départ, Voie, Origine, Terminus, Evo Voie, Matériel (2), Réutilisation (2), Voie, Divers.
- [ ] Test `test_programme_demo_illustre_la_notice` : construit le classeur dans un dossier temporaire puis vérifie avec `workbook_schedule_full` + `link_material` : une barre « 839913 → 839918 » (voie E), une mise en place « de GRIL ▸ 839703 » (voie A), une durée estimée (839915 « vers GRIL »), une alerte voie V `voie_v_alerts` pour 839610 à 08:55, et la convergence 839653/839703 toujours trouvée.
- [ ] Le voir échouer, ajouter les colonnes et ces lignes, le voir passer ; suite PC verte ; commit.

### Task 2: Captures et repères du PC
**Files:** Modify `docs/notice/outils/captures.py`, `docs/notice/outils/annoter.py`, `docs/notice/outils/fonts.conf` ; regenerate `docs/notice/img/*`, `docs/notice/annot/*`
**Interfaces:** Consumes Task 1. Produces captures nommées : 01_accueil, 02_departs, 04_menu_clic_droit, 05_dialogue_retard, 06_convergences, 17_voies, 18_voies_menu, 07_comparaison, 08_comparaison_ecarts, 09_menu_options, 10_menu_touche, 11_aide, 12a/12b_reglages, 13_gare_uic, 14_erreur_reseau, 15_alarmes, 19_mise_a_jour (+ `reperes.json`).
- [ ] Onglets par `app.select_tab(i)` (0 Départs, 1 Convergences, 2 Occupation des voies, 3 Comparaison) ; libellés 1.4.0 ; polices Bahnschrift de remplacement (Barlow renommée) ; alarmes à 08:50:30 (départ 839703, voie V 839610, convergence 839653/839703).
- [ ] Repères calculés depuis les widgets (plus de coordonnées en dur quand un widget existe), au style de la charte.
- [ ] Contrôle visuel de chaque image annotée ; commit.

### Task 3: Notice PC
**Files:** Modify `docs/notice/notice.html`, `docs/notice/outils/pdf.js` ; regenerate `docs/Notice_Logi_Reims.pdf`
- [ ] Réécrire au plan de la spec, habillage de la charte, chapitres nouveaux : voie V, occupation des voies, mises à jour.
- [ ] `pdftotext` : aucun « TrainTracker », aucun « ＋ Ouvrir » ; chaque libellé de bouton cité existe dans `logi_convergences.py`.
- [ ] Rendu de chaque page en PNG et contrôle visuel ; commit.

### Task 4: Notice téléphone
**Files:** Modify `mobile/tool/apercu.dart` (textes d'essai) ; Create `docs/notice/android.html`, `docs/notice/outils/captures_android.js`, `docs/notice/tel/*` ; regenerate `docs/Notice_Logi_Reims_Android.pdf`
- [ ] Aperçu web construit avec le programme de la tâche 1 ; captures 390×844 (×2) : en-tête, Départs, saisie d'un départ, Convergences, Voies + légende + fiche, Comparaison, Réglages, trois alarmes, quitter, bandeaux mise à jour et hors service.
- [ ] Page HTML → PDF, mêmes contrôles que la tâche 3 ; `flutter analyze` et `dart format` propres ; commit.

### Task 5: Publication et procédure
**Files:** Modify `.github/workflows/appli-android.yml`, `.github/workflows/publication.yml`, `mobile/LISEZ-MOI-ANDROID.txt`, `docs/notice/LISEZ-MOI.md`
- [ ] Le PDF Android est copié dans le paquet Android et joint à la page de version ; LISEZ-MOI-ANDROID.txt raccourci, renvoie au PDF ; procédure de refabrication des deux notices à jour.
- [ ] YAML relu (`python -c "import yaml…"`) ; suites PC et téléphone vertes ; commit et push.
