"""Fabrique la feuille d'essai « réutilisation du matériel » (tests PC et Android)
et le résultat attendu du PC que l'appli Android doit retrouver à l'identique.

Elle reproduit la feuille imprimée du dimanche 20 décembre 2026 (photo envoyée
par l'utilisateur) : colonnes Evo Voie, Matériel (2 cases), Réutilisation
(2 cases), Voie de la réutilisation et Divers, en plus des six colonnes
habituelles. Une ligne d'essai est ajoutée à la fin (839999, départ au garage
sans heure de réutilisation).

Usage, depuis la racine du dépôt :
    python -I tests/fabriquer_donnees_reutilisation.py
"""
import json
import sys
from datetime import datetime, time
from pathlib import Path

from openpyxl import Workbook

RACINE = Path(__file__).resolve().parents[1]
FEUILLE = RACINE / "mobile" / "test" / "donnees" / "programme_reutilisation.xlsx"
ATTENDU = RACINE / "mobile" / "test" / "donnees" / "occupation_reutilisation_attendue.json"
# Alertes voie V calculées par le PC (version 1.4.0), que l'appli Android doit retrouver.
ATTENDU_VOIE_V = RACINE / "mobile" / "test" / "donnees" / "alertes_voie_v_attendues.json"
# Dévoiement calculé par le PC (version 1.5.0), que l'appli Android doit retrouver.
ATTENDU_DEVOIEMENT = RACINE / "mobile" / "test" / "donnees" / "devoiement_attendu.json"
# Voies modifiées et trains annulés sur le programme de démonstration (1.2.0),
# que l'appli Android doit dessiner comme le PC.
DEMO = RACINE / "mobile" / "test" / "donnees" / "programme_demo.xlsx"
ATTENDU_SAISIES = RACINE / "mobile" / "test" / "donnees" / "occupation_saisies_attendue.json"
SAISIES_DEMO = {"voies": {"Programme:28:839612": "a", "Programme:8:2712": "voie 12",
                          "Programme:14:839703": "B", "Programme:12:839257": "A"},
                "annules": ["Programme:29:839721"]}
# Deux lignes dont la voie du train (B) diffère de la voie de la réutilisation (C).
DEUX_VOIES = RACINE / "mobile" / "test" / "donnees" / "programme_deux_voies.xlsx"
LIGNES_DEUX_VOIES = [
    (839001, time(10, 0), None, "B", "LAON", "REIMS", "SP", 1, "X76500", "pr 839002", time(10, 30), "C", None),
    (839002, None, time(10, 30), "B", "REIMS", "LAON", "EP", 1, "X76500", "du 839001", time(10, 0), "C", None),
]
# Train formé de deux rames (captures du 23/12/2026) : le 839771 part avec la
# rame du 839762 (sa tête, notée « T839771 ») et celle du 839671, reçue sur la
# voie F déjà occupée (« FOQP »). Le 839277 est un autre train, sur la voie A.
DEUX_RAMES = RACINE / "mobile" / "test" / "donnees" / "programme_deux_rames.xlsx"
LIGNES_DEUX_RAMES = [
    (839762, time(20, 0), None, "F", "CHARLEVILLE", "REIMS", "SP", 1, "Z27500", "pr T839771", time(22, 0), "F", None),
    (839277, time(21, 19), None, "A", "LAON", "REIMS", "SP", 1, "B82500", "pr 770636", time(21, 29), "A", None),
    (839671, time(21, 22), None, "FOQP", "CHAMP. TGV", "REIMS", "SP", 1, "Z27500", "pr 839771", time(22, 0), "F", None),
    (839771, None, time(22, 0), "F", "REIMS", "CHARLEVILLE", "EP", 2, "Z27500", "du 839762", time(20, 0), "F", None),
    (839771, None, time(22, 0), "F", "REIMS", "CHARLEVILLE", "EP", 2, "Z27500", "du 839671", time(21, 22), "F", None),
]

TITRES = ["Marche", "Arrivée", "Départ", "Voie", "Origine", "Terminus", "Evo Voie",
          "Matériel", None, "Réutilisation", None, "Voie", "Divers"]


def h(texte):
    """« 07:38 » ou « 10:36:30 » → heure Excel (datetime.time)."""
    parties = [int(p) for p in texte.split(":")]
    return time(*parties)


# Marche, Arrivée, Départ, Voie, Origine, Terminus, Evo Voie, nombre, matériel,
# réutilisation, heure, voie de la réutilisation, Divers.
LIGNES = [
    (839855, None, h("07:38"), "A", "REIMS", "CHAUMONT", "de GRIL", 1, "B82505", "du GR9855", h("07:33"), "A", "de 839764 J-1"),
    (839652, None, h("08:06"), "E", "REIMS", "CHAMP. TGV", "de GRIL", 1, "27921", "du GR9652", h("08:01"), "E", "de 839768 J-1"),
    (839715, None, h("08:30"), "G", "REIMS", "SEDAN", "de 27B", 1, "B82515", "du CB9715", h("08:25"), "G", "de 839860 J-1"),
    (839608, h("08:35"), None, "F", "CHALONS", "REIMS", "SP", 1, "X76500", "pr 839256", h("09:41"), "F", None),
    (2720, h("08:39"), None, "C", "SEDAN", "PARIS EST", "SP", 1, "TGV", "pr 2720", h("08:45"), "C", None),
    (2720, None, h("08:45"), "C", "SEDAN", "PARIS EST", "EP", 1, "TGV", "du 2720", h("08:39"), "C", None),
    (839653, h("08:52"), None, "V", "CHAMP. TGV", "REIMS", "SP", 1, "Z27500", "pr 720594", h("09:37"), "V", None),
    (839916, None, h("09:19"), "E", "REIMS", "EPERNAY", "de 23B à Raccoder", 2, "27689\n27923", "du CB9916", h("09:14"), "E",
     "T de Q839758 /Q de 839947 J-2"),
    (839259, h("09:26"), None, "C", "LAON", "REIMS", "SP", 1, "X76500", "pr 839607", h("09:35"), "C", None),
    (839607, None, h("09:35"), "C", "REIMS", "CHALONS", "EP", 1, "X76500", "du 839259", h("09:26"), "C", None),
    (720594, None, h("09:37"), "V", "REIMS", "CHAMP. TGV", "EP", 1, "Z27500", "du 839653", h("08:52"), "V", None),
    (839256, None, h("09:41"), "F", "REIMS", "LAON", "EP", 1, "X76500", "du 839608", h("08:35"), "F", None),
    (839723, h("10:22"), None, "G", "CHAMP. TGV", "CHARLEVILLE", "SP", 1, "Z27500", "pr 839723", h("10:30"), "G", None),
    (839854, h("10:23"), None, "F", "CULMONT-CH.", "REIMS", "SP", 1, "X76500", "pr 839861", h("11:35"), "F", None),
    (839722, h("10:30"), None, "A", "SEDAN", "CHAMP. TGV", "SP", 1, "Z27500", "pr 839722", h("10:36"), "A", None),
    (839723, None, h("10:30"), "G", "CHAMP. TGV", "CHARLEVILLE", "EP", 1, "Z27500", "du 839723", h("10:22"), "G", None),
    (839722, None, h("10:36"), "A", "SEDAN", "CHAMP. TGV", "EP", 1, "Z27500", "du 839722", h("10:30"), "A", None),
    (839917, h("10:36:30"), None, "D", "EPERNAY", "REIMS", "SP", 2, "Z27500", "pr 839922", h("11:19"), "D", None),
    (770928, None, h("10:45"), "E", "REIMS", "EPERNAY", "de 21B", 2, "76591\n76687", "du CB0928", h("10:40"), "E",
     "T de 839868 et Q de 839275 J-1"),
    (839922, None, h("11:19"), "D", "REIMS", "EPERNAY", "EP", 2, "Z27500", "du 839917", h("10:36:30"), "D", None),
    (839261, h("11:21"), None, "G", "LAON", "REIMS", "SP", 1, "X76500", "pr 839258", h("11:41"), "G", None),
    # Tête de passage et queue laissée à quai : même train, même heure ; la
    # réutilisation est un simple numéro et l'heure est écrite en texte.
    (2721, h("11:29:30"), None, "B", "PARIS EST", "CHARLEVILLE", "T PASS", 2, "TGV", 2721, "11h38", "B", None),
    (2721, h("11:29:30"), None, "B", "PARIS EST", "CHARLEVILLE", "Q SP", 2, "TGV", 2738, "13h15", "B", None),
    (839861, None, h("11:35"), "F", "REIMS", "CHAUMONT", "EP", 1, "X76500", "du 839854", h("10:23"), "F", None),
    (2721, None, h("11:38"), "B", "PARIS EST", "CHARLEVILLE", "EP", 1, "TGV", "du 2721", h("11:29:30"), "B", None),
    (839258, None, h("11:41"), "G", "REIMS", "LAON", "EP", 1, "X76500", "du 839261", h("11:21"), "G", None),
    (839733, h("12:22"), None, "G", "CHAMP. TGV", "CHARLEVILLE", "SP", 1, "Z27500", "pr 839733", h("12:30"), "G", None),
    # Ligne d'essai (pas sur la photo) : arrivée qui part au garage, sans heure.
    (839999, h("12:40"), None, "C", "LAON", "REIMS", "vers 27B", 1, "X76500", None, None, None, None),
]


# Raccordements prévus (version 1.5.2) : « FOQP » = le train arrive sur la voie F
# déjà occupée, pour s'y raccorder. Une situation par voie.
RACCORDEMENT = RACINE / "mobile" / "test" / "donnees" / "programme_raccordement.xlsx"
ATTENDU_RACCORDEMENT = RACINE / "mobile" / "test" / "donnees" / "raccordement_attendu.json"


def _sp(train, arrivee, voie, vers=None, heure=None):
    """Arrivée qui reste à quai (SP), réutilisée ou non par le train « vers »."""
    return (train, h(arrivee), None, voie, "LAON", "REIMS", "SP", 1, "X76500", f"pr {vers}" if vers else None,
            h(heure) if heure else None, None, None)


LIGNES_RACCORDEMENT = [
    # F : la colonne Réutilisation ne relie pas la rame qui se raccorde.
    _sp(839762, "20:00", "F", 839771, "22:00"),
    _sp(839671, "21:22", "FOQP"),
    # A : raccordement entre deux trains notés pour des départs différents, puis
    # un 3e train sans note, qui arrive sur la voie occupée : vraie alerte.
    _sp(839200, "20:00", "A", 839201, "21:00"),
    _sp(839300, "20:30", "A OQP", 839301, "21:30"),
    _sp(839400, "20:45", "A", 839401, "21:10"),
    # B : le train d'avant doit être parti quand le train noté OQP arrive.
    _sp(839500, "20:00", "B", 839501, "20:20"),
    _sp(839600, "20:30", "B\nOQP", 839601, "20:50"),
    # C : deux trains sans note : vraie alerte.
    _sp(839610, "20:00", "C", 839611, "21:00"),
    _sp(839612, "20:35", "C", 839613, "20:55"),
    # D : le train à quai n'a qu'une heure de départ au programme.
    (839620, None, h("21:00"), "D", "REIMS", "LAON", None, 1, "X76500", None, None, None, None),
    _sp(839622, "20:40", "DOQP", 839623, "21:20"),
]


def ecrire_feuille(chemin=FEUILLE, lignes=LIGNES, titres=TITRES):
    """Écrit la feuille : titre en ligne 1, commentaires en ligne 2, titres des
    colonnes en ligne 4 (Matériel et Réutilisation fusionnés sur 2 cases)."""
    classeur = Workbook()
    feuille = classeur.active
    feuille.title = "Programme"
    feuille["A1"] = "Journée du  dimanche 20 décembre 2026"
    feuille["A2"] = "Commentaires:"
    for colonne, titre in enumerate(titres, start=1):
        feuille.cell(row=4, column=colonne, value=titre)
    feuille.merge_cells("H4:I4")
    feuille.merge_cells("J4:K4")
    for numero, ligne in enumerate(lignes, start=5):
        for colonne, valeur in enumerate(ligne, start=1):
            if valeur is not None:
                feuille.cell(row=numero, column=colonne, value=valeur)
    # Dates fixes : le fichier ne change pas à chaque fabrication.
    classeur.properties.created = classeur.properties.modified = datetime(2026, 12, 20)
    classeur.save(chemin)


def _cle(lignes, train, role):
    """Clé (feuille:ligne:train) de la partie « role » de la barre « train »."""
    barre = next(r for r in lignes if r["train"] == train)
    return next(p["key"] for p in barre["parts"] if p["role"] == role)


def calculer_attendu(chemin=FEUILLE):
    """Occupations calculées par le PC, sans puis avec des saisies du jour :
    voie D sur le seul départ 839256, voie B sur la seule arrivée 839854
    (chevauche le 2721), annulation du seul départ 839607 et des deux lignes
    de « 839917 → 839922 »."""
    if str(RACINE) not in sys.path:
        sys.path.insert(0, str(RACINE))
    import logi_convergences as lc

    lignes = lc.link_material(lc.workbook_schedule_full(chemin)["occupations"])
    voies = {_cle(lignes, "839608 → 839256", "depart"): "D", _cle(lignes, "839854 → 839861", "arrivee"): "B"}
    annules = sorted({_cle(lignes, "839259 → 839607", "depart"), _cle(lignes, "839917 → 839922", "depart"),
                      _cle(lignes, "839917 → 839922", "arrivee")})

    def occupations(track_changes, cancelled):
        occ = lc.track_occupations(lc.apply_track_entries(lignes, track_changes, set(cancelled)))
        return [{"train": o["train"], "track": o["track"], "start": o["start"], "end": o["end"], "kind": o["kind"],
                 "placement": o["placement"], "estimated": o["estimated"], "conflict": o["conflict"],
                 "conflicts_with": o["conflicts_with"], "cancelled": o["cancelled"], "label": lc.track_label(o),
                 "text": lc.track_occupation_text(o), "keys": lc.occupation_keys(o)} for o in occ]

    sans = occupations({}, [])
    return {
        "saisies": {"voies": voies, "annules": annules},
        "sans_saisies": sans,
        "avec_saisies": occupations(voies, annules),
        "lignes": lc.track_rows(lc.track_occupations(lignes)),
    }


def ecrire_attendu():
    ATTENDU.write_text(json.dumps(calculer_attendu(), ensure_ascii=False, indent=1) + "\n", encoding="utf-8")


def calculer_alertes_voie_v(chemin=FEUILLE):
    """Alertes voie V calculées par le PC, sans puis avec des saisies du jour :
    arrivée 2720 (voie C) mise sur « v », les deux lignes de l'arrivée 2721
    (tête et queue, voie B) mises sur « V », arrivée 839653 annulée."""
    if str(RACINE) not in sys.path:
        sys.path.insert(0, str(RACINE))
    import logi_convergences as lc

    lignes = lc.workbook_schedule_full(chemin)["occupations"]

    def cles_arrivee(train):
        return [r["key"] for r in lignes if r["train"] == train and r["arrival"] is not None]

    voies = {**{cle: "v" for cle in cles_arrivee("2720")}, **{cle: "V" for cle in cles_arrivee("2721")}}
    annules = sorted(cles_arrivee("839653"))

    def alertes(track_changes, cancelled):
        return [{"train": a["train"], "arrival": a["arrival"], "alert_at": a["alert_at"], "clock": a["clock"],
                 "origin": a["origin"], "message": lc.voie_v_message(a), "keys": a["keys"]}
                for a in lc.voie_v_alerts(lignes, track_changes, set(cancelled))]

    return {"saisies": {"voies": voies, "annules": annules},
            "sans_saisies": alertes({}, []), "avec_saisies": alertes(voies, annules)}


def ecrire_alertes_voie_v():
    ATTENDU_VOIE_V.write_text(json.dumps(calculer_alertes_voie_v(), ensure_ascii=False, indent=1) + "\n",
                              encoding="utf-8")


def calculer_devoiement(chemin=FEUILLE):
    """Dévoiement calculé par le PC sur la feuille d'essai, à 09:00, écart de
    5 min : retards 2720 (+50 min) et 839854 (+25 min), et le train 839722
    (voie A) mis sur « V »."""
    if str(RACINE) not in sys.path:
        sys.path.insert(0, str(RACINE))
    import logi_convergences as lc

    lignes = lc.link_material(lc.workbook_schedule_full(chemin)["occupations"])
    retards, maintenant, ecart = {"2720": 50, "839854": 25}, 9 * 60, 5
    voies = {_cle(lignes, "839722 → 839722", role): "V" for role in ("depart", "arrivee")}
    occupations = lc.track_occupations(lc.apply_track_entries(lignes, voies, set()))
    barres = lc.effective_bars(occupations, lambda partie: retards.get(partie["train"], 0), maintenant)
    proposition = lc.propose_devoiement(barres, ecart)
    effet = None
    if proposition["changes"]:
        premier = proposition["changes"][0]
        e = lc.devoiement_effect(barres, premier["unit"]["id"], premier["to"], ecart)
        effet = {"unite": premier["unit"]["id"], "voie": premier["to"], "regles": e["solved"],
                 "nouveaux_problemes": e["new_problems"], "nouvelles_convergences": e["new_convergences"],
                 "texte": e["text"]}
    return {
        "retards": retards, "maintenant": maintenant, "ecart": ecart, "saisies": {"voies": voies},
        "barres": [{"train": b["train"], "track": b["track"], "real_start": b["real_start"],
                    "real_end": b["real_end"], "frozen": b["frozen"], "passed": b["passed"]} for b in barres],
        "problemes": [lc.problem_text(p) for p in lc.track_problems(barres)],
        "unites": [{"id": u["id"], "train": u["train"], "track": u["track"], "movable": u["movable"]}
                   for u in lc.devoiement_units(barres)],
        "proposition": {"changements": [{"train": c["unit"]["train"], "de": c["from"], "vers": c["to"]}
                                        for c in proposition["changes"]],
                        "restants": proposition["remaining"], "texte": proposition["text"]},
        "effet": effet,
    }


def calculer_occupation_saisies(chemin=DEMO):
    """Occupation des voies du programme de démonstration avec SAISIES_DEMO."""
    if str(RACINE) not in sys.path:
        sys.path.insert(0, str(RACINE))
    import logi_convergences as lc

    lignes = lc.workbook_schedule_full(chemin)["occupations"]
    occ = lc.track_occupations(lc.apply_track_entries(lignes, SAISIES_DEMO["voies"], set(SAISIES_DEMO["annules"])))
    return {"saisies": SAISIES_DEMO, "occupations": [
        {"key": o["key"], "train": o["train"], "track": o["track"], "kind": o["kind"], "conflict": o["conflict"],
         "conflicts_with": o["conflicts_with"], "cancelled": o["cancelled"], "label": lc.track_label(o),
         "text": lc.track_occupation_text(o)} for o in occ]}


def ecrire_occupation_saisies():
    ATTENDU_SAISIES.write_text(json.dumps(calculer_occupation_saisies(), ensure_ascii=False, indent=1) + "\n",
                               encoding="utf-8")


def ecrire_devoiement():
    ATTENDU_DEVOIEMENT.write_text(json.dumps(calculer_devoiement(), ensure_ascii=False, indent=1) + "\n",
                                  encoding="utf-8")


# Situations rejouées sur PC et sur Android : (nom, retards, voies saisies).
SITUATIONS_RACCORDEMENT = [
    ("programme", {}, {}),
    ("train à quai en retard : il devrait être parti", {"839500": 20}, {}),
    ("ordre inversé : le train à quai arrive après", {"839200": 45}, {}),
    ("train noté OQP déplacé à la main", {}, {"839300": "C"}),
    ("les deux trains du raccordement déplacés ensemble", {}, {"839200": "G", "839300": "G"}),
    ("raccordement en retard, train à quai aussi", {"839762": 10, "839671": 15}, {}),
]


def calculer_raccordement(chemin=RACCORDEMENT):
    """Voies occupées calculées par le PC pour chaque situation (écart 5 min)."""
    if str(RACINE) not in sys.path:
        sys.path.insert(0, str(RACINE))
    import logi_convergences as lc

    lignes = lc.link_material(lc.workbook_schedule_full(chemin)["occupations"])
    resultat = []
    for nom, retards, voies in SITUATIONS_RACCORDEMENT:
        saisies = {p["key"]: voies[p["train"]] for r in lignes for p in r["parts"] if p["train"] in voies}
        occ = lc.track_occupations(lc.apply_track_entries(lignes, saisies, set()))
        barres = lc.effective_bars(occ, lambda partie: retards.get(partie["train"], 0))
        resultat.append({
            "nom": nom, "retards": retards, "voies": saisies,
            "occupations": [{"train": o["train"], "track": o["track"], "conflict": o["conflict"],
                             "conflicts_with": o["conflicts_with"], "text": lc.track_occupation_text(o)} for o in occ],
            "problemes": [lc.problem_text(p) for p in lc.track_problems(barres)],
            "proposition": lc.propose_devoiement(barres, 5)["text"]})
    return resultat


def ecrire_raccordement():
    ATTENDU_RACCORDEMENT.write_text(json.dumps(calculer_raccordement(), ensure_ascii=False, indent=1) + "\n",
                                    encoding="utf-8")


def main():
    ecrire_feuille()
    ecrire_feuille(DEUX_VOIES, LIGNES_DEUX_VOIES)
    ecrire_feuille(DEUX_RAMES, LIGNES_DEUX_RAMES)
    ecrire_feuille(RACCORDEMENT, LIGNES_RACCORDEMENT)
    print(f"Feuille écrite : {FEUILLE.relative_to(RACINE)}")
    ecrire_attendu()
    print(f"Résultat attendu écrit : {ATTENDU.relative_to(RACINE)}")
    ecrire_alertes_voie_v()
    print(f"Alertes voie V attendues écrites : {ATTENDU_VOIE_V.relative_to(RACINE)}")
    ecrire_devoiement()
    print(f"Dévoiement attendu écrit : {ATTENDU_DEVOIEMENT.relative_to(RACINE)}")
    ecrire_occupation_saisies()
    print(f"Saisies attendues écrites : {ATTENDU_SAISIES.relative_to(RACINE)}")
    ecrire_raccordement()
    print(f"Raccordements attendus écrits : {ATTENDU_RACCORDEMENT.relative_to(RACINE)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
