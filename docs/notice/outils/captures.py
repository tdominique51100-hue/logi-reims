"""Pilote Logi Reims (Tk) sous Xvfb et réalise les captures de la notice.

python captures.py <dossier_logi_reims> <dossier_sortie> <board.json> <programme.xlsx> <fichier_horloge>
L'horloge (libfaketime) est fixée par le fichier d'horloge ; la source en
direct (Carto Tchoo, ou TrainTracker24 si LOGI_SOURCE=tt24) est rejouée depuis un relevé réel enregistré ; SNCF Live est simulé.
"""
import json
import subprocess
import sys
import tkinter as tk
from pathlib import Path

SRC, OUT, BOARD, XLSX, CLOCK = (Path(a) for a in sys.argv[1:6])
OUT.mkdir(parents=True, exist_ok=True)
sys.path.insert(0, str(SRC))
import logi_convergences as lc  # noqa: E402

board_data = json.loads(BOARD.read_text(encoding="utf-8"))
if lc.SOURCE_KEY == "tt24":
    lc.fetch_live_board = lambda uic=None: (lc.parse_tt24_board([board_data], lc.datetime.now()), lc.SRC_OK)
else:
    lc.fetch_live_board = lambda uic=None: (lc.parse_tchoo_board(board_data), lc.TCHOO_OK)
lc._live_delays = lambda token=None, stop_area_id=None: ({"839714": 3}, "02905", "Données SNCF Live actualisées", 1)
lc.filedialog.askopenfilename = lambda **k: str(XLSX)
lc.webbrowser.open = lambda *a, **k: True
lc.messagebox.showinfo = lambda *a, **k: None

app = lc.App()
app.geometry("1440x880+0+0")
boxes = {}


def all_widgets(w):
    yield w
    for c in w.winfo_children():
        yield from all_widgets(c)


def bbox(w):
    return [w.winfo_rootx(), w.winfo_rooty(), w.winfo_width(), w.winfo_height()]


def find(text, root=None, nth=0):
    hits = []
    for w in all_widgets(root or app):
        try:
            t = w.cget("text")
        except tk.TclError:
            continue
        if isinstance(t, str) and text in t and w.winfo_ismapped():
            hits.append(w)
    return bbox(hits[nth]) if len(hits) > nth else None


def shot(name, region=None, marks=None):
    app.update()
    path = OUT / f"{name}.png"
    cmd = ["import", "-window", "root"]
    if region:
        x, y, w, h = region
        cmd += ["-crop", f"{w}x{h}+{x}+{y}", "+repage"]
    subprocess.run(cmd + [str(path)], check=True)
    boxes[name] = {"region": region or [0, 0, 1440, 900], "marks": {k: v for k, v in (marks or {}).items() if v}}
    print("capture", name, flush=True)


def win_region(top):
    top.update()
    return bbox(top)


def set_clock(text):
    CLOCK.write_text(f"@{text}\n")


def nb():
    return [w for w in all_widgets(app) if isinstance(w, lc.ttk.Notebook)][0]


def menus():
    bar = app.nametowidget(app["menu"])
    return bar, {bar.entrycget(i, "label"): app.nametowidget(bar.entrycget(i, "menu")) for i in range(bar.index("end") + 1) if bar.type(i) == "cascade"}


STEPS = []


def step(delay):
    def deco(fn):
        STEPS.append((delay, fn))
        return fn
    return deco


@step(2500)
def accueil():
    shot("01_accueil", marks={
        "ouvrir": find("Ouvrir le programme Excel"), "ecart": find("Écart maximal"),
        "carte": find(f"Carte {lc.SRC_NAME}"), "voyants": find("SNCF Live", nth=0),
        "onglets": None, "horloge": bbox([w for w in all_widgets(app) if isinstance(w, tk.Label) and str(w.cget("textvariable")) == str(app.clock_var)][0]),
    })


@step(200)
def ouvrir():
    app.open_file()


@step(2500)
def saisie_retard():
    tree = app.departure_tree
    key = next(k for k in tree.get_children() if tree.item(k, "values")[3] == "839719")
    tree.selection_set(key)
    tree.see(key)
    app._edit_departure()
    dlg = [w for w in app.winfo_children() if isinstance(w, tk.Toplevel)][-1]
    dlg.geometry("+525+300")
    entries = [w for w in all_widgets(dlg) if isinstance(w, lc.ttk.Entry)]
    entries[0].delete(0, "end")
    entries[0].insert(0, "10")
    app.after(600, lambda: (shot("05_dialogue_retard", win_region(dlg)), app.after(200, lambda: [b for b in all_widgets(dlg) if isinstance(b, lc.ttk.Button) and b.cget("text") == "Enregistrer"][0].invoke())))


@step(2000)
def annulation_voie():
    tree = app.departure_tree
    key = next(k for k in tree.get_children() if tree.item(k, "values")[3] == "839607")
    tree.selection_set(key)
    app._toggle_cancelled()
    key2 = next(k for k in tree.get_children() if tree.item(k, "values")[3] == "839918")
    app.track_changes[key2] = "B"
    app._save_departure_settings()
    app._refresh_departures()
    tree.selection_remove(tree.selection())


def row_box(tree, train):
    key = next(k for k in tree.get_children() if tree.item(k, "values")[3 if tree is app.departure_tree else 1] == train)
    tree.see(key)
    x, y, w, h = tree.bbox(key)
    return [tree.winfo_rootx() + x, tree.winfo_rooty() + y, w, h], key


@step(800)
def departs():
    nb().select(0)
    app.update()
    tree = app.departure_tree
    marks = {
        "zones": find("Destinations"), "actualiser": find("Actualiser maintenant"), "sso": find("Se connecter à SNCF Live"),
        "reglages": find("Destinations & colonnes"), "tester": find("Tester l"), "stats": find("DÉPARTS À SURVEILLER"),
        "statut_sncf": find("SNCF Live actualisée"),
    }
    for train, name in (("2716", "ligne_carto"), ("839714", "ligne_sncf"), ("839719", "ligne_manuel"), ("839607", "ligne_annule")):
        try:
            marks[name] = row_box(tree, train)[0]
        except StopIteration:
            pass
    shot("02_departs", marks=marks)


@step(500)
def clic_droit():
    tree = app.departure_tree
    box, key = row_box(tree, "839918")
    tree.selection_set(key)
    app.departure_menu.post(box[0] + 420, box[1] + box[3] // 2)
    app.after(400, lambda: (shot("04_menu_clic_droit", [box[0] + 120, box[1] - 120, 760, 300], {"menu": bbox(app.departure_menu)}), app.departure_menu.unpost(), tree.selection_remove(tree.selection())))


@step(1200)
def convergences():
    nb().select(1)
    app.update()
    shot("06_convergences", marks={"stats": find("PAIRES À EXAMINER"), "ecart": find("Écart maximal"),
                                   "ligne": [app.results.winfo_rootx(), app.results.winfo_rooty() + 34, app.results.winfo_width(), 34],
                                   "statut": find("Programme du")})


@step(800)
def comparaison():
    nb().select(2)
    app.update()
    marks = {"filtre": find("Afficher"), "actualiser": find(f"Actualiser {lc.SRC_NAME}"), "case": find("Appliquer les retards"),
             "statut": find(lc.SRC_OK), "pied": find("passé(s) retiré(s)")}
    tree = app.compare_tree
    for train, name in (("2716", "voie"), ("839719", "horaire"), ("839262", "absent_carto"), ("839654", "absent_prog")):
        for k in tree.get_children():
            if tree.item(k, "values")[1] == train:
                b = tree.bbox(k)
                if b:
                    marks[name] = [tree.winfo_rootx() + b[0], tree.winfo_rooty() + b[1], b[2], b[3]]
                break
    shot("07_comparaison", marks=marks)


@step(500)
def comparaison_ecarts():
    app.compare_filter.set("Écarts et retards uniquement")
    app._render_comparison()
    shot("08_comparaison_ecarts", marks={"filtre": find("Afficher")})
    app.compare_filter.set("Tous les trains")
    app._render_comparison()


@step(500)
def menu_options():
    bar, m = menus()
    opt = m["Options"]
    opt.post(8, 24)
    app.after(300, lambda: (shot("09_menu_options", [0, 0, 640, 300], {"menu": bbox(opt)}),))


@step(800)
def menu_touche():
    bar, m = menus()
    opt = m["Options"]
    sub = app.nametowidget(opt.entrycget(1, "menu"))
    y = opt.winfo_rooty() + opt.yposition(1)
    sub.post(opt.winfo_rootx() + opt.winfo_width() - 2, y)
    app.after(300, lambda: (shot("10_menu_touche", [0, 0, 760, 320], {"sub": bbox(sub)}), sub.unpost(), opt.unpost()))


@step(800)
def aide():
    app._open_user_manual()
    dlg = [w for w in app.winfo_children() if isinstance(w, tk.Toplevel)][-1]
    dlg.geometry("780x780+330+60")
    app.after(500, lambda: (shot("11_aide", win_region(dlg)), dlg.destroy()))


@step(1200)
def reglages():
    app._open_data_settings()
    dlg = [w for w in app.winfo_children() if isinstance(w, tk.Toplevel)][-1]
    dlg.geometry("+415+180")
    tabs = [w for w in all_widgets(dlg) if isinstance(w, lc.ttk.Notebook)][0]

    def second():
        tabs.select(1)
        app.after(300, lambda: (shot("12b_reglages_colonnes", win_region(dlg)), dlg.grab_release(), dlg.destroy()))
    app.after(500, lambda: (shot("12a_reglages_destinations", win_region(dlg)), app.after(200, second)))


@step(1500)
def uic():
    app._edit_tchoo_uic()
    dlg = [w for w in app.winfo_children() if isinstance(w, tk.Toplevel)][-1]
    dlg.geometry("+500+300")
    app.after(500, lambda: (shot("13_gare_uic", win_region(dlg)), dlg.grab_release(), dlg.destroy()))


@step(1200)
def erreur_reseau():
    good = lc.fetch_live_board
    lc.fetch_live_board = lambda uic=None: (None, f"{lc.SRC_NAME} inaccessible (accès direct : certificat HTTPS refusé (inspection du réseau de l'entreprise ?) ; via Windows : HTTP 403)")
    nb().select(2)
    app._request_tchoo()

    def capture():
        shot("14_erreur_reseau", [0, 0, 1440, 350], {"voyant": find("inaccessible"), "message": find(f"{lc.SRC_NAME} inaccessible")})
        lc.fetch_live_board = good
        app._request_tchoo()
    app.after(1500, capture)


@step(2500)
def alarmes():
    nb().select(0)
    set_clock("2026-12-02 08:44:30")
    app.after(400, lambda: (app._refresh_departures(), app._monitor()))
    app.after(2200, lambda: shot("15_alarmes"))


@step(4000)
def fin():
    app._close_alarm_popups()
    (OUT / "reperes.json").write_text(json.dumps(boxes, indent=1), encoding="utf-8")
    app.destroy()


def run(i=0):
    if i < len(STEPS):
        delay, fn = STEPS[i]
        def go():
            print("étape", fn.__name__, flush=True)
            try:
                fn()
            except Exception as exc:  # une capture ratée ne bloque pas les suivantes
                print("ERREUR", fn.__name__, repr(exc), flush=True)
            run(i + 1)
        app.after(delay, go)


run()
app.mainloop()
