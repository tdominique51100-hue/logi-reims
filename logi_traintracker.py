"""Logi Reims, version TrainTracker24.

Même logiciel que logi_convergences.py, mais les retards publics en direct,
la comparaison avec le programme et la carte proviennent de
www.traintracker24.com au lieu de carto.tchoo.net.
Lancement : python logi_traintracker.py
"""
import os

# Doit être fixé avant l'import : le module choisit sa source au chargement.
os.environ["LOGI_SOURCE"] = "tt24"

import logi_convergences  # noqa: E402

if __name__ == "__main__":
    logi_convergences.main()
