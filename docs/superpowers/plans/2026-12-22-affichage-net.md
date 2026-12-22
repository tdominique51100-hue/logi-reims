# Texte net, voies lisibles, onglets délimités — plan de réalisation

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Rendre le logiciel PC net sur un écran Windows agrandi (125 %, 150 %…), faciliter le suivi des voies dans « Occupation des voies » et délimiter les onglets.

**Architecture:** Le logiciel se déclare « conscient de l'échelle du système » avant de créer la fenêtre Tk, lit le facteur (points par pouce ÷ 96) et fait passer chaque taille en pixels par `px()`. Les polices, en points, suivent déjà toutes seules. La frise des voies reçoit des bandes alternées, un trait foncé entre voies et la lettre répétée à chaque heure ; la barre d'onglets devient une rangée de boutons encadrés.

**Tech Stack:** Python 3.12, Tkinter/ttk, ctypes (Windows), pytest, Xvfb + ImageMagick `import` pour les contrôles visuels.

**Spec:** `docs/superpowers/specs/2026-12-22-affichage-net-design.md`

## Global Constraints

- Logiciel PC seulement (`logi_convergences.py`) ; rien dans `mobile/`.
- Aucune nouvelle dépendance : `ctypes` seulement pour la déclaration Windows.
- Version inchangée : 1.5.0, même branche `claude/alerte-voie-v`.
- À facteur 1 (écran à 100 %, Linux à 96 points par pouce), toutes les tailles restent celles d'aujourd'hui ; seuls changent les bandes de voies et les onglets.
- `layout_track` garde exactement ses résultats actuels avec son échelle par défaut (même règle que l'appli Android).
- Si Windows refuse la déclaration, le logiciel démarre et fonctionne comme aujourd'hui (facteur 1).
- Mode `--carte` (fenêtre pywebview) non touché.
- Textes affichés en français.
- Contrôles à chaque tâche : `$PY -m pytest -q tests` (tout passe) et `$PY -m pyflakes logi_convergences.py` (seul l'avertissement déjà toléré « local variable 'train' »).
- Commits : `git commit -F - <<'EOF' … EOF`, message en français, avec les lignes
  `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>` et
  `Claude-Session: https://claude.ai/code/session_012sU6BWnm16LNAou7JV89ZV` ; `git push origin claude/alerte-voie-v` après chaque tâche.

`PY=/tmp/claude-0/s/597344177313/scratchpad/venv/bin/python`

## Review Focus

1. **Tailles calculées hors du garde statique** (`width - 52`, `event.width - 4`, `max(200, …)`, décalages de dessin) : à 150 %, aucun texte coupé ni chevauchant. Couvert par le rapport « textes coupés » de `tests/verif_echelle.py` à 144 comparé à 96 (tâches 2 et 3).
2. **Écran plus petit que la fenêtre agrandie** (portable 1366 × 768 à 125 %) : fenêtre principale et boîtes de dialogue bornées à la zone utile de l'écran. Tests `test_taille_bornee_a_l_ecran` (tâche 1) et garde `test_aucune_taille_de_cadre_ou_de_fenetre_en_dur` (tâche 2).
3. **Windows refuse ou ignore la déclaration** (déjà déclarée, ancienne version, fonction absente) : pas d'erreur, facteur cohérent. Tests de `enable_dpi_awareness` (tâche 1).
4. **Zoom et « Maintenant » de la frise à 150 %** : le défilement vers l'heure actuelle et la largeur de la frise utilisent les pixels par minute à l'échelle. Test `test_frise_utilise_le_zoom_a_l_echelle` (tâche 3).
5. **Parité avec l'appli Android** : `layout_track` à l'échelle 1 inchangé, et agrandissement uniforme à 1,5. Tests existants de `test_occupation_voies.py` + `test_mise_en_page_de_la_frise_a_l_echelle` (tâche 3).

---

### Task 1: Facteur d'échelle, déclaration à Windows, fenêtre principale

**Files:**
- Modify: `logi_convergences.py` (fonctions de module près de `fit_dialog_height` ; `App.__init__` ; `main`)
- Create: `tests/test_echelle.py`
- Create: `tests/verif_echelle.py` (contrôle visuel manuel, non lancé par pytest)

**Interfaces:**
- Produces:
  - `UI_SCALE = 1.0` (global de module, fixé dans `App.__init__`)
  - `ui_scale_factor(pixels_per_inch) -> float`
  - `scaled(value, factor)` : int → int, float → float, tuple/list → tuple
  - `px(value)` = `scaled(value, UI_SCALE)`
  - `enable_dpi_awareness(os_name=None, windll=None) -> bool`
  - `fit_window_size(width, height, area_width, area_height) -> tuple[int, int]`
  - `App._set_size(window, width, height, min_width=None, min_height=None)` : tailles de base (à 100 %) → `px()` → bornées à la zone utile de l'écran principal (`monitor_work_areas(self)[0]`) → `geometry("LxH")` et, si donné, `minsize`.

- [ ] **Step 1: Écrire les tests**

```python
"""Affichage net (version 1.5.0) : facteur d'échelle de Windows, tailles en
pixels agrandies, fenêtres bornées à l'écran."""
import re
import sys
from pathlib import Path
from types import SimpleNamespace

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import logi_convergences as lc  # noqa: E402

SOURCE = (Path(__file__).resolve().parents[1] / "logi_convergences.py").read_text(encoding="utf-8")
E_ACCESSDENIED = -2147024891   # déclaration déjà faite (manifeste, appel précédent)
E_INVALIDARG = -2147024809


class _Appel:
    def __init__(self, journal, nom, retour, echoue=False):
        self.journal, self.nom, self.retour, self.echoue = journal, nom, retour, echoue

    def __call__(self, *args):
        self.journal.append((self.nom, args))
        if self.echoue:
            raise OSError("refusé")
        return self.retour


def faux_windll(journal, shcore=0, user32=1, sans_shcore=False, shcore_echoue=False):
    w = SimpleNamespace(user32=SimpleNamespace(SetProcessDPIAware=_Appel(journal, "user32", user32)))
    if not sans_shcore:
        w.shcore = SimpleNamespace(SetProcessDpiAwareness=_Appel(journal, "shcore", shcore, shcore_echoue))
    return w


def test_facteur_selon_les_points_par_pouce():
    assert lc.ui_scale_factor(96) == 1.0
    assert lc.ui_scale_factor(95.9) == 1.0
    assert lc.ui_scale_factor(120) == 1.25
    assert lc.ui_scale_factor(144) == 1.5
    assert lc.ui_scale_factor(192) == 2.0


def test_facteur_borne_et_valeurs_invalides():
    assert lc.ui_scale_factor(72) == 1.0
    assert lc.ui_scale_factor(600) == 3.0
    for mauvais in (None, 0, -5, float("nan"), "x"):
        assert lc.ui_scale_factor(mauvais) == 1.0


def test_mise_a_l_echelle_d_une_taille():
    assert lc.scaled(12, 1.0) == 12
    assert lc.scaled(12, 1.5) == 18
    assert lc.scaled(5, 1.5) == 8          # 7,5 arrondi au-dessus
    assert lc.scaled(1, 1.25) == 1
    assert lc.scaled(1, 1.5) == 2
    assert lc.scaled(0, 2.0) == 0
    assert lc.scaled(-4, 1.5) == -6
    assert lc.scaled((0, 12, 0, 10), 1.5) == (0, 18, 0, 15)
    assert lc.scaled(2.5, 2.0) == 5.0 and isinstance(lc.scaled(2.5, 2.0), float)


def test_px_suit_le_facteur_de_l_ecran(monkeypatch):
    monkeypatch.setattr(lc, "UI_SCALE", 1.5)
    assert lc.px(10) == 15
    assert lc.px((0, 2)) == (0, 3)


def test_taille_bornee_a_l_ecran():
    assert lc.fit_window_size(1440, 880, 1920, 1032) == (1440, 880)
    assert lc.fit_window_size(2160, 1320, 1920, 1032) == (1920, 1032)
    assert lc.fit_window_size(1800, 1100, 1366, 728) == (1366, 728)
    assert lc.fit_window_size(1440, 880, 0, 0) == (1440, 880)   # écran inconnu : taille demandée


def test_declaration_sans_effet_hors_windows():
    journal = []
    assert lc.enable_dpi_awareness(os_name="posix", windll=faux_windll(journal)) is False
    assert journal == []


def test_declaration_au_niveau_du_systeme():
    journal = []
    assert lc.enable_dpi_awareness(os_name="nt", windll=faux_windll(journal)) is True
    assert journal == [("shcore", (1,))]
    journal = []
    assert lc.enable_dpi_awareness(os_name="nt", windll=faux_windll(journal, shcore=E_ACCESSDENIED)) is True
    assert journal == [("shcore", (1,))]


def test_declaration_de_repli_puis_echec_sans_erreur():
    journal = []
    assert lc.enable_dpi_awareness(os_name="nt", windll=faux_windll(journal, sans_shcore=True)) is True
    assert journal == [("user32", ())]
    journal = []
    assert lc.enable_dpi_awareness(os_name="nt", windll=faux_windll(journal, shcore=E_INVALIDARG)) is True
    assert journal == [("shcore", (1,)), ("user32", ())]
    journal = []
    assert lc.enable_dpi_awareness(os_name="nt", windll=faux_windll(journal, shcore_echoue=True, user32=0)) is False
    assert journal == [("shcore", (1,)), ("user32", ())]
```

- [ ] **Step 2: Lancer les tests, ils échouent**

Run: `$PY -m pytest -q tests/test_echelle.py`
Expected: FAIL (`AttributeError: module 'logi_convergences' has no attribute 'ui_scale_factor'` et suivants)

- [ ] **Step 3: Écrire les fonctions de module**

- `ui_scale_factor` : `round(ppi / 96, 2)` borné à [1.0, 3.0] ; toute valeur non numérique, nulle, négative ou NaN → 1.0.
- `scaled` : entier → `int(abs(v) * f + 0.5)` avec le signe, au moins 1 pour un entier positif, 0 reste 0 ; flottant → `v * f` ; tuple ou liste → tuple des éléments mis à l'échelle.
- `enable_dpi_awareness` : `os_name` par défaut `os.name`, `windll` par défaut `getattr(ctypes, "windll", None)`. Hors `"nt"` ou sans `windll` → `False` sans rien appeler. Sinon `windll.shcore.SetProcessDpiAwareness(1)` : retour 0 ou `E_ACCESSDENIED` → `True`. Toute autre valeur, ou une exception (`AttributeError`, `OSError`) → `windll.user32.SetProcessDPIAware()` : retour non nul → `True`, sinon ou exception → `False`. Aucune exception ne sort. Commentaire : niveau « système » et non « par écran », car Tk 8.6 ne redessine pas la fenêtre quand elle change d'écran.
- `fit_window_size` : chaque côté borné au côté de la zone si celui-ci est positif.

- [ ] **Step 4: Brancher dans le logiciel**

- `main()` : `enable_dpi_awareness()` juste avant `App().mainloop()` (pas dans la branche `--carte`).
- `App.__init__` : juste après `super().__init__()`, `global UI_SCALE` puis `UI_SCALE = ui_scale_factor(self.winfo_fpixels("1i"))`.
- Ajouter `App._set_size` (voir Interfaces) et remplacer `self.geometry("1440x880")` / `self.minsize(1120, 700)` par `self._set_size(self, 1440, 880, 1120, 700)`.

- [ ] **Step 5: Lancer les tests, ils passent**

Run: `$PY -m pytest -q tests`
Expected: tout passe (127 + 8 nouveaux)

- [ ] **Step 6: Écrire `tests/verif_echelle.py`**

Usage : `xvfb-run -a -s "-screen 0 2400x1500x24 -dpi <96|120|144>" $PY -I tests/verif_echelle.py <dossier_sortie> <board.json> <programme.xlsx>`.
Reprend les remplacements réseau de `docs/notice/outils/captures.py` (lignes 21–33 : tableau Carto Tchoo rejoué, SNCF Live simulé, pas de recherche de mise à jour, choix du fichier imposé, `monitor_work_areas` = `[(0, 0, 2400, 1500)]`), crée `App()`, ouvre le programme (`app.open_file()`), puis :
- pour chaque onglet 0 à 4 : `select_tab(i)`, capture `onglet_<i>.png` de la fenêtre (`import -window root -crop`) ;
- ouvre `_open_user_manual`, `_open_sncf_settings`, `_open_data_settings`, puis `_create_alarm_popup("Essai", "Train 839714 : départ dans 2 min, voie G", "departure")` ; capture chaque fenêtre (`fenetre_<nom>.png`) puis la ferme ;
- à chaque capture, liste les **textes coupés** : tout widget visible avec une option `text` non vide dont `winfo_reqwidth() > winfo_width() + 1` ou `winfo_reqheight() > winfo_height() + 1` ;
- écrit `rapport.txt` : facteur, taille de la fenêtre principale, puis une ligne `<capture> : « <texte> » demandé LxH, obtenu LxH` par texte coupé ;
- termine la fenêtre et sort.

- [ ] **Step 7: Contrôle de référence à 96, 120 et 144**

Run (pour d = 96, 120, 144) : `xvfb-run -a -s "-screen 0 2400x1500x24 -dpi $d" $PY -I tests/verif_echelle.py $S/echelle/avant_$d docs/notice/donnees/carto_tchoo_reims_2026-12-02.json mobile/test/donnees/programme_demo.xlsx`
Expected: à 96, facteur 1.0 et fenêtre 1440 × 880 ; à 120, facteur 1.25 et fenêtre 1800 × 1100 ; à 144, facteur 1.5 et fenêtre 2160 × 1320. Le rapport à 96 est la **référence** des textes coupés (gardée dans le dossier de travail du plan). À 120 et 144, des textes coupés sont attendus à ce stade (marges pas encore agrandies) : ne rien corriger ici.

- [ ] **Step 8: Commit**

```bash
git add logi_convergences.py tests/test_echelle.py tests/verif_echelle.py
git commit -F - <<'EOF'
Affichage net : facteur d'échelle de Windows et fenêtre principale à l'échelle
…
EOF
```

---

### Task 2: Marges, styles, boîtes de dialogue et alarmes à l'échelle

**Files:**
- Modify: `logi_convergences.py` (styles ttk, construction des onglets et des boîtes de dialogue, `alarm_popup_geometry`, `_create_alarm_popup`, `fit_dialog_height` appelée avec des valeurs à l'échelle)
- Test: `tests/test_echelle.py`

**Interfaces:**
- Consumes: `px`, `scaled`, `App._set_size` (tâche 1).
- Produces: `alarm_popup_geometry(category, left, top, screen_width, screen_height, scale=1.0)`.

- [ ] **Step 1: Écrire les tests**

```python
TAILLE_EN_DUR = re.compile(r"\b(padx|pady|padding|wraplength|rowheight|borderwidth|arrowsize|bd)=(?!0\b)[\d(]")
CADRE_EN_DUR = re.compile(r"tk\.Frame\(.*\b(width|height)=(?!0\b)\d")
FENETRE_EN_DUR = re.compile(r"\.(geometry|minsize)\(\s*(f?\"\d|\d)")


def lignes(motif):
    return [f"{n}: {texte.strip()[:120]}" for n, texte in enumerate(SOURCE.splitlines(), 1) if motif.search(texte)]


def test_aucune_marge_en_pixels_ecrite_en_dur():
    assert lignes(TAILLE_EN_DUR) == []


def test_aucune_taille_de_cadre_ou_de_fenetre_en_dur():
    assert lignes(CADRE_EN_DUR) == []
    assert lignes(FENETRE_EN_DUR) == []


def test_fenetres_d_alarme_a_l_echelle():
    boites = {c: lc.alarm_popup_geometry(c, 0, 0, 2880, 1800, scale=1.5) for c in ("departure", "voie_v", "convergence")}
    assert boites["departure"] == (1140, 576, 870, 18)
    assert boites["voie_v"] == (1140, 576, 870, 612)
    assert boites["convergence"] == (1140, 576, 870, 1206)
    assert lc.alarm_popup_geometry("departure", 0, 0, 1920, 1040) == (760, 330, 580, 12)
```

(La dernière ligne fige le résultat actuel à l'échelle 1 ; vérifier la valeur avec le code d'aujourd'hui avant de lancer les tests.)

- [ ] **Step 2: Lancer les tests, ils échouent**

Run: `$PY -m pytest -q tests/test_echelle.py`
Expected: FAIL — les deux gardes listent les lignes à reprendre (environ 150) ; `alarm_popup_geometry` refuse `scale`.

- [ ] **Step 3: Mettre à l'échelle**

- Chaque `padx`, `pady`, `padding`, `wraplength`, `rowheight`, `borderwidth`, `arrowsize`, `bd` littéral non nul passe par `px(...)` (tuples compris : `px((0, 12, 0, 0))`). Une valeur 0 s'écrit `0`.
- Chaque `tk.Frame(..., width=…, height=…)` littéral passe par `px(...)`.
- Chaque taille de boîte de dialogue passe par `self._set_size(dlg, L, H[, Lmin, Hmin])` ; `_open_data_settings` (hauteur déjà calculée en vrais pixels) : `dlg.geometry(f"{px(610)}x{fit_dialog_height(dlg.winfo_reqheight(), dlg.winfo_screenheight(), px(520), px(80))}")` ; les positions `+x+y` calculées depuis la fenêtre principale gardent leurs décalages, mis à l'échelle.
- Les tailles calculées (`wraplength=width - 52`, `max(200, event.width - 4)`, etc.) : chaque constante passe par `px()`.
- `alarm_popup_geometry` : 760, 320, 32, 430, 180, 48 et 12 passent par `scaled(v, scale)`. `_create_alarm_popup` lui passe `scale=UI_SCALE`, et `body_size = 15 if height >= px(400) else 13`.
- Les tailles de police (points) et les largeurs en caractères (`width=` des `Label`, `Button`, `Entry`, `Spinbox`, `Combobox`) ne changent pas.

- [ ] **Step 4: Lancer les tests, ils passent**

Run: `$PY -m pytest -q tests`
Expected: tout passe

- [ ] **Step 5: Contrôle visuel à 96 et 144**

Run: `tests/verif_echelle.py` à 96 et 144 (même commande que la tâche 1, dossiers `apres2_96`, `apres2_144`).
Expected: à 96, captures identiques à la référence (même rapport, comparaison `compare -metric AE` des captures = 0 hors onglet 2) ; à 144, rapport sans aucun texte coupé absent de la référence (hors dessins de l'onglet 2, traités tâche 3) ; regarder chaque capture à 144 : mêmes proportions qu'à 96.

- [ ] **Step 6: Commit**

```bash
git add logi_convergences.py tests/test_echelle.py
git commit -F - <<'EOF'
Affichage net : marges, boîtes de dialogue et alarmes à l'échelle de l'écran
…
EOF
```

---

### Task 3: Dessins à l'échelle (en-tête, légendes, panneaux, frise des voies)

**Files:**
- Modify: `logi_convergences.py` (`layout_track`, `_build_ui` logo, `_status_pill`, `_build_tracks_tab`, `_track_sign`, `_render_tracks`, `_draw_track_now`, `_scroll_tracks_to_now`, `_track_geometry` / largeur de frise, tout canevas)
- Test: `tests/test_echelle.py`

**Interfaces:**
- Consumes: `px`, `scaled`, `UI_SCALE` (tâche 1).
- Produces:
  - `layout_track(items, first, zoom, measure, scale=1.0)` : les marges 2, 3, 4, 6, 7, 9 multipliées par `scale` (flottant, sans arrondi).
  - `track_px_per_minute(zoom, scale) -> float` = `zoom * scale`, et `App._track_px_per_minute()` = `track_px_per_minute(self.track_zoom, UI_SCALE)`.
  - Les constantes de classe `TRACK_ROW_H = 52`, `TRACK_AXIS_H = 32`, `TRACK_ZOOMS` restent des valeurs à 100 % ; on écrit `px(self.TRACK_ROW_H)` au dessin.

- [ ] **Step 1: Écrire les tests**

```python
# (imports en tête de fichier : inspect, pytest, et
#  sys.path.insert(0, str(Path(__file__).resolve().parent)) puis
#  from test_occupation_voies import _ligne)
CANEVAS_EN_DUR = re.compile(r"tk\.Canvas\(.*\b(width|height)=(?!0\b)\d")
TRAIT_EN_DUR = re.compile(r"(create_\w+|round_rect)\(.*\bwidth=(?!0\b)\d")


def test_aucune_taille_de_canevas_ni_de_trait_en_dur():
    assert lignes(CANEVAS_EN_DUR) == []
    assert lignes(TRAIT_EN_DUR) == []


def _occupations():
    return lc.track_occupations([_ligne("A1", "D", 622, 630), _ligne("A2", "D", arrivee=624),
                                 _ligne("A3", "D", 630, 640), _ligne("A4", "D", depart=649)])


def test_mise_en_page_de_la_frise_a_l_echelle():
    a, na = lc.layout_track(_occupations(), 600, 4, lambda t: len(t) * 10)
    b, nb = lc.layout_track(_occupations(), 600, 4 * 1.5, lambda t: len(t) * 15, scale=1.5)
    assert na == nb
    for pa, pb in zip(a, b):
        assert pb["left"] == pytest.approx(pa["left"] * 1.5)
        assert pb["right"] == pytest.approx(pa["right"] * 1.5)
        assert (pb["lane"], pb["inside"]) == (pa["lane"], pa["inside"])


def test_frise_utilise_le_zoom_a_l_echelle():
    assert lc.track_px_per_minute(6, 1.5) == 9.0
    for nom in ("_render_tracks", "_scroll_tracks_to_now", "_draw_track_now"):
        assert "self.track_zoom" not in inspect.getsource(getattr(lc.App, nom)), nom
```

- [ ] **Step 2: Lancer les tests, ils échouent**

Run: `$PY -m pytest -q tests/test_echelle.py`
Expected: FAIL (lignes de canevas et de traits listées ; `layout_track` refuse `scale` ; `track_px_per_minute` absente)

- [ ] **Step 3: Mettre les dessins à l'échelle**

- Tailles des canevas, épaisseurs de trait (`width=`), rayons de `round_rect`, décalages et coordonnées écrits en dur dans les fonctions listées sous **Files** : par `px()` (flottants acceptés pour les coordonnées et les épaisseurs).
- Frise : `top, row_h = px(self.TRACK_AXIS_H), px(self.TRACK_ROW_H)` ; hauteur d'une voie chargée `max(row_h, count * px(22) + px(12))` ; colonne des panneaux `px(72)` ; `zoom = self._track_px_per_minute()` partout où l'on convertit des minutes en pixels (dessin, ligne « maintenant », défilement, largeur) ; `layout_track(..., zoom, label_font.measure, scale=UI_SCALE)`.
- Panneau de voie (`_track_sign`) : `size` par défaut `px(36)` côté appelant, seuil de police `size >= px(34)`, pastille d'alerte à l'échelle.

- [ ] **Step 4: Lancer les tests, ils passent**

Run: `$PY -m pytest -q tests`
Expected: tout passe, `tests/test_occupation_voies.py` compris (parité Android inchangée)

- [ ] **Step 5: Contrôle visuel à 96 et 144**

Run: `tests/verif_echelle.py` à 96 et 144 (dossiers `apres3_96`, `apres3_144`).
Expected: à 96, les 5 captures et les fenêtres identiques à la référence (`compare -metric AE` = 0) ; à 144, aucun texte coupé absent de la référence ; l'onglet Occupation des voies à 144 a les mêmes proportions qu'à 96 (panneaux, hauteur des voies, numéros des trains à côté de leurs barres, heures de l'axe).

- [ ] **Step 6: Commit**

```bash
git add logi_convergences.py tests/test_echelle.py
git commit -F - <<'EOF'
Affichage net : en-tête, légendes et frise des voies à l'échelle de l'écran
…
EOF
```

---

### Task 4: Voies faciles à suivre

**Files:**
- Modify: `logi_convergences.py` (constantes de couleur près de `C_SOFT_LINE` ; `_render_tracks` ; aide intégrée `_open_user_manual`, partie « 4. Occupation des voies »)
- Test: `tests/test_echelle.py`

**Interfaces:**
- Consumes: `px`, `App._track_px_per_minute` (tâches 1 et 3).
- Produces:
  - `C_TRACK_BAND = "#F2F4F7"`, `C_TRACK_SEPARATOR = "#C5CCD6"`, `C_TRACK_LETTER = "#AEB6C2"`, `C_TRACK_HOUR = "#D5DAE1"`, `C_TRACK_QUARTER = "#E9ECF0"`
  - `track_band_color(index) -> str` : rang pair → `C_CARD`, impair → `C_TRACK_BAND`
  - `track_letter_minutes(first, last) -> list[int]` : chaque heure pleine de `first` (inclus) à `last` (exclu)

- [ ] **Step 1: Écrire les tests**

```python
def test_une_voie_sur_deux_sur_fond_gris():
    assert [lc.track_band_color(i) for i in range(4)] == [lc.C_CARD, lc.C_TRACK_BAND, lc.C_CARD, lc.C_TRACK_BAND]
    assert lc.C_TRACK_BAND == "#F2F4F7"
    assert lc.C_TRACK_SEPARATOR == "#C5CCD6"


def test_lettre_de_voie_rappelee_a_chaque_heure():
    assert lc.track_letter_minutes(420, 660) == [420, 480, 540, 600]
    assert lc.track_letter_minutes(420, 480) == [420]
    assert lc.track_letter_minutes(1380, 1500) == [1380, 1440]


def test_mode_d_emploi_parle_des_bandes_de_voie():
    texte = inspect.getsource(lc.App._open_user_manual)
    assert "Une voie sur deux est sur fond gris" in texte
    assert "la lettre de la voie est rappelée à chaque heure pleine" in texte
```

- [ ] **Step 2: Lancer les tests, ils échouent**

Run: `$PY -m pytest -q tests/test_echelle.py`
Expected: FAIL (`track_band_color` absente…)

- [ ] **Step 3: Dessiner les bandes, les traits et les lettres**

Dans `_render_tracks`, pour chaque voie (rang `i`, haut `ty`, hauteur `h`), dans cet ordre, sous les trains :
1. bande pleine `track_band_color(i)` sur toute la largeur, dans la colonne des panneaux (0 à `px(72)`) et dans la frise ;
2. traits des heures (`C_TRACK_HOUR`) et des quarts d'heure (`C_TRACK_QUARTER`) au lieu de `C_BORDER` / `#F1F3F6` ;
3. trait de séparation en bas de chaque voie, couleur `C_TRACK_SEPARATOR`, épaisseur `px(1)`, dans les deux canevas (remplace `C_SOFT_LINE`) ;
4. pour chaque minute de `track_letter_minutes(first, last)` : la lettre de la voie, police `(UI_FONT_SEMI, 9)`, couleur `C_TRACK_LETTER`, ancrée en haut à gauche à `x(minute) + px(6)`, `ty + px(4)` ;
5. puis les trains, la sélection et la ligne « maintenant », inchangés. Panneau de voie dessiné par-dessus sa bande.

Aide intégrée, à la fin du texte de « 4. Occupation des voies » : « Une voie sur deux est sur fond gris et la lettre de la voie est rappelée à chaque heure pleine : on garde sa voie des yeux jusqu'au bout de la frise. » (garder exactement les deux morceaux testés).

- [ ] **Step 4: Lancer les tests, ils passent**

Run: `$PY -m pytest -q tests`
Expected: tout passe

- [ ] **Step 5: Contrôle visuel à 96 et 144**

Run: `tests/verif_echelle.py` à 96 et 144 (dossiers `apres4_96`, `apres4_144`) ; regarder `onglet_2.png`.
Expected: bandes alternées de la lettre jusqu'au bout, traits entre voies nettement visibles, lettre grise à chaque heure, trains et numéros lisibles par-dessus ; aucun nouveau texte coupé.

- [ ] **Step 6: Commit**

```bash
git add logi_convergences.py tests/test_echelle.py
git commit -F - <<'EOF'
Occupation des voies : bandes alternées, traits entre voies et lettre rappelée chaque heure
…
EOF
```

---

### Task 5: Onglets délimités

**Files:**
- Modify: `logi_convergences.py` (`_build_ui` barre d'onglets, `_tab_button`, `_refresh_tab_bar`)
- Test: `tests/test_echelle.py`

**Interfaces:**
- Consumes: `px` (tâche 1).
- Produces:
  - `C_TAB_HOVER = "#EEF1F5"`
  - `tab_colors(chosen, hover=False) -> tuple[str, str, str]` (fond, texte, cadre)
  - `App.tab_buttons` : liste de `(label, cell)` où `cell` est le cadre de l'onglet (`label.master` est `cell` : `docs/notice/outils/captures.py` s'en sert)

- [ ] **Step 1: Écrire le test**

```python
def test_couleurs_des_onglets():
    assert lc.tab_colors(True) == (lc.C_NAVY, "#FFFFFF", lc.C_NAVY)
    assert lc.tab_colors(True, hover=True) == (lc.C_NAVY, "#FFFFFF", lc.C_NAVY)
    assert lc.tab_colors(False) == (lc.C_CARD, lc.C_LABEL, lc.C_FIELD_BORDER)
    assert lc.tab_colors(False, hover=True) == (lc.C_TAB_HOVER, lc.C_NAVY, lc.C_FIELD_BORDER)
```

- [ ] **Step 2: Lancer le test, il échoue**

Run: `$PY -m pytest -q tests/test_echelle.py::test_couleurs_des_onglets`
Expected: FAIL (`tab_colors` absente)

- [ ] **Step 3: Construire les onglets encadrés**

- `_tab_button(bar, text, index)` : `cell = tk.Frame(bar, highlightthickness=px(1))` placé `side="left", padx=(0, px(6))` ; `label` dedans, `padx=px(18), pady=px(9)`, police `(UI_FONT, 11)` ; clic sur la cellule ou le texte → `select_tab(index)` ; survol d'un onglet non choisi → couleurs `tab_colors(False, hover=True)` ; sortie → `_refresh_tab_bar()`. Renvoie `(label, cell)`.
- `_refresh_tab_bar` : pour chaque onglet, `bg, fg, border = tab_colors(i == current)` appliqués à la cellule (`bg`, `highlightbackground`, `highlightcolor`) et au texte (`bg`, `fg`, police semi-grasse si choisi).
- Supprimer le trait de soulignement et la ligne grise de 1 px sous la barre ; la barre garde sa place au-dessus du contenu.

- [ ] **Step 4: Lancer les tests, ils passent**

Run: `$PY -m pytest -q tests`
Expected: tout passe

- [ ] **Step 5: Contrôle visuel à 96 et 144**

Run: `tests/verif_echelle.py` à 96 et 144 (dossiers `apres5_96`, `apres5_144`).
Expected: cinq boutons encadrés séparés, l'onglet choisi en bleu nuit texte blanc, aucun texte coupé dans la barre ; mêmes proportions à 144.

- [ ] **Step 6: Commit**

```bash
git add logi_convergences.py tests/test_echelle.py
git commit -F - <<'EOF'
Onglets délimités : boutons encadrés, onglet choisi en bleu nuit
…
EOF
```

---

### Task 6: Notice PC et description de la PR

**Files:**
- Modify: `docs/notice/notice.html`, `docs/notice/outils/captures.py` (seulement si un repère des onglets ou de la frise est mal placé), `docs/notice/img/*`, `docs/notice/annot/*`, `docs/Notice_Logi_Reims.pdf`
- Ne pas toucher : `docs/notice/android.html`, `docs/Notice_Logi_Reims_Android.pdf`, `mobile/`

- [ ] **Step 1: Textes de la notice**

- Légende 8 de la fenêtre principale : « L'onglet choisi est souligné. » → « L'onglet choisi est en bleu nuit. »
- Chapitre Occupation des voies, paragraphe « Une ligne par voie (A à G… » : ajouter « Une voie sur deux est sur fond gris et la lettre de la voie est rappelée à chaque heure pleine : on garde sa voie des yeux jusqu'au bout de la frise. »
- Encadré « Nouveau dans la version 1.5.0 », nouvelle puce : « <b>Affichage net</b> sur les écrans agrandis par Windows (125 %, 150 %…), <b>voies en bandes</b> faciles à suivre et <b>onglets</b> mieux délimités. »

- [ ] **Step 2: Captures et PDF**

Refaire les captures PC, l'annotation et le PDF avec les commandes de `docs/notice/LISEZ-MOI.md` (écran simulé à 96 points par pouce). Regarder chaque capture annotée : repère 8 sur la barre d'onglets, repères de l'onglet Occupation des voies à leur place ; corriger `captures.py` seulement si un repère est décalé.
Expected: 24 pages ; `pdftotext docs/Notice_Logi_Reims.pdf - | grep -c "bleu nuit\|Affichage net\|fond gris"` ≥ 3 ; aucune mention de « souligné » pour les onglets.

- [ ] **Step 3: Contrôles finaux**

Run: `$PY -m pytest -q tests` ; `$PY -m pyflakes logi_convergences.py` ; `git diff --stat <BASE de la tâche 1>..HEAD -- mobile/` ; `tests/verif_echelle.py` à 96, 120 et 144 (dossiers `final_96`, `final_120`, `final_144`).
Expected: tout passe ; seul l'avertissement « train » ; aucun fichier `mobile/` touché par ce plan ; à 120 et 144, aucun texte coupé absent de la référence, et les captures regardées une à une.

- [ ] **Step 4: Commit et description de la PR**

```bash
git add docs/notice
git commit -F - <<'EOF'
Notice PC : texte net, voies en bandes et onglets délimités
…
EOF
git push origin claude/alerte-voie-v
```

Puis compléter la description de la PR 15 (`gh api -X PATCH repos/tdominique51100-hue/logi-reims/pulls/15`) : section « Affichage » (texte net à l'échelle de Windows, voies en bandes avec lettre rappelée, onglets encadrés), ligne de contrôle « 125 % et 150 % vérifiés sur écran simulé ; rendu réel à confirmer sur le PC », sans retirer le reste.
