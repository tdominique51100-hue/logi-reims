"""Saisies manuelles (retards, voies, annulations) rattachées au jour du programme."""
import sys
from datetime import date
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import logi_convergences as lc  # noqa: E402


def _reglages():
    return {"delays": {"Programme:12:839719": 10}, "tracks": {"Programme:20:839918": "B"}, "cancelled": ["Programme:15:839607"]}


def test_meme_jour_saisies_conservees():
    reglages = _reglages()
    reglages["entries_day"] = "2026-12-02"
    assert lc.reset_entries_for_new_day(reglages, date(2026, 12, 2)) is False
    assert reglages["delays"] == {"Programme:12:839719": 10}
    assert reglages["cancelled"] == ["Programme:15:839607"]


def test_nouveau_jour_saisies_effacees():
    reglages = _reglages()
    reglages["entries_day"] = "2026-12-01"
    assert lc.reset_entries_for_new_day(reglages, date(2026, 12, 2)) is True
    assert reglages["delays"] == {} and reglages["tracks"] == {} and reglages["cancelled"] == []
    assert reglages["entries_day"] == "2026-12-02"


def test_anciens_reglages_sans_date():
    # Réglages d'une version précédente : les saisies d'origine inconnue sont effacées une fois.
    reglages = _reglages()
    assert lc.reset_entries_for_new_day(reglages, date(2026, 12, 2)) is True
    assert reglages["delays"] == {}


def test_rien_a_effacer():
    reglages = {"delays": {}, "tracks": {}, "cancelled": [], "entries_day": "2026-12-01"}
    assert lc.reset_entries_for_new_day(reglages, date(2026, 12, 2)) is False
    assert reglages["entries_day"] == "2026-12-02"


def test_voie_v_saisie_dessinee_sur_v():
    """Version 1.5.0 : une voie saisie « V » place le train sur la ligne V ;
    une saisie qui n'est pas une voie (« 12 ») le laisse sur sa voie."""
    rows = [{"train": "839722", "track": "A", "arrival": 630, "departure": 636,
             "origin": "", "destination": "", "key": "P:9:839722"}]
    (o,) = lc.track_occupations(lc.apply_track_entries(rows, {"P:9:839722": "v"}, set()))
    assert (o["track"], o["track_changed"], o["requested_track"]) == ("V", True, None)
    assert lc.track_rows([o])[-1] == "V"
    (o,) = lc.track_occupations(lc.apply_track_entries(rows, {"P:9:839722": "12"}, set()))
    assert (o["track"], o["requested_track"]) == ("A", "12")
    assert "hors voies A–G et V" in lc.track_occupation_text(o)
    assert lc.CHOOSABLE_TRACKS == ("A", "B", "C", "D", "E", "F", "G", "V")


def test_fichier_attendu_saisies_a_jour():
    """Le fichier relu par l'appli Android suit les textes du PC (1.5.0 :
    « hors voies A–G et V »)."""
    import json
    sys.path.insert(0, str(Path(__file__).resolve().parent))
    import fabriquer_donnees_reutilisation as fabrique
    attendu = json.loads(fabrique.ATTENDU_SAISIES.read_text(encoding="utf-8"))
    assert attendu == json.loads(json.dumps(fabrique.calculer_occupation_saisies(), ensure_ascii=False))
