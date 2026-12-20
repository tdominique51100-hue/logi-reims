# Fin de la version TrainTracker24 — plan de réalisation

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Il ne reste qu'une version PC, « Complet » (Carto Tchoo) : plus de code, d'EXE, de notice ni de texte TrainTracker24.

**Architecture:** Les constantes de source (`SRC_NAME`, `SRC_SITE`, `SRC_SHORT`, `SRC_OK`) gardent leur nom mais ne valent plus que Carto Tchoo ; `fetch_live_board` reste (les captures de la notice le remplacent) et appelle `fetch_tchoo_board`. Tout ce qui ne servait qu'à TrainTracker24 est supprimé.

**Tech Stack:** Python 3 / Tkinter / pytest ; GitHub Actions (Windows, PyInstaller).

**Spec:** `docs/superpowers/specs/2026-12-20-alerte-voie-v-design.md`, partie « Fin de la version TrainTracker24 ».

## Global Constraints

- Le nom `Logi_Reims_Complet_Portable.exe` ne change pas.
- Les annulations saisies à la main ne changent pas ; seul le constat « Supprimé » (venu de la source) disparaît.
- Notes historiques gardées : `mobile/LISEZ-MOI-ANDROID.txt` (passage à Carto Tchoo en 1.1.1) et le commentaire de `mobile/lib/services/gare_en_direct.dart`.
- Contrôle PC : `$PY -m pytest -q tests` et `$PY -m pyflakes logi_convergences.py tests`.
- Commits en français avec les deux lignes de fin habituelles ; envoi (push) après chaque tâche.

## Review Focus

1. Aucun reste de `SOURCE_KEY`, `tt24`, `TT24` ou `live_train_url` dans le code PC (une référence oubliée planterait au démarrage).
2. Le double-clic dans la comparaison ouvre toujours la carte de la gare.
3. La fabrication ne fabrique, ne vérifie et ne publie plus qu'un EXE ; la publication ne cite plus aucun fichier TrainTracker.

---

### Task 1: PC — retrait du code TrainTracker24

**Files:**
- Modify: `logi_convergences.py`, `tests/test_mises_a_jour.py`, `tests/verif_reseau_windows.py`
- Delete: `logi_traintracker.py`, `tests/test_traintracker.py`, `tests/donnees/tt24_reims_board.json`

- [ ] **Step 1: Test d'abord.** Dans `tests/test_mises_a_jour.py`, le test du lien direct prend `Logi_Reims_Complet_Portable.exe`, et un nouveau test `test_une_seule_version_pc` vérifie `lc.update_asset_name() == "Logi_Reims_Complet_Portable.exe"`, `lc.SRC_NAME == "Carto Tchoo"` et l'absence de `SOURCE_KEY`, `parse_tt24_board`, `fetch_tt24_board`, `live_train_url` dans `lc`.
- [ ] **Step 2:** `$PY -m pytest -q tests/test_mises_a_jour.py` — Expected: `test_une_seule_version_pc` échoue.
- [ ] **Step 3:** Dans `logi_convergences.py` : constantes Carto Tchoo seules ; suppression de `tt24_station_id`, `parse_tt24_board`, `fetch_tt24_board`, `live_train_url`, des constantes `TT24_*` et du constat « Supprimé » ; `update_asset_name`, `fetch_live_board`, `live_map_url`, aide (points 9 et 10), en-tête de la comparaison, fenêtre du code UIC et commentaires ne parlent plus que de Carto Tchoo ; `quote` n'est plus importé s'il ne sert plus.
- [ ] **Step 4:** Supprimer `logi_traintracker.py`, `tests/test_traintracker.py`, `tests/donnees/tt24_reims_board.json` ; retirer la partie TrainTracker24 de `tests/verif_reseau_windows.py`.
- [ ] **Step 5:** `$PY -m pytest -q tests` — Expected: tout passe. `$PY -m pyflakes logi_convergences.py tests` — Expected: seulement l'avertissement déjà connu (`_toggle_cancelled`).
- [ ] **Step 6:** `grep -rn "SOURCE_KEY\|tt24\|TT24\|TrainTracker\|live_train_url" logi_convergences.py tests` — Expected: aucune ligne.
- [ ] **Step 7:** Commit « PC : retrait de la version TrainTracker24 » et push.

### Task 2: Fabrication, publication et textes

**Files:**
- Modify: `.github/workflows/fabrication-exe.yml`, `.github/workflows/publication.yml`, `LISEZ-MOI-SOURCE.txt`, `mobile/web/index.html`, `mobile/web/manifest.json`

- [ ] **Step 1:** `fabrication-exe.yml` : un seul EXE fabriqué, vérifié au démarrage et publié ; plus de `paquet_tt` ; commentaires et noms d'étapes à jour.
- [ ] **Step 2:** `publication.yml` : plus de fichier TrainTracker joint ; la ligne PC des notes dit de prendre `Logi_Reims_Complet_Portable.exe` (y compris pour les postes qui avaient la version TrainTracker24, réglages gardés).
- [ ] **Step 3:** `LISEZ-MOI-SOURCE.txt` : une seule version PC, une seule notice. Descriptions web de l'appli : Carto Tchoo au lieu de TrainTracker24.
- [ ] **Step 4:** Vérifier les deux fichiers YAML (lecture par `yaml.safe_load`) — Expected: pas d'erreur. `grep -rn "TrainTracker\|paquet_tt\|logi_traintracker" .github LISEZ-MOI-SOURCE.txt mobile/web` — Expected: aucune ligne.
- [ ] **Step 5:** Commit « Fabrication et publication : une seule version PC » et push.

### Task 3: Notice — retrait des outils TrainTracker

**Files:**
- Modify: `docs/notice/outils/captures.py`, `docs/notice/LISEZ-MOI.md`
- Delete: `docs/Notice_Logi_Reims_TrainTracker.pdf`, `docs/notice/traintracker/`, `docs/notice/outils/notice_traintracker.py`, `docs/notice/outils/tchoo_vers_tt24.py`, `docs/notice/donnees/traintracker24_reims_2026-12-02.json`

- [ ] **Step 1:** `captures.py` : relevé Carto Tchoo seul. `LISEZ-MOI.md` : partie TrainTracker24 retirée.
- [ ] **Step 2:** Supprimer les fichiers listés.
- [ ] **Step 3:** `$PY -m pyflakes docs/notice/outils/captures.py` — Expected: rien de nouveau. `grep -rln "TrainTracker\|tt24" --exclude-dir=superpowers --exclude-dir=build --exclude-dir=.dart_tool .` — Expected: seulement les deux notes historiques du téléphone.
- [ ] **Step 4:** `$PY -m pytest -q tests` — Expected: tout passe. Commit « Notice : retrait des outils TrainTracker24 » et push.
