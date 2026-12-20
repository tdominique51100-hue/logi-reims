"""Charte graphique 1.4.0 : couleurs et police de signalétique."""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import logi_convergences as lc  # noqa: E402

# Valeurs de la charte validée (maquettes 1.4.0).
CHARTE_ATTENDUE = {
    "bleu_nuit": "#0B1F3A",
    "jaune_signal": "#FFC400",
    "bleu_quai": "#2952A3",
    "rouge_alerte": "#B0122C",
    "orange_retard": "#9A4D00",
    "gris_annule": "#E3E6EA",
    "sarcelle": "#0F766E",
    "violet": "#6D28D9",
    "vert_source": "#2FBF71",
    "fond": "#F2F3F5",
    "encre": "#13171F",
    "encre_douce": "#5F6672",
}


def test_police_de_signaletique():
    assert lc.pick_ui_font(["Arial", "Bahnschrift", "Segoe UI"]) == "Bahnschrift"
    assert lc.pick_ui_font(["Arial", "Segoe UI"]) == "Segoe UI"
    assert lc.pick_ui_font([]) == "Segoe UI"


def test_charte_du_pc():
    assert lc.CHARTE == CHARTE_ATTENDUE
    assert (lc.C_NAVY, lc.C_BG, lc.C_TEXT, lc.C_MUTED) == ("#0B1F3A", "#F2F3F5", "#13171F", "#5F6672")


def test_police_des_titres_et_chiffres():
    # Graisse « semi-grasse » de la même famille quand Windows la fournit.
    assert lc.pick_semibold_font(["Bahnschrift", "Bahnschrift SemiBold"], "Bahnschrift") == "Bahnschrift SemiBold"
    assert lc.pick_semibold_font(["Segoe UI", "Segoe UI Semibold"], "Segoe UI") == "Segoe UI Semibold"
    assert lc.pick_semibold_font(["Segoe UI"], "Segoe UI") == "Segoe UI"
