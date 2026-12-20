"""Occupation des voies avec réutilisation du matériel et mises en place
(colonnes Evo Voie, Matériel, Réutilisation et Divers ; version 1.3.0)."""
import sys
from datetime import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
sys.path.insert(0, str(Path(__file__).resolve().parent))

import fabriquer_donnees_reutilisation as fabrique  # noqa: E402
import logi_convergences as lc  # noqa: E402

DONNEES = Path(__file__).resolve().parents[1] / "mobile" / "test" / "donnees"
XLSX = DONNEES / "programme_reutilisation.xlsx"
DEMO = DONNEES / "programme_demo.xlsx"


# --- Lecture des colonnes supplémentaires ---

def test_colonnes_supplementaires_lues_par_titre():
    rows = {(r["train"], r["row"]): r for r in lc.workbook_schedule_full(XLSX)["occupations"]}
    arr = next(r for r in rows.values() if r["train"] == "839608")
    assert (arr["evo"], arr["reuse_dir"], arr["reuse_train"], arr["reuse_time"], arr["reuse_track"]) == ("SP", "pr", "839256", 581, "F")
    assert arr["material"] == "1 · X76500" and arr["reuse_columns"]
    dep = next(r for r in rows.values() if r["train"] == "839855")
    assert (dep["evo"], dep["reuse_dir"], dep["reuse_train"], dep["reuse_time"]) == ("de GRIL", "du", "GR9855", 453)
    assert dep["misc"] == "de 839764 J-1"
    queue = [r for r in rows.values() if r["train"] == "2721" and r["evo"] == "Q SP"][0]
    assert (queue["reuse_dir"], queue["reuse_train"], queue["reuse_time"]) == ("", "2738", 795)
    assert next(r for r in rows.values() if r["train"] == "839653")["track"] == "V"
    assert next(r for r in rows.values() if r["train"] == "839916")["material"] == "2 · 27689 27923"


def test_tete_et_queue_du_meme_train_gardees_toutes_les_deux():
    rows = lc.workbook_schedule_full(XLSX)["occupations"]
    assert sorted(r["evo"] for r in rows if r["train"] == "2721") == ["EP", "Q SP", "T PASS"]
    assert len(rows) == 28


def test_premiere_colonne_voie_est_celle_du_train(tmp_path):
    chemin = tmp_path / "deux_voies.xlsx"
    fabrique.ecrire_feuille(chemin, [
        (839001, time(10, 0), None, "B", "LAON", "REIMS", "SP", 1, "X76500", "pr 839002", time(10, 30), "C", None),
        (839002, None, time(10, 30), "B", "REIMS", "LAON", "EP", 1, "X76500", "du 839001", time(10, 0), "C", None),
    ])
    rows = lc.workbook_schedule_full(chemin)["occupations"]
    assert [(r["track"], r["reuse_track"]) for r in rows] == [("B", "C"), ("B", "C")]
    # L'onglet Départs lit lui aussi la première colonne « Voie ».
    departs = [r for r in lc._legacy_departures(chemin) if r[2] == 839002]
    assert departs[0][4] == "B"


def test_programme_de_demonstration_inchange():
    rows = lc.workbook_schedule_full(DEMO)["occupations"]
    assert len(rows) == 52 and not any(r["reuse_columns"] for r in rows)


def test_parse_reuse_et_voie():
    assert lc.parse_reuse("du GR9855") == ("du", "GR9855")
    assert lc.parse_reuse(" pr 839256 ") == ("pr", "839256")
    assert lc.parse_reuse(2721) == ("", "2721")
    assert lc.parse_reuse(None) == ("", "")
    assert lc.parse_any_track("V") == "V" and lc.parse_any_track("voie 12") is None
    assert lc.parse_any_track("A ") == "A"
