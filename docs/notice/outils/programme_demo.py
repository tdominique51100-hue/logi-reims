"""Construit un programme Excel de démonstration (Reims) à partir d'un relevé Carto Tchoo.

python programme_demo.py <board.json> <sortie.xlsx> <AAAA-MM-JJ>
Écarts volontaires pour illustrer la comparaison : voie, horaire, train absent.
Colonnes Evo Voie, Matériel, Réutilisation, Voie et Divers (comme la feuille
réelle) pour illustrer l'occupation des voies : réutilisation du matériel,
mise en place depuis le garage, durée estimée, chevauchement, voie V.
"""
import json
import sys
from datetime import datetime, time

from openpyxl import Workbook
from openpyxl.styles import Alignment, Font, PatternFill

board_path, out, day = sys.argv[1], sys.argv[2], datetime.strptime(sys.argv[3], "%Y-%m-%d")
data = json.load(open(board_path, encoding="utf-8"))


def hm(text):
    h, m = text[:5].split(":")
    return time(int(h), int(m))


trains = {}
for item in data["departures"]:
    stops = item.get("etapes") or []
    trains.setdefault(item["num"], {})["dep"] = (hm(item["fin"]), stops[-1]["localite"] if stops else "")
for item in data["arrivals"]:
    trains.setdefault(item["num"], {})["arr"] = (hm(item["debut"]), item["localite"])

TRACK = {"Paris Est": "B", "Épernay": "E", "Sedan": "D", "Charleville-Mézières": "C", "Champagne-Ardenne TGV": "G",
         "Laon": "F", "Fismes": "G", "Châlons-en-Champagne": "D", "Dijon": "B", "Culmont - Chalindrey": "C"}
rows = []
for num, t in trains.items():
    if num in ("839654", "839659"):      # absents du programme (publiés sur Carto Tchoo uniquement)
        continue
    arr, dep = t.get("arr"), t.get("dep")
    place = (dep or arr)[1]
    rows.append([num, arr[0] if arr else None, dep[0] if dep else None, TRACK.get(place, "A"),
                 arr[1] if arr else "", dep[1] if dep else ""])

by = {r[0]: r for r in rows}
# Écarts volontaires pour la démonstration
by["2716"][3] = "B"                       # voie différente (Carto Tchoo : A)
by["839719"][2] = time(9, 32)              # horaire différent (Carto Tchoo : 09:30)
by["839257"][3] = "F"                      # convergence : arrivée Laon voie F …
by["839914"][3] = "E"                      # … départ Épernay voie E à 08:49
by["839653"][3] = "B"                      # arrivée Champagne TGV voie B …
by["839610"][3] = "C"
# Un seul chevauchement dans la démonstration (voie E, ci-dessous) : ces
# arrivées vont sur une voie libre.
by["839211"][3] = "F"
by["839612"][3] = "C"
by["839614"][3] = "C"
# Trains de début de matinée (déjà passés à l'heure de la démonstration)
rows += [["839908", time(6, 36), time(6, 49), "E", "Épernay", "Épernay"],
         ["839701", None, time(7, 30), "D", "", "Sedan"],
         ["839251", time(7, 49), None, "F", "Laon", ""],
         ["2712", None, time(7, 56), "A", "", "Paris Est"]]
# Train ajouté au programme, absent de Carto Tchoo (départ 08:47 vers Laon)
rows.append(["839262", None, time(8, 47), "C", "", "Laon"])
# Départ Sedan voie A à 08:53 : convergence avec l'arrivée 839653 voie B (Champagne TGV)
rows.append(["839703", None, time(8, 53), "A", "", "Sedan"])

# Arrivée sur la voie V (itinéraire à ouvrir à la main), matériel réutilisé
# au départ 839609 sur la même voie.
by["839610"][3] = "V"
by["839609"][3] = "V"

# Colonnes de réutilisation : Evo Voie, nombre, matériel, réutilisation,
# heure, voie de la réutilisation, Divers. Par défaut : SP à l'arrivée, EP au
# départ (simple repère, sans durée).
REUSE = {
    "839913": ["SP", 1, "Z27500", "pr 839918", time(9, 49), "E", None],
    "839918": ["EP", 1, "Z27500", "du 839913", time(9, 6), "E", None],
    "839915": ["vers GRIL", 1, "Z27500", None, None, None, None],          # chevauche 839913 → 839918
    "839257": ["vers GRIL", 1, "X76500", None, None, None, None],          # durée estimée (10 min)
    "839703": ["de GRIL", 1, "B82515", "du GR9703", time(8, 48), "A", "de 839764 J-1"],
    "839610": ["SP", 1, "X76500", "pr 839609", time(10, 35), "V", None],
    "839609": ["EP", 1, "X76500", "du 839610", time(8, 55), "V", None],
}
for r in rows:
    default = ["SP", 1, None, None, None, None, None] if r[2] is None else ["EP", 1, None, None, None, None, None] if r[1] is None else [None] * 7
    r += REUSE.get(r[0], default)

rows.sort(key=lambda r: (r[2] or r[1]))
wb = Workbook()
ws = wb.active
ws.title = "Programme"
ws["A1"] = "PROGRAMME DE CIRCULATION — GARE DE REIMS (exemple de démonstration)"
ws["A1"].font = Font(bold=True, size=13)
ws["A2"] = day
ws["A2"].number_format = "dd/mm/yyyy"
heads = ["Marche", "Arrivée", "Départ", "Voie", "Origine", "Terminus", "Evo Voie",
         "Matériel", None, "Réutilisation", None, "Voie", "Divers"]
for c, h in enumerate(heads, 1):
    cell = ws.cell(row=4, column=c, value=h)
    cell.font = Font(bold=True, color="FFFFFF")
    cell.fill = PatternFill("solid", fgColor="1F3A5F")
    cell.alignment = Alignment(horizontal="center")
for r, row in enumerate(rows, 5):
    for c, v in enumerate(row, 1):
        cell = ws.cell(row=r, column=c, value=v)
        if isinstance(v, time):
            cell.number_format = "hh:mm"
        cell.alignment = Alignment(horizontal="center" if c <= 4 or c >= 8 else "left")
for col, w in zip("ABCDEFGHIJKLM", (11, 10, 10, 7, 26, 26, 12, 5, 10, 13, 8, 6, 16)):
    ws.column_dimensions[col].width = w
wb.save(out)
json.dump([[x.strftime("%H:%M") if isinstance(x, time) else x for x in r] for r in rows], open(out + ".json", "w"), ensure_ascii=False)
print(len(rows), "lignes")
