"""Construit un programme Excel de démonstration (Reims) à partir d'un relevé Carto Tchoo.

python programme_demo.py <board.json> <sortie.xlsx> <AAAA-MM-JJ>
Écarts volontaires pour illustrer la comparaison : voie, horaire, train absent.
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
# Trains de début de matinée (déjà passés à l'heure de la démonstration)
rows += [["839908", time(6, 36), time(6, 49), "E", "Épernay", "Épernay"],
         ["839701", None, time(7, 30), "D", "", "Sedan"],
         ["839251", time(7, 49), None, "F", "Laon", ""],
         ["2712", None, time(7, 56), "A", "", "Paris Est"]]
# Train ajouté au programme, absent de Carto Tchoo (départ 08:47 vers Laon)
rows.append(["839262", None, time(8, 47), "C", "", "Laon"])
# Départ Sedan voie A à 08:53 : convergence avec l'arrivée 839653 voie B (Champagne TGV)
rows.append(["839703", None, time(8, 53), "A", "", "Sedan"])

rows.sort(key=lambda r: (r[2] or r[1]))
wb = Workbook()
ws = wb.active
ws.title = "Programme"
ws["A1"] = "PROGRAMME DE CIRCULATION — GARE DE REIMS (exemple de démonstration)"
ws["A1"].font = Font(bold=True, size=13)
ws["A2"] = day
ws["A2"].number_format = "dd/mm/yyyy"
heads = ["Marche", "Arrivée", "Départ", "Voie", "Origine", "Terminus"]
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
        cell.alignment = Alignment(horizontal="center" if c <= 4 else "left")
for col, w in zip("ABCDEF", (11, 10, 10, 7, 26, 26)):
    ws.column_dimensions[col].width = w
wb.save(out)
json.dump([[x.strftime("%H:%M") if isinstance(x, time) else x for x in r] for r in rows], open(out + ".json", "w"), ensure_ascii=False)
print(len(rows), "lignes")
