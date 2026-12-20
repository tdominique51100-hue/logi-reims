"""Tests de l'intégration Carto Tchoo (lecture, retards, comparaison).

Lancement : python -m pytest tests  (depuis le dossier du logiciel)
Les données de test sont une vraie réponse de api.tchoo.net pour Reims.
"""
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))

import logi_convergences as lc  # noqa: E402

DATA = json.loads((ROOT / "tests" / "donnees" / "tchoo_reims_deparr.json").read_text(encoding="utf-8"))


def test_lecture_retards():
    board = lc.parse_tchoo_board(DATA)
    assert board["delays"]["839210"] == {"minutes": 15, "cause": "Réutilisation d'un train"}
    assert board["delays"]["839260"]["minutes"] == 5


def test_lecture_depart_heure_voie_terminus():
    board = lc.parse_tchoo_board(DATA)
    dep = board["departures"]["839210"]
    assert dep["clock"] == "12:30"
    assert dep["track"] == "G"
    assert dep["endpoint"] == "Fismes"
    # Train de passage : arrivée 12:30, départ 12:36 → on retient le départ.
    assert board["departures"]["839726"]["clock"] == "12:36"


def test_lecture_arrivee_origine():
    board = lc.parse_tchoo_board(DATA)
    arr = board["arrivals"]["839921"]
    assert arr["clock"] == "12:36"
    assert arr["endpoint"] == "Épernay"


def test_reponse_vide_ou_invalide():
    assert lc.parse_tchoo_board(None) == {"delays": {}, "departures": {}, "arrivals": {}}
    assert lc.parse_tchoo_board({"delayed": [], "departures": [{"num": "x"}]})["departures"] == {}


def test_minutes_diff_passage_minuit():
    assert lc.minutes_diff(5, 1435) == 10
    assert lc.minutes_diff(1435, 5) == -10


def test_same_place_tolerant():
    assert lc.same_place("Chalons en Champagne", "Châlons-en-Champagne")
    assert lc.same_place("Champ. TGV", "Champagne-Ardenne TGV")
    assert lc.same_place("St-Dizier", "Saint-Dizier")
    assert not lc.same_place("Laon", "Épernay")


def _board():
    return lc.parse_tchoo_board(DATA)


def test_comparaison_concordant_et_retard():
    programme = [
        {"kind": "Départ", "train": "839926", "minutes": 12 * 60 + 49, "track": "D", "endpoint": "Épernay"},
        {"kind": "Départ", "train": "839210", "minutes": 12 * 60 + 30, "track": "G", "endpoint": "Fismes"},
    ]
    rows, _, _ = lc.compare_with_tchoo(programme, _board(), 12 * 60 + 25)
    by_train = {(r["kind"], r["train"]): r for r in rows}
    assert by_train[("Départ", "839926")]["level"] == "ok"
    retard = by_train[("Départ", "839210")]
    assert retard["delay"] == 15 and retard["level"] == "alert"
    assert "Retard +15 min" in retard["verdict"]


def test_comparaison_ecarts():
    programme = [
        {"kind": "Départ", "train": "839926", "minutes": 12 * 60 + 47, "track": "B", "endpoint": "Épernay"},
        {"kind": "Départ", "train": "999999", "minutes": 13 * 60, "track": "A", "endpoint": "Laon"},
        {"kind": "Départ", "train": "888888", "minutes": 23 * 60, "track": "A", "endpoint": "Laon"},
    ]
    rows, outside, _ = lc.compare_with_tchoo(programme, _board(), 12 * 60 + 25)
    by_train = {(r["kind"], r["train"]): r for r in rows}
    ecart = by_train[("Départ", "839926")]
    assert "Horaire différent (+2 min)" in ecart["verdict"]
    assert "Voie différente (B → D)" in ecart["verdict"]
    assert ecart["level"] == "alert"
    assert by_train[("Départ", "999999")]["verdict"] == "Absent de Carto Tchoo"
    # 23:00 est hors de la fenêtre publiée par Carto Tchoo : non signalé.
    assert ("Départ", "888888") not in by_train and outside == 1
    # Les trains publiés par Carto Tchoo mais absents du programme sont listés.
    assert by_train[("Départ", "839611")]["verdict"].startswith("Retard +10 min")
    assert "Absent du programme Excel" in by_train[("Départ", "839611")]["verdict"]


def test_comparaison_sans_tableau():
    rows, outside, _ = lc.compare_with_tchoo([], None, 600)
    assert rows == [] and outside == 0


def _depart(train, minutes):
    return {"kind": "Départ", "train": train, "minutes": minutes, "track": "", "endpoint": ""}


def test_train_passe_retire():
    board = {"delays": {}, "arrivals": {}, "departures": {
        "1": {"train": "1", "minutes": 600, "clock": "10:00", "track": "A", "endpoint": "", "family": "", "line": "", "arrived": False},
        "2": {"train": "2", "minutes": 620, "clock": "10:20", "track": "A", "endpoint": "", "family": "", "line": "", "arrived": False},
    }}
    rows, _, passed = lc.compare_with_tchoo([_depart("1", 600), _depart("2", 620)], board, 610)
    assert [r["train"] for r in rows] == ["2"] and passed == 1


def test_train_a_l_heure_encore_affiche():
    board = {"delays": {}, "arrivals": {}, "departures": {
        "1": {"train": "1", "minutes": 600, "clock": "10:00", "track": "A", "endpoint": "", "family": "", "line": "", "arrived": False},
    }}
    rows, _, passed = lc.compare_with_tchoo([_depart("1", 600)], board, 600)
    assert len(rows) == 1 and passed == 0
    rows, _, passed = lc.compare_with_tchoo([_depart("1", 600)], board, 601)
    assert rows == [] and passed == 1


def test_train_en_retard_reste_affiche():
    board = {"delays": {"1": {"minutes": 15, "cause": "x"}}, "arrivals": {}, "departures": {
        "1": {"train": "1", "minutes": 600, "clock": "10:00", "track": "A", "endpoint": "", "family": "", "line": "", "arrived": False},
    }}
    # 10:10 : le départ prévu à 10:00 a 15 min de retard → pas encore parti.
    rows, _, passed = lc.compare_with_tchoo([_depart("1", 600)], board, 610)
    assert len(rows) == 1 and passed == 0
    rows, _, passed = lc.compare_with_tchoo([_depart("1", 600)], board, 616)
    assert rows == [] and passed == 1


def test_arrivee_signalee_arrivee_retiree():
    board = {"delays": {}, "departures": {}, "arrivals": {
        "5": {"train": "5", "minutes": 700, "clock": "11:40", "track": "B", "endpoint": "", "family": "", "line": "", "arrived": True},
    }}
    rows, _, passed = lc.compare_with_tchoo([], board, 690)
    assert rows == [] and passed == 1


def test_passage_de_minuit():
    # 23:58 prévu, il est 00:05 : passé ; 00:10 prévu à 23:58 : à venir.
    assert lc.is_train_passed("Départ", _depart("1", 23 * 60 + 58), None, None, 5)
    assert not lc.is_train_passed("Départ", _depart("1", 10), None, None, 23 * 60 + 58)


def test_sans_programme_pas_d_ecart():
    board = {"delays": {"1": {"minutes": 7, "cause": ""}}, "arrivals": {}, "departures": {
        "1": {"train": "1", "minutes": 620, "clock": "10:20", "track": "A", "endpoint": "", "family": "", "line": "", "arrived": False},
    }}
    rows, _, _ = lc.compare_with_tchoo([], board, 600, programme_loaded=False)
    assert len(rows) == 1 and rows[0]["level"] == "info"
    assert rows[0]["verdict"] == "Retard +7 min · Publié sur Carto Tchoo"
    assert "Absent du programme" not in rows[0]["verdict"]


def test_programme_compare_toutes_les_arrivees():
    """Une arrivée sur la voie V, ou d'une gare hors des zones de convergence,
    est bien au programme : elle ne doit pas être signalée « Absent du
    programme Excel » (défaut corrigé en 1.4.0). Tête et queue d'un même
    train (même heure) ne comptent qu'une fois."""
    rows = lc.workbook_schedule_full(ROOT / "mobile" / "test" / "donnees" / "programme_reutilisation.xlsx")["occupations"]
    source = [("Programme", 9, "839855", "07:38", "A", "CHAUMONT")]
    programme = lc.comparison_programme(source, rows)
    assert programme[0] == {"kind": "Départ", "train": "839855", "minutes": 458, "track": "A", "endpoint": "CHAUMONT"}
    arrivals = [p for p in programme if p["kind"] == "Arrivée"]
    assert {"kind": "Arrivée", "train": "839653", "minutes": 532, "track": "V", "endpoint": "CHAMP. TGV"} in arrivals
    assert {"kind": "Arrivée", "train": "839608", "minutes": 515, "track": "F", "endpoint": "CHALONS"} in arrivals
    assert [p["train"] for p in arrivals].count("2721") == 1
    assert len(arrivals) == len({(p["train"], p["minutes"]) for p in arrivals})
