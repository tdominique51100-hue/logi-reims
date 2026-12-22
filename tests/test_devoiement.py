"""Dévoiement (version 1.5.0) : heures réelles des voies, voies occupées par
deux trains, proposition avec le moins de changements de voie."""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import logi_convergences as lc  # noqa: E402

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
