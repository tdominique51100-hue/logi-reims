# Version 1.5.0 « Dévoiement » : plan de réalisation

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Ajouter l'onglet Dévoiement sur PC et sur téléphone. Il montre les
voies occupées par deux trains, retards compris, et propose les changements de
voie les plus économes. Les convergences suivent désormais les voies modifiées,
et une voie saisie « V » est dessinée sur la ligne V.

**Architecture:**
- La logique pure se trouve dans `logi_convergences.py` sur PC (le fichier
  unique, comme aujourd'hui). Sur le téléphone, elle va dans le nouveau fichier
  `mobile/lib/logique/devoiement.dart`.
- Les deux côtés partent des barres de l'onglet Voies. Ils calculent les heures
  réelles, puis les problèmes, puis la recherche.
- La recherche est guidée par les problèmes, en profondeur croissante de 1 à 3.
- L'identité PC/téléphone est garantie par un fichier attendu, écrit par le PC
  (`mobile/test/donnees/devoiement_attendu.json`) et relu par les tests du
  téléphone, comme pour l'alerte voie V.

**Tech Stack:**
- PC : Python 3.12, Tkinter/ttk, openpyxl, pytest.
- Téléphone : Flutter 3.47.9 / Dart.
- Aucune nouvelle dépendance.

**Spec:** `docs/superpowers/specs/2026-12-22-devoiement-design.md`

## Global Constraints

- Les textes affichés sont en français, et ceux qui sont imposés le sont mot
  pour mot :
  - « 10:20 · Voie C occupée · 839653 (+20 min) arrive, 12345 est à quai
    jusqu'à 10:40 » ;
  - « Aucune voie occupée à venir » ;
  - « 1 changement · 839653 : voie C → E · aucune convergence créée » ;
  - « Solution partielle : il reste N problème(s) », écrit au singulier ou au
    pluriel (« il reste 1 problème », « il reste 2 problèmes ») ;
  - « Aucune voie libre trouvée pour ce problème » ;
  - « Les données ont changé : cliquez à nouveau sur Proposer » ;
  - « Voie E : règle 1 problème · ne crée aucune voie occupée · ne crée aucune
    convergence » ;
  - « Train à quai : voie non modifiable » ;
  - « Dévoiement appliqué : 839653 voie E ».
- Voies choisissables pour un dévoiement, dans cet ordre : A B C D E F G V.
- Les convergences restent limitées aux voies A à G (V n'en a pas).
- 3 changements au plus par groupe de problèmes.
- Durée minimale à quai : la plus petite valeur entre la durée prévue et
  `MATERIAL_DEFAULT_MIN` (10 min).
- Départage, dans l'ordre :
  1. le moins de changements ;
  2. le moins de trains envoyés sur V ;
  3. le moins de trains à l'heure déplacés ;
  4. le moins de convergences au total ;
  5. un ordre fixe (heure réelle du train, numéro, lettre de voie).
- Un train à quai (début réel ≤ maintenant) n'est jamais déplacé. Un train passé
  (fin réelle ≤ maintenant) est ignoré. Si le programme n'est pas celui du jour,
  maintenant = aucun.
- Retard d'une partie : même règle que l'onglet Départs. C'est le plus grand
  entre le retard automatique (numéro de train) et la saisie manuelle (clé
  `feuille:ligne:train`). Un retard négatif compte pour 0.
- Rien n'est appliqué sans clic. Appliquer passe par les saisies du jour
  existantes (`track_changes` / `saisies.voies`, `manual_delays` /
  `saisies.retards`).
- Version 1.5.0 : `APP_VERSION = "1.5.0"`, pubspec `version: 1.5.0+8`,
  `versionAppli = '1.5.0'`.
- Contrôles (une tâche n'est finie que s'ils passent) :
  - PC : `$PY -m pytest -q tests` et `$PY -m pyflakes logi_convergences.py`.
    Seul l'avertissement « train » déjà présent est toléré.
  - Téléphone (dans `mobile/`) : `flutter analyze`,
    `dart format --output none --set-exit-if-changed lib test tool` et
    `TZ=Europe/Paris flutter test`.
- Commits en français, avec la signature habituelle (Co-Authored-By et
  Claude-Session). Pousser après chaque tâche.

## Review Focus

1. **Programme d'un autre jour** (maintenant = aucun) : rien n'est figé, la
   proposition fonctionne, sans plantage. Test :
   `test_programme_d_un_autre_jour_rien_de_fige` (tâche 4).
2. **Tête et queue du 2721** (T PASS / Q SP) : elles bougent ensemble et
   comptent pour un seul changement. Appliquer écrit les deux clés. Test :
   `test_tete_et_queue_bougent_ensemble` (tâche 4).
3. **Retard qui change entre Proposer et Appliquer** : la proposition est
   périmée et Appliquer est désactivé. Tests : `test_signature_change_avec_le_retard`
   (tâche 4) et le test d'écran « proposition périmée » (tâche 8).
4. **Départ après minuit**, alors que maintenant est 23:55 : le train n'est pas
   vu comme passé. Test : `test_depart_apres_minuit_pas_passe` (tâche 3).
5. **Aucun problème** : l'onglet affiche « Aucune voie occupée à venir » et
   Proposer répond « Aucun dévoiement nécessaire ». Test : `test_aucun_probleme`
   (tâche 4).

---

### Task 1: PC, voie V dessinée sur la ligne V et choisissable

**Files:**
- Modify: `logi_convergences.py` (`apply_track_entries`, `track_occupation_text`, `_track_menu`)
- Test: `tests/test_saisies.py`

**Interfaces:**
- Produces: `CHOOSABLE_TRACKS = ("A", "B", "C", "D", "E", "F", "G", "V")`, défini
  juste après `MANUAL_TRACK`.
  - `apply_track_entries` accepte une saisie qui se lit (`parse_any_track`)
    comme une lettre de `CHOOSABLE_TRACKS`.
  - Pour toute autre saisie, `requested_track` reste rempli et le train reste
    sur sa voie du programme.

- [ ] **Step 1: Write the failing test**

```python
def test_voie_v_saisie_dessinee_sur_v():
    rows = [{"train": "839722", "track": "A", "arrival": 630, "departure": 636,
             "origin": "", "destination": "", "key": "P:9:839722"}]
    (o,) = lc.track_occupations(lc.apply_track_entries(rows, {"P:9:839722": "v"}, set()))
    assert (o["track"], o["track_changed"], o["requested_track"]) == ("V", True, None)
    assert lc.track_rows([o])[-1] == "V"
    (o,) = lc.track_occupations(lc.apply_track_entries(rows, {"P:9:839722": "12"}, set()))
    assert (o["track"], o["requested_track"]) == ("A", "12")
    assert "hors voies A–G et V" in lc.track_occupation_text(o)
```

- [ ] **Step 2: Run it**

Run: `$PY -m pytest -q tests/test_saisies.py -k voie_v_saisie`
Expected: FAIL. La voie reste « A » et `requested_track` vaut « v ».

- [ ] **Step 3: Implement**

- `apply_track_entries` : lire la saisie avec `parse_any_track`. Elle est
  retenue si sa lettre est dans `CHOOSABLE_TRACKS`.
- Le texte « hors voies A–G » de `track_occupation_text` devient « hors voies
  A–G et V ». On le modifie aussi dans la docstring.
- `_track_menu` : parcourir `CHOOSABLE_TRACKS` au lieu de `sorted(TRACKS)`.

- [ ] **Step 4: Run the tests**

- `$PY -m pytest -q tests` → tout passe.
- `$PY -I tests/fabriquer_donnees_reutilisation.py && git status --short mobile/test/donnees`
  → aucun fichier modifié. Les saisies du fichier attendu n'utilisent pas V.

- [ ] **Step 5: Commit and push**

`git commit -m "Voie V : un train saisi sur V est dessiné sur la ligne V"`

### Task 2: PC, convergences qui suivent les voies modifiées

**Files:**
- Modify: `logi_convergences.py` (nouvelles fonctions près de `find_conflicts`, `_analyze`, `_monitor`, `_tracks_changed`, texte d'aide)
- Test: `tests/test_convergences_saisies.py` (nouveau)

**Interfaces:**
- Consumes: `CHOOSABLE_TRACKS` (tâche 1).
- Produces:
  - `convergence_endpoints(rows, track_changes, cancelled) -> tuple[list[dict], list[dict]]`
    - `rows` : lignes du programme (`workbook_schedule_full(...)["occupations"]`,
      avant `link_material`).
    - Rend `(arrivals, departures)`. Les champs sont les mêmes que ceux des
      listes actuelles (`train, parity, track, endpoint, zone, minutes, clock,
      sheet, row`), plus `key`, `planned_track` et `track_changed`.
    - La voie retenue est la saisie lue par `parse_any_track` si elle se lit,
      sinon la voie du programme. On ne garde que les voies de `TRACKS`.
    - Une ligne dont la clé est annulée est ignorée.
    - Les doublons sont filtrés par `(train, track, minutes)`, dans l'ordre des
      lignes.
  - `convergence_alarm_key(item) -> tuple` : `(arr.train, arr.minutes,
    arr.track, dep.train, dep.minutes, dep.track)`.

- [ ] **Step 1: Write the failing tests**

```python
DEMO = Path(...)/"mobile"/"test"/"donnees"/"programme_demo.xlsx"

def _r(n, train, voie, arr=None, dep=None, orig="", dest=""):
    return {"train": train, "track": voie, "arrival": arr, "departure": dep, "origin": orig,
            "destination": dest, "sheet": "P", "row": n, "key": f"P:{n}:{train}"}

ROWS = [_r(5, "2720", "B", arr=600, orig="SEDAN"),          # arrivée P, zone 1
        _r(6, "839607", "C", dep=602, dest="EPERNAY"),     # départ zone 2
        _r(7, "839609", "V", dep=603, dest="EPERNAY")]

def test_sans_saisies_identique_au_programme():
    data = lc.workbook_schedule_full(DEMO)
    arr, dep = lc.convergence_endpoints(data["occupations"], {}, set())
    assert [{k: a[k] for k in data["arrivals"][0]} for a in arr] == data["arrivals"]
    assert [{k: d[k] for k in data["departures"][0]} for d in dep] == data["departures"]

def test_convergence_suit_la_voie_saisie():
    pairs = lambda tc, ca=set(): lc.find_conflicts(*lc.convergence_endpoints(ROWS, tc, ca), 5)
    assert [(p["arrival"]["track"], p["departure"]["train"]) for p in pairs({})] == [("B", "839607")]
    assert pairs({"P:5:2720": "E"}) == []                       # (E, C) hors matrice
    assert pairs({"P:5:2720": "V"}) == []                       # sur V : plus de convergence
    got = pairs({"P:7:839609": "D"})                            # de V vers D : entre
    assert sorted(p["departure"]["train"] for p in got) == ["839607", "839609"]
    assert pairs({}, {"P:5:2720"}) == []                        # annulé

def test_cle_d_alarme_independante_de_la_liste():
    a = lc.find_conflicts(*lc.convergence_endpoints(ROWS, {"P:7:839609": "D"}, set()), 5)
    b = list(reversed(a))
    assert {lc.convergence_alarm_key(x) for x in a} == {lc.convergence_alarm_key(x) for x in b}
    c = lc.find_conflicts(*lc.convergence_endpoints(ROWS, {"P:6:839607": "D"}, set()), 5)
    assert lc.convergence_alarm_key(c[0]) != lc.convergence_alarm_key(a[0])
```

- [ ] **Step 2: Run them**

Run: `$PY -m pytest -q tests/test_convergences_saisies.py`
Expected: FAIL, `AttributeError: convergence_endpoints`.

- [ ] **Step 3: Implement the two functions**

La parité vient de `parse_train_number(train)`. La zone vient de
`classify_zone(origin)` pour une arrivée, et de `classify_zone(destination)`
pour un départ.

- [ ] **Step 4: Wire the app**

- `_analyze` : avant `find_conflicts`, recalculer `self.arrivals,
  self.departures = convergence_endpoints(self.programme_rows,
  self.track_changes, self.cancelled)`. Le nombre de lignes ignorées
  (`skipped`) reste celui du chargement.
- `_monitor` : la clé d'alarme devient `("convergence",) +
  convergence_alarm_key(item)`, à la place de `(index, …)`.
- `_tracks_changed` : appeler `self.reanalyze()` en mode silencieux
  (`_analyze(..., quiet=True)`). Il est déjà appelé après chaque saisie : menu
  Voies, fiche Départs, annulation.
- `reanalyze` teste `self.programme_rows` au lieu de `self.arrivals or
  self.departures`. Sinon, un programme dont toutes les arrivées sont annulées
  ne serait plus recalculé au rétablissement.
- Liste des convergences : la voie d'arrivée ou de départ s'affiche « C ⇄ »
  quand `track_changed`.
- Texte d'aide : on ajoute la phrase « Les voies modifiées (onglets Départs,
  Voies et Dévoiement) et les trains annulés sont pris en compte ; les heures
  restent celles du programme. » à la partie Convergences.

- [ ] **Step 5: Run everything and look**

- `$PY -m pytest -q tests` → tout passe.
- Vérification visuelle (`apercu_pc.sh`, xvfb) : charger le programme de
  démonstration, déplacer un train dans l'onglet Voies, puis vérifier que la
  liste des convergences change et montre ⇄.

- [ ] **Step 6: Commit and push**

`git commit -m "Convergences : la voie modifiée et les annulations comptent"`

### Task 3: PC, heures réelles et voies occupées

**Files:**
- Modify: `logi_convergences.py` (`link_material`, nouvelles fonctions après `track_rows`)
- Test: `tests/test_devoiement.py` (nouveau)

**Interfaces:**
- Consumes: `CHOOSABLE_TRACKS`, `find_conflicts`, `classify_zone`, `parse_train_number`.
- Produces:
  - `link_material` : chaque barre reçoit `arrival_part` et `departure_part`
    (une partie `{"key", "role", "train"}`, ou `None`) :
    - barre liée X → Y : arrivée X, départ Y ;
    - ligne qui a les deux heures : arrivée et départ = elle-même ;
    - arrivée seule (prolongée ou non) : arrivée = elle-même, départ = None ;
    - départ seul (prolongé ou non) : arrivée = None, départ = elle-même.
    - Une barre sans ces champs (non passée par `link_material`) : on les
      déduit de `arrival` / `departure`, `key` et `train`.
  - `effective_bars(occupations, delay_of, now=None) -> list[dict]` :
    - `occupations` est la sortie de `track_occupations` ;
    - `delay_of(part) -> int` ;
    - `now` est en minutes ou vaut None.
    - Chaque barre est copiée avec `real_start`, `real_end`, `arrival_delay`,
      `departure_delay`, `frozen` et `passed`.
  - `track_problems(bars) -> list[dict]`. Chaque problème contient
    `{"id", "track", "later", "earlier", "time"}`, où `id = (track,
    later["key"], earlier["key"])`. Tri par `(time, track, later train)`.
  - `problem_text(p) -> str`.
  - `realtime_convergences(bars, max_gap) -> list` (format de `find_conflicts`).
  - `convergence_pair_id(item) -> tuple` = `(arr.train, arr.minutes, dep.train, dep.minutes)`.

Règle des heures réelles. `da` est le retard de `arrival_part` (0 s'il n'y en a
pas), `dd` celui de `departure_part`.

```
repère (kind "arrivee"/"depart") : real_start = real_end = start + (da si arrival_part sinon dd)
sinon : real_start = start + da
        real_end   = end + (dd si departure_part sinon da)
        real_end   = max(real_end, real_start + min(duration, MATERIAL_DEFAULT_MIN))
frozen = now is not None and real_start <= now ; passed = now is not None and real_end <= now
```

Problème :
- deux barres de la même voie qui ne sont pas annulées, ne sont pas deux
  parties d'un même train (`_same_train_parts`), et ne sont pas passées toutes
  les deux ;
- avec `a.real_start < b.real_end and b.real_start < a.real_end`.
- `later` est la barre qui a le plus grand `real_start` (à égalité, le numéro
  de train).

Texte :
- `HH:MM` de `later.real_start`, « · Voie X occupée · », le train `later`,
  « (+N min) » si son retard affiché est positif, puis « arrive » s'il a une
  arrivée, sinon « occupe la voie ».
- Puis « , », le train `earlier`, avec son retard s'il en a un, « est à quai
  jusqu'à » et `HH:MM` de `earlier.real_end % 1440`.
- Le retard affiché est `arrival_delay` s'il y a une arrivée, sinon
  `departure_delay`.

- [ ] **Step 1: Write the failing tests**

Un helper de test `_barre(train, voie, debut, fin, arr=True, dep=True,
kind="sejour", arr_train=None, dep_train=None, **extra)` construit une barre au
format de `apply_track_entries` + `track_occupations` :
- `start`, `end`, `duration`, `kind` ;
- `track` et `planned_track` égaux à `voie`, `cancelled=False`, `group_in` et
  `group_out` à None, `origin` et `destination` vides ;
- `arrival_part` de clé `P:<train>:a` (train `arr_train or train`) et
  `departure_part` de clé `P:<train>:d` (train `dep_train or train`) ;
- `parts` = les parties présentes, départ d'abord, et `key` = la clé de la
  première ;
- `**extra` écrase n'importe quel champ.

`retards({"101": 15})` rend un `delay_of` qui lit le numéro de train de la
partie.

```python
def test_retard_decale_arrivee_et_depart():
    (b,) = lc.effective_bars([_barre("101", "C", 600, 620)], retards({"101": 15}))
    assert (b["real_start"], b["real_end"]) == (615, 635)

def test_arrivee_en_retard_duree_minimale():        # X arrive 20 min en retard, Y part à l'heure
    bar = _barre("X → Y", "C", 600, 610, arr_train="X", dep_train="Y")
    (b,) = lc.effective_bars([bar], retards({"X": 20}))
    assert (b["real_start"], b["real_end"]) == (620, 630)

def test_mise_en_place_fixe():
    (b,) = lc.effective_bars([_barre("102", "E", 590, 600, arr=False, placement="garage_in")], retards({"102": 5}))
    assert (b["real_start"], b["real_end"]) == (590, 605)

def test_depart_au_garage_suit_l_arrivee():
    (b,) = lc.effective_bars([_barre("103", "C", 600, 610, dep=False, placement="garage_out")], retards({"103": 7}))
    assert (b["real_start"], b["real_end"]) == (607, 617)

def test_repere_decale():
    (b,) = lc.effective_bars([_barre("104", "A", 600, 600, dep=False, kind="arrivee")], retards({"104": 3}))
    assert (b["real_start"], b["real_end"]) == (603, 603)

def test_avance_comptee_zero():
    (b,) = lc.effective_bars([_barre("105", "A", 600, 620)], retards({"105": -5}))
    assert b["real_start"] == 600

def test_fige_et_passe():
    a, b = lc.effective_bars([_barre("106", "A", 600, 630), _barre("107", "B", 580, 600)], retards({}), now=610)
    assert (a["frozen"], a["passed"], b["passed"]) == (True, False, True)
    assert not any(x["frozen"] for x in lc.effective_bars([_barre("106", "A", 600, 630)], retards({})))

def test_depart_apres_minuit_pas_passe():                       # Review Focus 4
    (b,) = lc.effective_bars([_barre("108", "D", 1430, 1450)], retards({}), now=1435)
    assert (b["frozen"], b["passed"]) == (True, False)

def test_cas_1_le_train_en_retard_bloque_le_suivant():
    bars = lc.effective_bars([_barre("101", "C", 600, 620), _barre("102", "C", 630, 650)], retards({"101": 15}))
    (p,) = lc.track_problems(bars)
    assert lc.problem_text(p) == "10:30 · Voie C occupée · 102 arrive, 101 (+15 min) est à quai jusqu'à 10:35"

def test_cas_2_arrive_sur_une_voie_prise():
    bars = lc.effective_bars([_barre("101", "C", 600, 610), _barre("102", "C", 615, 640)], retards({"101": 20}))
    (p,) = lc.track_problems(bars)
    assert lc.problem_text(p) == "10:20 · Voie C occupée · 101 (+20 min) arrive, 102 est à quai jusqu'à 10:40"

def test_voie_v_aussi_et_exclusions():
    bars = [_barre("101", "V", 600, 610), _barre("102", "V", 615, 640)]
    assert len(lc.track_problems(lc.effective_bars(bars, retards({"101": 20})))) == 1
    bars[1]["cancelled"] = True
    assert lc.track_problems(lc.effective_bars(bars, retards({"101": 20}))) == []
    tete, queue = _barre("2721", "B", 689, 698, group_in="2721@689"), _barre("2721", "B", 689, 795, group_in="2721@689")
    assert lc.track_problems(lc.effective_bars([tete, queue], retards({}))) == []
    both_passed = lc.effective_bars([_barre("101", "C", 600, 610), _barre("102", "C", 605, 615)], retards({}), now=700)
    assert lc.track_problems(both_passed) == []

def test_parties_des_barres_du_programme_reel():
    bars = {b["train"]: b for b in lc.link_material(lc.workbook_schedule_full(REUTIL)["occupations"])}
    b = bars["839259 → 839607"]
    assert (b["arrival_part"]["train"], b["departure_part"]["train"]) == ("839259", "839607")
    assert bars["839999"]["departure_part"] is None and bars["839855"]["arrival_part"] is None

def test_convergence_en_heures_reelles():
    arr = _barre("2720", "B", 600, 600, dep=False, kind="arrivee", origin="SEDAN")
    dep = _barre("839607", "C", 612, 612, arr=False, kind="depart", destination="EPERNAY")
    assert lc.realtime_convergences(lc.effective_bars([arr, dep], retards({})), 5) == []
    (c,) = lc.realtime_convergences(lc.effective_bars([arr, dep], retards({"2720": 10})), 5)
    assert lc.convergence_pair_id(c) == ("2720", 610, "839607", 612)
```

- [ ] **Step 2: Run them**

Run: `$PY -m pytest -q tests/test_devoiement.py`
Expected: FAIL, fonctions inconnues.

- [ ] **Step 3: Implement** the five functions and the two new fields of `link_material`.

Dans `realtime_convergences` :
- les arrivées sont les barres qui ont `arrival_part`, ne sont pas annulées et
  sont sur une voie de `TRACKS`. Zone `classify_zone(origin)`, minutes
  `real_start`, parité du train de `arrival_part` ;
- les départs sont les barres qui ont `departure_part`. Zone
  `classify_zone(destination)`, minutes `real_end`.

- [ ] **Step 4: Run the tests**

`$PY -m pytest -q tests` → tout passe. Le fichier attendu existant ne change pas.

- [ ] **Step 5: Commit and push**

`git commit -m "Dévoiement : heures réelles des voies et voies occupées"`

### Task 4: PC, recherche de la proposition et effet d'un changement

**Files:**
- Modify: `logi_convergences.py` (nouvelles fonctions après celles de la tâche 3)
- Modify: `tests/fabriquer_donnees_reutilisation.py` (fichier attendu `devoiement_attendu.json`)
- Create: `mobile/test/donnees/devoiement_attendu.json` (fabriqué par le script)
- Test: `tests/test_devoiement.py`

**Interfaces:**
- Consumes: la tâche 3.
- Produces:
  - `devoiement_units(bars) -> list[dict]` : regroupe, de proche en proche, les
    barres de la même voie qui partagent `group_in` ou `group_out`. Chaque unité
    contient :
    `{"id": <clé de la 1re barre>, "bars": [...], "train", "track",
    "planned_track", "real_start", "real_end", "delay", "frozen", "movable"}`.
    - `delay` est le plus grand retard de ses barres ;
    - `frozen` vaut vrai si une de ses barres est figée ;
    - `movable` = non figée, pas toutes passées, pas toutes annulées.
  - `propose_devoiement(bars, max_gap, max_changes=3) -> dict` rend :
    `{"changes": [{"unit", "from", "to"}], "groups": [{"problems", "changes",
    "remaining", "status"}], "remaining": int, "text": str, "signature": tuple}`.
    - `status` vaut `"ok"`, `"partiel"`, `"aucune"` ou `"rien"`.
  - `devoiement_effect(bars, unit_id, to, max_gap) -> dict` rend
    `{"solved", "new_problems", "new_convergences", "text"}`.
  - `devoiement_signature(bars) -> tuple` : les `(key, track, real_start,
    real_end, cancelled)` de chaque barre.
  - `apply_devoiement(track_changes, changes)` : appelle `set_track_entry` pour
    chaque barre de chaque unité déplacée.

Recherche, pour un groupe :

```
B  = ids des problèmes au départ ;  C0 = convergence_pair_id des convergences réelles au départ
groupes : pour chaque problème, essayés = unités déplaçables des deux barres
          + unités déplaçables dont [real_start, real_end] chevauche celui de l'une d'elles ;
          deux problèmes sont du même groupe si leurs essayés se recoupent (de proche en proche) ;
          groupes triés par heure du 1er problème ; chacun part de l'état laissé par les précédents
écarts(S) = (problèmes(S) qui sont dans P_groupe ou hors de B) + (convergences(S) hors de C0), triés par heure
cherche(S, reste) : si écarts(S) vide → garder S ; sinon si reste > 0 :
          premier écart → pour chacune de ses deux unités déplaçables,
          pour chaque voie de CHOOSABLE_TRACKS sauf sa voie dans S : cherche(S + (unité → voie), reste - 1)
profondeur 1, puis 2, puis 3 : on s'arrête à la première profondeur qui trouve.
On classe les solutions trouvées par la clé de départage (Global Constraints).
Changements = unités dont la voie dans S diffère de l'état de départ.
Si rien n'est trouvé : partielle = meilleur état visité avec problèmes(S) ⊆ B et convergences(S) ⊆ C0,
          en retirant au moins un problème du groupe (moins de problèmes restants, puis départage) ;
          sinon « aucune ».
```

`problèmes(S)` et `convergences(S)` se recalculent seulement autour des unités
déplacées : on reprend B et C0, on retire les paires qui touchent une unité
déplacée, puis on ajoute les paires de ses barres sur la nouvelle voie.

Texte (`text`) :
- « N changement(s) · 839653 : voie C → E[ · 2716 : voie B → D] · aucune
  convergence créée » ;
- ou « Solution partielle : il reste 1 problème » ;
- ou « Aucune voie libre trouvée pour ce problème » ;
- ou « Aucun dévoiement nécessaire » quand il n'y a aucun problème.

Effet : « Voie E : règle 1 problème · ne crée aucune voie occupée · ne crée
aucune convergence ». Quand quelque chose est créé : « crée 1 voie occupée »,
« crée 2 convergences ».

- [ ] **Step 1: Write the failing tests**

Les trains n'ont pas d'origine ni de destination, donc aucune convergence,
sauf dans le test qui en parle.

```python
def test_un_changement_suffit_et_le_train_en_retard_bouge():
    bars = lc.effective_bars([_barre("101", "C", 600, 620), _barre("102", "C", 630, 650)], retards({"101": 15}))
    p = lc.propose_devoiement(bars, 5)
    assert [(c["unit"]["train"], c["from"], c["to"]) for c in p["changes"]] == [("101", "C", "A")]
    assert p["text"] == "1 changement · 101 : voie C → A · aucune convergence créée"

def test_train_a_quai_jamais_deplace():
    bars = lc.effective_bars([_barre("101", "C", 600, 620), _barre("102", "C", 630, 650)], retards({"101": 15}), now=625)
    assert [(c["unit"]["train"], c["to"]) for c in lc.propose_devoiement(bars, 5)["changes"]] == [("102", "A")]

def _pleines(voies, debut=590, fin=700):
    return [_barre(f"9{v}", v, debut, fin) for v in voies]

def test_sans_v_prefere_puis_v_si_seule_libre():
    base = [_barre("101", "C", 600, 620), _barre("102", "C", 630, 650)]
    p = lc.propose_devoiement(lc.effective_bars(base + _pleines("ABDFG"), retards({"101": 15})), 5)
    assert [c["to"] for c in p["changes"]] == ["E"]
    p = lc.propose_devoiement(lc.effective_bars(base + _pleines("ABDEFG"), retards({"101": 15})), 5)
    assert [c["to"] for c in p["changes"]] == ["V"]

def test_refuse_une_convergence():
    t = _barre("2720", "A", 600, 620, origin="SEDAN")          # arrivée P, zone 1, réelle 615
    gene = _barre("102", "A", 630, 650)
    depart = _barre("839607", "C", 590, 616, arr=False, destination="EPERNAY")
    p = lc.propose_devoiement(lc.effective_bars([t, gene, depart], retards({"2720": 15})), 5)
    # B et D donneraient (B, C) et (D, C) : convergence créée ; C est occupée.
    assert [(c["unit"]["train"], c["to"]) for c in p["changes"]] == [("2720", "E")]

def test_deux_changements_quand_un_ne_suffit_pas():
    t1, t2 = _barre("101", "C", 600, 620), _barre("102", "C", 630, 650)
    x = _barre("103", "A", 625, 640)
    g1, g2 = _barre("9G1", "G", 590, 620), _barre("9G2", "G", 645, 700)
    # now=595 : g1 et les voies pleines sont à quai (figées), seuls 101, 102, 103 et g2 bougent.
    p = lc.propose_devoiement(lc.effective_bars([t1, t2, x, g1, g2] + _pleines("BDEFV"), retards({"101": 15}), now=595), 5)
    assert [(c["unit"]["train"], c["to"]) for c in p["changes"]] == [("101", "A"), ("103", "G")]

def test_solution_partielle_et_aucune():
    t = [_barre("101", "C", 600, 620), _barre("102", "C", 630, 650),
         _barre("201", "D", 600, 620), _barre("202", "D", 630, 650)]
    p = lc.propose_devoiement(lc.effective_bars(t + _pleines("BEFGV"), retards({"101": 15, "201": 15})), 5)
    assert p["groups"][0]["status"] == "partiel" and p["remaining"] == 1
    assert p["text"] == "Solution partielle : il reste 1 problème"
    p = lc.propose_devoiement(lc.effective_bars(t[:2] + _pleines("ABDEFGV"), retards({"101": 15})), 5)
    assert p["text"] == "Aucune voie libre trouvée pour ce problème" and p["changes"] == []

def test_groupes_separes():
    t = [_barre("101", "C", 600, 620), _barre("102", "C", 630, 650),
         _barre("301", "C", 900, 920), _barre("302", "C", 930, 950)]
    p = lc.propose_devoiement(lc.effective_bars(t, retards({"101": 15, "301": 15})), 5)
    assert len(p["groups"]) == 2 and [c["unit"]["train"] for c in p["changes"]] == ["101", "301"]

def test_aucun_probleme():                                       # Review Focus 5
    p = lc.propose_devoiement(lc.effective_bars([_barre("101", "C", 600, 620)], retards({})), 5)
    assert p["text"] == "Aucun dévoiement nécessaire" and p["changes"] == []

def test_programme_d_un_autre_jour_rien_de_fige():               # Review Focus 1
    bars = lc.effective_bars([_barre("101", "C", 600, 620), _barre("102", "C", 630, 650)], retards({"101": 15}), now=None)
    assert all(u["movable"] for u in lc.devoiement_units(bars))
    assert lc.propose_devoiement(bars, 5)["changes"]

def test_tete_et_queue_bougent_ensemble():                       # Review Focus 2
    lignes = lc.link_material(lc.workbook_schedule_full(REUTIL)["occupations"])
    bars = lc.effective_bars(lc.track_occupations(lc.apply_track_entries(lignes, {}, set())), retards({}))
    (u,) = [u for u in lc.devoiement_units(bars) if u["train"].startswith("2721")]
    assert len(u["bars"]) == 2
    changes = {}
    lc.apply_devoiement(changes, [{"unit": u, "from": "B", "to": "E"}])
    assert sorted(changes) == sorted(k for b in u["bars"] for k in lc.occupation_keys(b))

def test_signature_change_avec_le_retard():                      # Review Focus 3
    base = [_barre("101", "C", 600, 620)]
    assert lc.devoiement_signature(lc.effective_bars(base, retards({}))) != \
           lc.devoiement_signature(lc.effective_bars(base, retards({"101": 5})))

def test_effet_d_un_changement():
    bars = lc.effective_bars([_barre("101", "C", 600, 620), _barre("102", "C", 630, 650), _barre("9B", "B", 590, 700)],
                             retards({"101": 15}))
    uid = next(u["id"] for u in lc.devoiement_units(bars) if u["train"] == "101")
    assert lc.devoiement_effect(bars, uid, "A", 5)["text"] == \
        "Voie A : règle 1 problème · ne crée aucune voie occupée · ne crée aucune convergence"
    assert lc.devoiement_effect(bars, uid, "B", 5)["new_problems"] == 1

def test_proposition_rapide_sur_programme_reel():
    lignes = lc.link_material(lc.workbook_schedule_full(DEMO)["occupations"])
    occ = lc.track_occupations(lc.apply_track_entries(lignes, {}, set()))
    sejours = sorted((b for b in occ if b["kind"] == "sejour"), key=lambda b: b["start"])[:3]
    late = dict(zip((b["arrival_part"]["train"] for b in sejours), (20, 30, 45)))   # trois retards (spec)
    bars = lc.effective_bars(occ, lambda part: late.get(part["train"], 0))
    t0 = time.perf_counter(); lc.propose_devoiement(bars, 5)
    assert time.perf_counter() - t0 < 1.0

def test_fichier_attendu_devoiement_a_jour():
    attendu = json.loads(fabrique.ATTENDU_DEVOIEMENT.read_text(encoding="utf-8"))
    assert attendu == json.loads(json.dumps(fabrique.calculer_devoiement(), ensure_ascii=False))
    assert attendu["problemes"] and attendu["proposition"]["changements"]
```

- [ ] **Step 2: Run them**

Run: `$PY -m pytest -q tests/test_devoiement.py`
Expected: FAIL, fonctions inconnues.

- [ ] **Step 3: Implement** `devoiement_units`, `propose_devoiement`, `devoiement_effect`, `devoiement_signature`, `apply_devoiement`.

- [ ] **Step 4: Fabriquer le fichier attendu**

Dans `tests/fabriquer_donnees_reutilisation.py`, ajouter
`ATTENDU_DEVOIEMENT = …/devoiement_attendu.json`, `calculer_devoiement()` et
l'écriture dans `main()`.

Le scénario utilise la feuille `programme_reutilisation.xlsx` :
- retards par numéro `{"2720": 50, "839854": 25}`, `now = 540` (09:00),
  écart 5 ;
- une saisie : 839722 (voie A) mis sur « V ».

La sortie contient :
- `retards`, `maintenant`, `saisies` ;
- `barres` : `[{train, track, real_start, real_end, frozen, passed}]` ;
- `problemes` : `[texte]` ;
- `unites` : `[{id, train, track, movable}]` ;
- `proposition` : `{changements: [{train, de, vers}], restants, texte}` ;
- `effet` : effet du premier changement proposé.

Lancer `$PY -I tests/fabriquer_donnees_reutilisation.py`. Ouvrir le JSON et
vérifier qu'il contient au moins un problème (2720 à 09:29 sur C, contre
839259 → 839607) et une proposition non vide.

- [ ] **Step 5: Run the tests**

`$PY -m pytest -q tests` → tout passe, test de durée compris.

- [ ] **Step 6: Commit and push**

`git commit -m "Dévoiement : proposition avec le moins de changements"`

### Task 5: PC, onglet Dévoiement

**Files:**
- Modify: `logi_convergences.py` (`_build_ui` : nouvel onglet ; nouvelles méthodes `_build_devoiement_tab`, `_refresh_devoiement`, `_devoiement_bars`, `_open_devoiement_sheet`, `_apply_devoiement_changes` ; texte d'aide)

**Interfaces:**
- Consumes: les tâches 2 à 4.
- Produces: rien pour les autres tâches.

- [ ] **Step 1: L'onglet**

- Il se place dans la liste des onglets juste après « Occupation des voies ».
- Il a trois blocs, dans la charte 1.4.0 (petites capitales, couleurs `C_*`,
  `Primary.TButton`) :
  1. **« PROBLÈMES À VENIR (retards compris) »** : une Treeview Heure · Voie ·
     Problème, `problem_text`. À droite, le compte « N voie(s) occupée(s) » et
     le bouton « Proposer ». Quand il n'y a aucun problème : « Aucune voie
     occupée à venir ».
  2. **« PROPOSITION »** : le texte de la proposition et le bouton
     « Appliquer », désactivé s'il n'y a rien à appliquer.
     - Si `devoiement_signature` des barres actuelles diffère de celle de la
       proposition, le texte devient « Les données ont changé : cliquez à
       nouveau sur Proposer » et Appliquer est désactivé.
  3. **« TRAINS À VENIR »** : une Treeview Heure réelle · Train · Voie (« C ⇄ »
     si modifiée) · Retard · Trajet. Elle liste les unités non passées, triées
     par heure réelle.
- La barre de défilement verticale ne s'affiche que si elle est utile (même
  méthode que l'onglet Voies).

- [ ] **Step 2: Les données**

- `_devoiement_bars(extra=None)` calcule `effective_bars(self.occupations,
  delay_of, now)`, avec :
  - `delay_of(part) = self._effective_delay(part["train"], int(self.manual_delays.get(part["key"], 0) or 0))[0]` ;
  - `extra` : un retard d'essai `{clé: minutes}` pour la fiche ;
  - `now` en minutes si `self.schedule_date == date.today()`, sinon None.
- `_refresh_devoiement()` est appelé :
  - depuis `_tracks_changed` ;
  - après chaque mise à jour Carto Tchoo ou SNCF Live ;
  - depuis `_monitor`, toutes les 15 s.

- [ ] **Step 3: La fiche d'un train**

- Elle s'ouvre par un clic sur une ligne de « Trains à venir », ou sur un
  problème : on ouvre alors l'unité de sa barre `later`.
- C'est un Toplevel :
  - « Train X · voie C (programme : C) » ;
  - un champ « Retard (minutes) » : la saisie sous la clé de `arrival_part`,
    ou de `departure_part` s'il n'y a pas d'arrivée ;
  - les boutons de voie de `CHOOSABLE_TRACKS`, la voie retenue en style
    `Primary`, et « Programme (voie X) » ;
  - la ligne d'effet (`devoiement_effect`, calculée avec le retard du champ),
    en rouge si quelque chose est créé ;
  - les boutons « Appliquer » et « Fermer ».
- Pour un train figé : les boutons de voie sont désactivés, avec la mention
  « Train à quai : voie non modifiable ».

- [ ] **Step 4: Appliquer**

`_apply_devoiement_changes(changes, delay=None)` :
1. `apply_devoiement(self.track_changes, changes)` ;
2. le retard éventuel va dans `self.manual_delays` ;
3. `_save_departure_settings()`, puis `_refresh_departures()`, puis
   `_tracks_changed("Dévoiement appliqué : 839653 voie E")`. Plusieurs
   changements sont séparés par « · ».

- [ ] **Step 5: Texte d'aide**

Ajouter une partie « Dévoiement » au menu Aide. Elle explique en quatre
phrases : problèmes, Proposer, essai à la main, Appliquer.

- [ ] **Step 6: Vérifier**

- `$PY -m pytest -q tests` et pyflakes passent.
- Vérification visuelle sous xvfb, avec la démonstration à 08:30 et un retard
  saisi qui crée un problème : capture de l'onglet, de la fiche et de la
  proposition, puis Appliquer. Vérifier que la voie a changé dans Départs,
  Voies et Convergences.

- [ ] **Step 7: Commit and push**

`git commit -m "Onglet Dévoiement sur le logiciel PC"`

### Task 6: Téléphone, voie V et convergences qui suivent les voies

**Files:**
- Modify: `mobile/lib/logique/voies.dart` (`appliquerSaisies`, `voiesChoisissables`)
- Modify: `mobile/lib/logique/programme.dart` (`Circulation` : `cle`, `voieModifiee`)
- Create: `mobile/lib/logique/convergences.dart` (`pointsConvergence`)
- Modify: `mobile/lib/logique/departs.dart` (clé d'alarme)
- Modify: `mobile/lib/etat.dart`, `mobile/lib/ecrans/convergences.dart`, `mobile/lib/ecrans/voies.dart`, `mobile/lib/ecrans/departs.dart`
- Test: `mobile/test/convergences_saisies_test.dart` (nouveau), `mobile/test/voies_test.dart`

**Interfaces:**
- Consumes: les règles des tâches 1 et 2, à l'identique.
- Produces:
  - `const voiesChoisissables = ['A','B','C','D','E','F','G','V'];` dans
    `voies.dart`.
  - `({List<Circulation> arrivees, List<Circulation> departs}) pointsConvergence(List<LigneVoie> lignes, Saisies saisies)`.
  - Clé d'alarme de convergence :
    `'conv:${a.train}:${a.minutes}:${a.voie}:${d.train}:${d.minutes}:${d.voie}'`.

- [ ] **Step 1: Write the failing tests**

Ce sont les cas de la tâche 2, sur les mêmes lignes 2720 / 839607 / 839609 :
- « sans saisies : mêmes points que le programme » sur `programme_demo.xlsx`,
  en comparant train, voie, minutes, zone, parité et lieu ;
- « la convergence suit la voie saisie » : E, V, de V vers D, annulé ;
- « clé d'alarme : voie comprise ».

Plus, dans `voies_test.dart`, « voie V saisie dessinée sur V » et « 12 reste
sur la voie du programme », sur 839722 comme à la tâche 1.

- [ ] **Step 2: Run them** — `TZ=Europe/Paris flutter test test/convergences_saisies_test.dart test/voies_test.dart` → FAIL.

- [ ] **Step 3: Implement**

- `appliquerSaisies` accepte une lettre de `voiesChoisissables`, lue avec
  `parseVoieQuelconque`. Le texte « hors voies A–G » devient « hors voies A–G
  et V ».
- `pointsConvergence` suit les règles de `convergence_endpoints`.
- Les tests existants qui attendent l'ancienne clé `conv:…` sont mis à jour
  pour la nouvelle (voie et heure du départ comprises).
- `etat.dart` :
  `convergences = trouverConvergences(pts.arrivees, pts.departs, ecartMax)`,
  avec `pts = pointsConvergence(p.lignesVoies, saisies)`. Le recalcul suit
  déjà chaque saisie, et les alarmes sont replanifiées par
  `_synchroniserAlarmes`.
- Écran Convergences : afficher « C ⇄ » si `voieModifiee`.
- Fiche Voies (`_voies`) et fiche Départs (`'ABCDEFG'`) : utiliser
  `voiesChoisissables`. Les 8 boutons doivent tenir à 320 px de large.

- [ ] **Step 4: Run all phone checks**

`flutter analyze`, `dart format …`, `TZ=Europe/Paris flutter test` → tout
passe. Les tests « petit écran et grande police » des fiches existantes
passent aussi.

- [ ] **Step 5: Commit and push**

`git commit -m "Appli Android : voie V et convergences qui suivent les voies"`

### Task 7: Téléphone, logique du dévoiement

**Files:**
- Modify: `mobile/lib/logique/programme.dart` (`LigneVoie` : `partieArrivee`, `partieDepart`, gardés par `copier`)
- Modify: `mobile/lib/logique/reutilisation.dart` (`lierMateriel` les remplit, mêmes règles que la tâche 3)
- Create: `mobile/lib/logique/devoiement.dart`
- Test: `mobile/test/devoiement_test.dart` (nouveau)

**Interfaces:**
- Consumes: le fichier `devoiement_attendu.json` (tâche 4).
- Produces, avec les mêmes règles et le même départage que les tâches 3 et 4 :
  - `class BarreReelle` : `occupation`, `debut`, `fin`, `retardArrivee`,
    `retardDepart`, `figee`, `passee`, `String get cle`.
  - `List<BarreReelle> barresReelles(List<Occupation> occupations, int Function(Partie) retardDe, {double? maintenant})`.
  - `class ProblemeVoie` : `id`, `voie`, `plusTard`, `plusTot`, `heure`,
    `String get texte`.
  - `List<ProblemeVoie> problemesVoies(List<BarreReelle> barres)`.
  - `List<Convergence> convergencesReelles(List<BarreReelle> barres, double ecartMax)`.
  - `class UniteDeplacable` : `id`, `barres`, `train`, `voie`, `voieProgramme`,
    `debut`, `fin`, `retard`, `figee`, `deplacable`.
  - `List<UniteDeplacable> unitesDeplacables(List<BarreReelle> barres)`.
  - `class ChangementVoie` : `unite`, `de`, `vers`.
  - `class Proposition` : `changements`, `restants`, `statuts`, `texte`,
    `signature`.
  - `Proposition proposerDevoiement(List<BarreReelle> barres, double ecartMax, {int maxChangements = 3})`.
  - `({int regles, int nouveauxProblemes, int nouvellesConvergences, String texte}) effetChangement(List<BarreReelle> barres, String uniteId, String voie, double ecartMax)`.
  - `String signatureBarres(List<BarreReelle> barres)`.

- [ ] **Step 1: Write the failing tests**

- Chaque test PC des tâches 3 et 4 a son équivalent, avec les mêmes valeurs et
  les mêmes textes attendus. Seul le test de durée change : il passe à moins de
  1 s sur `programme_demo.xlsx`.
- Plus un test « mêmes résultats que le PC », qui relit
  `devoiement_attendu.json` : même feuille, mêmes retards, même maintenant,
  même saisie V. On compare les barres réelles, les textes des problèmes, les
  unités, la proposition et l'effet.

- [ ] **Step 2: Run them** — `TZ=Europe/Paris flutter test test/devoiement_test.dart` → FAIL.

- [ ] **Step 3: Implement** `devoiement.dart`, et les deux champs de `LigneVoie` remplis par `lierMateriel`.

- [ ] **Step 4: Run all phone checks** → tout passe.

- [ ] **Step 5: Commit and push**

`git commit -m "Appli Android : calcul du dévoiement identique au PC"`

### Task 8: Téléphone, onglet Dévoiement

**Files:**
- Create: `mobile/lib/ecrans/devoiement.dart` (`EcranDevoiement`)
- Modify: `mobile/lib/etat.dart`, `mobile/lib/main.dart`, `mobile/tool/apercu.dart` (démonstration : un retard qui crée un problème)
- Test: `mobile/test/ecrans_test.dart`

**Interfaces:**
- Consumes: la tâche 7.
- Produces, dans `etat.dart` :
  - `List<BarreReelle> barres` et `List<ProblemeVoie> problemes`, recalculés
    dans `_recalculer`. Le retard vient de `retardRetenu(p.train,
    retardsSource, saisies.retards[p.cle] ?? 0)`. Maintenant vaut l'heure
    actuelle si `programmeDuJour`, sinon null.
  - `Proposition? proposition` et `bool get propositionPerimee`.
  - `void proposer()`.
  - `void appliquerProposition()`.
  - `void appliquerDevoiement(UniteDeplacable u, String voie, {int? retard})`.

- [ ] **Step 1: Write the failing widget tests**

- « onglet Dévoiement : problème, Proposer, Appliquer » : démonstration avec un
  retard. On vérifie le texte du problème, on touche Proposer, puis Appliquer.
  Ensuite, `saisies.voies` contient la nouvelle voie, et la liste affiche
  « Aucune voie occupée à venir ».
- « fiche : effet d'un choix de voie ». Pour un train figé, on vérifie la
  mention « Train à quai : voie non modifiable ».
- « proposition périmée » : on change un retard après Proposer. Le texte
  devient « Les données ont changé : touchez à nouveau Proposer » et
  Appliquer est désactivé.
- « petit écran et grande police » : 320 × 568, ×1,3, sans débordement.

- [ ] **Step 2: Run them** → FAIL (onglet absent).

- [ ] **Step 3: Implement**

- 5ᵉ `NavigationDestination` après « Voies » : `label: 'Dévoiement'`, icône
  `Icons.alt_route`, avec une `_Pastille(problemes.length, …)` comme pour les
  autres onglets.
- L'écran a trois blocs, comme la tâche 5.
- La fiche reprend celle de l'onglet Voies : `PanneauVoie`, champ retard,
  `BoutonVoie` pour `voiesChoisissables`, Programme, ligne d'effet,
  « Appliquer ».

- [ ] **Step 4: Run all phone checks**, plus un aperçu web (`flutter build web -t tool/apercu.dart …`) regardé à l'œil.

- [ ] **Step 5: Commit and push**

`git commit -m "Onglet Dévoiement sur l'appli Android"`

### Task 9: Version 1.5.0 et notices

**Files:**
- Modify: `logi_convergences.py` (`APP_VERSION`), `mobile/pubspec.yaml`, `mobile/lib/version.dart`
- Modify: `docs/notice/notice.html`, `docs/notice/android.html`, `docs/notice/outils/captures_android.js`, `docs/notice/LISEZ-MOI.md`
- Create/Modify: captures dans `docs/notice/img`, `docs/notice/annot`, `docs/notice/tel/*`
- Modify: `Notice_Logi_Reims.pdf`, `Notice_Logi_Reims_Android.pdf`

- [ ] **Step 1: Version** : 1.5.0 partout. Les tests de version (PC = Android) passent.
- [ ] **Step 2: Notices**
  - Ajouter une partie « Nouveau dans la version 1.5.0 », et une partie
    « Dévoiement » avec ses captures et repères : problèmes, Proposer,
    Appliquer, fiche.
  - Dans la partie Convergences, ajouter la phrase sur les voies modifiées.
  - Pages de garde et pieds de page en 1.5.0.
- [ ] **Step 3: Captures** : on suit `docs/notice/LISEZ-MOI.md`, en ajoutant
  à la démonstration un retard qui crée un problème. On refait seulement les
  captures qui changent, et on les regarde.
- [ ] **Step 4: PDF** : régénérer les deux notices, puis les regarder sur une
  planche contact. `pdftotext` doit trouver « 1.5.0 » et « Dévoiement ».
- [ ] **Step 5: All checks** : PC et téléphone passent.
- [ ] **Step 6: Commit and push**

`git commit -m "Version 1.5.0 et notices à jour"`

## Self-review notes

Points de la spec qui ont dû être tranchés :
- Le test de durée se fait sur `programme_demo.xlsx`. Le fichier
  `notice_demo.xlsx` de la spec est fabriqué hors du dépôt (dans `/tmp`).
- La spec ne dit pas qui occupe le premier rang de la fiche d'un problème.
  Elle ouvre l'unité de la barre `later`.
- Le texte d'un problème suit la règle de la spec (« le train nommé en premier
  est celui qui arrive le plus tard »). Le 2ᵉ exemple du croquis PC n'était
  qu'une illustration.
- Sur le téléphone, le texte de la proposition périmée dit « touchez » au lieu
  de « cliquez ».
