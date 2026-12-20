"""Vérification réelle (GitHub Actions, Windows) : téléchargement Carto Tchoo par Windows.

Lancement : python tests/verif_reseau_windows.py  (Windows uniquement, accès Internet)
"""
import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import logi_convergences as lc  # noqa: E402

url = lc.TCHOO_API_URL + "?action=deparr&uic=" + lc.TCHOO_REIMS_UIC
texte, cause = lc._system_fetch(url, {"User-Agent": "LogiReims/1.1"}, 15)
if texte is None:
    sys.exit(f"Échec du téléchargement par Windows : {cause}")
board = lc.parse_tchoo_board(json.loads(texte))
if not board["departures"]:
    sys.exit("Réponse Carto Tchoo vide")
print(f"Téléchargement par Windows OK : {len(board['departures'])} départs, {len(board['delays'])} retard(s)")

