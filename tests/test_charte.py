"""Charte graphique 1.4.0 : couleurs et police de signalétique."""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import logi_convergences as lc  # noqa: E402

# Valeurs de la charte validée (maquettes 1.4.0).
CHARTE_ATTENDUE = {
    "bleu_nuit": "#0B1F3A",
    "jaune_signal": "#FFC400",
    "bleu_quai": "#2952A3",
    "rouge_alerte": "#B0122C",
    "orange_retard": "#9A4D00",
    "gris_annule": "#E3E6EA",
    "sarcelle": "#0F766E",
    "violet": "#6D28D9",
    "vert_source": "#2FBF71",
    "fond": "#F2F3F5",
    "encre": "#13171F",
    "encre_douce": "#5F6672",
}


def test_police_de_signaletique():
    assert lc.pick_ui_font(["Arial", "Bahnschrift", "Segoe UI"]) == "Bahnschrift"
    assert lc.pick_ui_font(["Arial", "Segoe UI"]) == "Segoe UI"
    assert lc.pick_ui_font([]) == "Segoe UI"


def test_charte_du_pc():
    assert lc.CHARTE == CHARTE_ATTENDUE
    assert (lc.C_NAVY, lc.C_BG, lc.C_TEXT, lc.C_MUTED) == ("#0B1F3A", "#F2F3F5", "#13171F", "#5F6672")


def test_police_des_titres_et_chiffres():
    # Graisse « semi-grasse » de la même famille quand Windows la fournit.
    assert lc.pick_semibold_font(["Bahnschrift", "Bahnschrift SemiBold"], "Bahnschrift") == "Bahnschrift SemiBold"
    assert lc.pick_semibold_font(["Segoe UI", "Segoe UI Semibold"], "Segoe UI") == "Segoe UI Semibold"
    assert lc.pick_semibold_font(["Segoe UI"], "Segoe UI") == "Segoe UI"


def _occ(**autres):
    o = {"kind": "sejour", "start": 600, "end": 640, "cancelled": False, "conflict": False}
    o.update(autres)
    return o


def test_couleur_des_barres_de_voie():
    # Séjour à quai : bleu plein ; déjà passé : bleu pâle (seulement si l'heure est connue).
    assert lc.track_bar_kind(_occ(), 620) == "sejour"
    assert lc.track_bar_kind(_occ(), 641) == "passe"
    assert lc.track_bar_kind(_occ(), None) == "sejour"
    assert lc.track_bar_kind(_occ(estimated=True), 620) == "estime"
    assert lc.track_bar_kind(_occ(conflict=True), 620) == "conflit"
    # Annulé l'emporte, puis « déjà passé » (un chevauchement fini n'est plus à traiter).
    assert lc.track_bar_kind(_occ(conflict=True, cancelled=True), 620) == "annule"
    assert lc.track_bar_kind(_occ(conflict=True), 700) == "passe"
    # Arrivée seule / départ seul : trait sarcelle / violet.
    assert lc.track_bar_kind(_occ(kind="arrivee", end=600), 700) == "arrivee"
    assert lc.track_bar_kind(_occ(kind="depart", end=600), 500) == "depart"
    assert lc.track_bar_kind(_occ(kind="depart", conflict=True), 500) == "conflit"
    assert set(lc.TRACK_BAR_COLORS) == {"sejour", "passe", "estime", "conflit", "annule", "arrivee", "depart"}


def test_couleurs_des_alarmes():
    # Couleur de fond principale de chaque catégorie d'alarme = charte.
    assert lc.ALARM_COLORS["departure"][0] == lc.CHARTE["rouge_alerte"]
    assert lc.ALARM_COLORS["voie_v"][0] == lc.CHARTE["bleu_quai"]
    assert lc.ALARM_COLORS["convergence"][0] == lc.CHARTE["orange_retard"]


# Nom de chaque couleur de la charte dans l'appli Android (mobile/lib/ecrans/commun.dart).
NOMS_TELEPHONE = {
    "bleu_nuit": "cBleuNuit", "jaune_signal": "cJauneSignal", "bleu_quai": "cBleuQuai",
    "rouge_alerte": "cRougeAlerte", "orange_retard": "cOrangeRetard", "gris_annule": "cGrisAnnule",
    "sarcelle": "cSarcelle", "violet": "cViolet", "vert_source": "cVertSource",
    "fond": "cFond", "encre": "cEncre", "encre_douce": "cEncreDouce",
}


def test_charte_identique_sur_le_telephone():
    import re
    texte = (Path(__file__).resolve().parents[1] / "mobile" / "lib" / "ecrans" / "commun.dart").read_text(encoding="utf-8")
    dart = {nom: "#" + valeur.upper() for nom, valeur in re.findall(r"const (c\w+) = Color\(0xFF([0-9A-Fa-f]{6})\);", texte)}
    assert {cle: dart.get(nom) for cle, nom in NOMS_TELEPHONE.items()} == lc.CHARTE


def test_hauteur_fenetre_limitee_a_l_ecran():
    """Fenêtre « Destinations et colonnes Excel » : au moins 520 px, au plus
    la hauteur de l'écran moins 80 px (barre des tâches) ; l'écran l'emporte."""
    assert lc.fit_dialog_height(600, 1080) == 600
    assert lc.fit_dialog_height(400, 1080) == 520
    assert lc.fit_dialog_height(900, 768) == 688
    assert lc.fit_dialog_height(600, 560) == 480
