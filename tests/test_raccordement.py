"""Raccordement prévu, noté « OQP » (version 1.5.2).

« FOQP » dans la colonne Voie : le train arrive sur la voie F déjà occupée, en
général pour se raccorder au train à quai. Cette occupation est voulue : pas
d'alerte avec le train que le programme laisse à quai à ce moment-là. Toute
autre occupation de la voie reste signalée."""
import json
import sys
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
sys.path.insert(0, str(Path(__file__).resolve().parent))

import fabriquer_donnees_reutilisation as fab  # noqa: E402
import logi_convergences as lc  # noqa: E402


@pytest.fixture(scope="module")
def lignes(tmp_path_factory):
    chemin = tmp_path_factory.mktemp("raccordement") / "p.xlsx"
    fab.ecrire_feuille(chemin, fab.LIGNES_RACCORDEMENT)
    return lc.link_material(lc.workbook_schedule_full(chemin)["occupations"])


def _occ(lignes, voies=None):
    saisies = {p["key"]: voies[p["train"]] for r in lignes for p in r["parts"] if p["train"] in (voies or {})}
    return lc.track_occupations(lc.apply_track_entries(lignes, saisies, set()))


def _alertes(lignes, retards=None, voies=None):
    """Paires de trains signalées par le Dévoiement (heures réelles)."""
    barres = lc.effective_bars(_occ(lignes, voies), lambda partie: (retards or {}).get(partie["train"], 0))
    return {(p["earlier"]["train"][:6], p["later"]["train"][:6]) for p in lc.track_problems(barres)}


# Alertes voulues quoi qu'il arrive : 3e train sur la voie A, et la voie C.
TOUJOURS = {("839200", "839400"), ("839300", "839400"), ("839610", "839612")}


def test_note_oqp_lue():
    for texte in ("FOQP", "F OQP", "F\nOQP", "FOQ P", "f oqp", "F (OQP)"):
        assert lc.track_noted_occupied(texte), texte
        assert lc.parse_any_track(texte) == "F"
    for texte in ("F", "V", "", None, "OQP", "voie 12 OQP"):
        assert not lc.track_noted_occupied(texte), texte


def test_raccordement_prevu_sans_alerte(lignes):
    rouges = {o["train"][:6]: [t[:6] for t in o["conflicts_with"]] for o in _occ(lignes) if o["conflict"]}
    assert rouges == {"839200": ["839400"], "839300": ["839400"], "839400": ["839200", "839300"],
                      "839610": ["839612"], "839612": ["839610"]}
    assert _alertes(lignes) == TOUJOURS


def test_retards_l_alerte_reste_si_l_occupation_n_est_pas_celle_prevue(lignes):
    # Voie B : le train d'avant, en retard, est encore là : ce n'était pas prévu.
    assert _alertes(lignes, {"839500": 20}) == TOUJOURS | {("839500", "839600")}
    # Voie A : le train « à quai » arrive finalement après l'autre.
    assert ("839300", "839200") in _alertes(lignes, {"839200": 45})
    # Voie F : les deux en retard, dans le même ordre : raccordement inchangé.
    assert _alertes(lignes, {"839762": 10, "839671": 15}) == TOUJOURS


def test_voie_changee_a_la_main(lignes):
    # Seul le train noté OQP change de voie : la note ne vaut pas pour la voie C.
    assert {("839610", "839300"), ("839300", "839612")} <= _alertes(lignes, voies={"839300": "C"})
    # Un autre train mis à la main sur la voie du raccordement est signalé.
    assert ("839500", "839300") in _alertes(lignes, voies={"839500": "A"}, retards={"839500": 20})
    # Les deux trains déplacés ensemble : le raccordement tient toujours.
    assert _alertes(lignes, voies={"839200": "G", "839300": "G"}) == {("839610", "839612")}


def test_fiche_du_train(lignes):
    def texte(train, voies=None):
        return next(lc.track_occupation_text(o) for o in _occ(lignes, voies) if o["train"].startswith(train))
    assert " · raccordement prévu (OQP) avec 839762 → 839771 · " in texte("839671")
    assert " · raccordement prévu (OQP) avec 839200 → 839201 · " in texte("839300")
    assert " · raccordement prévu (OQP) · " in texte("839600")   # personne à quai au programme
    assert "OQP" not in texte("839762") and "OQP" not in texte("839400")
    assert "OQP" not in texte("839300", {"839300": "C"})
    assert "raccordement prévu (OQP) avec 839200" in texte("839300", {"839200": "G", "839300": "G"})


def test_deux_rames_reliees_la_fiche_nomme_l_autre():
    """Cas du 23/12/2026 : pas d'alerte (déjà en 1.5.1), et la fiche le dit."""
    occ = lc.track_occupations(lc.link_material(lc.workbook_schedule_full(fab.DEUX_RAMES)["occupations"]))
    o = next(o for o in occ if o["train"] == "839671 → 839771")
    assert not o["conflict"] and "raccordement prévu (OQP) avec 839762 → 839771" in lc.track_occupation_text(o)


def test_proposer_ne_separe_pas_un_raccordement():
    """Un 3e train gêne le train raccordé : c'est lui qui change de voie."""
    def barre(train, debut, fin, oqp=False):
        return {"train": train, "track": "F", "planned_track": "F", "arrival": debut, "departure": fin,
                "key": f"P:1:{train}", "origin": "", "destination": "", "occupied": oqp}
    occ = lc.track_occupations([barre("100", 1200, 1320), barre("102", 1260, 1350, True), barre("104", 1330, 1340)])
    proposition = lc.propose_devoiement(lc.effective_bars(occ, lambda partie: 0), 5)
    assert [(c["unit"]["train"], c["from"]) for c in proposition["changes"]] == [("104", "F")]
    # À la main, tout reste possible : l'effet est calculé sans refus.
    effet = lc.devoiement_effect(lc.effective_bars(occ, lambda partie: 0), "P:1:102", "G", 5)
    assert (effet["solved"], effet["new_problems"]) == (1, 0)


def test_fichier_attendu_raccordement_a_jour():
    """L'appli Android relit ce fichier : il doit suivre le calcul du PC."""
    assert json.loads(fab.ATTENDU_RACCORDEMENT.read_text(encoding="utf-8")) == fab.calculer_raccordement()
