"""Vérification réelle (GitHub Actions, Windows) : Espace acquitte hors de la fenêtre.

Réserve Espace comme pendant une alarme, simule un appui clavier (le
logiciel n'a pas le focus) et vérifie que l'acquittement est reçu, puis que la
touche est bien rendue après stop().
Lancement : python tests/verif_acquittement_windows.py  (Windows uniquement)
"""
import ctypes
import sys
import threading
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import logi_convergences as lc  # noqa: E402

KEYEVENTF_KEYUP = 0x0002
user32 = ctypes.windll.user32


def appuyer_espace():
    user32.keybd_event(0x20, 0, 0, 0)
    user32.keybd_event(0x20, 0, KEYEVENTF_KEYUP, 0)


recu = threading.Event()
touches = lc.GlobalAckKeys(recu.set)
touches.start(lc.global_ack_codes("Return"))
appuyer_espace()
if not recu.wait(5):
    sys.exit("Échec : l'appui sur Espace n'a pas acquitté l'alarme")
touches.stop()
# Après acquittement, Espace doit être libre : on peut le réserver à nouveau.
threading.Event().wait(0.5)
if not user32.RegisterHotKey(None, 99, lc.MOD_NOREPEAT, 0x20):
    sys.exit("Échec : la touche Espace n'a pas été rendue après l'acquittement")
user32.UnregisterHotKey(None, 99)
print("Acquittement par Espace hors de la fenêtre OK, touche rendue après acquittement")
