"""Affichage net (version 1.5.0) : facteur d'échelle de Windows, tailles en
pixels agrandies, fenêtres bornées à l'écran."""
import inspect
import re
import sys
from pathlib import Path
from types import SimpleNamespace

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
sys.path.insert(0, str(Path(__file__).resolve().parent))

import logi_convergences as lc  # noqa: E402
from test_occupation_voies import _ligne  # noqa: E402

SOURCE = (Path(__file__).resolve().parents[1] / "logi_convergences.py").read_text(encoding="utf-8")
E_ACCESSDENIED = -2147024891   # déclaration déjà faite (manifeste, appel précédent)
E_INVALIDARG = -2147024809


class _Appel:
    """Fausse fonction Windows : note chaque appel, renvoie une valeur ou échoue."""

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


TAILLE_EN_DUR = re.compile(r"\b(padx|pady|padding|wraplength|rowheight|borderwidth|arrowsize|bd)=(?!0\b)[\d(]")
CADRE_EN_DUR = re.compile(r"tk\.Frame\(.*\b(width|height)=(?!0\b)\d")
FENETRE_EN_DUR = re.compile(r"\.(geometry|minsize)\(\s*(f?\"\d|\d)")


def lignes(motif):
    return [f"{n}: {texte.strip()[:120]}" for n, texte in enumerate(SOURCE.splitlines(), 1) if motif.search(texte)]


def test_aucune_marge_en_pixels_ecrite_en_dur():
    assert lignes(TAILLE_EN_DUR) == []


COLONNE_EN_DUR = re.compile(r"\.column\(.*\bwidth=(?!px\()(?!0\b)")
TEXTE_EN_DUR = re.compile(r"\b(spacing[123]|lmargin[12]|rmargin|highlightthickness)=(?!0\b)[\d(]")


def test_colonnes_des_tableaux_et_textes_a_l_echelle():
    assert lignes(COLONNE_EN_DUR) == []
    assert lignes(TEXTE_EN_DUR) == []


def test_aucune_taille_de_cadre_ou_de_fenetre_en_dur():
    assert lignes(CADRE_EN_DUR) == []
    assert lignes(FENETRE_EN_DUR) == []


def test_fenetres_d_alarme_a_l_echelle():
    boites = {c: lc.alarm_popup_geometry(c, 0, 0, 2880, 1800, scale=1.5) for c in ("departure", "voie_v", "convergence")}
    assert boites["departure"] == (1140, 576, 870, 18)
    assert boites["voie_v"] == (1140, 576, 870, 612)
    assert boites["convergence"] == (1140, 576, 870, 1206)
    assert lc.alarm_popup_geometry("departure", 0, 0, 1920, 1040) == (760, 330, 580, 12)


CANEVAS_EN_DUR = re.compile(r"tk\.Canvas\(.*\b(width|height)=(?!0\b)\d")
# webview.create_window : fenêtre de la carte, qui gère elle-même son échelle.
TRAIT_EN_DUR = re.compile(r"(?<!webview\.)\b(create_\w+|round_rect)\(.*\bwidth=(?!0\b)\d")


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
