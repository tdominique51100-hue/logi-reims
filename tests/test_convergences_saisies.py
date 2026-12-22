"""Convergences qui suivent les voies modifiées et les annulations (1.5.0)."""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import logi_convergences as lc  # noqa: E402

DEMO = Path(__file__).resolve().parents[1] / "mobile" / "test" / "donnees" / "programme_demo.xlsx"


def _r(n, train, voie, arr=None, dep=None, orig="", dest=""):
    return {"train": train, "track": voie, "arrival": arr, "departure": dep, "origin": orig,
            "destination": dest, "sheet": "P", "row": n, "key": f"P:{n}:{train}"}


ROWS = [_r(5, "2720", "B", arr=600, orig="SEDAN"),          # arrivée P, zone 1
        _r(6, "839607", "C", dep=602, dest="EPERNAY"),     # départ zone 2
        _r(7, "839609", "V", dep=603, dest="EPERNAY")]     # départ sur V : pas de convergence


def _pairs(track_changes, cancelled=frozenset()):
    return lc.find_conflicts(*lc.convergence_endpoints(ROWS, track_changes, set(cancelled)), 5)


def test_sans_saisies_identique_au_programme():
    data = lc.workbook_schedule_full(DEMO)
    arr, dep = lc.convergence_endpoints(data["occupations"], {}, set())
    assert data["arrivals"] and data["departures"]
    assert [{k: a[k] for k in data["arrivals"][0]} for a in arr] == data["arrivals"]
    assert [{k: d[k] for k in data["departures"][0]} for d in dep] == data["departures"]


def test_convergence_suit_la_voie_saisie():
    assert [(p["arrival"]["track"], p["departure"]["train"]) for p in _pairs({})] == [("B", "839607")]
    assert _pairs({"P:5:2720": "E"}) == []                      # (E, C) hors matrice
    assert _pairs({"P:5:2720": "V"}) == []                      # sur V : plus de convergence
    got = _pairs({"P:7:839609": "D"})                           # de V vers D : entre
    assert sorted(p["departure"]["train"] for p in got) == ["839607", "839609"]
    assert next(p for p in got if p["departure"]["train"] == "839609")["departure"]["track_changed"] is True
    assert _pairs({}, {"P:5:2720"}) == []                       # train annulé


def test_cle_d_alarme_independante_de_la_liste():
    a = _pairs({"P:7:839609": "D"})
    b = list(reversed(a))
    assert {lc.convergence_alarm_key(x) for x in a} == {lc.convergence_alarm_key(x) for x in b}
    c = _pairs({"P:6:839607": "D"})
    assert lc.convergence_alarm_key(c[0]) != lc.convergence_alarm_key(a[0])
