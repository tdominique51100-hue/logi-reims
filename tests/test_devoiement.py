"""Dévoiement (version 1.5.0) : heures réelles des voies, voies occupées par
deux trains, proposition avec le moins de changements de voie."""
import json
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
sys.path.insert(0, str(Path(__file__).resolve().parent))

import logi_convergences as lc  # noqa: E402
import fabriquer_donnees_reutilisation as fabrique  # noqa: E402

DONNEES = Path(__file__).resolve().parents[1] / "mobile" / "test" / "donnees"
REUTIL = DONNEES / "programme_reutilisation.xlsx"
DEMO = DONNEES / "programme_demo.xlsx"


def _barre(train, voie, debut, fin, arr=True, dep=True, kind="sejour", arr_train=None, dep_train=None, **extra):
    """Barre au format de apply_track_entries + track_occupations."""
    arrival_part = {"key": f"P:{train}:a", "role": "arrivee", "train": arr_train or train} if arr else None
    departure_part = {"key": f"P:{train}:d", "role": "depart", "train": dep_train or train} if dep else None
    parts = [p for p in (departure_part, arrival_part) if p]
    bar = {"train": train, "track": voie, "planned_track": voie, "start": debut, "end": fin,
           "duration": fin - debut, "kind": kind, "cancelled": False, "conflict": False, "conflicts_with": [],
           "group_in": None, "group_out": None, "origin": "", "destination": "", "placement": "",
           "arrival": debut if arr else None, "departure": fin if dep else None,
           "arrival_part": arrival_part, "departure_part": departure_part, "parts": parts,
           "key": parts[0]["key"], "track_changed": False, "requested_track": None}
    bar.update(extra)
    return bar


def retards(par_train):
    """delay_of qui lit le numéro de train de la partie."""
    return lambda part: par_train.get(part["train"], 0)


# --- Heures réelles ---

def test_retard_decale_arrivee_et_depart():
    (b,) = lc.effective_bars([_barre("101", "C", 600, 620)], retards({"101": 15}))
    assert (b["real_start"], b["real_end"]) == (615, 635)
    assert (b["arrival_delay"], b["departure_delay"]) == (15, 15)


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
    assert b["real_start"] == 600 and b["arrival_delay"] == 0


def test_fige_et_passe():
    a, b = lc.effective_bars([_barre("106", "A", 600, 630), _barre("107", "B", 580, 600)], retards({}), now=610)
    assert (a["frozen"], a["passed"], b["passed"]) == (True, False, True)
    assert not any(x["frozen"] for x in lc.effective_bars([_barre("106", "A", 600, 630)], retards({})))


def test_depart_apres_minuit_pas_passe():                       # Review Focus 4
    (b,) = lc.effective_bars([_barre("108", "D", 1430, 1450)], retards({}), now=1435)
    assert (b["frozen"], b["passed"]) == (True, False)


def test_barres_d_origine_inchangees():
    bar = _barre("101", "C", 600, 620)
    lc.effective_bars([bar], retards({"101": 15}))
    assert "real_start" not in bar


# --- Voies occupées ---

def test_cas_1_le_train_en_retard_bloque_le_suivant():
    bars = lc.effective_bars([_barre("101", "C", 600, 620), _barre("102", "C", 630, 650)], retards({"101": 15}))
    (p,) = lc.track_problems(bars)
    assert lc.problem_text(p) == "10:30 · Voie C occupée · 102 arrive, 101 (+15 min) est à quai jusqu'à 10:35"
    assert p["id"] == ("C", "P:102:d", "P:101:d") and p["time"] == 630


def test_cas_2_arrive_sur_une_voie_prise():
    bars = lc.effective_bars([_barre("101", "C", 600, 610), _barre("102", "C", 615, 640)], retards({"101": 20}))
    (p,) = lc.track_problems(bars)
    assert lc.problem_text(p) == "10:20 · Voie C occupée · 101 (+20 min) arrive, 102 est à quai jusqu'à 10:40"


def test_mise_en_place_occupe_la_voie():
    bars = lc.effective_bars([_barre("101", "C", 600, 620), _barre("102", "C", 625, 640, arr=False)],
                             retards({"101": 15}))
    (p,) = lc.track_problems(bars)
    assert lc.problem_text(p) == "10:25 · Voie C occupée · 102 occupe la voie, 101 (+15 min) est à quai jusqu'à 10:35"


def test_le_train_a_quai_montre_le_retard_de_son_depart():
    a = _barre("X → Y", "C", 600, 620, arr_train="X", dep_train="Y")
    b = _barre("102", "C", 625, 650)
    (p,) = lc.track_problems(lc.effective_bars([a, b], retards({"Y": 15})))
    assert lc.problem_text(p) == "10:25 · Voie C occupée · 102 arrive, X → Y (+15 min) est à quai jusqu'à 10:35"


def test_voie_v_aussi_et_exclusions():
    bars = [_barre("101", "V", 600, 610), _barre("102", "V", 615, 640)]
    assert len(lc.track_problems(lc.effective_bars(bars, retards({"101": 20})))) == 1
    bars[1]["cancelled"] = True
    assert lc.track_problems(lc.effective_bars(bars, retards({"101": 20}))) == []
    tete = _barre("2721", "B", 689, 698, group_in="2721@689")
    queue = _barre("2721", "B", 689, 795, group_in="2721@689")
    assert lc.track_problems(lc.effective_bars([tete, queue], retards({}))) == []
    both_passed = lc.effective_bars([_barre("101", "C", 600, 610), _barre("102", "C", 605, 615)], retards({}), now=700)
    assert lc.track_problems(both_passed) == []


def test_parties_des_barres_du_programme_reel():
    bars = {b["train"]: b for b in lc.link_material(lc.workbook_schedule_full(REUTIL)["occupations"])}
    b = bars["839259 → 839607"]
    assert (b["arrival_part"]["train"], b["departure_part"]["train"]) == ("839259", "839607")
    assert bars["839999"]["departure_part"] is None and bars["839999"]["arrival_part"]["train"] == "839999"
    assert bars["839855"]["arrival_part"] is None and bars["839855"]["departure_part"]["train"] == "839855"


def test_convergence_en_heures_reelles():
    arr = _barre("2720", "B", 600, 600, dep=False, kind="arrivee", origin="SEDAN")
    dep = _barre("839607", "C", 612, 612, arr=False, kind="depart", destination="EPERNAY")
    assert lc.realtime_convergences(lc.effective_bars([arr, dep], retards({})), 5) == []
    (c,) = lc.realtime_convergences(lc.effective_bars([arr, dep], retards({"2720": 10})), 5)
    assert lc.convergence_pair_id(c) == ("2720", 610, "839607", 612)


# --- Proposition (recherche avec le moins de changements) ---

def _pleines(voies, debut=590, fin=700):
    """Une voie occupée tout le temps de l'essai par un train « 9X »."""
    return [_barre(f"9{v}", v, debut, fin) for v in voies]


def _changes(p):
    return [(c["unit"]["train"], c["to"]) for c in p["changes"]]


def test_un_changement_suffit_et_le_train_en_retard_bouge():
    bars = lc.effective_bars([_barre("101", "C", 600, 620), _barre("102", "C", 630, 650)], retards({"101": 15}))
    p = lc.propose_devoiement(bars, 5)
    assert [(c["unit"]["train"], c["from"], c["to"]) for c in p["changes"]] == [("101", "C", "A")]
    assert p["text"] == "1 changement · 101 : voie C → A · aucune convergence créée"
    assert p["groups"][0]["status"] == "ok" and p["remaining"] == 0


def test_train_a_quai_jamais_deplace():
    bars = lc.effective_bars([_barre("101", "C", 600, 620), _barre("102", "C", 630, 650)], retards({"101": 15}), now=625)
    assert _changes(lc.propose_devoiement(bars, 5)) == [("102", "A")]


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
    assert _changes(p) == [("2720", "E")]


def test_deux_changements_quand_un_ne_suffit_pas():
    t1, t2 = _barre("101", "C", 600, 620), _barre("102", "C", 630, 650)
    x = _barre("103", "A", 625, 640)
    g1, g2 = _barre("9G1", "G", 590, 620), _barre("9G2", "G", 645, 700)
    # now=595 : g1 et les voies pleines sont à quai (figées), seuls 101, 102, 103 et g2 bougent.
    p = lc.propose_devoiement(lc.effective_bars([t1, t2, x, g1, g2] + _pleines("BDEFV"), retards({"101": 15}), now=595), 5)
    assert _changes(p) == [("101", "A"), ("103", "G")]
    assert p["text"] == "2 changements · 101 : voie C → A · 103 : voie A → G · aucune convergence créée"


def test_solution_partielle_et_aucune():
    t = [_barre("101", "C", 600, 620), _barre("102", "C", 630, 650),
         _barre("201", "D", 600, 620), _barre("202", "D", 630, 650)]
    p = lc.propose_devoiement(lc.effective_bars(t + _pleines("BEFGV"), retards({"101": 15, "201": 15})), 5)
    assert p["groups"][0]["status"] == "partiel" and p["remaining"] == 1
    assert p["text"] == "Solution partielle : il reste 1 problème"
    assert _changes(p) == [("101", "A")]
    p = lc.propose_devoiement(lc.effective_bars(t[:2] + _pleines("ABDEFGV"), retards({"101": 15})), 5)
    assert p["text"] == "Aucune voie libre trouvée pour ce problème" and p["changes"] == []
    assert p["groups"][0]["status"] == "aucune"


def test_probleme_entre_deux_trains_a_quai_ne_bloque_pas_les_autres():
    # 501 et 502 sont à quai tous les deux sur E (rien à faire) ; le 101, en
    # retard, bloque le 102 sur C au même moment : il doit quand même bouger.
    t = [_barre("501", "E", 580, 640), _barre("502", "E", 590, 650),
         _barre("101", "C", 600, 620), _barre("102", "C", 630, 650)]
    p = lc.propose_devoiement(lc.effective_bars(t, retards({"101": 15}), now=600), 5)
    assert _changes(p) == [("101", "A")]
    assert p["remaining"] == 1 and p["text"] == "Solution partielle : il reste 1 problème"


def test_groupes_separes():
    t = [_barre("101", "C", 600, 620), _barre("102", "C", 630, 650),
         _barre("301", "C", 900, 920), _barre("302", "C", 930, 950)]
    p = lc.propose_devoiement(lc.effective_bars(t, retards({"101": 15, "301": 15})), 5)
    assert len(p["groups"]) == 2 and [c["unit"]["train"] for c in p["changes"]] == ["101", "301"]


def test_aucun_probleme():                                       # Review Focus 5
    p = lc.propose_devoiement(lc.effective_bars([_barre("101", "C", 600, 620)], retards({})), 5)
    assert p["text"] == "Aucun dévoiement nécessaire" and p["changes"] == [] and p["groups"] == []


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
    assert set(changes.values()) == {"E"}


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
    effet = lc.devoiement_effect(bars, uid, "B", 5)
    assert (effet["solved"], effet["new_problems"]) == (1, 1)
    assert effet["text"] == "Voie B : règle 1 problème · crée 1 voie occupée · ne crée aucune convergence"


def test_proposition_rapide_sur_programme_reel():
    lignes = lc.link_material(lc.workbook_schedule_full(DEMO)["occupations"])
    occ = lc.track_occupations(lc.apply_track_entries(lignes, {}, set()))
    sejours = sorted((b for b in occ if b["kind"] == "sejour"), key=lambda b: b["start"])[:3]
    late = dict(zip((b["arrival_part"]["train"] for b in sejours), (20, 30, 45)))   # trois retards (spec)
    bars = lc.effective_bars(occ, lambda part: late.get(part["train"], 0))
    t0 = time.perf_counter()
    lc.propose_devoiement(bars, 5)
    assert time.perf_counter() - t0 < 1.0


def test_fichier_attendu_devoiement_a_jour():
    attendu = json.loads(fabrique.ATTENDU_DEVOIEMENT.read_text(encoding="utf-8"))
    assert attendu == json.loads(json.dumps(fabrique.calculer_devoiement(), ensure_ascii=False))
    assert attendu["problemes"] and attendu["proposition"]["changements"]
