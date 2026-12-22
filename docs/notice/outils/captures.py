"""Pilote Logi Reims (Tk) sous Xvfb et réalise les captures de la notice PC.

python captures.py <dossier_logi_reims> <dossier_sortie> <board.json> <programme.xlsx> <fichier_horloge>
L'horloge (libfaketime) est fixée par le fichier d'horloge ; la source en
direct (Carto Tchoo) est rejouée depuis un relevé réel enregistré ; SNCF Live
et la recherche de mise à jour sont simulés. Les repères numérotés de chaque
capture (cadres calculés d'après les vrais boutons) sont écrits dans
reperes.json, puis dessinés par annoter.py.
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
# Démonstration : la cause du retard du 2716 n'était pas publiée ce jour-là ;
# on lui donne la cause type citée par les agents, pour montrer la colonne.
board_data["delayed"]["2716"]["cause"] = "Réutilisation d'un train"
lc.fetch_live_board = lambda uic=None: (lc.parse_tchoo_board(board_data), lc.TCHOO_OK)
lc._live_delays = lambda token=None, stop_area_id=None: ({"839714": 3}, "02905", "Données SNCF Live actualisées", 1)
lc.check_for_update = lambda *a, **k: (None, None)
lc.filedialog.askopenfilename = lambda **k: str(XLSX)
lc.webbrowser.open = lambda *a, **k: True
lc.messagebox.showinfo = lambda *a, **k: None
# Alarmes placées comme sur un écran de 1440 × 900 (l'écran virtuel est plus
# haut pour la capture de l'occupation des voies).
lc.monitor_work_areas = lambda fallback=None: [(0, 0, 1440, 900)]

app = lc.App()
app.geometry("1440x880+0+0")
boxes = {}


def show_row(tree, row):
    """Fait défiler le tableau jusqu'à voir la ligne en entier : « see » se
    contente d'une ligne coupée en bas, et le repère entourerait du vide."""
    tree.see(row)
    app.update()
    for _ in range(3):
        box = tree.bbox(row)
        if box and box[1] + box[3] <= tree.winfo_height():
            return
        tree.yview_scroll(1, "units")
        app.update()
    raise RuntimeError(f"ligne {row} impossible à montrer en entier")


def all_widgets(w):
    yield w
    for c in w.winfo_children():
        yield from all_widgets(c)


def bbox(w):
    return [w.winfo_rootx(), w.winfo_rooty(), w.winfo_width(), w.winfo_height()]


def union(*items):
    items = [b for b in items if b]
    x0, y0 = min(b[0] for b in items), min(b[1] for b in items)
    x1, y1 = max(b[0] + b[2] for b in items), max(b[1] + b[3] for b in items)
    return [x0, y0, x1 - x0, y1 - y0]


def widget(text, root=None, nth=0):
    hits = []
    for w in all_widgets(root or app):
        try:
            t = w.cget("text")
        except tk.TclError:
            continue
        if isinstance(t, str) and text in t and w.winfo_ismapped():
            hits.append(w)
    return hits[nth] if len(hits) > nth else None


def find(text, root=None, nth=0):
    w = widget(text, root, nth)
    return bbox(w) if w else None


def shot(name, region=None, marks=()):
    """Capture d'écran (région x, y, l, h de l'écran ; par défaut la fenêtre
    entière) et repères : liste de (numéro, cadre, côté de la pastille :
    « haut », « droite », « gauche »)."""
    app.update()
    region = region or [0, 0, app.winfo_width(), app.winfo_rooty() + app.winfo_height()]
    path = OUT / f"{name}.png"
    cmd = ["import", "-window", "root"]
    x, y, w, h = region
    cmd += ["-crop", f"{w}x{h}+{x}+{y}", "+repage"]
    subprocess.run(cmd + [str(path)], check=True)
    boxes[name] = {"region": region,
                   "marks": [[n, box, side] for n, box, side in (m if len(m) == 3 else (*m, "haut") for m in marks) if box]}
    print("capture", name, flush=True)


def win_region(top):
    top.update()
    return bbox(top)


def last_toplevel():
    return [w for w in app.winfo_children() if isinstance(w, tk.Toplevel)][-1]


def set_clock(text):
    CLOCK.write_text(f"@{text}\n")


def menus():
    bar = app.nametowidget(app["menu"])
    return bar, {bar.entrycget(i, "label"): app.nametowidget(bar.entrycget(i, "menu")) for i in range(bar.index("end") + 1) if bar.type(i) == "cascade"}


def row_key(tree, train, col):
    return next(k for k in tree.get_children() if tree.item(k, "values")[col] == train)


def cell_box(tree, train, column=None):
    """Cadre d'une ligne (ou d'une seule case) d'un tableau, à l'écran ; None
    si la ligne n'est pas visible (le tableau n'est pas défilé)."""
    col = 3 if tree is app.departure_tree else 1
    key = row_key(tree, train, col)
    b = tree.bbox(key, column) if column else tree.bbox(key)
    return [tree.winfo_rootx() + b[0], tree.winfo_rooty() + b[1], b[2], b[3]] if b else None


def track_tag(label):
    return next((t for t, o in app.track_items.items() if lc.track_label(o) == label), None)


def track_box(label):
    """Cadre d'un train de l'onglet Occupation des voies, à l'écran."""
    canvas = app.track_canvas
    tag = track_tag(label)
    b = canvas.bbox(tag) if tag else None
    if not b:
        return None
    x0, y0 = canvas.canvasx(0), canvas.canvasy(0)
    return [int(canvas.winfo_rootx() + b[0] - x0), int(canvas.winfo_rooty() + b[1] - y0), b[2] - b[0], b[3] - b[1]]


def track_row_box(*labels):
    """Bande de la frise qui contient ces trains (panneaux des voies compris)."""
    b = union(*[track_box(label) for label in labels])
    return [app.track_labels.winfo_rootx(), b[1] - 8, app.track_labels.winfo_width() + app.track_canvas.winfo_width(), b[3] + 16]


STEPS = []


def step(delay):
    def deco(fn):
        STEPS.append((delay, fn))
        return fn
    return deco


@step(3000)
def accueil():
    clock = [w for w in all_widgets(app) if isinstance(w, tk.Label) and str(w.cget("textvariable")) == str(app.clock_var)][0]
    pills = app.pill_sncf[0].master.master
    title = widget("LOGI REIMS")
    shot("01_accueil", marks=[
        (1, [0, 0, 175, app.winfo_rooty()], "droite"),
        (2, union(bbox(title.master), bbox(title.master.master.winfo_children()[0])), "haut"),
        (3, bbox(pills), "haut"),
        (4, bbox(clock.master), "haut"),
        (5, find("Ouvrir le programme Excel"), "haut"),
        (6, union(find("Écart maximal"), find("Actualiser", root=widget("Écart maximal").master)), "haut"),
        (7, find(f"Carte {lc.SRC_NAME}"), "haut"),
        (8, union(*[bbox(label.master) for label, _line in app.tab_buttons]), "haut"),
    ])


@step(200)
def ouvrir():
    app.open_file()


@step(3000)
def saisie_retard():
    tree = app.departure_tree
    key = row_key(tree, "839719", 3)
    tree.selection_set(key)
    show_row(tree, key)
    app._edit_departure()
    dlg = last_toplevel()
    dlg.geometry("+525+300")
    entries = [w for w in all_widgets(dlg) if isinstance(w, lc.ttk.Entry)]
    entries[0].delete(0, "end")
    entries[0].insert(0, "10")
    app.after(600, lambda: (shot("05_dialogue_retard", win_region(dlg)),
                            app.after(200, lambda: [b for b in all_widgets(dlg) if isinstance(b, lc.ttk.Button) and b.cget("text") == "Enregistrer"][0].invoke())))


@step(2000)
def annulation_voie():
    tree = app.departure_tree
    tree.selection_set(row_key(tree, "839607", 3))
    app._toggle_cancelled()
    # Voie modifiée à la main : le 2709 passe de la voie D à la voie C.
    app.track_changes[row_key(tree, "2709", 3)] = "C"
    app._save_departure_settings()
    app._refresh_departures()
    app._tracks_changed()
    tree.selection_remove(tree.selection())


@step(1000)
def departs():
    app.select_tab(0)
    tree = app.departure_tree
    tree.yview_moveto(0)
    app.update()
    status = [w for w in all_widgets(app) if isinstance(w, lc.ttk.Label) and str(w.cget("textvariable")) == str(app.api_status)][0]
    zone = widget("Destinations")
    shot("02_departs", marks=[
        (1, union(bbox(zone), *[bbox(w) for w in zone.master.winfo_children() if isinstance(w, lc.ttk.Combobox)]), "haut"),
        (2, find("Actualiser maintenant"), "haut"),
        (3, union(find("Se connecter à SNCF Live"), find("Source SNCF Live")), "haut"),
        (4, find("Destinations & colonnes"), "haut"),
        (5, find("Tester l’alerte"), "haut"),
        (6, bbox(status), "droite"),
        (7, bbox(widget("DÉPARTS À SURVEILLER").master.master.master), "haut"),
        (8, cell_box(tree, "2716", "source"), "droite"),
        (9, cell_box(tree, "839714", "source"), "droite"),
        (10, cell_box(tree, "2709", "voie"), "haut"),
        (11, cell_box(tree, "839607", "statut"), "haut"),
        (12, cell_box(tree, "839719", "source"), "droite"),
    ])


@step(600)
def clic_droit():
    tree = app.departure_tree
    box = cell_box(tree, "839714")
    tree.selection_set(row_key(tree, "839714", 3))
    app.departure_menu.post(box[0] + 420, box[1] + box[3] // 2)
    app.after(400, lambda: (shot("04_menu_clic_droit", [box[0] + 120, box[1] - 120, 760, 300], [(1, bbox(app.departure_menu), "droite")]),
                            app.departure_menu.unpost(), tree.selection_remove(tree.selection())))


@step(1200)
def convergences():
    app.select_tab(1)
    app.update()
    res = app.results
    first = res.get_children()[0]
    b = res.bbox(first)
    status = [w for w in all_widgets(app) if isinstance(w, lc.ttk.Label) and str(w.cget("textvariable")) == str(app.status)][0]
    shot("06_convergences", marks=[
        (1, bbox(widget("PAIRES À EXAMINER").master.master.master), "haut"),
        (2, union(find("Écart maximal"), find("Actualiser", root=widget("Écart maximal").master)), "haut"),
        (3, [res.winfo_rootx() + b[0], res.winfo_rooty() + b[1], b[2], b[3]], "gauche"),
        (4, [res.winfo_rootx() + c[0], res.winfo_rooty() + c[1], c[2], c[3]] if (c := res.bbox(first, "ecart_estime")) else None, "haut"),
        (5, bbox(status), "droite"),
    ])


@step(1500)
def voies():
    # Fenêtre plus haute (grand écran) : les huit voies tiennent sans défiler.
    app.geometry("1440x905+0+0")
    app.select_tab(2)
    app.update()
    app.after(300, voies_selection)


def voies_selection():
    app._select_track_item(track_tag("839913 → 839918"))
    app.update()
    strip = app.track_sign.master
    shot("17_voies", marks=[
        (1, union(bbox(app.track_count), bbox(app.track_conflicts)), "gauche"),
        (2, union(find("Zoom"), find("Maintenant")), "haut"),
        (3, bbox(widget("Séjour à quai").master), "haut"),
        (4, track_box("839913 → 839918"), "haut"),
        (5, track_box("839915 ▸ vers GRIL"), "droite"),
        (6, track_box("de GRIL ▸ 839703"), "haut"),
        (7, track_box("839257 ▸ vers GRIL"), "droite"),
        (8, track_box("⇄ 2709"), "haut"),
        (9, track_box("▸ 839607"), "gauche"),
        (10, track_box("839610 → 839609"), "gauche"),
        (11, bbox(strip), "haut"),
    ])


@step(2500)
def voies_menu():
    tag = track_tag("839915 ▸ vers GRIL")
    box = track_box("839915 ▸ vers GRIL")
    event = type("Evenement", (), {"x_root": box[0] + 30, "y_root": box[1] + box[3] // 2})()
    before = set(str(w) for w in app.winfo_children())
    original = tk.Menu.tk_popup
    tk.Menu.tk_popup = lambda self, x, y, entry="": self.post(x, y)  # sans saisie du pointeur sous Xvfb
    try:
        app._track_menu(tag, event)
    finally:
        tk.Menu.tk_popup = original
    menu = [w for w in app.winfo_children() if isinstance(w, tk.Menu) and str(w) not in before][-1]
    app.update()
    menu.tk.call(menu, "postcascade", 2)
    sub = app.nametowidget(menu.entrycget(2, "menu"))

    def capture():
        mb, sb = bbox(menu), bbox(sub)
        region = union(mb, sb, [box[0] - 40, box[1] - 30, 80, 60])
        region = [region[0] - 30, region[1] - 30, region[2] + 60, region[3] + 60]
        shot("18_voies_menu", region, [(1, mb, "gauche"), (2, sb, "droite")])
        sub.unpost()
        menu.unpost()
        o = app.track_items[tag]
        app._set_train_track(o, "F")
        app.after(800, apres)

    def apres():
        # Zoom maximal (bouton « + »), frise calée sur 08:40 : les deux voies en gros plan.
        app.track_zoom = 12
        app._render_tracks()
        first, last, _height = app._track_geometry
        app.track_canvas.xview_moveto((8 * 60 + 40 - first) * 12 / ((last - first) * 12 + 60))
        app.update()
        band = track_row_box("839913 → 839918", "⇄ 839915 ▸ vers GRIL", "839257 ▸ vers GRIL")
        shot("19_voies_deplace", [band[0], band[1] - 4, 980, band[3] + 8],
             [(1, track_box("⇄ 839915 ▸ vers GRIL"), "droite"), (2, track_box("839913 → 839918"), "haut")])
    app.after(500, capture)


# Dévoiement : le 839714 prend 21 min de retard (saisi dans la fiche) et bloque
# le 839655 sur la voie G ; « Proposer » le met sur la voie A. Les saisies
# d'avant sont rétablies ensuite (les captures suivantes n'en dépendent pas).
DEVOIEMENT = {}


def text_box(w):
    """Cadre du seul texte d'une étiquette étirée sur toute la largeur."""
    w.update_idletasks()
    return [w.winfo_rootx(), w.winfo_rooty(), min(w.winfo_reqwidth(), w.winfo_width()), w.winfo_height()]


def devoiement_unite(train):
    return next(u for u in lc.devoiement_units(app._devoiement_bars()) if u["train"] == train)


@step(2500)
def devoiement():
    DEVOIEMENT["avant"] = (dict(app.manual_delays), dict(app.track_changes))
    app.geometry("1440x880+0+0")
    app.select_tab(3)
    part = next(b["arrival_part"] for b in devoiement_unite("839714")["bars"] if b.get("arrival_part"))
    app._apply_devoiement_changes([], (part["key"], 21))
    app._propose_devoiement()
    app.update()
    problems, units = app.devoiement_problems_tree, app.devoiement_units_tree
    status = [w for w in all_widgets(app) if isinstance(w, lc.ttk.Label)
              and str(w.cget("textvariable")) == str(app.devoiement_status)][0]
    first = problems.get_children()[0]
    b = problems.bbox(first)
    row = next(k for k in units.get_children() if units.item(k, "values")[1] == "839714")
    show_row(units, row)
    app.update()
    r = units.bbox(row)
    shot("21_devoiement", marks=[
        (1, [problems.winfo_rootx() + b[0], problems.winfo_rooty() + b[1], b[2], b[3]], "gauche"),
        (2, find("Proposer"), "haut"),
        (3, text_box(app.devoiement_text), "droite"),
        (4, bbox(app.devoiement_apply), "haut"),
        (5, [units.winfo_rootx() + r[0], units.winfo_rooty() + r[1], r[2], r[3]] if r else None, "gauche"),
        (6, text_box(status), "droite"),
    ])


@step(1500)
def devoiement_fiche():
    dlg = app._open_devoiement_sheet(devoiement_unite("839714")["id"])
    dlg.update()
    # Un peu de marge à droite : place pour la pastille du repère 2.
    dlg.geometry(f"{dlg.winfo_reqwidth() + 40}x{dlg.winfo_reqheight()}+430+150")
    dlg.update()
    buttons = {w.cget("text"): w for w in all_widgets(dlg) if isinstance(w, lc.ttk.Button)}
    buttons["A"].invoke()

    def capture():
        entry = [w for w in all_widgets(dlg) if isinstance(w, lc.ttk.Entry)][0]
        effect = [w for w in all_widgets(dlg) if isinstance(w, tk.Label) and w.cget("text").startswith("Voie A")][0]
        shot("22_devoiement_fiche", win_region(dlg), [
            (1, union(bbox(entry), bbox(entry.master.winfo_children()[-1])), "droite"),
            (2, union(*[bbox(buttons[t]) for t in lc.CHOOSABLE_TRACKS], bbox(buttons["Programme (voie G)"])), "droite"),
            (3, text_box(effect), "droite"),
            (4, bbox(buttons["Appliquer"]), "haut"),
        ])
        dlg.grab_release()
        dlg.destroy()
    app.after(600, capture)


@step(1500)
def devoiement_applique():
    app._apply_devoiement_proposal()
    app.update()
    card = app.devoiement_text.master
    problems = app.devoiement_problems_tree
    top = problems.master.master
    region = [0, top.winfo_rooty() - 10, 1440, card.winfo_rooty() + card.winfo_height() + 12 - top.winfo_rooty() + 10]
    shot("23_devoiement_applique", region, [
        (1, bbox(problems), "gauche"),
        (2, text_box(app.devoiement_text), "droite"),
    ])
    delays, tracks = DEVOIEMENT["avant"]
    app.manual_delays.clear()
    app.manual_delays.update(delays)
    app.track_changes.clear()
    app.track_changes.update(tracks)
    app._save_departure_settings()
    app._refresh_departures()
    app._tracks_changed()


@step(2500)
def comparaison():
    app.geometry("1440x880+0+0")
    app.select_tab(4)
    tree = app.compare_tree
    tree.yview_moveto(0)
    app.update()
    status = [w for w in all_widgets(app) if isinstance(w, lc.ttk.Label) and str(w.cget("textvariable")) == str(app.tchoo_status)][0]
    foot = [w for w in all_widgets(app) if isinstance(w, lc.ttk.Label) and str(w.cget("textvariable")) == str(app.compare_status)][0]
    shot("07_comparaison", marks=[
        (1, union(find("Afficher"), *[bbox(w) for w in widget("Afficher").master.winfo_children() if isinstance(w, lc.ttk.Combobox)]), "haut"),
        (2, find(f"Actualiser {lc.SRC_NAME}"), "haut"),
        (3, find("Appliquer les retards"), "haut"),
        (4, bbox(status), "droite"),
        (5, bbox(widget("TRAINS CONCORDANTS").master.master.master), "haut"),
        (6, cell_box(tree, "2716", "constat"), "haut"),
        (7, cell_box(tree, "839262", "constat"), "haut"),
        (8, bbox(foot), "droite"),
    ])


@step(600)
def comparaison_ecarts():
    app.compare_filter.set("Écarts et retards uniquement")
    app._render_comparison()
    shot("08_comparaison_ecarts", marks=[(1, union(find("Afficher"), *[bbox(w) for w in widget("Afficher").master.winfo_children() if isinstance(w, lc.ttk.Combobox)]), "haut")])
    app.compare_filter.set("Tous les trains")
    app._render_comparison()


@step(600)
def menu_options():
    _bar, m = menus()
    opt = m["Options"]
    opt.post(8, 24)

    def capture():
        y0 = opt.winfo_rooty()

        def entry_box(first, last):
            top = y0 + opt.yposition(first)
            bottom = y0 + (opt.yposition(last + 1) if last + 1 <= opt.index("end") else opt.winfo_height())
            return [opt.winfo_rootx() + 2, top, opt.winfo_width() - 4, bottom - top]
        shot("09_menu_options", [0, 0, 640, opt.winfo_rooty() + opt.winfo_height() + 16],
             [(1, entry_box(0, 2), "droite"), (2, entry_box(3, 3), "droite"), (3, entry_box(5, 5), "droite"), (4, entry_box(7, 8), "droite")])
    app.after(300, capture)


@step(800)
def menu_touche():
    _bar, m = menus()
    opt = m["Options"]
    sub = app.nametowidget(opt.entrycget(1, "menu"))
    sub.post(opt.winfo_rootx() + opt.winfo_width() - 2, opt.winfo_rooty() + opt.yposition(1))
    app.after(300, lambda: (shot("10_menu_touche", [0, 0, 760, 320], [(1, bbox(sub), "droite")]), sub.unpost(), opt.unpost()))


@step(800)
def menu_aide():
    _bar, m = menus()
    aide = m["Aide"]
    bar = app.nametowidget(app["menu"])
    x = 8 + sum(len(bar.entrycget(i, "label")) for i in range(bar.index("end") + 1) if bar.type(i) == "cascade" and bar.entrycget(i, "label") != "Aide") * 9 + 40
    aide.post(x, 24)
    app.after(300, lambda: (shot("09b_menu_aide", [0, 0, 640, aide.winfo_rooty() + aide.winfo_height() + 16], [(1, bbox(aide), "droite")]), aide.unpost()))


@step(800)
def aide():
    app._open_user_manual()
    dlg = last_toplevel()
    dlg.geometry("780x780+330+60")
    app.after(500, lambda: (shot("11_aide", win_region(dlg)), dlg.destroy()))


@step(1200)
def reglages():
    app._open_data_settings()
    dlg = last_toplevel()
    dlg.geometry("+415+180")
    tabs = [w for w in all_widgets(dlg) if isinstance(w, lc.ttk.Notebook)][0]

    def second():
        tabs.select(1)
        app.after(300, lambda: (shot("12b_reglages_colonnes", win_region(dlg)), dlg.grab_release(), dlg.destroy()))
    app.after(500, lambda: (shot("12a_reglages_destinations", win_region(dlg)), app.after(200, second)))


@step(1500)
def uic():
    app._edit_tchoo_uic()
    dlg = last_toplevel()
    dlg.geometry("+500+300")
    app.after(500, lambda: (shot("13_gare_uic", win_region(dlg)), dlg.grab_release(), dlg.destroy()))


@step(1200)
def mise_a_jour():
    app._show_update_dialog({
        "version": "1.6.0",
        "notes": "Exemple : les nouveautés de la version sont décrites ici.",
        "download": "https://github.com/", "page": "https://github.com/",
    })
    dlg = last_toplevel()
    def button(text):
        return next(bbox(w) for w in all_widgets(dlg) if isinstance(w, lc.ttk.Button) and w.cget("text") == text)
    app.after(500, lambda: (shot("20_mise_a_jour", win_region(dlg), [(1, button("Télécharger"), "haut"), (2, button("Plus tard"), "haut"),
                                                                     (3, button("Voir la page"), "haut")]), dlg.destroy()))


@step(1200)
def erreur_reseau():
    good = lc.fetch_live_board
    lc.fetch_live_board = lambda uic=None: (None, f"{lc.SRC_NAME} inaccessible (accès direct : certificat HTTPS refusé (inspection du réseau de l'entreprise ?) ; via Windows : HTTP 403)")
    app.select_tab(4)
    app._request_tchoo()

    def capture():
        status = [w for w in all_widgets(app) if isinstance(w, lc.ttk.Label) and str(w.cget("textvariable")) == str(app.tchoo_status)][0]
        shot("14_erreur_reseau", [0, 0, 1440, status.winfo_rooty() + status.winfo_height() + 14],
             [(1, bbox(app.pill_tchoo[0].master), "haut"), (2, bbox(status), "droite")])
        lc.fetch_live_board = good
        app._request_tchoo()
    app.after(1500, capture)


@step(3000)
def alarmes():
    app.select_tab(0)
    # 08:50:30 : départ 839703 dans 3 min, 839610 attendu voie V à 08:55,
    # convergence 839653 (arrivée 08:52) / 839703.
    set_clock("2026-12-02 08:50:30")
    app.after(400, lambda: (app._refresh_departures(), app._monitor()))

    def capture():
        marks = []
        for n, category in ((1, "departure"), (2, "voie_v"), (3, "convergence")):
            group = app.alarmes_actives.get(category)
            if group:
                marks.append((n, bbox(group["widgets"][0][0]), "gauche"))
        group = app.alarmes_actives.get("departure")
        if group:
            ack = [w for w in group["widgets"][0][0].winfo_children() if isinstance(w, tk.Button)][0]
            marks.append((4, bbox(ack), "droite"))
        shot("15_alarmes", [0, 0, 1440, 900], marks)
    app.after(2600, capture)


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
