"""Train formé de deux rames, écrit sur deux lignes du programme (version 1.5.1).

Exemple du 23/12/2026 : le 839771 part à 22:00 voie F avec la rame du 839762 et
celle du 839671. Il compte pour un seul train : une ligne dans l'onglet Départs,
une alarme, et une voie ou un retard saisi vaut pour ses deux rames."""
import sys
from pathlib import Path
from types import SimpleNamespace

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import logi_convergences as lc  # noqa: E402

XLSX = Path(__file__).resolve().parents[1] / "mobile" / "test" / "donnees" / "programme_deux_rames.xlsx"
CLE_1, CLE_2 = "Programme:8:839771", "Programme:9:839771"
CLES_VOIE_F = {"Programme:5:839762", "Programme:7:839671", CLE_1, CLE_2}


def _occupations(track_changes=(), cancelled=()):
    rows = lc.link_material(lc.workbook_schedule_full(XLSX)["occupations"])
    return lc.track_occupations(lc.apply_track_entries(rows, dict(track_changes), set(cancelled)))


def _barre(occupations, arrivee):
    return next(o for o in occupations if o["train"] == f"{arrivee} → 839771")


# --- Onglet Départs ---

def test_deux_lignes_du_meme_depart_reunies():
    source = lc._legacy_departures(XLSX)
    jumeaux = lc.departure_twins(source)
    assert jumeaux[CLE_1] == jumeaux[CLE_2] == [CLE_1, CLE_2]


def test_departs_differents_non_reunis():
    source = [("P", 5, 100, 0.5, "A", "LAON"), ("P", 6, 100, 0.5, "B", "LAON"),   # autre voie
              ("P", 7, 100, 0.6, "A", "LAON"), ("P", 8, 101, 0.5, "A", "LAON"),   # autre heure, autre train
              ("P", 9, None, 0.5, "A", "LAON"), ("P", 10, 100, None, "A", "LAON")]
    assert lc.departure_twins(source) == {f"P:{n}:{t}": [f"P:{n}:{t}"] for n, t in ((5, 100), (6, 100), (7, 100), (8, 101))}
    # Voie notée occupée sur une seule des deux lignes : même départ.
    source = [("P", 5, 100, 0.5, "F", "LAON"), ("P", 6, 100, 0.5, "FOQP", "LAON")]
    assert lc.departure_twins(source)["P:6:100"] == ["P:5:100", "P:6:100"]


def test_saisies_reunies_d_un_depart():
    cles = [CLE_1, CLE_2]
    assert lc.departure_entries(cles, {}, {}, set()) == (0, "", False)
    # Une saisie faite avant la 1.5.1 sur une seule ligne est quand même lue.
    assert lc.departure_entries(cles, {CLE_2: 12}, {CLE_2: "G"}, {CLE_2}) == (12, "G", False)
    # Annulé seulement si ses deux rames le sont.
    assert lc.departure_entries(cles, {}, {}, {CLE_1, CLE_2})[2] is True


def test_une_seule_ligne_affichee_meme_si_la_premiere_est_incomplete():
    """Terminus absent (ou hors de la zone choisie) sur la première ligne : le
    train reste affiché, avec son alarme, grâce à la seconde."""
    def lignes(source, zone=None):
        return [(d["key"], d["keys"], d["dest"]) for d in lc.shown_departures(source, zone)]
    a, b = ("P", 5, 100, 0.5, "F", "LAON"), ("P", 6, 100, 0.5, "F", "SEDAN")
    cles = ["P:5:100", "P:6:100"]
    assert lignes([a, b]) == [("P:5:100", cles, "LAON")]
    assert lignes([(*a[:5], None), b]) == [("P:6:100", cles, "SEDAN")]
    assert lignes([a, b], ["Sedan"]) == [("P:6:100", cles, "SEDAN")]
    assert lignes([a, b], ["Paris"]) == []


class _Tableau:
    def selection(self):
        return (CLE_1,)


def _logiciel(**etat):
    rien = lambda *a, **k: None  # noqa: E731
    return SimpleNamespace(departure_tree=_Tableau(), departure_twins={CLE_1: [CLE_1, CLE_2], CLE_2: [CLE_1, CLE_2]},
                           _selected_departure=lambda: ("22:00", "22:00", "—", "839771", "F", "CHARLEVILLE", "", ""),
                           _save_departure_settings=rien, _refresh_departures=rien, _tracks_changed=rien, **etat)


def test_annuler_dans_departs_vaut_pour_les_deux_rames():
    app = _logiciel(manual_delays={}, track_changes={}, cancelled=set())
    lc.App._toggle_cancelled(app)
    assert app.cancelled == {CLE_1, CLE_2}
    lc.App._toggle_cancelled(app)
    assert app.cancelled == set()
    app.cancelled = {CLE_2}   # une seule rame annulée dans l'onglet Voies : le train part encore
    lc.App._toggle_cancelled(app)
    assert app.cancelled == {CLE_1, CLE_2}


def test_retard_de_la_fiche_devoiement_vaut_pour_les_deux_rames():
    etats = []
    app = _logiciel(manual_delays={}, track_changes={}, cancelled=set(),
                    devoiement_text=SimpleNamespace(configure=lambda **k: etats.append(k)),
                    devoiement_lines=SimpleNamespace(pack_forget=lambda: None),
                    devoiement_apply=SimpleNamespace(configure=lambda **k: None))
    lc.App._apply_devoiement_changes(app, [], (CLE_1, 20))
    assert app.manual_delays == {CLE_1: 20, CLE_2: 20}
    lc.App._apply_devoiement_changes(app, [], (CLE_2, 0))
    assert app.manual_delays == {}


# --- Onglet Occupation des voies ---

def test_changer_la_voie_deplace_les_deux_rames():
    occupations, voies = _occupations(), {}
    app = _logiciel(occupations=occupations, track_changes=voies)
    app._tracks_changed = lambda message=None: setattr(app, "message", message)
    lc.App._set_train_track(app, _barre(occupations, "839671"), "G")
    assert voies == {cle: "G" for cle in CLES_VOIE_F}
    assert app.message == "Trains 839762 → 839771 et 839671 → 839771 déplacés sur la voie G (programme : F)."
    apres = _occupations(voies)
    assert {o["track"] for o in apres if "839771" in o["train"]} == {"G"} and not any(o["conflict"] for o in apres)
    app.occupations = apres
    lc.App._set_train_track(app, _barre(apres, "839762"), "F")   # voie du programme : saisies effacées
    assert voies == {} and app.message == "Trains 839762 → 839771 et 839671 → 839771 remis sur leur voie du programme (F)."


def test_changer_la_voie_d_un_train_seul_comme_avant():
    occupations, voies = _occupations(), {}
    app = _logiciel(occupations=occupations, track_changes=voies)
    app._tracks_changed = lambda message=None: setattr(app, "message", message)
    seul = next(o for o in occupations if o["train"].startswith("839277"))
    lc.App._set_train_track(app, seul, "B")
    assert voies == {"Programme:6:839277": "B"}
    assert app.message == "Train 839277 → 770636 déplacé sur la voie B (programme : A)."


def test_annuler_une_rame_garde_l_autre():
    """L'autre rame arrive avec un autre train : elle reste sur la voie."""
    annules = set()
    lc.toggle_cancelled_entry(annules, _barre(_occupations(), "839671"))
    apres = _occupations(cancelled=annules)
    assert _barre(apres, "839671")["cancelled"] and not _barre(apres, "839762")["cancelled"]


# --- Onglet Comparaison ---

def test_un_seul_depart_dans_la_comparaison():
    rows = lc.workbook_schedule_full(XLSX)["occupations"]
    programme = lc.comparison_programme(lc._legacy_departures(XLSX), rows)
    assert [(p["kind"], p["minutes"]) for p in programme if str(p["train"]) == "839771"] == [("Départ", 1320)]
