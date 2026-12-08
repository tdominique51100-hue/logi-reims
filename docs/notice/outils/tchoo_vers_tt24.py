"""Convertit le relevé Carto Tchoo de démonstration au format TrainTracker24.

python tchoo_vers_tt24.py <carto_tchoo.json> <sortie_tt24.json> <AAAA-MM-JJ>
Les captures des deux notices montrent ainsi les mêmes trains, horaires,
voies et retards. TrainTracker24 ne publie pas la cause des retards : elle
n'est pas reprise. Lancer avec TZ=Europe/Paris (heures locales de Reims).
"""
import json
import sys
from datetime import datetime

source, sortie, jour = sys.argv[1], sys.argv[2], datetime.strptime(sys.argv[3], "%Y-%m-%d")
data = json.load(open(source, encoding="utf-8"))
retards = {}
delayed = data.get("delayed") or {}
for item in (delayed.values() if isinstance(delayed, dict) else delayed):
    retards[str(item["numero"]).lstrip("0")] = int(float(item.get("min") or 0))


def element(item, heure, origine, destination):
    numero = str(item["num"]).lstrip("0")
    h, m = heure[:5].split(":")
    prevu = int(jour.replace(hour=int(h), minute=int(m)).timestamp())
    retard = retards.get(numero, 0)
    return {"trainNumber": numero, "trainType": str(item.get("origine") or "ter").lower(),
            "origin": origine, "destination": destination, "scheduled": prevu,
            "actual": prevu + retard * 60, "delaySec": retard * 60,
            "status": "delayed" if retard else "on_time", "platform": item.get("platform") or None}


departs = []
for item in data["departures"]:
    etapes = item.get("etapes") or []
    departs.append(element(item, item.get("fin") or item["debut"], "Reims", etapes[-1]["localite"] if etapes else ""))
arrivees = [element(item, item.get("debut") or item["fin"], item.get("localite", ""), "Reims") for item in data["arrivals"]]
json.dump({"stationId": "StopArea:OCE87171009", "stationName": "Reims", "date": jour.strftime("%Y%m%d"),
           "departures": departs, "arrivals": arrivees}, open(sortie, "w", encoding="utf-8"), ensure_ascii=False, indent=0)
print(len(departs), "départs,", len(arrivees), "arrivées,", len(retards), "retard(s)")
