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
