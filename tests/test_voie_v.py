"""Version 1.4.0 : alerte « itinéraire manuel » pour les arrivées sur la voie V,
et cause du retard affichée avant le nom de la source."""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import logi_convergences as lc  # noqa: E402


# --- Origine du retard ---

def test_origine_du_retard_cause_d_abord():
    assert lc.delay_origin_text("Carto Tchoo", "Réutilisation d'un train") == "Réutilisation d'un train (Carto Tchoo)"
    assert lc.delay_origin_text("Carto Tchoo", "") == "Carto Tchoo"
    assert lc.delay_origin_text("Carto Tchoo", "  ") == "Carto Tchoo"
    assert lc.delay_origin_text("Carto Tchoo", None) == "Carto Tchoo"
