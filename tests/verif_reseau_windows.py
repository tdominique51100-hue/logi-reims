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

# Version TrainTracker24 : même passage par Windows.
url = lc.TT24_BASE_URL + "/api/stations/StopArea%3AOCE" + lc.TCHOO_REIMS_UIC + "/board?date=" + lc.datetime.now().strftime("%Y%m%d")
texte, cause = lc._system_fetch(url, {"User-Agent": "LogiReims/1.1"}, 15)
if texte is None:
    if "403" in str(cause):
        # TrainTracker24 (Cloudflare) refuse souvent les adresses des centres de
        # données, dont les serveurs de GitHub : ce n'est pas un défaut du
        # logiciel. Le passage par Windows est déjà vérifié avec Carto Tchoo.
        print(f"::warning::TrainTracker24 refuse le serveur de fabrication (HTTP 403, filtrage Cloudflare des centres de données) : {cause}")
        sys.exit(0)
    sys.exit(f"Échec du téléchargement TrainTracker24 par Windows : {cause}")
donnees = json.loads(texte)
if not donnees.get("departures"):
    sys.exit("Réponse TrainTracker24 vide")
print(f"TrainTracker24 par Windows OK : {len(donnees['departures'])} départs dans la journée")
