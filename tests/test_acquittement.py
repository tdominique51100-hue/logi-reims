"""Tests de l'acquittement global (touches réservées pendant une alarme)."""
import os
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))

import logi_convergences as lc  # noqa: E402


def test_espace_toujours_reserve():
    assert lc.global_ack_codes("Return") == [0x20, 0x0D]
    assert lc.global_ack_codes("F2") == [0x20, 0x71]


def test_pas_de_doublon_si_espace_choisi():
    assert lc.global_ack_codes("space") == [0x20]


def test_touche_inconnue_ignoree():
    assert lc.global_ack_codes("Inconnue") == [0x20]


def test_inactif_hors_windows():
    keys = lc.GlobalAckKeys(lambda: None)
    if os.name != "nt":
        keys.start([0x20])
        assert not keys.active
    keys.stop()
    assert not keys.active
