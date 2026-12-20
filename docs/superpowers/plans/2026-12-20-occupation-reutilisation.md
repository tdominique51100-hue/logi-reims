# Occupation des voies : réutilisation et mises en place — plan de réalisation

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** dessiner la vraie occupation des voies à partir des colonnes « Evo Voie », « Matériel », « Réutilisation » et « Divers » du programme, sur PC et sur Android, avec exactement les mêmes barres.

**Architecture:** le PC (`logi_convergences.py`) lit les colonnes supplémentaires par leur titre, puis une fonction pure `link_material(rows)` transforme les lignes Excel en barres (fusion arrivée SP ↔ départ EP, mises en place, départs au garage) avant `apply_track_entries` et `track_occupations`. L'appli Android reproduit la même chaîne (`lireProgramme` → `lierMateriel` → `appliquerSaisies` → `occupationsVoies`) et compare son résultat à un fichier attendu produit par le PC.

**Tech Stack:** Python 3.12 + Tkinter + openpyxl + pytest (PC) ; Flutter 3.47.9 / Dart (Android).

**Spec:** `docs/superpowers/specs/2026-12-20-occupation-reutilisation-design.md`

## Global Constraints

- Textes affichés et messages en français ; aucun identifiant de modèle dans les commits.
- Même résultat PC et Android (barres, étiquettes, textes de détail, chevauchements) : vérifié par `mobile/test/donnees/occupation_reutilisation_attendue.json`.
- Fichier sans colonnes « Evo Voie » / « Réutilisation » : comportement actuel inchangé (les tests existants passent sans modification de leurs valeurs : 52 occupations, conflits `['839211', '839612', '839614', '839716', '839721', '839725']`).
- Durée estimée : 10 minutes (`MATERIAL_DEFAULT_MIN = 10` / `dureeGarageParDefaut = 10`).
- Version 1.3.0 identique dans `APP_VERSION`, `mobile/pubspec.yaml` (`1.3.0+5`) et `mobile/lib/version.dart`.
- Vérifications : `pytest tests`, `flutter analyze`, `dart format --output none --set-exit-if-changed lib test tool`, `TZ=Europe/Paris flutter test`.
- Les convergences restent limitées aux voies A–G et aux voies du programme.

## Review Focus

1. Deux colonnes titrées « Voie » (la vraie et celle de la réutilisation) : la PREMIÈRE est la voie du train — Task 1 (PC) et Task 5 (Android) testent une ligne où les deux diffèrent.
2. Heure de réutilisation écrite en texte « 11h38 » / « 13h15 » ou en heure Excel : même minute — Task 1 / Task 5.
3. Un départ EP « du X » dont l'arrivée X n'existe pas dans la feuille (matériel de la veille) : barre depuis l'heure de réutilisation, pas d'erreur — Task 2 / Task 6.
4. Deux arrivées du même train à la même heure (T PASS / Q SP) : le départ EP « du 2721 » ne se lie qu'à la tête (celle dont la réutilisation vise 2721) — Task 2 / Task 6.
5. Annulation saisie dans l'onglet Départs sur le seul départ d'une barre fusionnée : barre non annulée, détail « départ 839256 annulé » — Task 2 / Task 6.

---

### Task 1: PC — lire les colonnes Evo Voie, Matériel, Réutilisation, Divers + feuille d'essai

**Files:**
- Create: `tests/fabriquer_donnees_reutilisation.py` (fabrique la feuille d'essai et, à la Task 4, le fichier attendu)
- Create: `mobile/test/donnees/programme_reutilisation.xlsx` (produit par le script)
- Modify: `logi_convergences.py` (`workbook_schedule_full`, détection des titres, `_legacy_departures`)
- Test: `tests/test_reutilisation.py`

**Interfaces:**
- Produces: chaque ligne de `workbook_schedule_full(path)["occupations"]` porte en plus `evo: str`, `material: str` (« 1 · X76500 », retours à la ligne → espaces), `misc: str`, `reuse_dir: "du"|"pr"|""`, `reuse_train: str` (« GR9855 », « 839256 »), `reuse_time: float|None`, `reuse_track: str`, `reuse_columns: bool` (la feuille a « Evo Voie » ou « Réutilisation »), et `track` peut être une lettre hors A–G (ex. « V ») — mais seules les voies A–G alimentent arrivées/départs/convergences.
- Produces: `parse_reuse(text) -> tuple[str, str]` : `"du GR9855"` → `("du", "GR9855")`, `"pr 839256"` → `("pr", "839256")`, `"2721"` → `("", "2721")`, `""` → `("", "")`.
- Produces: `parse_any_track(value) -> str|None` : une lettre seule en tête (`"V"` → `"V"`, `"A "` → `"A"`, `"voie 12"` → `None`).

- [ ] **Step 1: écrire le script de la feuille d'essai** reproduisant la photo du 20 décembre 2026 : ligne 1 « Journée du  dimanche 20 décembre 2026 », ligne 2 « Commentaires: », ligne 4 de titres `Marche, Arrivée, Départ, Voie, Origine, Terminus, Evo Voie, Matériel (fusionné sur 2 cases), Réutilisation (fusionné sur 2 cases), Voie, Divers`, puis les 28 lignes de la photo (heures en `datetime.time`, sauf « 11h38 » et « 13h15 » en texte ; `27689\n27923` et `76591\n76687` sur deux lignes). Ajouter une 29e ligne d'essai : `839999` arrivée 12:40 voie C, Evo Voie `vers 27B`, rien en Réutilisation (départ au garage estimé). Écrire dans `mobile/test/donnees/programme_reutilisation.xlsx`.
- [ ] **Step 2: tests de lecture** dans `tests/test_reutilisation.py` :

```python
def test_colonnes_supplementaires_lues_par_titre():
    rows = {(r["train"], r["row"]): r for r in lc.workbook_schedule_full(XLSX)["occupations"]}
    arr = next(r for r in rows.values() if r["train"] == "839608")
    assert (arr["evo"], arr["reuse_dir"], arr["reuse_train"], arr["reuse_time"], arr["reuse_track"]) == ("SP", "pr", "839256", 581, "F")
    assert arr["material"] == "1 · X76500" and arr["reuse_columns"]
    dep = next(r for r in rows.values() if r["train"] == "839855")
    assert (dep["evo"], dep["reuse_dir"], dep["reuse_train"], dep["reuse_time"]) == ("de GRIL", "du", "GR9855", 453)
    assert dep["misc"] == "de 839764 J-1"
    queue = [r for r in rows.values() if r["train"] == "2721" and r["evo"] == "Q SP"][0]
    assert (queue["reuse_dir"], queue["reuse_train"], queue["reuse_time"]) == ("", "2738", 795)
    assert next(r for r in rows.values() if r["train"] == "839653")["track"] == "V"
    assert next(r for r in rows.values() if r["train"] == "839916")["material"] == "2 · 27689 27923"

def test_premiere_colonne_voie_est_celle_du_train(tmp_path): ...
    # feuille de 2 lignes où Voie = "B" et la Voie de réutilisation = "C" : track == "B", reuse_track == "C"

def test_programme_de_demonstration_inchange():
    rows = lc.workbook_schedule_full(DEMO)["occupations"]
    assert len(rows) == 52 and not any(r["reuse_columns"] for r in rows)

def test_parse_reuse_et_voie():
    assert lc.parse_reuse("du GR9855") == ("du", "GR9855")
    assert lc.parse_reuse(" pr 839256 ") == ("pr", "839256")
    assert lc.parse_reuse(2721) == ("", "2721")
    assert lc.parse_reuse(None) == ("", "")
    assert lc.parse_any_track("V") == "V" and lc.parse_any_track("voie 12") is None
```

- [ ] **Step 3: lancer** `python -m pytest -q tests/test_reutilisation.py` → échecs attendus (`parse_reuse` inconnu, champs absents).
- [ ] **Step 4: implémenter** : détection des titres en gardant la **première** occurrence de chaque titre (`found.setdefault`), y compris dans `_legacy_departures` ; repérage facultatif de `evo voie`, `materiel` (nombre en c, type en c+1), `reutilisation` (texte en c, heure en c+1, voie en c+2), `divers` dans la même ligne de titres ; `data_max_col` couvre ces colonnes ; la ligne d'occupation est gardée si `parse_any_track(voie)` donne une lettre (A–G ou autre), le reste de la boucle (arrivées, départs, `skipped`) ne change pas pour les voies hors A–G.
- [ ] **Step 5: relancer** `python -m pytest -q tests` → tout passe (dont les tests existants).
- [ ] **Step 6: commit** « PC : lecture des colonnes Evo Voie, Matériel, Réutilisation et Divers ».

### Task 2: PC — barres de matériel (`link_material`), même train, saisies sur plusieurs lignes

**Files:**
- Modify: `logi_convergences.py` (`link_material`, `apply_track_entries`, `track_occupations`, `track_label`, `track_occupation_text`, `track_rows`, `workbook_schedule_full`)
- Test: `tests/test_reutilisation.py`, `tests/test_occupation_voies.py` (inchangé, doit passer)

**Interfaces:**
- Consumes: champs de la Task 1.
- Produces: `link_material(rows: list[dict]) -> list[dict]` appelé à la fin de `workbook_schedule_full` (« occupations » rendues = lignes liées). Chaque ligne liée garde les champs d'origine et a : `parts: list[{"key", "role": "depart"|"arrivee", "train"}]` (départ d'abord), `key` = `parts[0]["key"]`, `train` (affichage : « 839608 → 839256 » pour une fusion, « X → T » pour un départ EP « du X » sans arrivée, « T → Y » pour une arrivée SP « pr Y » sans départ, sinon le numéro), `arrival`/`departure` = début/fin de la barre (minutes ; `None` pour les traits), `placement: ""|"garage_in"|"garage_out"`, `placement_text` (« de GRIL », « de 27B », « vers 27B », « vers garage »), `estimated: bool`, `group_in: str|None` (`f"{train_arrivée}@{minutes}"`), `group_out: str|None` (`f"{train_sortant}@{minutes}"`), `origin`/`destination` (origine de l'arrivée → terminus du départ), `material`/`misc` (valeurs distinctes jointes par « / »).
- Produces: `track_rows(occupations) -> list[str]` : A–G puis les autres voies trouvées, triées.
- Produces: `apply_track_entries(rows, track_changes, cancelled)` lit `parts` (ou `key` seul) : voie = première saisie non vide en suivant `parts` ; `cancelled` = toutes les clés annulées ; `cancelled_parts` = rôles/trains annulés si annulation partielle.

Règles de `link_material` (ordre de la spec) :
1. Ligne avec arrivée ET départ : barre arrivée → départ comme aujourd'hui (`parts` = sa clé, rôle « depart »).
2. Fusion : un départ D (sans arrivée) avec `reuse_train` = X et `reuse_time` t' se lie à l'arrivée A (sans départ) dont `train` = X, même `track`, |arrivée − t'| ≤ 1, `reuse_train` vide ou = D.train, A pas déjà liée → une barre A.arrivée → D.départ, `group_in` de A, `group_out` de D.
3. Arrivée non liée : `reuse_time` présent et Evo Voie contient « SP » ou « T PASS » → barre arrivée → `reuse_time` (`group_out` = `reuse_train@reuse_time`) ; sinon si `reuse_columns` et Evo Voie sans « SP » : `placement="garage_out"`, fin = `reuse_time` ou arrivée + 10 (`estimated`) ; sinon trait (comme aujourd'hui).
4. Départ non lié : `reuse_time` présent → barre `reuse_time` → départ (`placement="garage_in"` si Evo Voie commence par « de ») ; sinon Evo Voie commence par « de » → début = départ − 10 (`estimated`) ; sinon trait.
5. `placement_text` : les deux premiers mots d'Evo Voie s'ils commencent par « de »/« vers » (« de 23B à Raccoder » → « de 23B »), sinon « vers garage ».

- [ ] **Step 1: tests** (feuille d'essai, `occ = lc.track_occupations(lc.apply_track_entries(lc.workbook_schedule_full(XLSX)["occupations"], {}, set()))`) :

```python
def par(occ, train): return [o for o in occ if o["train"] == train]

def test_arrivee_sp_et_depart_ep_une_seule_barre():
    (b,) = par(occ, "839608 → 839256")
    assert (b["track"], b["start"], b["end"], b["kind"]) == ("F", 515, 581, "sejour")
    assert not par(occ, "839256") and len(b["parts"]) == 2 and b["parts"][0]["role"] == "depart"
    assert lc.track_label(b) == "839608 → 839256"

def test_mise_en_place_depuis_le_grill():
    (b,) = par(occ, "839855")
    assert (b["track"], b["start"], b["end"], b["placement"]) == ("A", 453, 458, "garage_in")
    assert lc.track_label(b) == "de GRIL ▸ 839855"
    assert "mise en place de GRIL (GR9855 à quai à 07:33)" in lc.track_occupation_text(b)
    assert "matériel 1 · B82505" in lc.track_occupation_text(b) and "de 839764 J-1" in lc.track_occupation_text(b)

def test_tete_et_queue_meme_train_sans_conflit():
    tete, queue = par(occ, "2721 → 2721"), par(occ, "2721 → 2738")
    assert (tete[0]["start"], tete[0]["end"], queue[0]["end"]) == (689.5, 698, 795)
    assert not tete[0]["conflict"] and not queue[0]["conflict"]

def test_depart_au_garage_estime_10_min():
    (b,) = par(occ, "839999")
    assert (b["start"], b["end"], b["placement"], b["estimated"]) == (760, 770, "garage_out", True)
    assert lc.track_label(b) == "839999 ▸ vers 27B"
    assert "part au garage (estimation : 10 min après l'arrivée)" in lc.track_occupation_text(b)

def test_voie_v_et_aucun_chevauchement():
    assert par(occ, "839653 → 720594")[0]["track"] == "V"
    assert lc.track_rows(occ) == list("ABCDEFG") + ["V"]
    assert not [o["train"] for o in occ if o["conflict"]]

def test_materiel_de_la_veille_sans_arrivee():   # Review Focus 3
    rows = [_dep("839715", "G", 510, evo="de 27B", reuse=("du", "CB9715", 505))]
    (b,) = lc.track_occupations(lc.link_material(rows))
    assert (b["start"], b["end"], b["placement"]) == (505, 510, "garage_in")

def test_mise_en_place_sans_heure_estimee():
    (b,) = lc.track_occupations(lc.link_material([_dep("1", "A", 600, evo="de GRIL", reuse=("", "", None))]))
    assert (b["start"], b["estimated"]) == (590, True)

def test_autre_train_sur_la_voie_reste_en_conflit():
    rows = [_arr("1", "B", 600, evo="SP", reuse=("pr", "2", 640)), _arr("3", "B", 610, evo="SP", reuse=("pr", "4", 620))]
    assert all(o["conflict"] for o in lc.track_occupations(lc.link_material(rows)))

def test_deux_materiels_accroches_au_meme_depart_sans_conflit():
    rows = [_arr("1", "B", 600, evo="Q SP", reuse=("", "9", 700)), _arr("3", "B", 650, evo="SP", reuse=("pr", "9", 700))]
    assert not any(o["conflict"] for o in lc.track_occupations(lc.link_material(rows)))

def test_saisies_sur_une_barre_fusionnee():         # Review Focus 5
    rows = lc.workbook_schedule_full(XLSX)["occupations"]
    b = next(r for r in lc.link_material(rows) if r["train"] == "839608 → 839256")   # déjà liées : link_material idempotent
    dep_key, arr_key = b["parts"][0]["key"], b["parts"][1]["key"]
    (m,) = [r for r in lc.apply_track_entries([b], {dep_key: "D"}, set())]
    assert m["track"] == "D" and m["track_changed"]
    (p,) = lc.apply_track_entries([b], {}, {dep_key})
    assert not p["cancelled"] and "départ 839256 annulé" in lc.track_occupation_text(lc.track_occupations([p])[0])
    (t,) = lc.apply_track_entries([b], {}, {dep_key, arr_key})
    assert t["cancelled"]
```

(`_arr`/`_dep` : petites fabriques de lignes brutes avec `reuse_columns=True`, clés `P:n:train`.)

- [ ] **Step 2: lancer** les tests → échecs attendus.
- [ ] **Step 3: implémenter** `link_material`, `track_rows`, et adapter `apply_track_entries` (parts), `track_occupations` (pas de conflit si `group_in` égaux et non nuls, ou `group_out` égaux et non nuls), `track_label` (garage_in : `f"{placement_text} ▸ {train}"`, garage_out : `f"{train} ▸ {placement_text}"`, puis préfixe ⇄), `track_occupation_text` (après le trajet, dans l'ordre : mise en place / départ au garage, `matériel …`, Divers, annulation partielle « départ X annulé » / « arrivée X annulée », puis les mentions existantes). `link_material` est idempotente (une ligne qui a déjà `parts` est rendue telle quelle).
- [ ] **Step 4: relancer** `python -m pytest -q tests` → tout passe, `tests/test_occupation_voies.py` compris.
- [ ] **Step 5: commit** « PC : barres de matériel (réutilisation, mises en place, garage) ».

### Task 3: PC — tableau, menu et aide

**Files:**
- Modify: `logi_convergences.py` (`_render_tracks`, hauteur initiale, `_set_train_track`, `_toggle_train_cancelled`, légende, aide section 4)

**Interfaces:**
- Consumes: `track_rows`, `parts`, `placement`, `estimated` (Task 2).

- [ ] **Step 1:** `_render_tracks` et la hauteur du canevas utilisent `track_rows(self.occupations)` ; une barre `estimated` a un contour pointillé (`dash=(4, 2)`), une barre `garage_in`/`garage_out` garde la couleur du séjour.
- [ ] **Step 2:** `_set_train_track` / `_toggle_train_cancelled` écrivent sur toutes les clés de `o["parts"]` (annuler : toutes ; rétablir : toutes) ; l'en-tête du menu affiche `o["train"]`.
- [ ] **Step 3:** légende : « - - - durée estimée (10 min) » ; aide section 4 : une phrase sur Evo Voie / Réutilisation (matériel qui reste à quai : une seule barre « 839608 → 839256 » ; mise en place « de GRIL » depuis l'heure de la manœuvre ; départ au garage estimé à 10 min ; tête et queue d'un même train sans alerte ; voies hors A–G en bas).
- [ ] **Step 4:** `python -m pytest -q tests` passe ; capture xvfb de l'onglet avec la feuille d'essai (voie V visible, barre « 839608 → 839256 », « de GRIL ▸ 839855 », 2721 tête/queue) et contrôle visuel.
- [ ] **Step 5: commit** « PC : occupation des voies avec réutilisation (tableau, menu, aide) ».

### Task 4: Fichier attendu pour l'appli

**Files:**
- Modify: `tests/fabriquer_donnees_reutilisation.py`
- Create: `mobile/test/donnees/occupation_reutilisation_attendue.json`

**Interfaces:**
- Produces: JSON `{"saisies": {"voies": {...}, "annules": [...]}, "sans_saisies": [...], "avec_saisies": [...]}` ; chaque occupation : `train, track, start, end, kind, placement, estimated, conflict, conflicts_with, cancelled, label (track_label), text (track_occupation_text), keys ([p["key"] for p in parts])`, plus `"lignes": track_rows(...)`. Saisies d'essai : voie « D » sur la clé du départ 839256, annulation de la seule clé du départ 839607, annulation des deux clés de « 839917 → 839922 ».

- [ ] **Step 1:** le script écrit ce JSON (après la feuille) ; `python -I tests/fabriquer_donnees_reutilisation.py` le produit.
- [ ] **Step 2:** test `test_fichier_attendu_a_jour` dans `tests/test_reutilisation.py` : recalculer et comparer au JSON committé (protège contre un oubli de régénération).
- [ ] **Step 3: commit** « Données d'essai de la réutilisation pour l'appli Android ».

### Task 5: Android — lire les colonnes supplémentaires

**Files:**
- Modify: `mobile/lib/logique/programme.dart` (`LigneVoie`, `lireProgramme`, détection des titres, liste des départs)
- Test: `mobile/test/reutilisation_test.dart`

**Interfaces:**
- Produces: `LigneVoie` gagne `evo`, `materiel`, `divers`, `sensReutilisation` (`'du'|'pr'|''`), `trainReutilisation`, `heureReutilisation` (`double?`), `voieReutilisation`, `colonnesReutilisation` (`bool`), toutes avec valeur par défaut (les `const LigneVoie(...)` existants compilent toujours) ; `Programme.lignesVoies` contient aussi les voies hors A–G.
- Produces: `(String, String) lireReutilisation(Object? valeur)` et `String? parseVoieQuelconque(Object? valeur)`, mêmes résultats que `parse_reuse` / `parse_any_track`.

- [ ] **Step 1: tests** équivalents à ceux de la Task 1 (839608, 839855, 2721 Q SP « 13h15 » → 795, 839653 sur « V », 839916 « 2 · 27689 27923 », démonstration : 52 lignes sans `colonnesReutilisation`, première colonne « Voie » retenue).
- [ ] **Step 2:** `TZ=Europe/Paris flutter test test/reutilisation_test.dart` → échecs attendus.
- [ ] **Step 3:** implémenter (première occurrence des titres avec `putIfAbsent`, y compris pour la liste des départs ; colonnes facultatives comme au PC ; `texteCellule` + retours à la ligne → espaces).
- [ ] **Step 4:** `flutter analyze`, format, `TZ=Europe/Paris flutter test` → tout passe.
- [ ] **Step 5: commit** « Appli Android : lecture des colonnes Evo Voie, Matériel, Réutilisation et Divers ».

### Task 6: Android — barres de matériel, identiques au PC

**Files:**
- Create: `mobile/lib/logique/reutilisation.dart` (`lierMateriel`)
- Modify: `mobile/lib/logique/voies.dart` (`Occupation`, `occupationsVoies`, `appliquerSaisies`, `etiquette`, `detail`, `lignesDuTableau`), `mobile/lib/logique/programme.dart` (champs liés de `LigneVoie`), `mobile/lib/etat.dart`
- Test: `mobile/test/reutilisation_test.dart`

**Interfaces:**
- Consumes: Task 5 ; JSON de la Task 4.
- Produces: `List<LigneVoie> lierMateriel(List<LigneVoie> lignes)` (mêmes règles que `link_material`) ; `LigneVoie` gagne `parties` (`List<(String cle, String role, String train)>`, vide = `[(cle, 'depart', train)]` ; getter `List<String> get cles`), `placement` (`''|'garage_in'|'garage_out'`), `texteMiseEnPlace`, `estime`, `groupeArrivee`, `groupeDepart`, `annulesPartiels` ; `List<String> lignesDuTableau(List<Occupation> occ)` ; `EtatAppli` calcule `occupationsVoies(appliquerSaisies(lierMateriel(p.lignesVoies), saisies))` et gagne `basculerAnnulationTrain(LigneVoie l)` ; `changerVoieTrain` écrit sur toutes les clés de `parties` (une seule sauvegarde).

- [ ] **Step 1: test de parité** : pour la feuille d'essai, sans saisies puis avec les saisies du JSON, comparer pour chaque occupation `[train, voie, debut, fin, type.name, placement, estime, conflit, conflitsAvec, annule, etiquette(o), detail, cles]` au JSON, et `lignesDuTableau` à `"lignes"` ; plus `voies_test.dart` et `ecrans_test.dart` existants inchangés.
- [ ] **Step 2:** lancer → échecs attendus.
- [ ] **Step 3:** implémenter ; textes recopiés à l'identique du PC.
- [ ] **Step 4:** analyze, format, tests → tout passe.
- [ ] **Step 5: commit** « Appli Android : barres de matériel identiques au PC ».

### Task 7: Android — écran Voies, aide, version 1.3.0 et livraison

**Files:**
- Modify: `mobile/lib/ecrans/voies.dart` (lignes dynamiques, contour pointillé pour `estime`, fiche : titre `o.train`, annulation via `basculerAnnulationTrain`), `mobile/lib/ecrans/reglages.dart` (aide 4), `mobile/LISEZ-MOI-ANDROID.txt`, `mobile/tool/apercu.dart` (`?fichier=programme_reutilisation.xlsx`), `mobile/pubspec.yaml` (`1.3.0+5`), `mobile/lib/version.dart` (`'1.3.0'`), `logi_convergences.py` (`APP_VERSION = "1.3.0"`)

- [ ] **Step 1:** les lignes de voies viennent de `lignesDuTableau(occ)` (les pastilles de la fiche restent A–G) ; légende « durée estimée (10 min) » ; aide et LISEZ-MOI : même phrase qu'au PC.
- [ ] **Step 2:** test d'écran : avec la feuille d'essai chargée, l'onglet Voies affiche l'en-tête « N trains · aucun chevauchement » et une ligne « V ».
- [ ] **Step 3:** versions 1.3.0 ; toutes les vérifications (pytest, analyze, format, flutter test) passent.
- [ ] **Step 4:** aperçu web avec la feuille d'essai : capture de l'onglet Voies et de la fiche « 839608 → 839256 » ; contrôle visuel.
- [ ] **Step 5: commit** « Version 1.3.0 : occupation des voies avec réutilisation du matériel », push de la branche `claude/reutilisation-materiel`, puis proposer la demande de fusion à l'utilisateur.
