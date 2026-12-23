"""Occupation des voies avec réutilisation du matériel et mises en place
(colonnes Evo Voie, Matériel, Réutilisation et Divers ; version 1.3.0)."""
import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
sys.path.insert(0, str(Path(__file__).resolve().parent))

import fabriquer_donnees_reutilisation as fabrique  # noqa: E402
import logi_convergences as lc  # noqa: E402

DONNEES = Path(__file__).resolve().parents[1] / "mobile" / "test" / "donnees"
XLSX = DONNEES / "programme_reutilisation.xlsx"
DEMO = DONNEES / "programme_demo.xlsx"


# --- Lecture des colonnes supplémentaires ---

def test_colonnes_supplementaires_lues_par_titre():
    rows = {(r["train"], r["row"]): r for r in lc.workbook_schedule_full(XLSX)["occupations"]}
    arr = next(r for r in rows.values() if r["train"] == "839608")
    assert (arr["evo"], arr["reuse_dir"], arr["reuse_train"], arr["reuse_time"], arr["reuse_track"]) == ("SP", "pr", "839256", 581, "F")
    assert arr["material"] == "1 · X76500" and arr["reuse_columns"]
    dep = next(r for r in rows.values() if r["train"] == "839855")
    assert (dep["evo"], dep["reuse_dir"], dep["reuse_train"], dep["reuse_time"]) == ("de GRIL", "du", "GR9855", 453)
    assert dep["misc"] == "de 839764 J-1"
    queue = [r for r in rows.values() if r["train"] == "2721" and r["evo"] == "Q SP"][0]
    assert (queue["reuse_dir"], queue["reuse_train"], queue["reuse_time"]) == ("", "2738", 795)
    assert next(r for r in rows.values() if r["train"] == "839653")["track"] == "V"
    assert next(r for r in rows.values() if r["train"] == "839916")["material"] == "2 · 27689 27923"


def test_tete_et_queue_du_meme_train_gardees_toutes_les_deux():
    rows = lc.workbook_schedule_full(XLSX)["occupations"]
    assert sorted(r["evo"] for r in rows if r["train"] == "2721") == ["EP", "Q SP", "T PASS"]
    assert len(rows) == 28


def test_premiere_colonne_voie_est_celle_du_train(tmp_path):
    chemin = tmp_path / "deux_voies.xlsx"
    fabrique.ecrire_feuille(chemin, fabrique.LIGNES_DEUX_VOIES)
    rows = lc.workbook_schedule_full(chemin)["occupations"]
    assert [(r["track"], r["reuse_track"]) for r in rows] == [("B", "C"), ("B", "C")]
    # L'onglet Départs lit lui aussi la première colonne « Voie ».
    departs = [r for r in lc._legacy_departures(chemin) if r[2] == 839002]
    assert departs[0][4] == "B"


def test_programme_de_demonstration_inchange():
    rows = lc.workbook_schedule_full(DEMO)["occupations"]
    assert len(rows) == 52 and not any(r["reuse_columns"] for r in rows)


def test_parse_reuse_et_voie():
    assert lc.parse_reuse("du GR9855") == ("du", "GR9855")
    assert lc.parse_reuse(" pr 839256 ") == ("pr", "839256")
    assert lc.parse_reuse(2721) == ("", "2721")
    assert lc.parse_reuse(None) == ("", "")
    assert lc.parse_any_track("V") == "V" and lc.parse_any_track("voie 12") is None


def test_tete_ou_queue_devant_le_numero_reutilise():
    """« T839771 » (tête) et « Q839758 » (queue) désignent le train lui-même."""
    assert lc.parse_reuse("pr T839771") == ("pr", "839771")
    assert lc.parse_reuse("du Q839758") == ("du", "839758")
    assert lc.parse_reuse("pr T 839771") == ("pr", "839771")
    assert lc.parse_reuse("q2738") == ("", "2738")
    # Mises en place : la lettre fait partie du nom.
    assert lc.parse_reuse("du CB9715") == ("du", "CB9715") and lc.parse_reuse("du GR9855") == ("du", "GR9855")


def test_voie_notee_occupee():
    """« FOQP » : voie F, déjà occupée par la rame à laquelle le train s'accroche."""
    for texte in ("FOQP", "F OQP", "F\nOQP", "FOQ P", "foqp"):
        assert lc.parse_track(texte) == "F" and lc.parse_any_track(texte) == "F", texte
    assert lc.parse_any_track("VOQP") == "V" and lc.parse_track("VOQP") is None
    assert lc.parse_track("FOO") is None and lc.parse_any_track("voie 12") is None


# --- Train formé de deux rames (839762 + 839671 = 839771) ---

def _deux_rames(tmp_path, lignes=None):
    chemin = tmp_path / "deux_rames.xlsx"
    fabrique.ecrire_feuille(chemin, lignes or fabrique.LIGNES_DEUX_RAMES)
    return lc.workbook_schedule_full(chemin)


def test_train_forme_de_deux_rames_sans_voie_occupee(tmp_path):
    data = _deux_rames(tmp_path)
    assert data["skipped"] == 0
    occ = lc.track_occupations(lc.link_material(data["occupations"]))
    assert [(o["train"], o["start"], o["end"]) for o in occ if o["track"] == "F"] == [
        ("839762 → 839771", 1200, 1320), ("839671 → 839771", 1282, 1320)]
    assert not any(o["conflict"] for o in occ)
    barres = lc.effective_bars(occ, lambda part: 0)
    assert lc.track_problems(barres) == []
    # Les deux rames bougent ensemble dans l'onglet Dévoiement.
    assert [len(u["bars"]) for u in lc.devoiement_units(barres) if u["track"] == "F"] == [2]


def test_arrivee_sur_voie_occupee_comptee_dans_les_convergences(tmp_path):
    arrivees = {a["train"]: a["track"] for a in _deux_rames(tmp_path)["arrivals"]}
    assert arrivees["839671"] == "F"


def test_troisieme_train_sur_la_voie_des_deux_rames_reste_signale(tmp_path):
    intrus = (839999, fabrique.time(21, 40), None, "F", "LAON", "REIMS", "SP", 1, "X76500", "pr 839998", fabrique.time(21, 50), "F", None)
    occ = lc.track_occupations(lc.link_material(_deux_rames(tmp_path, fabrique.LIGNES_DEUX_RAMES + [intrus])["occupations"]))
    assert next(o for o in occ if o["train"].startswith("839999"))["conflicts_with"] == ["839762 → 839771", "839671 → 839771"]
    assert lc.parse_any_track("A ") == "A"


# --- Barres de matériel (link_material) ---

def _occ(track_changes=None, cancelled=None):
    rows = lc.link_material(lc.workbook_schedule_full(XLSX)["occupations"])
    return lc.track_occupations(lc.apply_track_entries(rows, track_changes or {}, cancelled or set()))


def par(occ, train):
    return [o for o in occ if o["train"] == train]


_numero = iter(range(5, 1000))


def _ligne(train, voie, arrivee, depart, evo, reuse):
    sens, train_reutilise, heure = reuse
    return {"train": train, "track": voie, "arrival": arrivee, "departure": depart, "origin": "", "destination": "",
            "key": f"P:{next(_numero)}:{train}", "evo": evo, "material": "", "misc": "", "reuse_dir": sens,
            "reuse_train": train_reutilise, "reuse_time": heure, "reuse_track": "", "reuse_columns": True}


def _arr(train, voie, minutes, evo="", reuse=("", "", None)):
    return _ligne(train, voie, minutes, None, evo, reuse)


def _dep(train, voie, minutes, evo="", reuse=("", "", None)):
    return _ligne(train, voie, None, minutes, evo, reuse)


def test_arrivee_sp_et_depart_ep_une_seule_barre():
    occ = _occ()
    (b,) = par(occ, "839608 → 839256")
    assert (b["track"], b["start"], b["end"], b["kind"]) == ("F", 515, 581, "sejour")
    assert not par(occ, "839256") and len(b["parts"]) == 2 and b["parts"][0]["role"] == "depart"
    assert lc.track_label(b) == "839608 → 839256"
    assert (b["origin"], b["destination"]) == ("CHALONS", "LAON")


def test_mise_en_place_depuis_le_grill():
    (b,) = par(_occ(), "839855")
    assert (b["track"], b["start"], b["end"], b["placement"]) == ("A", 453, 458, "garage_in")
    assert lc.track_label(b) == "de GRIL ▸ 839855"
    texte = lc.track_occupation_text(b)
    assert "mise en place de GRIL (GR9855 à quai à 07:33)" in texte
    assert "matériel 1 · B82505" in texte and "de 839764 J-1" in texte


def test_mise_en_place_de_23b_a_raccoder():
    (b,) = par(_occ(), "839916")
    assert lc.track_label(b) == "de 23B ▸ 839916" and (b["start"], b["end"]) == (554, 559)


def test_tete_et_queue_meme_train_sans_conflit():
    occ = _occ()
    tete, queue = par(occ, "2721 → 2721"), par(occ, "2721 → 2738")
    assert (tete[0]["start"], tete[0]["end"], queue[0]["end"]) == (689.5, 698, 795)
    assert not tete[0]["conflict"] and not queue[0]["conflict"]


def test_depart_au_garage_estime_10_min():
    (b,) = par(_occ(), "839999")
    assert (b["start"], b["end"], b["placement"], b["estimated"]) == (760, 770, "garage_out", True)
    assert lc.track_label(b) == "839999 ▸ vers 27B"
    assert "part au garage (estimation : 10 min après l'arrivée)" in lc.track_occupation_text(b)


def test_voie_v_et_aucun_chevauchement():
    occ = _occ()
    assert par(occ, "839653 → 720594")[0]["track"] == "V"
    assert lc.track_rows(occ) == list("ABCDEFG") + ["V"]
    assert not [o["train"] for o in occ if o["conflict"]]


def test_materiel_de_la_veille_sans_arrivee():   # Review Focus 3
    rows = [_dep("839715", "G", 510, evo="de 27B", reuse=("du", "CB9715", 505))]
    (b,) = lc.track_occupations(lc.link_material(rows))
    assert (b["start"], b["end"], b["placement"]) == (505, 510, "garage_in")


def test_depart_ep_sans_son_arrivee():
    rows = [_dep("720594", "V", 577, evo="EP", reuse=("du", "839653", 532))]
    (b,) = lc.track_occupations(lc.link_material(rows))
    assert (b["train"], b["start"], b["end"], b["placement"]) == ("839653 → 720594", 532, 577, "")


def test_mise_en_place_sans_heure_estimee():
    (b,) = lc.track_occupations(lc.link_material([_dep("1", "A", 600, evo="de GRIL", reuse=("", "", None))]))
    assert (b["start"], b["estimated"]) == (590, True)
    assert "mise en place de GRIL (estimation : 10 min avant le départ)" in lc.track_occupation_text(b)


def test_mise_en_place_depuis_x_ou_z():
    """La spec range aussi « X » et « Z » parmi les garages d'origine."""
    (b,) = lc.track_occupations(lc.link_material([_dep("1", "A", 600, evo="Z", reuse=("du", "CB0001", 595))]))
    assert (b["placement"], lc.track_label(b)) == ("garage_in", "de Z ▸ 1")


def test_autre_train_sur_la_voie_reste_en_conflit():
    rows = [_arr("1", "B", 600, evo="SP", reuse=("pr", "2", 640)), _arr("3", "B", 610, evo="SP", reuse=("pr", "4", 620))]
    assert all(o["conflict"] for o in lc.track_occupations(lc.link_material(rows)))


def test_deux_materiels_accroches_au_meme_depart_sans_conflit():
    rows = [_arr("1", "B", 600, evo="Q SP", reuse=("", "9", 700)), _arr("3", "B", 650, evo="SP", reuse=("pr", "9", 700))]
    assert not any(o["conflict"] for o in lc.track_occupations(lc.link_material(rows)))


def test_depart_ep_ne_se_lie_qu_a_la_tete():   # Review Focus 4
    rows = [_arr("2721", "B", 689.5, evo="T PASS", reuse=("", "2721", 698)),
            _arr("2721", "B", 689.5, evo="Q SP", reuse=("", "2738", 795)),
            _dep("2721", "B", 698, evo="EP", reuse=("du", "2721", 689.5))]
    # La queue est donnée en premier : elle ne doit pas prendre le départ de la tête.
    trains = sorted(o["train"] for o in lc.link_material([rows[1], rows[0], rows[2]]))
    assert trains == ["2721 → 2721", "2721 → 2738"]


def test_voie_de_reutilisation_differente_pas_de_fusion():
    arr = {**_arr("1", "B", 600, evo="SP", reuse=("pr", "2", 640)), "reuse_track": "C"}
    dep = {**_dep("2", "C", 640, evo="EP", reuse=("du", "1", 600)), "reuse_track": "B"}
    a, d = sorted(lc.track_occupations(lc.link_material([arr, dep])), key=lambda o: o["track"])
    assert (a["track"], a["train"], d["track"], d["train"]) == ("B", "1 → 2", "C", "1 → 2")
    assert "réutilisation sur la voie C" in lc.track_occupation_text(a)


def test_link_material_idempotent_et_demo_inchangee():
    rows = lc.workbook_schedule_full(XLSX)["occupations"]
    once = lc.link_material(rows)
    assert lc.link_material(once) == once
    demo = lc.workbook_schedule_full(DEMO)["occupations"]
    occ = lc.track_occupations(lc.link_material(demo))
    assert len(occ) == 52 and len([o for o in occ if o["kind"] == "sejour"]) == 14
    assert sorted(o["train"] for o in occ if o["conflict"]) == ["839211", "839612", "839614", "839716", "839721", "839725"]
    assert lc.track_rows(occ) == list("ABCDEFG")


def test_saisies_sur_une_barre_fusionnee():         # Review Focus 5
    rows = lc.workbook_schedule_full(XLSX)["occupations"]
    b = next(r for r in lc.link_material(rows) if r["train"] == "839608 → 839256")
    dep_key, arr_key = b["parts"][0]["key"], b["parts"][1]["key"]
    (m,) = lc.apply_track_entries([b], {dep_key: "D"}, set())
    assert m["track"] == "D" and m["track_changed"]
    (m2,) = lc.apply_track_entries([b], {arr_key: "E", dep_key: "D"}, set())
    assert m2["track"] == "D"  # la voie du départ passe en premier
    (p,) = lc.apply_track_entries([b], {}, {dep_key})
    assert not p["cancelled"] and "départ 839256 annulé" in lc.track_occupation_text(lc.track_occupations([p])[0])
    (q,) = lc.apply_track_entries([b], {}, {arr_key})
    assert not q["cancelled"] and "arrivée 839608 annulée" in lc.track_occupation_text(lc.track_occupations([q])[0])
    (t,) = lc.apply_track_entries([b], {}, {dep_key, arr_key})
    assert t["cancelled"]


# --- Saisies depuis le tableau (menu du clic droit) ---

def test_saisies_ecrites_sur_toutes_les_lignes_d_une_barre():
    rows = lc.link_material(lc.workbook_schedule_full(XLSX)["occupations"])
    (b,) = lc.apply_track_entries([r for r in rows if r["train"] == "839608 → 839256"], {}, set())
    dep_key, arr_key = lc.occupation_keys(b)
    assert (dep_key, arr_key) == (b["parts"][0]["key"], b["parts"][1]["key"])
    assert lc.occupation_keys({"key": "P:5:1", "train": "1"}) == ["P:5:1"]
    changes = {}
    lc.set_track_entry(changes, b, "D")
    assert changes == {dep_key: "D", arr_key: "D"}
    lc.set_track_entry(changes, b, "F")   # voie du programme : saisie effacée
    assert changes == {}
    annules = {dep_key}                   # départ seul annulé dans l'onglet Départs
    (p,) = lc.apply_track_entries([b], {}, annules)
    assert lc.toggle_cancelled_entry(annules, p) is True and annules == {dep_key, arr_key}
    (t,) = lc.apply_track_entries([b], {}, annules)
    assert lc.toggle_cancelled_entry(annules, t) is False and annules == set()


# --- Parité avec l'appli Android ---

def test_arrondi_des_demi_minutes_comme_android():
    """Dart arrondit 0,5 vers le haut (10:36:30 → 10:37) ; Python arrondissait
    au pair (10:36) : les textes du PC et de l'appli différaient."""
    assert lc.clock_text(636.5) == "10:37" and lc.clock_text(689.5) == "11:30"
    (o,) = lc.track_occupations([{"train": "1", "track": "B", "arrival": 689.5, "departure": 698, "origin": "", "destination": ""}])
    assert "(9 min à quai)" in lc.track_occupation_text(o)


def test_fichier_attendu_a_jour():
    """Le fichier lu par les tests de l'appli Android correspond au calcul
    actuel du PC (sinon : python -I tests/fabriquer_donnees_reutilisation.py)."""
    attendu = json.loads(fabrique.ATTENDU.read_text(encoding="utf-8"))
    assert attendu == json.loads(json.dumps(fabrique.calculer_attendu(), ensure_ascii=False))
