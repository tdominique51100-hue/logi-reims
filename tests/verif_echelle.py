"""Contrôle de l'affichage à l'échelle de l'écran (version 1.5.0).

FONTCONFIG_FILE=$PWD/docs/notice/outils/fonts.conf xvfb-run -a -s "-screen 0 2400x1500x24 -dpi 144" \\
    python -I tests/verif_echelle.py <dossier_sortie> <board.json> <programme.xlsx> [dossier_du_logiciel]

Écran simulé à 96 (100 %), 120 (125 %) ou 144 (150 %) points par pouce. Ouvre
le logiciel sur le programme donné, capture chaque onglet et les fenêtres
secondaires, et liste dans rapport.txt les textes coupés : widget visible
dont la taille demandée dépasse la place obtenue. Le rapport à 96 sert de
référence : à 120 et 144, aucun texte coupé ne doit s'y ajouter. L'horloge
est fixée au jour du programme de démonstration, pour comparer les captures
au pixel près ; le 4e argument contrôle une autre version du logiciel. Non
lancé par pytest (il faut un écran virtuel et ImageMagick).
"""
import json
import subprocess
import sys
import time
import tkinter as tk
from datetime import date, datetime
from pathlib import Path

OUT, BOARD, XLSX = (Path(a) for a in sys.argv[1:4])
OUT.mkdir(parents=True, exist_ok=True)
sys.path.insert(0, str(Path(sys.argv[4] if len(sys.argv) > 4 else Path(__file__).resolve().parents[1])))
import logi_convergences as lc  # noqa: E402

NOW = datetime(2026, 12, 2, 8, 30, 13)


class _FixedType(type):
    def __instancecheck__(cls, value):
        return isinstance(value, cls.__mro__[1])


class FixedDatetime(datetime, metaclass=_FixedType):
    @classmethod
    def now(cls, tz=None):
        return NOW


class FixedDate(date, metaclass=_FixedType):
    @classmethod
    def today(cls):
        return NOW.date()


lc.datetime, lc.date = FixedDatetime, FixedDate
# Pas de réseau : mêmes remplacements que les captures de la notice.
board_data = json.loads(BOARD.read_text(encoding="utf-8"))
lc.fetch_live_board = lambda uic=None: (lc.parse_tchoo_board(board_data), lc.TCHOO_OK)
lc._live_delays = lambda token=None, stop_area_id=None: ({}, "02905", "Données SNCF Live actualisées", 1)
lc.check_for_update = lambda *a, **k: (None, None)
lc.filedialog.askopenfilename = lambda **k: str(XLSX)
lc.webbrowser.open = lambda *a, **k: True
lc.messagebox.showinfo = lambda *a, **k: None
lc.monitor_work_areas = lambda fallback=None: [(0, 0, 2400, 1500)]

app = lc.App()
lines = []


def pump(seconds=0.4):
    end = time.time() + seconds
    while time.time() < end:
        app.update()
        time.sleep(0.02)


def all_widgets(w):
    yield w
    for c in w.winfo_children():
        yield from all_widgets(c)


def clipped(root):
    """Textes visibles qui n'ont pas la place demandée (au pixel près)."""
    found = []
    for w in all_widgets(root):
        try:
            text = w.cget("text")
        except (tk.TclError, AttributeError):
            continue
        if not isinstance(text, str) or not text.strip() or not w.winfo_viewable():
            continue
        rw, rh, aw, ah = w.winfo_reqwidth(), w.winfo_reqheight(), w.winfo_width(), w.winfo_height()
        if rw > aw + 1 or rh > ah + 1:
            found.append(f"« {text.strip()[:60]} » demandé {rw}x{rh}, obtenu {aw}x{ah}")
    return found


def capture(name, window):
    pump()
    x, y, w, h = window.winfo_rootx(), window.winfo_rooty(), window.winfo_width(), window.winfo_height()
    subprocess.run(["import", "-window", "root", "-crop", f"{w}x{h}+{x}+{y}", "+repage", str(OUT / f"{name}.png")], check=True)
    for item in clipped(window):
        lines.append(f"{name} : {item}")


pump()
app.open_file()
pump(1.5)
lines.append(f"facteur {getattr(lc, 'UI_SCALE', None)} ; fenêtre {app.winfo_width()}x{app.winfo_height()}")
for index in range(5):
    app.select_tab(index)
    capture(f"onglet_{index}", app)


def last_toplevel():
    return [w for w in app.winfo_children() if isinstance(w, tk.Toplevel)][-1]


for name, opener in (("mode_d_emploi", app._open_user_manual), ("sncf", app._open_sncf_settings),
                     ("donnees", app._open_data_settings),
                     ("alarme", lambda: app._create_alarm_popup("Essai", "Train 839714 : départ dans 2 min, voie G", "departure"))):
    opener()
    pump()
    dlg = last_toplevel()
    capture(f"fenetre_{name}", dlg)
    if name == "alarme":
        app._close_alarm_popups()
    else:
        dlg.destroy()
    pump(0.2)

(OUT / "rapport.txt").write_text("\n".join(lines) + "\n", encoding="utf-8")
print("\n".join(lines))
app.destroy()
