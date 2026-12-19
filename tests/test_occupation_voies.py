"""Occupation théorique des voies : de l'arrivée au départ de chaque train."""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import logi_convergences as lc  # noqa: E402

DEMO = Path(__file__).resolve().parents[1] / "mobile" / "test" / "donnees" / "programme_demo.xlsx"


def _ligne(train, voie, arrivee=None, depart=None):
    return {"train": train, "track": voie, "arrival": arrivee, "departure": depart, "origin": "", "destination": ""}


def test_sejour_de_l_arrivee_au_depart():
    (o,) = lc.track_occupations([_ligne("839714", "G", 9 * 60, 9 * 60 + 6)])
    assert o["kind"] == "sejour" and o["start"] == 540 and o["end"] == 546 and o["duration"] == 6
    assert o["conflict"] is False


def test_arrivee_seule_et_depart_seul_sans_duree():
    a, d = lc.track_occupations([_ligne("1", "A", arrivee=600), _ligne("2", "B", depart=700)])
    assert (a["kind"], a["start"], a["end"]) == ("arrivee", 600, 600)
    assert (d["kind"], d["start"], d["end"]) == ("depart", 700, 700)


def test_depart_apres_minuit():
    (o,) = lc.track_occupations([_ligne("3", "C", 23 * 60 + 50, 10)])
    assert o["end"] == 1450 and o["duration"] == 20


def test_chevauchement_sur_la_meme_voie():
    occ = lc.track_occupations([
        _ligne("A1", "D", 622, 630),       # séjour 10:22 → 10:30
        _ligne("A2", "D", arrivee=624),    # arrive pendant le séjour
        _ligne("A3", "D", 630, 640),       # arrive juste au départ : pas de conflit
        _ligne("A4", "E", 622, 630),       # autre voie
    ])
    par_train = {o["train"]: o for o in occ}
    assert par_train["A1"]["conflict"] and par_train["A1"]["conflicts_with"] == ["A2"]
    assert par_train["A2"]["conflict"]
    assert not par_train["A3"]["conflict"] and not par_train["A4"]["conflict"]


def test_programme_de_demonstration():
    data = lc.workbook_schedule_full(DEMO)
    occ = lc.track_occupations(data["occupations"])
    assert len(occ) == 52
    sejours = [o for o in occ if o["kind"] == "sejour"]
    assert len(sejours) == 14
    conflits = sorted(o["train"] for o in occ if o["conflict"])
    assert conflits == ["839211", "839612", "839614", "839716", "839721", "839725"]
    # workbook_schedule garde son ancien format (4 valeurs).
    assert len(lc.workbook_schedule(DEMO)) == 4


def test_texte_du_detail():
    (o,) = lc.track_occupations([{**_ligne("839721", "D", 622, 630), "origin": "Champagne-Ardenne TGV", "destination": "Sedan"}])
    assert lc.track_occupation_text(o) == "Train 839721 · voie D · 10:22 → 10:30 (8 min à quai) · Champagne-Ardenne TGV → Sedan"


def test_mise_en_page_sans_superposition():
    """Arrivée 10:36 (numéro à droite) et départ 10:49 (numéro à gauche) : à
    4 px/min les numéros se toucheraient, ils passent sur deux couloirs."""
    occ = lc.track_occupations([_ligne("839917", "E", arrivee=636), _ligne("839920", "E", depart=649)])
    mesure = lambda texte: len(texte) * 7  # noqa: E731
    placed, count = lc.layout_track(occ, 600, 4, mesure)
    assert count == 2 and {p["lane"] for p in placed} == {0, 1}
    assert lc.layout_track(occ, 600, 12, mesure)[1] == 1


def test_mise_en_page_comme_android():
    occ = lc.track_occupations([_ligne("A1", "D", 622, 630), _ligne("A2", "D", arrivee=624), _ligne("A3", "D", 630, 640)])
    placed, count = lc.layout_track(occ, 600, 4, lambda texte: len(texte) * 10)
    assert [(p["item"]["train"], p["lane"]) for p in placed] == [("A1", 0), ("A2", 1), ("A3", 0)]
    assert placed[0]["inside"] is True and count == 2


# --- Saisies du jour : voies modifiées et trains annulés (version 1.2.0) ---

def _cles(rows):
    return {r["key"]: r for r in rows}


def test_meme_cle_que_l_onglet_departs():
    """Un changement de voie saisi dans l'onglet Départs (clé feuille:ligne:train)
    doit retrouver le même train dans l'occupation des voies."""
    data = lc.workbook_schedule_full(DEMO)
    occupations = _cles(data["occupations"])
    cles_departs = set()
    for sheet, rownum, train_raw, raw_time, _voie, _dest in lc._legacy_departures(DEMO):
        train, _n = lc.parse_train_number(train_raw)
        if train and lc.parse_clock(raw_time) is not None:
            cles_departs.add(f"{sheet}:{rownum}:{train}")
    avec_depart = {k for k, r in occupations.items() if r["departure"] is not None}
    assert avec_depart and avec_depart == cles_departs
    assert occupations["Programme:29:839721"]["train"] == "839721"


def test_changement_de_voie_et_chevauchements_recalcules():
    data = lc.workbook_schedule_full(DEMO)
    # 839612 arrive sur D pendant le séjour du 839721 : on le déplace sur A.
    rows = lc.apply_track_entries(data["occupations"], {"Programme:28:839612": "a"}, set())
    occ = {o["train"]: o for o in lc.track_occupations(rows)}
    assert occ["839612"]["track"] == "A" and occ["839612"]["planned_track"] == "D"
    assert occ["839612"]["track_changed"] is True
    assert occ["839721"]["conflict"] is False
    assert lc.track_label(occ["839612"]) == "⇄ 839612 ▸"
    assert "voie modifiée (programme : D)" in lc.track_occupation_text(occ["839612"])
    # Les lignes d'origine ne sont pas touchées.
    assert _cles(data["occupations"])["Programme:28:839612"]["track"] == "D"


def test_train_annule_libere_la_voie():
    data = lc.workbook_schedule_full(DEMO)
    rows = lc.apply_track_entries(data["occupations"], {}, {"Programme:29:839721"})
    occ = {o["train"]: o for o in lc.track_occupations(rows)}
    assert occ["839721"]["cancelled"] is True
    assert occ["839721"]["conflict"] is False and occ["839612"]["conflict"] is False
    assert "TRAIN ANNULÉ" in lc.track_occupation_text(occ["839721"])


def test_voie_saisie_hors_plan_ou_identique():
    rows = [{**_ligne("1", "B", 600, 610), "key": "P:5:1"}, {**_ligne("2", "C", 600, 610), "key": "P:6:2"}]
    a, b = lc.apply_track_entries(rows, {"P:5:1": "voie 12", "P:6:2": "C"}, set())
    assert a["track"] == "B" and a["requested_track"] == "voie 12" and not a["track_changed"]
    assert b["track"] == "C" and not b["track_changed"] and b["requested_track"] is None
    # Une deuxième application repart bien de la voie du programme.
    (c,) = lc.apply_track_entries(lc.apply_track_entries(rows[:1], {"P:5:1": "D"}, set()), {}, set())
    assert c["track"] == "B" and not c["track_changed"]
