"""Tests de la version TrainTracker24 (lecture du tableau de gare, sans réseau réel)."""
import json
import sys
from datetime import datetime, timedelta
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))

import logi_convergences as lc  # noqa: E402

# Relevé réel du tableau de Reims (traintracker24.com, 8 décembre 2026).
REEL = json.loads((ROOT / "tests" / "donnees" / "tt24_reims_board.json").read_text(encoding="utf-8"))


def item(numero, quand, retard_min=0, statut="on_time", voie="B", origine="Laon", destination="Reims"):
    return {"trainNumber": numero, "trainType": "ter", "origin": origine, "destination": destination,
            "scheduled": int(quand.timestamp()), "delaySec": retard_min * 60, "status": statut, "platform": voie}


def test_lecture_du_releve_reel():
    # Heure de référence : 30 min avant l'arrivée du 839610 (retardé d'une heure).
    train = next(r for r in REEL["arrivals"] if r["trainNumber"] == "839610")
    prevu = datetime.fromtimestamp(train["scheduled"])
    board = lc.parse_tt24_board([REEL], prevu - timedelta(minutes=30))
    arrivee = board["arrivals"]["839610"]
    assert arrivee["clock"] == f"{prevu:%H:%M}"
    assert arrivee["endpoint"] == "Châlons-en-Champagne" and arrivee["track"] == "B"
    assert board["delays"]["839610"] == {"minutes": 60, "cause": ""}
    assert board["departures"] and board["arrivals"]


def test_suppression_et_retard():
    now = datetime(2026, 12, 8, 8, 0)
    page = {"departures": [item("839268", now + timedelta(minutes=20), statut="cancelled", voie=None, origine="Reims", destination="Laon"),
                           item("839859", now + timedelta(minutes=40), retard_min=10, statut="delayed", origine="Reims", destination="Chaumont")],
            "arrivals": []}
    board = lc.parse_tt24_board([page], now)
    assert board["departures"]["839268"]["cancelled"] is True
    assert "839268" not in board["delays"]
    assert board["delays"]["839859"]["minutes"] == 10
    assert board["departures"]["839859"]["endpoint"] == "Chaumont"


def test_fenetre_horaire_et_doublons():
    now = datetime(2026, 12, 8, 22, 0)
    aujourd_hui = {"arrivals": [item("1", now - timedelta(hours=4)),          # trop ancien
                                item("2", now + timedelta(minutes=30)),
                                item("3", now + timedelta(hours=6))]}        # trop loin
    # Le lendemain : le même numéro 2 circule de nouveau, plus tard.
    lendemain = {"arrivals": [item("2", now + timedelta(hours=4)), item("4", now + timedelta(hours=2))]}
    board = lc.parse_tt24_board([aujourd_hui, lendemain], now)
    assert sorted(board["arrivals"]) == ["2", "4"]
    assert board["arrivals"]["2"]["clock"] == "22:30"
    assert board["arrivals"]["4"]["clock"] == "00:00"


def test_telechargement_du_lendemain_le_soir(monkeypatch):
    dates = []

    def faux(url, params=None, headers=None, timeout=15):
        assert "StopArea%3AOCE87171009" in url
        dates.append(params["date"])
        return {"departures": [], "arrivals": []}, None

    monkeypatch.setattr(lc, "http_get_json", faux)
    board, statut = lc.fetch_tt24_board(now=datetime(2026, 12, 8, 21, 0))
    assert dates == ["20261208", "20261209"] and statut == "TrainTracker24 actualisé"
    dates.clear()
    lc.fetch_tt24_board(now=datetime(2026, 12, 8, 9, 0))
    assert dates == ["20261208"]


def test_inaccessible(monkeypatch):
    monkeypatch.setattr(lc, "http_get_json", lambda *a, **k: (None, "accès direct : HTTP 403"))
    board, statut = lc.fetch_tt24_board(now=datetime(2026, 12, 8, 9, 0))
    assert board is None and statut == "TrainTracker24 inaccessible (accès direct : HTTP 403)"


def test_comparaison_signale_le_train_supprime():
    now = datetime(2026, 12, 8, 8, 0)
    page = {"departures": [item("839268", now + timedelta(minutes=20), statut="cancelled", voie=None, origine="Reims", destination="Laon")]}
    board = lc.parse_tt24_board([page], now)
    programme = [{"kind": "Départ", "train": "839268", "minutes": 8 * 60 + 20, "track": "F", "endpoint": "Laon"}]
    rows, _hors, _passes = lc.compare_with_tchoo(programme, board, 8 * 60)
    assert rows[0]["verdict"].startswith("Supprimé") and rows[0]["level"] == "alert"


def test_liens_du_site(monkeypatch):
    monkeypatch.setattr(lc, "SOURCE_KEY", "tt24")
    assert lc.live_train_url("839277") == "https://www.traintracker24.com/?train=839277&op=sncf"
    assert lc.live_map_url("87171009").endswith("/fr/data/stations/reims")
    monkeypatch.setattr(lc, "SOURCE_KEY", "tchoo")
    assert lc.live_train_url("839277") is None
    assert lc.live_map_url("87171009") == lc.TCHOO_MAP_URL


def test_lanceur_choisit_traintracker():
    import subprocess
    code = "import logi_traintracker, logi_convergences as lc; print(lc.SOURCE_KEY, lc.SRC_NAME)"
    sortie = subprocess.run([sys.executable, "-c", code], cwd=ROOT, capture_output=True, text=True, check=True).stdout
    assert sortie.strip() == "tt24 TrainTracker24"
