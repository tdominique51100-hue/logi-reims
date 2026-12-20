# Alerte voie V et vraie cause du retard — plan de réalisation

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Une alarme « itinéraire manuel » 5 minutes avant chaque arrivée prévue sur la voie V (PC et téléphone), et la cause du retard affichée avant le nom de la source.

**Architecture:** Fonctions pures côté PC (`logi_convergences.py`) et côté téléphone (`mobile/lib/logique/voie_v.dart`), testées seules, puis branchées sur la boucle de surveillance du PC (`_monitor`, nouvelle catégorie d'alarme « voie_v ») et sur le calcul des notifications du téléphone (`calculerAlertes`). Un fichier attendu produit par le PC garantit que le téléphone donne les mêmes alertes.

**Tech Stack:** Python 3 / Tkinter / openpyxl / pytest ; Flutter (Dart) / flutter_local_notifications / flutter_test.

**Spec:** `docs/superpowers/specs/2026-12-20-alerte-voie-v-design.md` (parties « Règle voie V », « Choix faits », « Vérification »). Hors de ce plan : refonte graphique, retrait de TrainTracker24, tutos, passage du numéro de version à 1.4.0.

## Global Constraints

- Tout texte affiché en français.
- Titre de l'alarme : `ITINÉRAIRE MANUEL · VOIE V`.
- Message, trois lignes séparées par `\n` : `Train 839653 arrive voie V à 08:52 · provenance CHAMP. TGV`, puis `Réutilisation : 720594 à 09:37` (seulement si la feuille donne un train de réutilisation), puis `Ouvrir l'itinéraire manuellement vers la voie V. Alerte basée sur le programme : vérifier l'IHM selon la consigne en vigueur.`
- Fenêtre : de `arrivée − 5 min` (ALERT_LEAD_MINUTES / avanceAlerteMinutes) jusqu'à l'heure d'arrivée du programme ; retards ignorés ; seulement le jour du programme.
- La voie V n'entre jamais dans les convergences (find_conflicts / trouverConvergences inchangés).
- Cause du retard : `Réutilisation d'un train (Carto Tchoo)` ; sans cause : `Carto Tchoo` ; `SNCF Live` et `Saisie manuelle` inchangés.
- Commandes de contrôle : PC `$PY -m pytest -q tests` ; téléphone (dans `mobile/`) `flutter analyze`, `dart format --output none --set-exit-if-changed lib test tool`, `TZ=Europe/Paris flutter test`.
- Commits en français, avec les deux lignes de fin habituelles (Co-Authored-By, Claude-Session).

## Review Focus

1. Train déplacé vers V depuis l'onglet Départs avec « v » minuscule ou « V » suivi d'un espace : l'alerte doit sonner (parse_any_track / parseVoieQuelconque).
2. Tête et queue d'un même train sur V à la même heure, l'une annulée seulement : une alerte reste (le train arrive quand même).
3. Arrivée à la demi-minute (10:36:30) : heure affichée arrondie comme partout (clock_text / clockText), fenêtre calculée sur l'heure exacte.
4. Trois alarmes en même temps (départ, convergence, voie V) sur un écran 1920×1080 : aucune fenêtre ne cache le bouton d'acquittement d'une autre.
5. Programme d'un autre jour chargé : aucune alerte voie V (testé par `voie_v_due`) ; une alerte déjà sonnée ne ressonne pas au passage suivant de la boucle (clé gardée dans `self.alerted`, vidé au chargement d'un programme comme pour les convergences).

---

### Task 1: PC — texte de l'origine du retard

**Files:**
- Modify: `logi_convergences.py` (nouvelle fonction près de `_live_delays`, appel dans `App._auto_delay`)
- Test: `tests/test_voie_v.py` (nouveau fichier, partagé avec la tâche 2)

**Interfaces:**
- Produces: `delay_origin_text(source: str, cause: str) -> str`

- [ ] **Step 1: Write the failing test**

```python
def test_origine_du_retard_cause_d_abord():
    assert lc.delay_origin_text("Carto Tchoo", "Réutilisation d'un train") == "Réutilisation d'un train (Carto Tchoo)"
    assert lc.delay_origin_text("Carto Tchoo", "") == "Carto Tchoo"
    assert lc.delay_origin_text("Carto Tchoo", "  ") == "Carto Tchoo"
    assert lc.delay_origin_text("Carto Tchoo", None) == "Carto Tchoo"
```

- [ ] **Step 2: Run test to verify it fails** — `$PY -m pytest -q tests/test_voie_v.py` → FAIL (`delay_origin_text` absent).
- [ ] **Step 3: Implement** `delay_origin_text` (cause nettoyée par `strip()`), et dans `_auto_delay` remplacer la construction `f"{SRC_NAME}" + (f" · {info['cause']}" ...)` par `delay_origin_text(SRC_NAME, info["cause"])`.
- [ ] **Step 4: Run** `$PY -m pytest -q tests` → tout passe.
- [ ] **Step 5: Commit** « PC : la cause du retard s'affiche avant la source ».

### Task 2: PC — alertes voie V (logique pure)

**Files:**
- Modify: `logi_convergences.py` (après `find_conflicts`)
- Test: `tests/test_voie_v.py`

**Interfaces:**
- Consumes: lignes de `workbook_schedule_full(path)["occupations"]` (avant `link_material`) : `train`, `track`, `arrival`, `origin`, `key`, `reuse_train`, `reuse_time`.
- Produces:
  - `MANUAL_TRACK = "V"`
  - `voie_v_alerts(rows, track_changes, cancelled) -> list[dict]` ; chaque alerte : `{"id": "voie_v:<train>:<arrival>", "train": str, "arrival": float, "alert_at": float, "clock": str, "origin": str, "reuses": [{"train": str, "time": float|None}], "keys": [str]}`, triée par (`arrival`, `train`).
  - `voie_v_message(alert) -> str`
  - `voie_v_due(alerts, schedule_date, now) -> list[dict]` (alertes dont la fenêtre contient `now`).

Règles : voie retenue = `parse_any_track(track_changes[key])` si la saisie existe et se lit, sinon `row["track"]` ; une ligne compte si `arrival` n'est pas None, voie retenue == `MANUAL_TRACK` et `key` hors de `cancelled` ; les lignes de même (`train`, `arrival`) donnent une seule alerte (réutilisations et clés réunies, dans l'ordre des lignes) ; `alert_at = arrival - ALERT_LEAD_MINUTES` ; `clock = clock_text(arrival)`.

- [ ] **Step 1: Write the failing tests** (lignes fabriquées à la main avec une petite fonction `_ligne(train, track, arrival, key, origin="", reuse_train="", reuse_time=None)`) :

```python
def test_exemple_839653():
    rows = [_ligne("839653", "V", 532, "P:11:839653", "CHAMP. TGV", "720594", 577),
            _ligne("720594", "V", None, "P:15:720594")]          # départ seul : ignoré
    [a] = lc.voie_v_alerts(rows, {}, set())
    assert (a["train"], a["arrival"], a["alert_at"], a["clock"]) == ("839653", 532, 527, "08:52")
    assert lc.voie_v_message(a) == ("Train 839653 arrive voie V à 08:52 · provenance CHAMP. TGV\n"
        "Réutilisation : 720594 à 09:37\n"
        "Ouvrir l'itinéraire manuellement vers la voie V. Alerte basée sur le programme : "
        "vérifier l'IHM selon la consigne en vigueur.")

def test_saisies_du_jour():
    rows = [_ligne("839653", "V", 532, "k1"), _ligne("2720", "C", 519, "k2", "SEDAN")]
    assert [a["train"] for a in lc.voie_v_alerts(rows, {"k2": " v "}, set())] == ["2720", "839653"]
    assert lc.voie_v_alerts(rows, {"k1": "C"}, set()) == []
    assert lc.voie_v_alerts(rows, {"k1": "voie 12"}, set())[0]["train"] == "839653"  # saisie illisible : programme
    assert lc.voie_v_alerts(rows, {}, {"k1"}) == []

def test_tete_et_queue_une_seule_alerte():
    rows = [_ligne("2721", "V", 689.5, "k1", "PARIS EST", "2721", 698),
            _ligne("2721", "V", 689.5, "k2", "PARIS EST", "2738", 795)]
    [a] = lc.voie_v_alerts(rows, {}, set())
    assert a["keys"] == ["k1", "k2"] and a["clock"] == "11:30"
    assert "Réutilisation : 2721 à 11:38 · 2738 à 13:15" in lc.voie_v_message(a)
    assert len(lc.voie_v_alerts(rows, {}, {"k1"})) == 1                 # Review Focus 2

def test_sans_provenance_ni_reutilisation():
    [a] = lc.voie_v_alerts([_ligne("839001", "V", 600, "k")], {}, set())
    assert lc.voie_v_message(a).split("\n")[0] == "Train 839001 arrive voie V à 10:00"
    assert len(lc.voie_v_message(a).split("\n")) == 2
    [b] = lc.voie_v_alerts([_ligne("839002", "V", 600, "k", reuse_train="720594")], {}, set())
    assert "Réutilisation : 720594\n" in lc.voie_v_message(b)

def test_fenetre_de_l_alerte():
    alerts = lc.voie_v_alerts([_ligne("839653", "V", 532, "k")], {}, set())
    jour = date(2026, 12, 20)
    assert lc.voie_v_due(alerts, jour, datetime(2026, 12, 20, 8, 46, 59)) == []
    assert len(lc.voie_v_due(alerts, jour, datetime(2026, 12, 20, 8, 47))) == 1
    assert len(lc.voie_v_due(alerts, jour, datetime(2026, 12, 20, 8, 52))) == 1
    assert lc.voie_v_due(alerts, jour, datetime(2026, 12, 20, 8, 52, 1)) == []
    assert lc.voie_v_due(alerts, date(2026, 12, 19), datetime(2026, 12, 20, 8, 50)) == []
    assert lc.voie_v_due(alerts, None, datetime(2026, 12, 20, 8, 50)) == []

def test_feuille_reelle_et_pas_de_convergence_en_v():
    data = lc.workbook_schedule_full(RACINE / "mobile/test/donnees/programme_reutilisation.xlsx")
    assert [a["train"] for a in lc.voie_v_alerts(data["occupations"], {}, set())] == ["839653"]
    assert all(c["arrival"]["track"] != "V" for c in lc.find_conflicts(data["arrivals"], data["departures"], 60))
```

- [ ] **Step 2: Run** `$PY -m pytest -q tests/test_voie_v.py` → FAIL (fonctions absentes).
- [ ] **Step 3: Implement** les trois fonctions et `MANUAL_TRACK`. `voie_v_due` : `schedule_date` None → `[]` ; début = `datetime.combine(schedule_date, time()) + timedelta(minutes=alert_at)`, fin = même base + `arrival` ; bornes incluses.
- [ ] **Step 4: Run** `$PY -m pytest -q tests` → tout passe.
- [ ] **Step 5: Commit** « PC : calcul des alertes voie V ».

### Task 3: PC — alarme voie V à l'écran

**Files:**
- Modify: `logi_convergences.py` (`App.__init__`, `_load_schedule`, remises à zéro de `occupation_rows`, `_create_alarm_popup`, `_monitor`, aide section 5)
- Test: `tests/test_voie_v.py`

**Interfaces:**
- Consumes: `voie_v_alerts`, `voie_v_message`, `voie_v_due` (tâche 2).
- Produces: `alarm_popup_geometry(category: str, left: int, top: int, screen_width: int, screen_height: int) -> tuple[int, int, int, int]` (largeur, hauteur, x, y) ; `ALARM_COLORS = {"departure": ("#A71920", "#D12B32"), "convergence": ("#A53A16", "#C45120"), "voie_v": ("#1D3F8C", "#2952A3")}`.

Règles : largeur `min(760, max(320, screen_width - 32))`, hauteur `min(430, max(180, (screen_height - 48) // 3))`, x centré ; y : `departure` en haut (`top + 12`), `voie_v` au milieu (`top + (screen_height - height) // 2`), `convergence` en bas (`top + screen_height - height - 12`). Police du message : 15 si la hauteur ≥ 400, sinon 13.

- [ ] **Step 1: Write the failing test**

```python
def test_trois_alarmes_sans_chevauchement():                       # Review Focus 4
    for sw, sh in ((1920, 1040), (1366, 728), (2560, 1400)):
        boites = {c: lc.alarm_popup_geometry(c, 0, 0, sw, sh) for c in ("departure", "voie_v", "convergence")}
        haut, milieu, bas = boites["departure"], boites["voie_v"], boites["convergence"]
        assert haut[3] + haut[1] <= milieu[3] and milieu[3] + milieu[1] <= bas[3]
        assert bas[3] + bas[1] <= sh
    assert set(lc.ALARM_COLORS) == {"departure", "convergence", "voie_v"}
```

- [ ] **Step 2: Run** → FAIL (`alarm_popup_geometry` absent).
- [ ] **Step 3: Implement** `alarm_popup_geometry` et `ALARM_COLORS`, puis s'en servir dans `_create_alarm_popup` (couleurs par catégorie, géométrie, police 15/13).
- [ ] **Step 4: Brancher** : `self.programme_rows = []` dans `__init__` ; `_load_schedule` garde `data["occupations"]` dans `self.programme_rows` ; partout où `self.occupation_rows` est remis à `[]`, remettre aussi `self.programme_rows`. Dans `_monitor`, en plus des convergences (et même s'il n'y en a aucune) : pour chaque alerte de `voie_v_due(voie_v_alerts(self.programme_rows, self.track_changes, self.cancelled), self.schedule_date, datetime.now())` dont `("voie_v", alert["id"])` n'est pas dans `self.alerted` : l'ajouter et appeler `self._show_alert("ITINÉRAIRE MANUEL · VOIE V", voie_v_message(alert), "voie_v")` ; garder `self.schedule_date == date.today()` comme condition commune.
- [ ] **Step 5: Aide** section « 5. Alarmes et acquittement » : « Les alertes Départ sont placées en haut de chaque écran détecté, les alertes Voie V (itinéraire à ouvrir à la main, 5 minutes avant chaque arrivée prévue sur la voie V) au milieu, les alertes Convergence en bas… » (le reste inchangé).
- [ ] **Step 6: Run** `$PY -m pytest -q tests` et `$PY -m pyflakes logi_convergences.py` → tout passe, aucun avertissement nouveau.
- [ ] **Step 7: Vérifier à l'écran** (Xvfb, horloge figée au 20/12/2026 08:47 avec la feuille `programme_reutilisation.xlsx`) : l'alarme bleue apparaît au milieu avec le bon texte ; capture regardée.
- [ ] **Step 8: Commit** « PC : alarme voie V au milieu de chaque écran ».

### Task 4: Données d'essai communes PC / téléphone

**Files:**
- Modify: `tests/fabriquer_donnees_reutilisation.py`
- Create: `mobile/test/donnees/alertes_voie_v_attendues.json` (fabriqué par le script)
- Test: `tests/test_voie_v.py`

**Interfaces:**
- Consumes: `voie_v_alerts`, `voie_v_message`.
- Produces: `calculer_alertes_voie_v(chemin=FEUILLE) -> dict` et la constante `ATTENDU_VOIE_V` ; le fichier JSON a la forme `{"saisies": {"voies": {...}, "annules": [...]}, "sans_saisies": [alerte...], "avec_saisies": [alerte...]}` avec pour chaque alerte `{"train", "arrival", "alert_at", "clock", "origin", "message", "keys"}`.

Saisies d'essai : arrivée 2720 (C, 08:39) mise sur « v » ; les deux lignes 2721 (T PASS et Q SP, B, 11:29:30) mises sur « V » ; 839653 annulé.

- [ ] **Step 1: Write the failing test**

```python
def test_fichier_attendu_voie_v_a_jour():
    attendu = json.loads(fabrique.ATTENDU_VOIE_V.read_text(encoding="utf-8"))
    assert attendu == json.loads(json.dumps(fabrique.calculer_alertes_voie_v(), ensure_ascii=False))
    assert [a["train"] for a in attendu["sans_saisies"]] == ["839653"]
    assert [a["train"] for a in attendu["avec_saisies"]] == ["2720", "2721"]
```

- [ ] **Step 2: Run** → FAIL.
- [ ] **Step 3: Implement** `calculer_alertes_voie_v` et l'écriture du fichier dans `main()` ; lancer `$PY -I tests/fabriquer_donnees_reutilisation.py`.
- [ ] **Step 4: Run** `$PY -m pytest -q tests` → tout passe ; `git diff --stat` ne montre aucun changement des feuilles `.xlsx` ni des autres fichiers attendus.
- [ ] **Step 5: Commit** « Données d'essai des alertes voie V pour l'appli Android ».

### Task 5: Téléphone — texte de l'origine du retard

**Files:**
- Modify: `mobile/lib/logique/departs.dart` (`retardRetenu`, note de `calculerAlertes`)
- Test: `mobile/test/logique_test.dart`

- [ ] **Step 1: Mettre à jour le test** existant : `'Carto Tchoo · Travaux en cours'` devient `'Travaux en cours (Carto Tchoo)'` ; ajouter dans le même groupe une alerte de départ avec ce retard dont le texte contient `' · retard +12 min · Travaux en cours (Carto Tchoo)'` (plus de parenthèses doublées).
- [ ] **Step 2: Run** `TZ=Europe/Paris flutter test test/logique_test.dart` → FAIL.
- [ ] **Step 3: Implement** : `retardRetenu` renvoie `'$cause (Carto Tchoo)'` (cause nettoyée par `trim()`) ; note de l'alerte de départ : `' · retard +${d.retard} min · ${d.origineRetard}'` (même forme que le PC). Commentaire de `origineRetard` mis à jour.
- [ ] **Step 4: Run** les trois commandes du téléphone → tout passe.
- [ ] **Step 5: Commit** « Appli Android : la cause du retard s'affiche avant la source ».

### Task 6: Téléphone — alertes voie V (logique pure)

**Files:**
- Create: `mobile/lib/logique/voie_v.dart`
- Test: `mobile/test/voie_v_test.dart`

**Interfaces:**
- Consumes: `LigneVoie` (`train`, `voie`, `arrivee`, `origine`, `cle`, `trainReutilisation`, `heureReutilisation`) de `Programme.lignesVoies` (avant `lierMateriel`) ; `Saisies` ; `parseVoieQuelconque`, `clockText`, `avanceAlerteMinutes`.
- Produces:
  - `const voieManuelle = 'V';`
  - `class AlerteVoieV { train, arrivee (double), alerteA (double), heure (String), origine, reutilisations (List<(String, double?)>), cles (List<String>) }`
  - `List<AlerteVoieV> alertesVoieV(List<LigneVoie> lignes, Saisies saisies)` — mêmes règles que `voie_v_alerts`.
  - `String texteVoieV(AlerteVoieV a)` — même texte que `voie_v_message`.

- [ ] **Step 1: Write the failing tests** : les cas de la tâche 2 (839653, saisies « v », sortie de V, saisie illisible, annulation, tête et queue, sans provenance) écrits avec `LigneVoie(...)`, et le test d'égalité avec le PC :

```dart
test('mêmes alertes voie V que le PC', () {
  final attendu = jsonDecode(File('test/donnees/alertes_voie_v_attendues.json').readAsStringSync()) as Map<String, dynamic>;
  final lignes = _lire('programme_reutilisation.xlsx').lignesVoies;
  final s = attendu['saisies'] as Map<String, dynamic>;
  final saisies = Saisies(voies: {for (final e in (s['voies'] as Map).entries) '${e.key}': '${e.value}'},
      annules: {for (final c in s['annules'] as List) '$c'});
  for (final (cas, sai) in [('sans_saisies', Saisies()), ('avec_saisies', saisies)]) {
    final liste = alertesVoieV(lignes, sai);
    final att = attendu[cas] as List;
    expect(liste.map((a) => a.train).toList(), [for (final a in att) a['train']]);
    for (var i = 0; i < liste.length; i++) {
      final a = att[i] as Map<String, dynamic>;
      expect([liste[i].arrivee, liste[i].alerteA, liste[i].heure, liste[i].origine, texteVoieV(liste[i]), liste[i].cles],
          [(a['arrival'] as num).toDouble(), (a['alert_at'] as num).toDouble(), a['clock'], a['origin'], a['message'], a['keys']]);
    }
  }
});
```

- [ ] **Step 2: Run** `TZ=Europe/Paris flutter test test/voie_v_test.dart` → FAIL (fichier absent).
- [ ] **Step 3: Implement** `voie_v.dart`.
- [ ] **Step 4: Run** les trois commandes du téléphone → tout passe.
- [ ] **Step 5: Commit** « Appli Android : calcul des alertes voie V, identique au PC ».

### Task 7: Téléphone — notification voie V

**Files:**
- Modify: `mobile/lib/logique/departs.dart` (`TypeAlerte`, `calculerAlertes`), `mobile/lib/services/alarmes.dart` (couleur, description du canal), `mobile/lib/etat.dart` (appel), `mobile/lib/ecrans/reglages.dart` (libellé de l'interrupteur, aide « 6. Alarmes et acquittement »)
- Test: `mobile/test/logique_test.dart`

**Interfaces:**
- Consumes: `alertesVoieV`, `texteVoieV` (tâche 6).
- Produces: `enum TypeAlerte { depart, convergence, voieV }` ; `calculerAlertes({..., List<AlerteVoieV> voieV = const []})` ajoute pour chacune `Alerte(cle: 'voieV:${a.train}:${a.arrivee}', type: TypeAlerte.voieV, debut: jour + alerteA, fin: jour + arrivee, titre: 'ITINÉRAIRE MANUEL · VOIE V', texte: texteVoieV(a))`.

- [ ] **Step 1: Write the failing test** : `calculerAlertes` avec l'alerte 839653 sur le jour 20/12/2026 donne une alerte `TypeAlerte.voieV`, `debut` 08:47, `fin` 08:52, titre et texte exacts ; `planifier` à 08:40 la met dans `aProgrammer`, à 08:50 dans `aAfficher`, à 08:53 nulle part.
- [ ] **Step 2: Run** → FAIL.
- [ ] **Step 3: Implement** le paramètre, la couleur `Color(0xFF2952A3)` pour `voieV` dans `_details`, la description du canal « Départs dans 5 minutes, convergences et itinéraires voie V », l'appel dans `etat.dart` (`voieV: alertesVoieV(p.lignesVoies, saisies)` quand le programme est du jour), l'interrupteur « Alarmes départs, convergences et voie V » et l'aide.
- [ ] **Step 4: Run** les trois commandes du téléphone → tout passe.
- [ ] **Step 5: Commit** « Appli Android : notification voie V ».

## Fin

- [ ] `$PY -m pytest -q tests` et `$PY -m pyflakes logi_convergences.py tests` → verts.
- [ ] Dans `mobile/` : `flutter analyze`, `dart format --output none --set-exit-if-changed lib test tool`, `TZ=Europe/Paris flutter test` → verts.
- [ ] `git push` de la branche `claude/alerte-voie-v`, vérifié par `git ls-remote`.
