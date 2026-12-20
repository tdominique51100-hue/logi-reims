"""Le programme de démonstration des notices (docs/notice/outils/programme_demo.py)
doit contenir de quoi illustrer chaque fonction de la version 1.4.0."""
import subprocess
import sys
from datetime import date
from pathlib import Path

import logi_convergences as lc

RACINE = Path(__file__).resolve().parents[1]
OUTIL = RACINE / "docs" / "notice" / "outils" / "programme_demo.py"
RELEVE = RACINE / "docs" / "notice" / "donnees" / "carto_tchoo_reims_2026-12-02.json"


def construire(tmp_path):
    sortie = tmp_path / "programme_demo.xlsx"
    subprocess.run([sys.executable, "-I", str(OUTIL), str(RELEVE), str(sortie), "2026-12-02"], check=True, capture_output=True)
    return lc.workbook_schedule_full(sortie)


def test_programme_demo_illustre_la_notice(tmp_path):
    programme = construire(tmp_path)
    assert programme["date"] == date(2026, 12, 2)
    barres = {lc.track_label(o): o for o in lc.track_occupations(lc.link_material(programme["occupations"]))}

    # Réutilisation du matériel : une seule barre de l'arrivée au départ.
    sejour = barres["839913 → 839918"]
    assert (sejour["track"], sejour["start"], sejour["end"]) == ("E", 9 * 60 + 6, 9 * 60 + 49)
    # Mise en place depuis le garage, à l'heure de la manœuvre.
    garage = barres["de GRIL ▸ 839703"]
    assert (garage["track"], garage["start"], garage["end"]) == ("A", 8 * 60 + 48, 8 * 60 + 53)
    # Arrivée qui part au garage sans heure : 10 minutes estimées.
    estime = barres["839257 ▸ vers GRIL"]
    assert estime["estimated"] and (estime["start"], estime["end"]) == (8 * 60 + 49, 8 * 60 + 59)
    # Chevauchement : 839915 arrive sur la voie E occupée par 839913 → 839918.
    assert barres["839915 ▸ vers GRIL"]["conflict"] and sejour["conflict"]
    assert {o["track"] for o in barres.values() if o["conflict"]} == {"E"}
    # Voie V : réutilisation sur la voie V et alarme « itinéraire manuel ».
    assert barres["839610 → 839609"]["track"] == "V"
    alertes = lc.voie_v_alerts(programme["occupations"], {}, set())
    assert [(a["train"], a["clock"]) for a in alertes] == [("839610", "08:55")]
    assert "Réutilisation : 839609 à 10:35" in lc.voie_v_message(alertes[0])

    # Les convergences de démonstration sont toujours trouvées.
    paires = {(c["arrival"]["train"], c["departure"]["train"])
              for c in lc.find_conflicts(programme["arrivals"], programme["departures"], 5)}
    assert {("839257", "839914"), ("839653", "839703")} <= paires
