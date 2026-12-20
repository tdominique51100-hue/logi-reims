"""Version 1.4.0 : alerte « itinéraire manuel » pour les arrivées sur la voie V,
et cause du retard affichée avant le nom de la source."""
import json
import sys
from datetime import date, datetime
from pathlib import Path

RACINE = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(RACINE))
sys.path.insert(0, str(RACINE / "tests"))

import fabriquer_donnees_reutilisation as fabrique  # noqa: E402
import logi_convergences as lc  # noqa: E402


# --- Origine du retard ---

def test_origine_du_retard_cause_d_abord():
    assert lc.delay_origin_text("Carto Tchoo", "Réutilisation d'un train") == "Réutilisation d'un train (Carto Tchoo)"
    assert lc.delay_origin_text("Carto Tchoo", "") == "Carto Tchoo"
    assert lc.delay_origin_text("Carto Tchoo", "  ") == "Carto Tchoo"
    assert lc.delay_origin_text("Carto Tchoo", None) == "Carto Tchoo"


# --- Alertes voie V ---

def _ligne(train, track, arrival, key, origin="", reuse_train="", reuse_time=None):
    """Ligne d'occupation comme workbook_schedule_full les lit (avant link_material)."""
    return {"train": train, "track": track, "arrival": arrival, "departure": None, "origin": origin,
            "destination": "REIMS", "key": key, "reuse_train": reuse_train, "reuse_time": reuse_time}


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
    assert [a["train"] for a in lc.voie_v_alerts(rows, {"k2": " v "}, set())] == ["2720", "839653"]   # Review Focus 1
    assert lc.voie_v_alerts(rows, {"k1": "C"}, set()) == []
    assert lc.voie_v_alerts(rows, {"k1": "voie 12"}, set())[0]["train"] == "839653"  # saisie illisible : programme
    assert lc.voie_v_alerts(rows, {}, {"k1"}) == []


def test_tete_et_queue_une_seule_alerte():
    rows = [_ligne("2721", "V", 689.5, "k1", "PARIS EST", "2721", 698),
            _ligne("2721", "V", 689.5, "k2", "PARIS EST", "2738", 795)]
    [a] = lc.voie_v_alerts(rows, {}, set())
    assert a["keys"] == ["k1", "k2"] and a["clock"] == "11:30"                       # Review Focus 3
    assert "Réutilisation : 2721 à 11:38 · 2738 à 13:15" in lc.voie_v_message(a)
    assert len(lc.voie_v_alerts(rows, {}, {"k1"})) == 1                              # Review Focus 2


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
    assert lc.voie_v_due(alerts, date(2026, 12, 19), datetime(2026, 12, 20, 8, 50)) == []   # Review Focus 5
    assert lc.voie_v_due(alerts, None, datetime(2026, 12, 20, 8, 50)) == []


def test_feuille_reelle_et_pas_de_convergence_en_v():
    data = lc.workbook_schedule_full(RACINE / "mobile/test/donnees/programme_reutilisation.xlsx")
    assert [a["train"] for a in lc.voie_v_alerts(data["occupations"], {}, set())] == ["839653"]
    assert all(c["arrival"]["track"] != "V" for c in lc.find_conflicts(data["arrivals"], data["departures"], 60))


# --- Fenêtres d'alarme : départ en haut, voie V au milieu, convergence en bas ---

def test_trois_alarmes_sans_chevauchement():                       # Review Focus 4
    for sw, sh in ((1920, 1040), (1366, 728), (2560, 1400)):
        boites = {c: lc.alarm_popup_geometry(c, 0, 0, sw, sh) for c in ("departure", "voie_v", "convergence")}
        haut, milieu, bas = boites["departure"], boites["voie_v"], boites["convergence"]
        assert haut[3] + haut[1] <= milieu[3] and milieu[3] + milieu[1] <= bas[3]
        assert bas[3] + bas[1] <= sh
    assert set(lc.ALARM_COLORS) == {"departure", "convergence", "voie_v"}


# --- Fichier attendu par l'appli Android ---

def test_fichier_attendu_voie_v_a_jour():
    attendu = json.loads(fabrique.ATTENDU_VOIE_V.read_text(encoding="utf-8"))
    assert attendu == json.loads(json.dumps(fabrique.calculer_alertes_voie_v(), ensure_ascii=False))
    assert [a["train"] for a in attendu["sans_saisies"]] == ["839653"]
    assert [a["train"] for a in attendu["avec_saisies"]] == ["2720", "2721"]
