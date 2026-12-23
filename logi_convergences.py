import re
import sys
import os
import json
import threading
import subprocess
import importlib.util
import webbrowser
import ctypes
from ctypes import wintypes
import math
import unicodedata
from datetime import date, datetime, time, timedelta
from pathlib import Path
from urllib.parse import urlencode
import tkinter as tk
from tkinter import filedialog, messagebox, ttk
from tkinter import font as tkfont

from openpyxl import load_workbook
try:
    import requests
except ImportError:
    requests = None
try:
    # Certificats du magasin Windows (dont ceux ajoutés par le réseau d'une
    # entreprise qui inspecte le HTTPS) au lieu de la seule liste de Python.
    import truststore
    truststore.inject_into_ssl()
except Exception:
    truststore = None
try:
    import winsound
except ImportError:
    winsound = None


# Matrices transcribed from the user's Reims convergence table.
MATRIX_P = {("B", "C"), ("B", "D"), ("C", "D"), ("D", "C"), ("E", "F"), ("F", "E")}
MATRIX_I = {("B", "A"), ("C", "D"), ("D", "C"), ("E", "F"), ("F", "E")}
TRACKS = set("ABCDEFG")
# Colonnes facultatives du programme, repérées par leur titre (feuille réelle :
# Evo Voie, Matériel sur 2 cases, Réutilisation sur 3 cases, Divers).
OPTIONAL_COLUMNS = ("evo voie", "materiel", "reutilisation", "divers")
# Durée estimée d'une manœuvre de garage (mise en place sans heure, départ au
# garage sans heure) : « dégare dans les 5-10 min max ».
MATERIAL_DEFAULT_MIN = 10

# Version de Logi Reims (identique à celle de l'appli Android, mobile/pubspec.yaml ;
# vérifié par les tests). À augmenter avant chaque publication.
APP_VERSION = "1.5.2"
# Les versions sont publiées sur la page « Releases » du dépôt GitHub (public).
RELEASES_API = "https://api.github.com/repos/tdominique51100-hue/logi-reims/releases/latest"
RELEASES_PAGE = "https://github.com/tdominique51100-hue/logi-reims/releases/latest"
ALERT_LEAD_MINUTES = 5
ZONE_ALIASES = {
    "Zone 1": ("dijon", "culmont", "sedan", "charleville", "laon", "st dizier", "saint dizier"),
    "Zone 2": ("luneville", "champ tgv", "champagne tgv", "champagne ardenne tgv", "epernay", "paris est", "fismes"),
}
DEPARTURE_DESTINATIONS = {
    "Zone 1": ["Châlons", "Châlons-en-Champagne", "Chaumont", "Dijon", "Dijon Ville", "Culmont", "Culmont-Chalindrey", "Sedan", "Charleville", "Charleville-Mézières", "Laon", "St-Dizier", "Saint-Dizier"],
    "Zone 2": ["Lunéville", "Champagne TGV", "Champagne-Ardenne TGV", "Champ. TGV", "Épernay", "Paris Est", "Fismes"],
}


class _WinRect(ctypes.Structure):
    _fields_ = [("left", wintypes.LONG), ("top", wintypes.LONG), ("right", wintypes.LONG), ("bottom", wintypes.LONG)]


class _MonitorInfo(ctypes.Structure):
    _fields_ = [("cbSize", wintypes.DWORD), ("rcMonitor", _WinRect), ("rcWork", _WinRect), ("dwFlags", wintypes.DWORD)]


def monitor_work_areas(fallback=None):
    """Return usable monitor rectangles, with the primary monitor first."""
    areas = []
    if os.name == "nt":
        user32 = ctypes.windll.user32
        enum_type = ctypes.WINFUNCTYPE(wintypes.BOOL, wintypes.HANDLE, wintypes.HANDLE, ctypes.POINTER(_WinRect), wintypes.LPARAM)

        def collect(monitor, _dc, _rect, _data):
            info = _MonitorInfo()
            info.cbSize = ctypes.sizeof(_MonitorInfo)
            if user32.GetMonitorInfoW(monitor, ctypes.byref(info)):
                r = info.rcWork
                areas.append((bool(info.dwFlags & 1), r.left, r.top, r.right - r.left, r.bottom - r.top))
            return True

        callback = enum_type(collect)
        user32.GetMonitorInfoW.argtypes = [wintypes.HANDLE, ctypes.POINTER(_MonitorInfo)]
        user32.GetMonitorInfoW.restype = wintypes.BOOL
        user32.EnumDisplayMonitors.argtypes = [wintypes.HANDLE, ctypes.POINTER(_WinRect), enum_type, wintypes.LPARAM]
        user32.EnumDisplayMonitors.restype = wintypes.BOOL
        user32.EnumDisplayMonitors(None, None, callback, 0)
    if areas:
        areas.sort(key=lambda item: (not item[0], item[2], item[1]))
        return [(left, top, width, height) for _primary, left, top, width, height in areas]
    if fallback is not None:
        return [(fallback.winfo_vrootx(), fallback.winfo_vrooty(), fallback.winfo_screenwidth(), fallback.winfo_screenheight())]
    return [(0, 0, 1280, 800)]


# ---------------------------------------------------------------------------
# Acquittement depuis n'importe quelle fenêtre (Windows)
# ---------------------------------------------------------------------------
# Pendant une alarme, la touche Espace (et la touche d'acquittement choisie)
# est réservée à Logi Reims dans tout Windows : on acquitte même si une autre
# application a le focus. Les touches sont rendues dès que les alarmes sont
# acquittées, elles ne gênent donc pas la frappe le reste du temps.
VK_CODES = {"space": 0x20, "Return": 0x0D, "Escape": 0x1B, "F1": 0x70, "F2": 0x71, "F3": 0x72, "F4": 0x73, "F5": 0x74}
MOD_NOREPEAT = 0x4000
WM_HOTKEY = 0x0312
WM_QUIT = 0x0012


def global_ack_codes(configured_key):
    """Codes de touches Windows à réserver : Espace + touche d'acquittement choisie."""
    codes = [VK_CODES["space"]]
    extra = VK_CODES.get(configured_key)
    if extra and extra not in codes:
        codes.append(extra)
    return codes


class GlobalAckKeys:
    """Touches globales actives seulement entre start() et stop().

    RegisterHotKey exige une boucle de messages sur le fil qui enregistre :
    un fil dédié s'en charge et appelle on_press à chaque appui.
    """

    def __init__(self, on_press):
        self.on_press = on_press
        self._thread = None
        self._thread_id = None

    @property
    def active(self):
        return self._thread is not None

    def start(self, codes):
        if os.name != "nt" or self._thread is not None:
            return
        ready = threading.Event()

        def run():
            user32 = ctypes.windll.user32
            self._thread_id = ctypes.windll.kernel32.GetCurrentThreadId()
            registered = [i for i, code in enumerate(codes, 1) if user32.RegisterHotKey(None, i, MOD_NOREPEAT, code)]
            ready.set()
            msg = wintypes.MSG()
            while user32.GetMessageW(ctypes.byref(msg), None, 0, 0) > 0:
                if msg.message == WM_HOTKEY:
                    self.on_press()
            for i in registered:
                user32.UnregisterHotKey(None, i)

        self._thread = threading.Thread(target=run, daemon=True)
        self._thread.start()
        ready.wait(2)

    def stop(self):
        if self._thread is None:
            return
        if self._thread_id:
            ctypes.windll.user32.PostThreadMessageW(self._thread_id, WM_QUIT, 0, 0)
        self._thread = None
        self._thread_id = None


def resource_path(relative_path):
    bundle_root = Path(getattr(sys, "_MEIPASS", Path(__file__).resolve().parent))
    return bundle_root / relative_path


def plain(value):
    text = unicodedata.normalize("NFKD", str(value or ""))
    return "".join(ch for ch in text if not unicodedata.combining(ch)).strip().lower()


def parse_clock(value):
    if isinstance(value, datetime):
        return value.hour * 60 + value.minute + value.second / 60
    if isinstance(value, time):
        return value.hour * 60 + value.minute + value.second / 60
    if isinstance(value, (int, float)) and not isinstance(value, bool):
        fraction = float(value) % 1
        return fraction * 24 * 60
    text = str(value or "").strip()
    match = re.fullmatch(r"(\d{1,2})[:h](\d{2})(?:[:](\d{2}))?", text, re.I)
    if not match:
        return None
    hour, minute, second = int(match.group(1)), int(match.group(2)), int(match.group(3) or 0)
    if hour > 23 or minute > 59 or second > 59:
        return None
    return hour * 60 + minute + second / 60


def parse_train_number(value):
    text = str(value or "").strip()
    match = re.fullmatch(r"(\d+)(?:\.0)?", text)
    return (text, int(match.group(1))) if match else (None, None)


def parse_track(value):
    """Voie A à G en tête de case, y compris notée occupée (« FOQP »)."""
    text = str(value or "").strip().upper()
    match = re.match(r"^([A-G])(?:\s|$|OQ\s*P)", text)
    return match.group(1) if match else None


def parse_any_track(value):
    """Voie écrite comme une lettre seule en tête de case, y compris hors A–G
    (ex. « V ») ou notée occupée (« FOQP » : le train arrive sur la voie F où
    une autre rame est déjà à quai) ; None sinon (« voie 12 »)."""
    text = str(value or "").strip().upper()
    match = re.match(r"^([A-Z])(?:\s|$|OQ\s*P)", text)
    return match.group(1) if match else None


def track_noted_occupied(value):
    """Vrai si la voie est notée occupée (« FOQP », « F OQP ») : le train arrive
    sur une voie où un autre est déjà à quai, en général pour s'y raccorder."""
    return parse_any_track(value) is not None and re.search(r"OQ\s*P", str(value).upper()) is not None


def cell_text(value):
    """Texte d'une case Excel sur une seule ligne (« 27689\\n27923 » →
    « 27689 27923 », 1.0 → « 1 »)."""
    if value is None:
        return ""
    if isinstance(value, float) and value.is_integer():
        value = int(value)
    return " ".join(str(value).split())


def parse_reuse(value):
    """Case « Réutilisation » : « du GR9855 » → (« du », « GR9855 »),
    « pr 839256 » → (« pr », « 839256 »), « 2721 » → (« », « 2721 »).

    La tête ou la queue d'un train formé de deux rames (« pr T839771 »,
    « du Q839758 ») désigne le train lui-même : « 839771 », « 839758 »."""
    text = cell_text(value)
    match = re.fullmatch(r"(du|pr)\s+(.+)", text, re.I)
    direction, train = (match.group(1).lower(), match.group(2).strip()) if match else ("", text)
    part = re.fullmatch(r"[TQ]\s*(\d+)", train, re.I)
    return direction, part.group(1) if part else train


def classify_zone(value):
    city = re.sub(r"[^a-z0-9]+", " ", plain(value)).strip()
    if not city:
        return None
    for zone, aliases in getattr(classify_zone, "aliases", ZONE_ALIASES).items():
        for alias in aliases:
            if city == alias or city.startswith(alias + " "):
                return zone
    return None


def workbook_schedule(path, config=None):
    """Date, arrivées, départs et lignes ignorées (analyse des convergences)."""
    data = workbook_schedule_full(path, config)
    return data["date"], data["arrivals"], data["departures"], data["skipped"]


def workbook_schedule_full(path, config=None):
    """Comme workbook_schedule, avec en plus les lignes « occupations » : une
    par train et par voie, avec ses heures d'arrivée et de départ (l'une des
    deux peut manquer), sans filtre de zone."""
    # Load normally and scan rows in sequence. Random cell access on an
    # openpyxl ReadOnlyWorksheet reparses the XML from the beginning each time.
    config = config or {"col_train": "A", "col_arrival": "B", "col_departure": "D", "col_track": "F", "col_origin": "G", "col_destination": "H", "first_row": 5}
    wb = load_workbook(path, read_only=False, data_only=True)
    schedule_date = None
    for sheet in wb.worksheets:
        for row in sheet.iter_rows(min_row=1, max_row=min(3, sheet.max_row), max_col=min(sheet.max_column, 100)):
            for cell in row:
                if isinstance(cell.value, datetime):
                    schedule_date = cell.value.date()
                    break
                if isinstance(cell.value, date):
                    schedule_date = cell.value
                    break
            if schedule_date:
                break
        if schedule_date:
            break

    arrivals = []
    departures = []
    occupations = []
    seen_occupations = set()
    skipped = 0
    for sheet in wb.worksheets:
        header_row = None
        columns = {}
        for row_num in range(1, min(sheet.max_row, 12) + 1):
            found = {}
            header_values = next(sheet.iter_rows(min_row=row_num, max_row=row_num, values_only=True, max_col=min(sheet.max_column, 100)))
            for col_num, value in enumerate(header_values):
                label = plain(value)
                # Première occurrence : la feuille réelle a une 2e colonne « Voie »
                # (celle de la réutilisation), qui ne doit pas remplacer la vraie.
                if label in ("marche", "arrivee", "depart", "voie", "origine", "terminus") + OPTIONAL_COLUMNS:
                    found.setdefault(label, col_num)
            if {"marche", "arrivee", "depart", "voie", "origine", "terminus"}.issubset(found):
                header_row, columns = row_num, found
                break
        if not header_row:
            try:
                columns = {
                    "marche": _column_index(config["col_train"]),
                    "arrivee": _column_index(config["col_arrival"]),
                    "depart": _column_index(config["col_departure"]),
                    "voie": _column_index(config["col_track"]),
                    "origine": _column_index(config["col_origin"]),
                    "terminus": _column_index(config["col_destination"]),
                }
                header_row = max(0, int(config.get("first_row", 5)) - 1)
            except (KeyError, TypeError, ValueError):
                continue

        seen_arrivals = set()
        seen_departures = set()
        # Colonnes facultatives : Matériel (nombre, type), Réutilisation (texte,
        # heure, voie) ; la feuille les a si elle a « Evo Voie » ou « Réutilisation ».
        reuse_columns = "evo voie" in columns or "reutilisation" in columns
        spans = {"materiel": 1, "reutilisation": 2}
        data_max_col = max(col + spans.get(label, 0) for label, col in columns.items()) + 1
        for row_num, row in enumerate(sheet.iter_rows(min_row=header_row + 1, max_col=data_max_col, values_only=True), start=header_row + 1):
            def cell(label, offset=0):
                col = columns.get(label)
                return row[col + offset] if col is not None and col + offset < len(row) else None
            train_raw = cell("marche")
            arrival_raw = cell("arrivee")
            departure_raw = cell("depart")
            track_raw = cell("voie")
            origin_raw = cell("origine")
            destination_raw = cell("terminus")
            train_text, train_value = parse_train_number(train_raw)
            track = parse_track(track_raw)
            any_track = parse_any_track(track_raw)
            arrival_min, departure_min = parse_clock(arrival_raw), parse_clock(departure_raw)
            # Le tableau d'occupation dessine aussi les voies hors A–G (ex. « V ») ;
            # les convergences (plus bas) restent limitées aux voies A–G.
            if train_value is not None and any_track is not None and (arrival_min is not None or departure_min is not None):
                reuse_dir, reuse_train = parse_reuse(cell("reutilisation"))
                extra = {
                    "evo": cell_text(cell("evo voie")),
                    "material": " · ".join(t for t in (cell_text(cell("materiel")), cell_text(cell("materiel", 1))) if t),
                    "misc": cell_text(cell("divers")),
                    "reuse_dir": reuse_dir, "reuse_train": reuse_train,
                    "reuse_time": parse_clock(cell("reutilisation", 1)),
                    "reuse_track": parse_any_track(cell("reutilisation", 2)) or "",
                    "reuse_columns": reuse_columns,
                    "occupied": track_noted_occupied(track_raw),
                }
                # La tête et la queue d'un même train (T PASS / Q SP) ont les mêmes
                # heures : la réutilisation les distingue.
                occupation_key = (train_text, any_track, arrival_min, departure_min, extra["evo"], reuse_train, extra["reuse_time"])
                if occupation_key not in seen_occupations:
                    seen_occupations.add(occupation_key)
                    occupations.append({
                        "train": train_text, "track": any_track,
                        "arrival": arrival_min, "departure": departure_min,
                        "origin": "" if origin_raw is None else str(origin_raw).strip(),
                        "destination": "" if destination_raw is None else str(destination_raw).strip(),
                        "sheet": sheet.title, "row": row_num,
                        # Même clé que l'onglet Départs : un changement de voie ou une
                        # annulation saisi d'un côté vaut aussi de l'autre.
                        "key": f"{sheet.title}:{row_num}:{train_text}",
                        **extra,
                    })
            if train_value is None or track not in TRACKS:
                if arrival_raw is not None or departure_raw is not None:
                    skipped += 1
                continue
            parity = "P" if train_value % 2 == 0 else "I"
            for raw_time, bucket in ((arrival_raw, arrivals), (departure_raw, departures)):
                minutes = parse_clock(raw_time)
                if minutes is None:
                    if raw_time is not None:
                        skipped += 1
                    continue
                endpoint = origin_raw if bucket is arrivals else destination_raw
                zone = classify_zone(endpoint)
                if zone is None:
                    skipped += 1
                    continue
                key = (train_text, track, minutes)
                seen = seen_arrivals if bucket is arrivals else seen_departures
                if key in seen:
                    continue
                seen.add(key)
                bucket.append({
                    "train": train_text,
                    "parity": parity,
                    "track": track,
                    "endpoint": str(endpoint).strip(),
                    "zone": zone,
                    "minutes": minutes,
                    "clock": f"{int(minutes // 60):02d}:{int(minutes % 60):02d}",
                    "sheet": sheet.title,
                    "row": row_num,
                })
    wb.close()
    if not arrivals and not departures:
        raise ValueError("Aucune circulation exploitable trouvée. Le fichier doit contenir les colonnes Marche, Arrivée, Départ, Voie, Origine et Terminus, avec des destinations classées en zone 1 ou zone 2.")
    return {"date": schedule_date, "arrivals": arrivals, "departures": departures, "skipped": skipped, "occupations": occupations}


def parse_version(text):
    """« v1.2.3 » ou « 1.2.3 » → (1, 2, 3) ; None si ce n'est pas un numéro de version."""
    m = re.fullmatch(r"v?(\d+)\.(\d+)(?:\.(\d+))?", str(text or "").strip())
    if not m:
        return None
    return int(m.group(1)), int(m.group(2)), int(m.group(3) or 0)


def newer_release(release, current, asset_name):
    """Si la publication GitHub « release » est plus récente que « current »,
    renvoie {version, notes, page, download} (download : lien direct du fichier
    « asset_name », ou la page de la publication s'il manque). Sinon None."""
    if not isinstance(release, dict) or release.get("draft") or release.get("prerelease"):
        return None
    latest, mine = parse_version(release.get("tag_name")), parse_version(current)
    if latest is None or mine is None or latest <= mine:
        return None
    page = release.get("html_url") or RELEASES_PAGE
    download = next((a.get("browser_download_url") for a in release.get("assets") or []
                     if a.get("name") == asset_name and a.get("browser_download_url")), page)
    return {"version": ".".join(map(str, latest)), "notes": (release.get("body") or "").strip(),
            "page": page, "download": download}


def update_asset_name():
    """Nom du fichier à télécharger pour mettre à jour le logiciel PC (depuis la
    1.4.0, il n'y a plus qu'une version : « Complet », Carto Tchoo)."""
    return "Logi_Reims_Complet_Portable.exe"


def check_for_update(current=APP_VERSION):
    """Interroge GitHub. Renvoie (mise à jour ou None, None) ou (None, cause de l'échec)."""
    data, error = http_get_json(RELEASES_API, headers={"Accept": "application/vnd.github+json", "User-Agent": "LogiReims"}, timeout=10)
    if error:
        if "404" in str(error):  # aucune version publiée pour l'instant
            return None, None
        return None, error
    return newer_release(data, current, update_asset_name()), None


def track_occupation_text(o):
    """Phrase de détail d'une occupation de voie (affichée au survol)."""
    if o["kind"] == "sejour":
        text = (f"Train {o['train']} · voie {o['track']} · {clock_text(o['start'])} → {clock_text(o['end'])} "
                f"({round_minutes(o['duration'])} min à quai)")
    elif o["kind"] == "arrivee":
        text = f"Train {o['train']} · voie {o['track']} · arrivée à {clock_text(o['start'])} (pas de départ au programme)"
    else:
        text = f"Train {o['train']} · voie {o['track']} · départ à {clock_text(o['start'])} (pas d'arrivée au programme)"
    route = " → ".join(p for p in (o.get("origin"), o.get("destination")) if p)
    if route:
        text += f" · {route}"
    for detail in _material_details(o):
        text += f" · {detail}"
    if o.get("track_changed"):
        text += f" · voie modifiée (programme : {o['planned_track']})"
    if o.get("requested_track"):
        text += f" · voie saisie « {o['requested_track']} » hors voies A–G et V : dessiné sur la voie du programme"
    if o.get("cancelled"):
        text += " · TRAIN ANNULÉ (voie libre)"
    if o["conflict"]:
        text += f" · ⚠ voie occupée en même temps par {', '.join(o['conflicts_with'])}"
    return text


def apply_track_entries(rows, track_changes, cancelled):
    """Applique aux lignes d'occupation les saisies manuelles du jour, les mêmes
    que l'onglet Départs : voie modifiée (« track_changes », clé → voie) et
    trains annulés (« cancelled », ensemble de clés).

    Chaque ligne garde sa voie du programme (« planned_track ») et reçoit
    « track_changed », « cancelled » et, si la voie saisie n'est pas une des
    voies A à G ou V (CHOOSABLE_TRACKS), « requested_track » (le train reste
    alors sur sa voie du programme). Les lignes d'origine ne sont pas modifiées.

    Une barre qui réunit deux lignes Excel (voir link_material) porte leurs deux
    clés dans « parts » : la voie retenue est la première saisie en suivant
    « parts » (le départ d'abord) ; la barre n'est annulée que si toutes ses
    lignes le sont, sinon « cancelled_parts » liste les lignes annulées.
    """
    result = []
    for row in rows:
        parts = row.get("parts") or [{"key": row.get("key"), "role": "depart", "train": row["train"]}]
        keys = [part["key"] for part in parts]
        planned = row.get("planned_track", row["track"])
        all_cancelled = all(key in cancelled for key in keys)
        new = {**row, "track": planned, "planned_track": planned, "track_changed": False,
               "requested_track": None, "cancelled": all_cancelled,
               "cancelled_parts": [] if all_cancelled else [part for part in parts if part["key"] in cancelled]}
        wanted = next((str(track_changes.get(key) or "").strip() for key in keys
                       if str(track_changes.get(key) or "").strip()), "")
        if wanted:
            track = parse_any_track(wanted)
            if track is None or track not in CHOOSABLE_TRACKS:
                new["requested_track"] = wanted
            elif track != planned:
                new["track"], new["track_changed"] = track, True
        result.append(new)
    return result


def track_label(o):
    """Texte écrit à côté d'un repère ou d'une barre de séjour (« ⇄ » : voie
    modifiée à la main)."""
    mark = "⇄ " if o.get("track_changed") else ""
    if o.get("placement") == "garage_in":
        return f"{mark}{o['placement_text']} ▸ {o['train']}"
    if o.get("placement") == "garage_out":
        return f"{mark}{o['train']} ▸ {o['placement_text']}"
    train = f"{mark}{o['train']}"
    return f"{train} ▸" if o["kind"] == "arrivee" else f"▸ {train}" if o["kind"] == "depart" else train


def track_px_per_minute(zoom, scale):
    """Pixels par minute de la frise : niveau de zoom (à 100 %) × facteur d'écran."""
    return zoom * scale


def track_letter_minutes(first, last):
    """Heures pleines où la lettre de la voie est rappelée sur sa bande."""
    return list(range(first, last, 60))


def track_letter_positions(first, last, zoom, placed, width, offset):
    """Abscisses (pixels) des lettres rappelées, « offset » après chaque heure
    pleine. Une lettre de largeur « width » qui toucherait un train du premier
    couloir (barre ou numéro) n'est pas dessinée : les textes se mélangeraient."""
    positions = []
    for minute in track_letter_minutes(first, last):
        x = (minute - first) * zoom + offset
        if not any(p["lane"] == 0 and p["left"] < x + width and p["right"] > x for p in placed):
            positions.append(x)
    return positions


def layout_track(items, first, zoom, measure, scale=1.0):
    """Met en page les occupations d'une voie (même règle que l'appli Android).

    Chaque élément reçoit son étendue horizontale en pixels, numéro du train
    compris avec une marge de 4 px (« left », « right »), « inside » (numéro écrit dans la barre) et
    un couloir (« lane ») : deux éléments qui se toucheraient vont dans des
    couloirs différents, pour que rien ne se superpose quel que soit le zoom.
    « scale » : facteur d'écran appliqué aux petites marges (1 : mêmes valeurs
    que l'appli Android). Renvoie (placements, nombre de couloirs).
    """
    placed = []
    for o in items:
        xa = (o["start"] - first) * zoom
        width = measure(track_label(o))
        if o["kind"] == "sejour":
            xb = max(xa + 3 * scale, (o["end"] - first) * zoom)
            inside = width + 6 * scale <= xb - xa
            placed.append({"item": o, "left": xa, "right": xb if inside else xb + 7 * scale + width, "inside": inside})
        elif o["kind"] == "arrivee":
            placed.append({"item": o, "left": xa - 2 * scale, "right": xa + 9 * scale + width, "inside": False})
        else:
            placed.append({"item": o, "left": xa - 9 * scale - width, "right": xa + 2 * scale, "inside": False})
    placed.sort(key=lambda p: p["left"])
    lane_ends = []
    for p in placed:
        lane = next((n for n, end in enumerate(lane_ends) if end <= p["left"]), None)
        if lane is None:
            lane_ends.append(p["right"])
            lane = len(lane_ends) - 1
        else:
            lane_ends[lane] = p["right"]
        p["lane"] = lane
    return placed, max(1, len(lane_ends))


def track_occupations(rows):
    """Occupation théorique des voies, à partir des lignes du programme.

    Un train qui a une arrivée et un départ occupe sa voie de l'une à l'autre
    (« sejour »). Un train qui n'a qu'une arrivée (« arrivee ») ou qu'un départ
    (« depart ») n'a pas de durée connue : il est repéré à son heure seulement.
    Deux occupations d'une même voie qui se chevauchent sont marquées
    « conflict » (un repère compte s'il tombe strictement pendant un séjour),
    sauf deux parties d'un même train (même « group_in » ou « group_out », voir
    link_material) et un raccordement prévu (_planned_coupling ; le train à quai
    est alors nommé dans « coupled_with ») ; un train annulé (« cancelled »,
    voir apply_track_entries) libère sa voie.
    Renvoie une liste triée par voie puis par heure de début.
    """
    result = []
    for row in rows:
        arrival, departure = row.get("arrival"), row.get("departure")
        if arrival is None and departure is None:
            continue
        start = arrival if arrival is not None else departure
        end = departure if departure is not None else arrival
        if end < start:  # départ après minuit
            end += 1440
        kind = "sejour" if arrival is not None and departure is not None else "arrivee" if departure is None else "depart"
        result.append({**row, "start": start, "end": end, "duration": end - start, "kind": kind,
                       "cancelled": bool(row.get("cancelled")), "conflict": False, "conflicts_with": [], "coupled_with": []})
    result.sort(key=lambda o: (o["track"], o["start"], o["end"], o["train"]))
    for i, a in enumerate(result):
        for b in result[i + 1:]:
            if b["track"] != a["track"]:
                break
            if a["cancelled"] or b["cancelled"]:
                continue
            coupled = [(x, y) for x, y in ((a, b), (b, a)) if _joins(x, y)]
            for x, y in coupled:
                x["coupled_with"].append(y["train"])
            if coupled or _same_train_parts(a, b):
                continue
            if a["start"] < b["end"] and b["start"] < a["end"]:
                a["conflict"] = b["conflict"] = True
                a["conflicts_with"].append(b["train"])
                b["conflicts_with"].append(a["train"])
    return result


def _same_train_parts(a, b):
    """Deux barres qui ont la même arrivée (tête et queue d'un même train) ou
    le même départ (matériels accrochés ensemble) ne sont pas en conflit."""
    return bool((a.get("group_in") and a.get("group_in") == b.get("group_in"))
                or (a.get("group_out") and a.get("group_out") == b.get("group_out")))


def _joins(x, y):
    """Vrai si « x », noté « OQP », se raccorde à « y » comme prévu : même voie
    au programme, et « y » y est à quai quand « x » arrive, aux heures du
    programme. Les barres aux heures réelles (effective_bars) doivent en plus
    garder cet ordre. Un train resté à quai à cause d'un retard, un autre mis là
    à la main ou un 3e train qui arrive ensuite ne sont donc pas concernés."""
    if not x.get("occupied") or x.get("planned_track", x["track"]) != y.get("planned_track", y["track"]):
        return False
    if x.get("group_in") and x.get("group_in") == y.get("group_in"):
        return False  # tête et queue d'un même train
    if y["kind"] == "depart":  # à quai avant son départ, depuis une heure inconnue
        return x["start"] <= y["start"] < x["end"]
    return (y["start"] <= x["start"] < y["end"]
            and y.get("real_start", y["start"]) <= x.get("real_start", x["start"]))


def _planned_coupling(a, b):
    """L'un des deux trains se raccorde à l'autre comme prévu (voir _joins)."""
    return _joins(a, b) or _joins(b, a)


def _material_details(o):
    """Mentions du détail venant des colonnes Evo Voie, Réutilisation, Matériel
    et Divers (vide pour un programme sans ces colonnes)."""
    details = []
    placement, where = o.get("placement"), o.get("placement_text")
    if placement == "garage_in":
        if o.get("estimated"):
            details.append(f"mise en place {where} (estimation : {MATERIAL_DEFAULT_MIN} min avant le départ)")
        elif o.get("reuse_train"):
            details.append(f"mise en place {where} ({o['reuse_train']} à quai à {clock_text(o['start'])})")
        else:
            details.append(f"mise en place {where} (à quai à {clock_text(o['start'])})")
    elif placement == "garage_out":
        if o.get("estimated"):
            details.append(f"part au garage (estimation : {MATERIAL_DEFAULT_MIN} min après l'arrivée)")
        elif o.get("reuse_train"):
            details.append(f"part au garage en {o['reuse_train']} à {clock_text(o['end'])}")
        else:
            details.append(f"part au garage à {clock_text(o['end'])}")
    if o.get("coupled_with"):
        details.append(f"raccordement prévu (OQP) avec {', '.join(o['coupled_with'])}")
    elif o.get("occupied") and not o.get("track_changed"):
        details.append("raccordement prévu (OQP)")
    reuse_track = o.get("reuse_track")
    if reuse_track and reuse_track != o.get("planned_track", o["track"]):
        details.append(f"réutilisation sur la voie {reuse_track}")
    if o.get("material"):
        details.append(f"matériel {o['material']}")
    if o.get("misc"):
        details.append(o["misc"])
    for part in o.get("cancelled_parts") or []:
        details.append(f"départ {part['train']} annulé" if part["role"] == "depart" else f"arrivée {part['train']} annulée")
    return details


def _group(train, minutes):
    """Identifiant d'un passage (train + heure) pour la règle « même train »."""
    return None if minutes is None else f"{train}@{minutes:g}"


def _joined(*values):
    """Valeurs distinctes non vides, jointes par « / »."""
    seen = []
    for value in values:
        if value and value not in seen:
            seen.append(value)
    return " / ".join(seen)


def _evo_stays(evo):
    """Arrivée dont le matériel reste à quai (SP, Q SP) ou repart (T PASS)."""
    words = plain(evo).split()
    return "sp" in words or "pass" in words


def _evo_from_garage(evo):
    """Départ dont le matériel vient d'un garage par manœuvre (« de GRIL »,
    « de 27B », « X », « Z »…) : tout sauf vide, EP ou SP."""
    words = plain(evo).split()
    return bool(words) and words[0] not in ("ep", "sp")


def _placement_text(evo, placement):
    """« de GRIL », « de 23B » (« de 23B à Raccoder »), « de Z », « vers 27B »,
    « vers garage »."""
    words = str(evo or "").split()
    first = plain(words[0]) if words else ""
    if placement == "garage_in":
        return " ".join(words[:2]) if first == "de" else f"de {words[0]}"
    return " ".join(words[:2]) if first == "vers" else "vers garage"


def link_material(rows):
    """Transforme les lignes du programme en barres d'occupation, en suivant le
    matériel grâce aux colonnes Evo Voie et Réutilisation (spec du 20/12/2026) :

    1. une ligne avec arrivée et départ : barre de l'une à l'autre ;
    2. une arrivée SP « pr Y » et le départ EP « du X » du même matériel (même
       voie, heures concordantes à 1 min près) : une seule barre « X → Y » ;
    3. une arrivée non liée : jusqu'à l'heure de sa réutilisation si elle reste
       à quai (SP, Q SP, T PASS), sinon départ au garage (« garage_out ») à
       l'heure écrite ou estimé à MATERIAL_DEFAULT_MIN minutes ;
    4. un départ non lié : depuis l'heure de sa réutilisation (mise en place
       « garage_in » s'il vient d'un garage), ou estimé MATERIAL_DEFAULT_MIN
       minutes avant le départ s'il vient d'un garage sans heure ;
    5. sinon un simple repère (arrivée ou départ seul), comme avant.

    Chaque barre reçoit « parts » (les lignes Excel réunies, départ d'abord),
    « placement », « placement_text », « estimated », « group_in » et
    « group_out » (règle « même train » de track_occupations), ainsi que
    « arrival_part » et « departure_part » : la ligne Excel dont l'heure
    d'arrivée (de départ) est le début (la fin) de la barre, ou None (une mise
    en place ou un départ au garage ne sont pas des heures du programme ;
    servent au dévoiement, version 1.5.0). La fonction est idempotente : une
    ligne qui a déjà « parts » est rendue telle quelle.
    """
    def part(row, role):
        return {"key": row.get("key"), "role": role, "train": row["train"]}

    def bar(row, **fields):
        base = {"placement": "", "placement_text": "", "estimated": False,
                "group_in": _group(row["train"], row.get("arrival")),
                "group_out": _group(row["train"], row.get("departure")),
                "arrival_part": part(row, "arrivee") if row.get("arrival") is not None else None,
                "departure_part": part(row, "depart") if row.get("departure") is not None else None}
        return {**row, **base, **fields}

    arrivals_only = [i for i, r in enumerate(rows) if "parts" not in r and r.get("arrival") is not None and r.get("departure") is None]
    linked = {}   # indice de l'arrivée → indice du départ
    for d, dep in enumerate(rows):
        if "parts" in dep or dep.get("arrival") is not None or dep.get("departure") is None:
            continue
        source, when = dep.get("reuse_train"), dep.get("reuse_time")
        if not source or when is None:
            continue
        for a in arrivals_only:
            arr = rows[a]
            if (a not in linked and arr["train"] == source and arr["track"] == dep["track"]
                    and abs(arr["arrival"] - when) <= 1 and arr.get("reuse_train") in ("", None, dep["train"])):
                linked[a] = d
                break
    linked_departures = set(linked.values())

    result = []
    for i, row in enumerate(rows):
        if "parts" in row:
            result.append(row)
            continue
        arrival, departure = row.get("arrival"), row.get("departure")
        evo, reuse_train, reuse_time = row.get("evo", ""), row.get("reuse_train", ""), row.get("reuse_time")
        if i in linked_departures:
            continue
        if i in linked:
            dep = rows[linked[i]]
            result.append(bar(
                {**row, **dep}, train=f"{row['train']} → {dep['train']}",
                arrival=arrival, departure=dep["departure"],
                parts=[part(dep, "depart"), part(row, "arrivee")],
                arrival_part=part(row, "arrivee"), departure_part=part(dep, "depart"),
                origin=row.get("origin", ""), destination=dep.get("destination", ""),
                material=_joined(row.get("material"), dep.get("material")),
                misc=_joined(row.get("misc"), dep.get("misc")),
                occupied=bool(row.get("occupied") or dep.get("occupied")),
                group_in=_group(row["train"], arrival), group_out=_group(dep["train"], dep["departure"])))
        elif arrival is not None and departure is not None:
            result.append(bar(row, parts=[part(row, "depart")]))
        elif arrival is not None:
            if _evo_stays(evo) and reuse_time is not None:
                result.append(bar(row, train=f"{row['train']} → {reuse_train}" if reuse_train else row["train"],
                                  departure=reuse_time, parts=[part(row, "arrivee")],
                                  group_out=_group(reuse_train or row["train"], reuse_time)))
            elif row.get("reuse_columns") and not _evo_stays(evo):
                result.append(bar(row, departure=reuse_time if reuse_time is not None else arrival + MATERIAL_DEFAULT_MIN,
                                  estimated=reuse_time is None, placement="garage_out",
                                  placement_text=_placement_text(evo, "garage_out"),
                                  parts=[part(row, "arrivee")], group_out=None))
            else:
                result.append(bar(row, parts=[part(row, "arrivee")]))
        else:
            from_garage = bool(row.get("reuse_columns")) and _evo_from_garage(evo)
            placement = {"placement": "garage_in", "placement_text": _placement_text(evo, "garage_in")} if from_garage else {}
            if reuse_time is not None:
                train = row["train"] if from_garage or not reuse_train else f"{reuse_train} → {row['train']}"
                result.append(bar(row, train=train, arrival=reuse_time, parts=[part(row, "depart")],
                                  group_in=_group(reuse_train or row["train"], reuse_time), **placement))
            elif from_garage:
                result.append(bar(row, arrival=departure - MATERIAL_DEFAULT_MIN, estimated=True,
                                  parts=[part(row, "depart")], group_in=None, **placement))
            else:
                result.append(bar(row, parts=[part(row, "depart")]))
    for linked_row in result:
        linked_row["key"] = linked_row["parts"][0]["key"]
    return result


# --- Dévoiement (version 1.5.0) ----------------------------------------------
# Heures réelles des barres (retards compris), voies occupées par deux trains,
# convergences en heures réelles, puis recherche des changements de voie.

def _bar_parts(o):
    """(arrival_part, departure_part) d'une barre ; déduits de ses heures si elle
    n'est pas passée par link_material."""
    if "arrival_part" in o or "departure_part" in o:
        return o.get("arrival_part"), o.get("departure_part")

    def part(role):
        return {"key": o.get("key"), "role": role, "train": o["train"]}
    return (part("arrivee") if o.get("arrival") is not None else None,
            part("depart") if o.get("departure") is not None else None)


def effective_bars(occupations, delay_of, now=None):
    """Barres de l'occupation (sortie de track_occupations) aux heures réelles.

    « delay_of(part) » donne le retard en minutes d'une ligne Excel (une avance
    compte pour 0). L'arrivée est décalée du retard du train qui arrive, le
    départ du retard du train qui part ; une mise en place (début sans arrivée)
    ne bouge pas ; un départ au garage ou une réutilisation (fin sans départ)
    suit le retard de l'arrivée. La barre garde au moins sa durée prévue,
    MATERIAL_DEFAULT_MIN minutes au plus. Un repère (sans durée) est décalé
    en entier. « now » (minutes, None si le programme n'est pas du jour) :
    « frozen » si le début réel est passé (train à quai), « passed » si la fin
    réelle l'est. Renvoie des copies : les barres reçues ne changent pas.
    """
    result = []
    for o in occupations:
        arrival_part, departure_part = _bar_parts(o)
        da = max(0, int(delay_of(arrival_part) or 0)) if arrival_part else 0
        dd = max(0, int(delay_of(departure_part) or 0)) if departure_part else 0
        if o["kind"] in ("arrivee", "depart"):
            real_start = real_end = o["start"] + (da if arrival_part else dd)
        else:
            real_start = o["start"] + da
            real_end = o["end"] + (dd if departure_part else da)
            real_end = max(real_end, real_start + min(o["end"] - o["start"], MATERIAL_DEFAULT_MIN))
        result.append({**o, "arrival_part": arrival_part, "departure_part": departure_part,
                       "real_start": real_start, "real_end": real_end,
                       "arrival_delay": da, "departure_delay": dd,
                       "frozen": now is not None and real_start <= now,
                       "passed": now is not None and real_end <= now})
    return result


def _bars_overlap(a, b):
    """Deux barres réelles d'une même voie en conflit (même règle que
    track_occupations : annulées, parties d'un même train, raccordements prévus
    et paires toutes deux passées ne comptent pas)."""
    if a.get("cancelled") or b.get("cancelled") or (a.get("passed") and b.get("passed")):
        return False
    if _same_train_parts(a, b) or _planned_coupling(a, b):
        return False
    return a["real_start"] < b["real_end"] and b["real_start"] < a["real_end"]


def _problem(a, b):
    later, earlier = (a, b) if (a["real_start"], a["train"]) > (b["real_start"], b["train"]) else (b, a)
    return {"id": (a["track"], later["key"], earlier["key"]), "track": a["track"],
            "later": later, "earlier": earlier, "time": later["real_start"]}


def track_problems(bars):
    """Voies occupées par deux trains en même temps, en heures réelles (voie V
    comprise). « later » est le train qui arrive le plus tard. Tri par heure."""
    problems = []
    ordered = sorted(bars, key=lambda b: (b["track"], b["real_start"], b["real_end"], b["train"]))
    for i, a in enumerate(ordered):
        for b in ordered[i + 1:]:
            if b["track"] != a["track"]:
                break
            if _bars_overlap(a, b):
                problems.append(_problem(a, b))
    problems.sort(key=lambda p: (p["time"], p["track"], p["later"]["train"]))
    return problems


def problem_text(p):
    """« 10:20 · Voie C occupée · 839653 (+20 min) arrive, 12345 est à quai jusqu'à 10:40 ».

    Le train qui arrive montre le retard de son arrivée ; le train à quai, le
    plus grand de ses deux retards (un départ en retard le garde à quai)."""
    def who(b, delay):
        return f"{b['train']} (+{delay} min)" if delay > 0 else b["train"]
    later, earlier = p["later"], p["earlier"]
    verb = "arrive" if later.get("arrival_part") else "occupe la voie"
    return (f"{clock_text(later['real_start'])} · Voie {p['track']} occupée · {who(later, later['arrival_delay'])} {verb}, "
            f"{who(earlier, max(earlier['arrival_delay'], earlier['departure_delay']))} est à quai jusqu'à "
            f"{clock_text(earlier['real_end'])}")


def _realtime_endpoints(bars):
    """Arrivées et départs des convergences en heures réelles, sur la voie
    retenue de chaque barre (voies A à G seulement, barres annulées exclues)."""
    arrivals, departures = [], []
    seen = set()
    for b in bars:
        if b.get("cancelled") or b["track"] not in TRACKS:
            continue
        for part, place, minutes, bucket in ((b.get("arrival_part"), b.get("origin"), b["real_start"], arrivals),
                                              (b.get("departure_part"), b.get("destination"), b["real_end"], departures)):
            if not part:
                continue
            train_text, value = parse_train_number(part["train"])
            endpoint = str(place or "").strip()
            zone = classify_zone(endpoint)
            if value is None or zone is None or (id(bucket), train_text, b["track"], minutes) in seen:
                continue
            seen.add((id(bucket), train_text, b["track"], minutes))
            bucket.append({"train": train_text, "parity": "P" if value % 2 == 0 else "I", "track": b["track"],
                           "endpoint": endpoint, "zone": zone, "minutes": minutes, "clock": clock_text(minutes),
                           "key": part["key"], "bar_key": b["key"]})
    return arrivals, departures


def realtime_convergences(bars, max_gap):
    """Convergences en heures réelles (format de find_conflicts)."""
    return find_conflicts(*_realtime_endpoints(bars), max_gap)


def convergence_pair_id(item):
    """Identité d'une paire pour savoir si un changement « crée » une convergence :
    ses deux trains et leurs heures (une paire qui change de voies reste la même)."""
    return (item["arrival"]["train"], item["arrival"]["minutes"],
            item["departure"]["train"], item["departure"]["minutes"])


def _plural(n, singular, plural=None):
    """« 1 changement », « 2 changements » (singulier pour 0 et 1)."""
    return f"{n} {singular if n < 2 else (plural or singular + 's')}"


def _union_groups(n, links):
    """Groupes d'indices reliés de proche en proche, dans l'ordre de leur plus
    petit indice."""
    parent = list(range(n))

    def find(i):
        while parent[i] != i:
            parent[i] = parent[parent[i]]
            i = parent[i]
        return i
    for i, j in links:
        ri, rj = find(i), find(j)
        if ri != rj:
            parent[max(ri, rj)] = min(ri, rj)
    groups = {}
    for i in range(n):
        groups.setdefault(find(i), []).append(i)
    return list(groups.values())


def _unit_indices(bars):
    """Barres d'un même train (même voie et même passage : tête et queue,
    matériels accrochés), qui bougent ensemble."""
    first, links = {}, []
    for i, b in enumerate(bars):
        for group in (b.get("group_in"), b.get("group_out")):
            if group:
                k = (b["track"], group)
                if k in first:
                    links.append((first[k], i))
                else:
                    first[k] = i
    return _union_groups(len(bars), links)


def _make_unit(bars, indices):
    members = [bars[i] for i in indices]
    head = members[0]
    frozen = any(b.get("frozen") for b in members)
    return {"id": head["key"], "bars": members, "train": head["train"], "track": head["track"],
            "planned_track": head.get("planned_track", head["track"]),
            "real_start": min(b["real_start"] for b in members), "real_end": max(b["real_end"] for b in members),
            "delay": max(max(b["arrival_delay"], b["departure_delay"]) for b in members),
            "frozen": frozen,
            "movable": not frozen and not all(b.get("passed") for b in members)
            and not all(b.get("cancelled") for b in members)}


def devoiement_units(bars):
    """Trains déplaçables d'un bloc (barres réelles d'effective_bars), triés
    par heure réelle. « movable » : ni à quai, ni passé, ni annulé."""
    units = [_make_unit(bars, idx) for idx in _unit_indices(bars)]
    return sorted(units, key=lambda u: (u["real_start"], u["train"]))


class _Devoiement:
    """Calculs de la recherche : quelles paires de barres se chevauchent dans le
    temps (conflit si elles sont sur la même voie), quelles paires
    arrivée/départ sont proches (convergence selon leurs voies). Un « état »
    est un dictionnaire unité → voie, pour les seules unités déplacées par
    rapport aux voies actuelles."""

    def __init__(self, bars, max_gap):
        self.bars = bars
        groups = _unit_indices(bars)
        self.units = [_make_unit(bars, idx) for idx in groups]
        self.unit_bars = groups
        self.unit_of = [0] * len(bars)
        for u, indices in enumerate(groups):
            for i in indices:
                self.unit_of[i] = u
        self.base = [u["track"] for u in self.units]
        # Paires de barres qui se chevauchent (heures réelles), quelle que soit la voie.
        self.partners = [[] for _ in bars]
        order = sorted(range(len(bars)), key=lambda i: (bars[i]["real_start"], i))
        for x, i in enumerate(order):
            for j in order[x + 1:]:
                if bars[j]["real_start"] >= bars[i]["real_end"]:
                    break
                if _bars_overlap(bars[i], bars[j]):
                    self.partners[i].append(j)
                    self.partners[j].append(i)
        # Raccordements prévus (paires d'unités d'une même voie) : à garder ensemble.
        self.couplings = {(min(u, v), max(u, v))
                          for i, a in enumerate(bars) for j, b in enumerate(bars[:i])
                          for u, v in [(self.unit_of[i], self.unit_of[j])]
                          if u != v and a["track"] == b["track"] and not a.get("cancelled") and not b.get("cancelled")
                          and _planned_coupling(a, b)}
        # Arrivées et départs (une fois par unité, train et heure).
        self.arrivals, self.departures = [], []
        seen = set()
        for i, b in enumerate(bars):
            if b.get("cancelled"):
                continue
            for part, place, minutes, bucket in ((b.get("arrival_part"), b.get("origin"), b["real_start"], self.arrivals),
                                                  (b.get("departure_part"), b.get("destination"), b["real_end"], self.departures)):
                if not part:
                    continue
                train_text, value = parse_train_number(part["train"])
                zone = classify_zone(str(place or "").strip())
                marker = (id(bucket), self.unit_of[i], train_text, minutes)
                if value is None or zone is None or marker in seen:
                    continue
                seen.add(marker)
                bucket.append({"bar": i, "unit": self.unit_of[i], "train": train_text, "zone": zone,
                               "minutes": minutes, "matrix": MATRIX_P if value % 2 == 0 else MATRIX_I})
        # Paires arrivée/départ assez proches pour converger (selon les voies).
        self.conv_partners = [[] for _ in self.arrivals]
        self.conv_by_departure = [[] for _ in self.departures]
        for a, arr in enumerate(self.arrivals):
            for d, dep in enumerate(self.departures):
                if arr["train"] != dep["train"] and arr["zone"] != dep["zone"] \
                        and abs(arr["minutes"] - dep["minutes"]) <= max_gap:
                    self.conv_partners[a].append(d)
                    self.conv_by_departure[d].append(a)
        self.unit_arrivals = [[] for _ in self.units]
        self.unit_departures = [[] for _ in self.units]
        for a, arr in enumerate(self.arrivals):
            self.unit_arrivals[arr["unit"]].append(a)
        for d, dep in enumerate(self.departures):
            self.unit_departures[dep["unit"]].append(d)
        # Voies occupées et convergences des voies actuelles (point de départ).
        self.B = {(min(i, j), max(i, j)) for i in range(len(bars)) for j in self.partners[i]
                  if self.base[self.unit_of[i]] == self.base[self.unit_of[j]]}
        self.C0 = {(a, d) for a in range(len(self.arrivals)) for d in self.conv_partners[a]
                   if self._converges({}, a, d)}

    def track(self, state, u):
        return state.get(u, self.base[u])

    def conflicts(self, state):
        """Voies occupées dans un état : celles du départ qui ne touchent pas un
        train déplacé, plus celles des trains déplacés sur leur nouvelle voie."""
        if not state:
            return self.B
        result = {p for p in self.B if self.unit_of[p[0]] not in state and self.unit_of[p[1]] not in state}
        for i in (i for u in state for i in self.unit_bars[u]):
            ti = self.track(state, self.unit_of[i])
            for j in self.partners[i]:
                if self.track(state, self.unit_of[j]) == ti:
                    result.add((min(i, j), max(i, j)))
        return result

    def _converges(self, state, a, d):
        arr, dep = self.arrivals[a], self.departures[d]
        return (self.track(state, arr["unit"]), self.track(state, dep["unit"])) in arr["matrix"]

    def convergences(self, state):
        """Convergences (heures réelles) dans un état, calculées de la même façon."""
        if not state:
            return self.C0
        result = {p for p in self.C0
                  if self.arrivals[p[0]]["unit"] not in state and self.departures[p[1]]["unit"] not in state}
        pairs = [(a, d) for u in state for a in self.unit_arrivals[u] for d in self.conv_partners[a]]
        pairs += [(a, d) for u in state for d in self.unit_departures[u] for a in self.conv_by_departure[d]]
        result.update(p for p in pairs if self._converges(state, *p))
        return result

    def conflict_time(self, p):
        a, b = self.bars[p[0]], self.bars[p[1]]
        return max(a["real_start"], b["real_start"])

    def issues(self, state, group):
        """Ce qui empêche un état d'être une solution pour un groupe de
        problèmes : un problème du groupe encore là, une voie occupée nouvelle,
        une convergence créée, un raccordement prévu séparé. Triés par heure
        (puis voie)."""
        found = [(self.conflict_time(p), 0, self.track(state, self.unit_of[p[0]]), p)
                 for p in self.conflicts(state) if p in group or p not in self.B]
        found += [(self.arrivals[p[0]]["minutes"], 1, "", p) for p in self.convergences(state) if p not in self.C0]
        found += [(max(self.units[u]["real_start"] for u in p), 2, "", p) for p in self.couplings
                  if self.track(state, p[0]) != self.track(state, p[1])]
        found.sort(key=lambda x: (x[0], x[1], x[2], x[3]))
        return found

    def issue_units(self, issue):
        _time, kind, _track, p = issue
        if kind == 0:
            units = [self.unit_of[p[0]], self.unit_of[p[1]]]
        elif kind == 2:
            units = p
        else:
            units = [self.arrivals[p[0]]["unit"], self.departures[p[1]]["unit"]]
        return sorted(set(units), key=lambda u: (self.units[u]["real_start"], self.units[u]["train"]))

    def changed(self, state, start):
        return [u for u in set(state) | set(start) if self.track(state, u) != self.track(start, u)]

    def tie_key(self, state, start):
        """Départage : le moins de changements, de trains sur V, de trains à
        l'heure déplacés, de convergences, puis un ordre fixe."""
        changed = self.changed(state, start)
        return (len(changed),
                sum(self.track(state, u) == MANUAL_TRACK for u in changed),
                sum(self.units[u]["delay"] == 0 for u in changed),
                len(self.convergences(state)),
                tuple(sorted((self.units[u]["real_start"], self.units[u]["train"], self.track(state, u)) for u in changed)))

    def solve(self, start, group, max_changes):
        """(état retenu, statut) pour un groupe, depuis l'état « start »."""
        initial = len(self.conflicts(start) & group)
        if not self.issues(start, group):
            return start, "ok"
        best_partial = None
        for depth in range(1, max_changes + 1):
            solutions, seen = [], {}

            def explore(state, remaining):
                nonlocal best_partial
                key = frozenset(state.items())
                if seen.get(key, -1) >= remaining:
                    return
                seen[key] = remaining
                issues = self.issues(state, group)
                if not issues:
                    solutions.append(dict(state))
                    return
                left = len(self.conflicts(state) & group)
                if left < initial and all(kind == 0 and p in group for _t, kind, _v, p in issues):
                    candidate = ((left,) + self.tie_key(state, start), dict(state))
                    if best_partial is None or candidate[0] < best_partial[0]:
                        best_partial = candidate
                if remaining == 0:
                    return
                for u in self.issue_units(issues[0]):
                    if not self.units[u]["movable"]:
                        continue
                    for track in CHOOSABLE_TRACKS:
                        if track == self.track(state, u):
                            continue
                        new = dict(state)
                        if track == self.base[u]:
                            new.pop(u, None)
                        else:
                            new[u] = track
                        explore(new, remaining - 1)
            explore(dict(start), depth)
            if solutions:
                return min(solutions, key=lambda s: self.tie_key(s, start)), "ok"
        if best_partial:
            return best_partial[1], "partiel"
        return start, "aucune"


def _overlaps(a, b):
    return a["real_start"] < b["real_end"] and b["real_start"] < a["real_end"]


def _change_text(c):
    return f"{c['unit']['train']} : voie {c['from']} → {c['to']}"


def propose_devoiement(bars, max_gap, max_changes=3):
    """Proposition de dévoiement (spec du 22/12/2026) : règle les voies
    occupées en déplaçant le moins de trains possible, sans créer de voie
    occupée ni de convergence (3 changements au plus par groupe de problèmes).

    Les problèmes dont les trains essayés se recoupent forment un groupe ;
    les groupes sont résolus dans l'ordre des heures, chacun à partir des
    changements retenus pour les précédents. Renvoie {changes, groups,
    remaining, text, lines, signature}.
    """
    search = _Devoiement(bars, max_gap)
    signature = devoiement_signature(bars)
    problems = sorted(search.B, key=lambda p: (search.conflict_time(p), bars[p[0]]["track"], p))
    if not problems:
        return {"changes": [], "groups": [], "remaining": 0, "text": "Aucun dévoiement nécessaire",
                "lines": [], "signature": signature}
    units = search.units
    tried = []
    for p in problems:
        own = {search.unit_of[p[0]], search.unit_of[p[1]]}
        if not any(units[u]["movable"] for u in own):
            # Deux trains à quai (ou passés) : rien à essayer. Problème laissé
            # seul, pour ne pas bloquer la recherche des problèmes voisins.
            tried.append(set())
            continue
        near = {v for v, unit in enumerate(units)
                if unit["movable"] and any(_overlaps(unit, units[u]) for u in own)}
        tried.append({u for u in own if units[u]["movable"]} | near)
    links = [(x, y) for x in range(len(problems)) for y in range(x + 1, len(problems)) if tried[x] & tried[y]]
    state, groups = {}, []
    for indices in _union_groups(len(problems), links):
        group = {problems[x] for x in indices}
        start = dict(state)
        state, status = search.solve(start, group, max_changes)
        changes = [{"unit": units[u], "from": search.track(start, u), "to": search.track(state, u)}
                   for u in search.changed(state, start)]
        changes.sort(key=lambda c: (c["unit"]["real_start"], c["unit"]["train"]))
        left = sorted(search.conflicts(state) & group)
        groups.append({"problems": [_problem(bars[i], bars[j]) for i, j in sorted(group)],
                       "changes": changes, "status": status,
                       "remaining": [_problem(bars[i], bars[j]) for i, j in left]})
    changes = [{"unit": units[u], "from": search.base[u], "to": search.track(state, u)} for u in state]
    changes.sort(key=lambda c: (c["unit"]["real_start"], c["unit"]["train"]))
    remaining = sum(len(g["remaining"]) for g in groups)
    lines = [_change_text(c) for c in changes]
    if remaining == 0:
        text = " · ".join([_plural(len(changes), "changement")] + lines + ["aucune convergence créée"])
    elif changes:
        text = f"Solution partielle : il reste {_plural(remaining, 'problème')}"
    elif remaining == 1:
        text = "Aucune voie libre trouvée pour ce problème"
    else:
        text = "Aucune voie libre trouvée pour ces problèmes"
    return {"changes": changes, "groups": groups, "remaining": remaining, "text": text,
            "lines": lines, "signature": signature}


def devoiement_effect(bars, unit_id, to, max_gap):
    """Effet du déplacement d'un train (unité « unit_id ») sur la voie « to » :
    problèmes réglés, voies occupées et convergences créées, et la phrase
    « Voie E : règle 1 problème · ne crée aucune voie occupée · ne crée aucune
    convergence »."""
    search = _Devoiement(bars, max_gap)
    u = next(i for i, unit in enumerate(search.units) if unit["id"] == unit_id)
    state = {} if to == search.base[u] else {u: to}
    after, conv = search.conflicts(state), search.convergences(state)
    solved, new_problems = len(search.B - after), len(after - search.B)
    new_conv = len(conv - search.C0)
    parts = [f"règle {_plural(solved, 'problème')}" if solved else "ne règle aucun problème",
             f"crée {_plural(new_problems, 'voie occupée', 'voies occupées')}" if new_problems
             else "ne crée aucune voie occupée",
             f"crée {_plural(new_conv, 'convergence')}" if new_conv else "ne crée aucune convergence"]
    return {"solved": solved, "new_problems": new_problems, "new_convergences": new_conv,
            "text": f"Voie {to} : " + " · ".join(parts)}


def devoiement_signature(bars):
    """Empreinte des données d'une proposition : elle change si une voie, un
    retard ou une annulation change (la proposition est alors périmée)."""
    return tuple((b["key"], b["track"], b["real_start"], b["real_end"], bool(b.get("cancelled"))) for b in bars)


def apply_devoiement(track_changes, changes):
    """Écrit la nouvelle voie de chaque train déplacé sur toutes ses lignes
    Excel (comme l'onglet Voies ; la voie du programme efface la saisie)."""
    for change in changes:
        for bar in change["unit"]["bars"]:
            set_track_entry(track_changes, bar, change["to"])


def occupation_keys(o):
    """Clés (feuille:ligne:train) des lignes Excel qu'une barre réunit."""
    return [part["key"] for part in o.get("parts") or [{"key": o.get("key")}] if part["key"]]


def set_track_entry(track_changes, o, track):
    """Voie choisie dans le tableau : écrite sur toutes les lignes de la barre
    (effacée si c'est la voie du programme)."""
    for key in occupation_keys(o):
        if track == o["planned_track"]:
            track_changes.pop(key, None)
        else:
            track_changes[key] = track


def toggle_cancelled_entry(cancelled, o):
    """Annule toutes les lignes de la barre, ou les rétablit toutes si elle est
    annulée ; renvoie True si le train est maintenant annulé."""
    keys = occupation_keys(o)
    if o.get("cancelled"):
        cancelled.difference_update(keys)
        return False
    cancelled.update(keys)
    return True


def same_train_bars(occupations, o):
    """Barres du même train que « o », elle comprise : tête et queue, rames
    accrochées au même départ (même règle que l'onglet Dévoiement)."""
    keys = occupation_keys(o)
    for indices in _unit_indices(occupations):
        members = [occupations[i] for i in indices]
        if any(occupation_keys(b) == keys for b in members):
            return members
    return [o]


def departure_twins(source):
    """Lignes Excel d'un même départ : {clé: [clés du départ, dans l'ordre]}.

    « source » : départs lus par _legacy_departures. Un train formé de deux
    rames est écrit sur deux lignes (« du 839762 » et « du 839671 ») : même
    numéro, même heure, même voie. Il compte pour un seul train ; les saisies
    sont écrites sur toutes ses lignes."""
    groups, twins = {}, {}
    for sheet, row, train_raw, raw_time, raw_track, _dest in source:
        train, _value = parse_train_number(train_raw)
        minutes = parse_clock(raw_time)
        if not train or minutes is None:
            continue
        key = f"{sheet}:{row}:{train}"
        group = groups.setdefault((train, minutes, parse_any_track(raw_track) or plain(raw_track)), [])
        group.append(key)
        twins[key] = group
    return twins


def shown_departures(source, wanted=None):
    """Départs affichés et surveillés, une seule ligne par train : la première
    de ses lignes Excel qui a une heure et un terminus (dans « wanted »,
    terminus de la zone choisie, si une zone est choisie)."""
    twins, shown, departures = departure_twins(source), set(), []
    for sheet, row, train_raw, raw_time, raw_track, raw_dest in source:
        train, _value = parse_train_number(train_raw)
        dest = str(raw_dest or "").strip()
        minutes = parse_clock(raw_time) if raw_time else None
        if not train or not dest or minutes is None:
            continue
        if wanted and not any(plain(term) in plain(dest) for term in wanted):
            continue
        key = f"{sheet}:{row}:{train}"
        keys = twins.get(key, [key])
        if keys[0] in shown:
            continue  # autre rame d'un train déjà affiché
        shown.add(keys[0])
        departures.append({"key": key, "keys": keys, "train": train, "minutes": minutes, "track": raw_track, "dest": dest})
    return departures


def departure_entries(keys, delays, track_changes, cancelled):
    """Saisies d'un départ écrit sur les lignes « keys » : (retard, voie saisie
    ou « », annulé). Annulé seulement si toutes ses lignes le sont : une rame
    annulée dans l'onglet Voies n'empêche pas le train de partir."""
    typed = max((int(delays.get(key, 0) or 0) for key in keys), default=0)
    track = next((track_changes[key] for key in keys if track_changes.get(key)), "")
    return typed, track, bool(keys) and all(key in cancelled for key in keys)


def track_rows(occupations):
    """Lignes du tableau d'occupation : A à G, puis les autres voies trouvées
    (ex. « V »), par ordre alphabétique."""
    return sorted(TRACKS) + sorted({o["track"] for o in occupations} - TRACKS)


def convergence_endpoints(rows, track_changes, cancelled):
    """Arrivées et départs de l'analyse des convergences, saisies du jour
    comprises (version 1.5.0).

    « rows » : lignes du programme (« occupations » de workbook_schedule_full,
    avant link_material). La voie retenue est la voie saisie (« track_changes »,
    lue comme parse_any_track) si elle se lit, sinon celle du programme ; seules
    les voies A à G comptent (V n'a pas de convergence). Une ligne annulée
    (« cancelled ») est ignorée. Mêmes champs que les listes de
    workbook_schedule, plus « key », « planned_track » et « track_changed » ;
    les doublons (même train, même voie, même heure) ne comptent qu'une fois.
    Renvoie (arrivées, départs).
    """
    arrivals, departures = [], []
    seen = {"arrival": set(), "departure": set()}
    for row in rows:
        key = row.get("key")
        if key in cancelled:
            continue
        train_text, train_value = parse_train_number(row.get("train"))
        if train_value is None:
            continue
        planned = row.get("track")
        wanted = str(track_changes.get(key) or "").strip()
        track = (parse_any_track(wanted) if wanted else None) or planned
        if track not in TRACKS:
            continue
        for field, bucket, place in (("arrival", arrivals, "origin"), ("departure", departures, "destination")):
            minutes = row.get(field)
            if minutes is None:
                continue
            endpoint = str(row.get(place) or "").strip()
            zone = classify_zone(endpoint)
            if zone is None or (train_text, track, minutes) in seen[field]:
                continue
            seen[field].add((train_text, track, minutes))
            bucket.append({
                "train": train_text,
                "parity": "P" if train_value % 2 == 0 else "I",
                "track": track,
                "endpoint": endpoint,
                "zone": zone,
                "minutes": minutes,
                "clock": f"{int(minutes // 60):02d}:{int(minutes % 60):02d}",
                "sheet": row.get("sheet"),
                "row": row.get("row"),
                "key": key,
                "planned_track": planned,
                "track_changed": track != planned,
            })
    return arrivals, departures


def convergence_alarm_key(item):
    """Identité d'une alarme de convergence, indépendante de la place de la paire
    dans la liste : une paire dont une voie change est une nouvelle paire."""
    arrival, departure = item["arrival"], item["departure"]
    return (arrival["train"], arrival["minutes"], arrival["track"],
            departure["train"], departure["minutes"], departure["track"])


def _shown_track(endpoint):
    """Voie affichée dans la liste des convergences : « C ⇄ » si elle est modifiée."""
    return f"{endpoint['track']} ⇄" if endpoint.get("track_changed") else endpoint["track"]


def find_conflicts(arrivals, departures, max_gap):
    conflicts = []
    for arrival in arrivals:
        for departure in departures:
            if arrival["train"] == departure["train"]:
                continue
            if arrival["zone"] == departure["zone"]:
                continue
            gap = abs(arrival["minutes"] - departure["minutes"])
            if gap > max_gap:
                continue
            if arrival["parity"] == "P":
                matrix = MATRIX_P
                reason = "table du haut (arrivée P)"
            else:
                matrix = MATRIX_I
                reason = "table du bas (arrivée I)"
            if (arrival["track"], departure["track"]) not in matrix:
                continue
            conflicts.append({
                "arrival": arrival,
                "departure": departure,
                "gap": gap,
                "reason": reason,
                "zones": f"{arrival['zone']} arrivée → {departure['zone']} départ",
                "alert_at": arrival["minutes"] - ALERT_LEAD_MINUTES,
            })
    conflicts.sort(key=lambda item: (item["arrival"]["minutes"], item["arrival"]["track"], item["departure"]["track"]))
    return conflicts


# Voie V : l'itinéraire d'arrivée s'ouvre à la main. Pas de convergence sur
# cette voie (find_conflicts ne voit que les voies A à G), mais une alarme
# 5 minutes avant chaque arrivée prévue (spec du 20/12/2026, version 1.4.0).
MANUAL_TRACK = "V"
# Voies où l'on peut mettre un train à la main ou par un dévoiement (1.5.0) :
# les voies A à G et la voie V, dans l'ordre des boutons et de la recherche.
CHOOSABLE_TRACKS = tuple(sorted(TRACKS)) + (MANUAL_TRACK,)


def voie_v_alerts(rows, track_changes, cancelled):
    """Alertes « itinéraire manuel » des arrivées sur la voie V.

    « rows » : lignes du programme telles que workbook_schedule_full les lit
    (« occupations », avant link_material). Une ligne compte si elle a une
    heure d'arrivée et si sa voie retenue est V : la voie saisie à la main
    (« track_changes », clé → voie, lue comme parse_any_track) si elle se lit,
    sinon celle du programme ; une ligne annulée (« cancelled ») ne compte pas.
    Les lignes d'un même train à la même heure (tête et queue) ne donnent
    qu'une alerte, avec leurs réutilisations et leurs clés réunies.
    Renvoie une liste triée par heure d'arrivée puis par train.
    """
    alerts = {}
    for row in rows:
        arrival = row.get("arrival")
        if arrival is None or row.get("key") in cancelled:
            continue
        wanted = str(track_changes.get(row.get("key")) or "").strip()
        track = (parse_any_track(wanted) if wanted else None) or row.get("track")
        if track != MANUAL_TRACK:
            continue
        alert = alerts.setdefault((row["train"], arrival), {
            "id": f"voie_v:{row['train']}:{arrival}", "train": row["train"], "arrival": arrival,
            "alert_at": arrival - ALERT_LEAD_MINUTES, "clock": clock_text(arrival),
            "origin": str(row.get("origin") or "").strip(), "reuses": [], "keys": []})
        if row.get("reuse_train"):
            alert["reuses"].append({"train": row["reuse_train"], "time": row.get("reuse_time")})
        alert["keys"].append(row.get("key"))
    return sorted(alerts.values(), key=lambda a: (a["arrival"], a["train"]))


def voie_v_message(alert):
    """Texte de l'alarme voie V (le même sur le téléphone, voir texteVoieV)."""
    first = f"Train {alert['train']} arrive voie V à {alert['clock']}"
    if alert["origin"]:
        first += f" · provenance {alert['origin']}"
    lines = [first]
    reuses = [r["train"] + (f" à {clock_text(r['time'])}" if r["time"] is not None else "") for r in alert["reuses"]]
    if reuses:
        lines.append("Réutilisation : " + " · ".join(reuses))
    lines.append("Ouvrir l'itinéraire manuellement vers la voie V. Alerte basée sur le programme : "
                 "vérifier l'IHM selon la consigne en vigueur.")
    return "\n".join(lines)


def voie_v_due(alerts, schedule_date, now):
    """Alertes voie V dont la fenêtre (5 minutes avant l'arrivée prévue jusqu'à
    l'arrivée, bornes comprises) contient « now », pour le jour du programme."""
    if schedule_date is None:
        return []
    base = datetime.combine(schedule_date, time())
    return [a for a in alerts
            if base + timedelta(minutes=a["alert_at"]) <= now <= base + timedelta(minutes=a["arrival"])]


# Couleurs des fenêtres d'alarme (deux teintes qui alternent pour clignoter).
# Fond de l'alarme, puis teinte plus claire du clignotement (charte 1.4.0).
ALARM_COLORS = {
    "departure": ("#B0122C", "#D0243F"),    # rouge alerte
    "convergence": ("#9A4D00", "#B65F05"),  # orange retard
    "voie_v": ("#2952A3", "#3B67C0"),       # bleu à quai
}


def alarm_popup_geometry(category, left, top, screen_width, screen_height, scale=1.0):
    """Place d'une fenêtre d'alarme sur un écran : (largeur, hauteur, x, y).
    Départ en haut, voie V au milieu, convergence en bas ; chaque fenêtre fait
    au plus un tiers de la hauteur, pour que les trois tiennent ensemble sans
    cacher le bouton d'acquittement d'une autre. « scale » : facteur d'écran."""
    max_width, min_width, side, max_height, min_height, gaps, edge = (
        scaled(v, scale) for v in (760, 320, 32, 430, 180, 48, 12))
    width = min(max_width, max(min_width, screen_width - side))
    height = min(max_height, max(min_height, (screen_height - gaps) // 3))
    x = left + max(0, (screen_width - width) // 2)
    if category == "departure":
        y = top + edge
    elif category == "voie_v":
        y = top + (screen_height - height) // 2
    else:
        y = top + screen_height - height - edge
    return width, height, x, y


def _settings_path():
    base = Path(os.environ.get("LOCALAPPDATA", Path.home())) / "LogiReims"
    try:
        base.mkdir(parents=True, exist_ok=True)
    except OSError:
        base = Path.home() / ".logi_reims"
        base.mkdir(parents=True, exist_ok=True)
    return base / "departures.json"


class _DataBlob(ctypes.Structure):
    _fields_ = [("cbData", wintypes.DWORD), ("pbData", ctypes.POINTER(ctypes.c_ubyte))]


def _dpapi_transform(data, protect):
    if os.name != "nt":
        raise OSError("Le stockage chiffré du jeton nécessite Windows.")
    source = (ctypes.c_ubyte * len(data)).from_buffer_copy(data)
    in_blob = _DataBlob(len(data), source)
    out_blob = _DataBlob()
    crypt32 = ctypes.windll.crypt32
    crypt32.CryptProtectData.argtypes = [ctypes.POINTER(_DataBlob), wintypes.LPCWSTR, ctypes.POINTER(_DataBlob), ctypes.c_void_p, ctypes.c_void_p, wintypes.DWORD, ctypes.POINTER(_DataBlob)]
    crypt32.CryptProtectData.restype = wintypes.BOOL
    crypt32.CryptUnprotectData.argtypes = [ctypes.POINTER(_DataBlob), ctypes.POINTER(wintypes.LPWSTR), ctypes.POINTER(_DataBlob), ctypes.c_void_p, ctypes.c_void_p, wintypes.DWORD, ctypes.POINTER(_DataBlob)]
    crypt32.CryptUnprotectData.restype = wintypes.BOOL
    ctypes.windll.kernel32.LocalFree.argtypes = [ctypes.c_void_p]
    ctypes.windll.kernel32.LocalFree.restype = ctypes.c_void_p
    if protect:
        ok = crypt32.CryptProtectData(ctypes.byref(in_blob), "Logi Reims SNCF", None, None, None, 0x1, ctypes.byref(out_blob))
    else:
        ok = crypt32.CryptUnprotectData(ctypes.byref(in_blob), None, None, None, None, 0x1, ctypes.byref(out_blob))
    if not ok:
        raise ctypes.WinError()
    try:
        return ctypes.string_at(out_blob.pbData, out_blob.cbData)
    finally:
        ctypes.windll.kernel32.LocalFree(out_blob.pbData)


def _credential_path():
    return _settings_path().parent / "sncf_api_key.dpapi"


def _load_sncf_token():
    path = _credential_path()
    try:
        encrypted = path.read_bytes()
        return _dpapi_transform(encrypted, False).decode("utf-8").strip()
    except FileNotFoundError:
        return ""
    except Exception:
        return ""


def _save_sncf_token(token):
    path = _credential_path()
    if token.strip():
        encrypted = _dpapi_transform(token.strip().encode("utf-8"), True)
        path.write_bytes(encrypted)
    elif path.exists():
        path.unlink()


# ---------------------------------------------------------------------------
# Accès réseau robuste (postes d'entreprise : proxy, inspection HTTPS)
# ---------------------------------------------------------------------------
# 1) accès direct (requests, certificats Windows via truststore) ;
# 2) en cas d'échec sous Windows : téléchargement par Windows lui-même
#    (PowerShell, WebClient) qui utilise le proxy du système, y compris un
#    proxy automatique (PAC) ou authentifié avec la session Windows.
# Une fois la voie Windows réussie, elle est essayée en premier.
_SYSTEM_FIRST = False
CREATE_NO_WINDOW = 0x08000000

_PS_SCRIPT = (
    "$ProgressPreference='SilentlyContinue';"
    "[Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12;"
    "$p=[Net.WebRequest]::GetSystemWebProxy();"
    "$p.Credentials=[Net.CredentialCache]::DefaultNetworkCredentials;"
    "$c=New-Object Net.WebClient;$c.Proxy=$p;$c.Encoding=[Text.Encoding]::UTF8;"
    "$c.Headers.Add('User-Agent',$env:LOGI_UA);$c.Headers.Add('Accept','application/json');"
    "[Console]::OutputEncoding=[Text.Encoding]::UTF8;"
    "try{[Console]::Out.Write($c.DownloadString($env:LOGI_URL))}"
    "catch{[Console]::Error.Write($_.Exception.InnerException.Message+' '+$_.Exception.Message);exit 2}"
)


def _explain_network_error(exc):
    """Traduit une erreur de requests en cause compréhensible."""
    if requests is None:
        return "module réseau indisponible"
    exc_mod = requests.exceptions
    if isinstance(exc, exc_mod.SSLError):
        return "certificat HTTPS refusé (inspection du réseau de l'entreprise ?)"
    if isinstance(exc, exc_mod.ProxyError):
        return "proxy refusé"
    if isinstance(exc, exc_mod.Timeout):
        return "délai dépassé"
    if isinstance(exc, exc_mod.HTTPError) and exc.response is not None:
        code = exc.response.status_code
        if code == 407:
            return "HTTP 407 : le proxy demande une authentification"
        return f"HTTP {code}"
    text = str(exc)
    if "NameResolution" in text or "getaddrinfo" in text or "Name or service" in text:
        return "nom du serveur introuvable (DNS ou proxy obligatoire)"
    if isinstance(exc, exc_mod.ConnectionError):
        return "connexion impossible (pare-feu ou proxy)"
    return type(exc).__name__


def _direct_fetch(url, headers, timeout):
    """Accès direct avec requests. Renvoie (texte, None) ou (None, cause)."""
    if requests is None:
        return None, "module réseau indisponible"
    try:
        response = requests.get(url, headers=headers, timeout=timeout)
        response.raise_for_status()
        return response.content.decode("utf-8", errors="replace"), None
    except Exception as exc:
        return None, _explain_network_error(exc)


def _system_fetch(url, headers, timeout):
    """Téléchargement par Windows (proxy du système). Renvoie (texte, None) ou (None, cause)."""
    if sys.platform != "win32":
        return None, None
    env = dict(os.environ, LOGI_URL=url, LOGI_UA=headers.get("User-Agent", "LogiReims"))
    try:
        done = subprocess.run(
            ["powershell.exe", "-NoProfile", "-NonInteractive", "-Command", _PS_SCRIPT],
            capture_output=True, timeout=timeout + 10, env=env, creationflags=CREATE_NO_WINDOW,
        )
    except subprocess.TimeoutExpired:
        return None, "délai dépassé"
    except OSError:
        return None, "PowerShell indisponible"
    if done.returncode != 0:
        detail = done.stderr.decode("utf-8", errors="replace").strip() or f"code {done.returncode}"
        return None, detail[:160]
    return done.stdout.decode("utf-8", errors="replace").lstrip("\ufeff"), None


def http_get_json(url, params=None, headers=None, timeout=15):
    """GET JSON tolérant aux réseaux d'entreprise.

    Renvoie (données, None) en cas de succès, (None, explication) sinon.
    """
    global _SYSTEM_FIRST
    headers = headers or {}
    full_url = url + ("?" + urlencode(params) if params else "")
    order = [("via Windows", _system_fetch), ("accès direct", _direct_fetch)]
    if not _SYSTEM_FIRST:
        order.reverse()
    causes = []
    for label, fetch in order:
        text, cause = fetch(full_url, headers, timeout)
        if text is None:
            if cause:
                causes.append(f"{label} : {cause}")
            continue
        try:
            data = json.loads(text)
        except ValueError:
            causes.append(f"{label} : réponse illisible (page de blocage du réseau ?)")
            continue
        _SYSTEM_FIRST = fetch is _system_fetch
        return data, None
    return None, " ; ".join(causes) or "aucun accès réseau"


def _live_delays(token=None, stop_area_id=None):
    """Fetch live Reims course data from the public SNCF Live website endpoint."""
    try:
        now = datetime.now().astimezone()
        url = "https://live.sncf.fr/api/courses"
        data, cause = http_get_json(url, params={
            "date": now.isoformat(timespec="seconds"),
            "duree": 1860,
            "includeHoraireEstimeInTimeRange": "true",
            "includeCoursesDesaffichees": "true",
            "includeEnRetrait": "true",
            "codeGare": "02905",
        }, headers={"Accept": "application/json", "User-Agent": "LogiReims/1.0"}, timeout=15)
        if data is None:
            return {}, stop_area_id, f"SNCF Live inaccessible ({cause})", 0
        delays = {}
        realtime_count = 0

        def walk(value):
            if isinstance(value, dict):
                yield value
                for child in value.values():
                    yield from walk(child)
            elif isinstance(value, list):
                for child in value:
                    yield from walk(child)

        courses = data.get("courses", []) if isinstance(data, dict) else []
        for course in courses:
            number, _ = parse_train_number(course.get("numeroCommercial") or course.get("numeroSillon"))
            if not number:
                continue
            # Find the stop at Reims and compare scheduled vs estimated departure.
            for node in walk(course):
                desserte = node.get("desserte") or {}
                if desserte.get("codeGare") != "02905":
                    continue
                arret = node.get("arret") or {}
                depart = arret.get("depart") or {}
                planned = depart.get("horaireVoyageur") or depart.get("horaire")
                estimated = depart.get("horaireEstime") or planned
                if not planned or not estimated:
                    continue
                try:
                    planned_dt = datetime.fromisoformat(planned)
                    estimated_dt = datetime.fromisoformat(estimated)
                    delay = round((estimated_dt - planned_dt).total_seconds() / 60)
                    delays[number] = max(0, delay)
                    if estimated != planned:
                        realtime_count += 1
                except (ValueError, TypeError):
                    continue
                break
        return delays, "02905", "Données SNCF Live actualisées", realtime_count
    except Exception:
        return {}, stop_area_id, "Réponse SNCF Live illisible", 0


# ---------------------------------------------------------------------------
# Carto Tchoo (carto.tchoo.net) : tableau des départs / arrivées de la gare
# ---------------------------------------------------------------------------
# Le site public carto.tchoo.net interroge l'API api.tchoo.net. L'action
# « deparr » renvoie, pour une gare (code UIC), les départs, les arrivées des
# prochaines heures et les trains signalés en retard (minutes + cause).
TCHOO_API_URL = "https://api.tchoo.net/api/carto.php"
TCHOO_MAP_URL = "https://carto.tchoo.net/station/Reims"
TCHOO_REIMS_UIC = "87171009"
TCHOO_REFRESH_MS = 60000
TCHOO_OK = "Carto Tchoo actualisé"

# Source des données publiques en direct : Carto Tchoo, seule source depuis la
# 1.4.0 (l'autre site utilisé avant interdit désormais l'accès automatisé).
SRC_NAME = "Carto Tchoo"
SRC_SITE = "carto.tchoo.net"
SRC_SHORT = "Carto"   # en-têtes de colonnes
SRC_OK = TCHOO_OK


def delay_origin_text(source, cause):
    """Colonne « Origine du retard » : la cause publiée d'abord, la source entre
    parenthèses (« Réutilisation d'un train (Carto Tchoo) ») ; la source seule
    si la cause n'est pas connue."""
    cause = str(cause or "").strip()
    return f"{cause} ({source})" if cause else source


def normalize_train(value):
    """Numéro de train sans zéros de tête ni « .0 » (ex. « 839210 »)."""
    text, number = parse_train_number(value)
    return str(number) if text else None


def minutes_diff(a, b):
    """Écart a − b en minutes, ramené dans [−720, 720] (passage de minuit)."""
    diff = (a - b) % 1440
    return diff - 1440 if diff > 720 else diff


def round_minutes(minutes):
    """Arrondi à la minute, 0,5 vers le haut comme l'appli Android (round() de
    Python arrondit au pair : 10:36:30 donnait 10:36 au PC et 10:37 sur Android)."""
    return int(math.floor(minutes + 0.5))


def clock_text(minutes):
    if minutes is None:
        return "—"
    minutes = round_minutes(minutes) % 1440
    return f"{minutes // 60:02d}:{minutes % 60:02d}"


def same_place(a, b):
    """Compare deux noms de gare de façon tolérante (accents, tirets, abréviations)."""
    pa = re.sub(r"[^a-z0-9]+", " ", plain(a)).strip()
    pb = re.sub(r"[^a-z0-9]+", " ", plain(b)).strip()
    if not pa or not pb:
        return True
    pa, pb = pa.replace("saint ", "st "), pb.replace("saint ", "st ")
    if pa in pb or pb in pa:
        return True
    # Abréviations du programme : « Champ. TGV » ↔ « Champagne-Ardenne TGV ».
    wa, wb = pa.split()[0], pb.split()[0]
    return min(len(wa), len(wb)) >= 4 and (wa.startswith(wb) or wb.startswith(wa))


def parse_tchoo_board(data):
    """Transforme la réponse « deparr » en dictionnaires indexés par numéro de train."""
    board = {"delays": {}, "departures": {}, "arrivals": {}}
    if not isinstance(data, dict):
        return board
    delayed = data.get("delayed") or {}
    if isinstance(delayed, dict):
        delayed = list(delayed.values())
    for item in delayed or []:
        if not isinstance(item, dict):
            continue
        number = normalize_train(item.get("numero"))
        try:
            minutes = int(float(item.get("min") or 0))
        except (TypeError, ValueError):
            minutes = 0
        if number and minutes > 0:
            board["delays"][number] = {"minutes": minutes, "cause": str(item.get("cause") or "").strip()}
    for kind in ("departures", "arrivals"):
        for item in data.get(kind) or []:
            if not isinstance(item, dict):
                continue
            number = normalize_train(item.get("num"))
            if not number:
                continue
            if kind == "departures":
                # « fin » = heure de départ de Reims ; terminus = dernière étape.
                minutes = parse_clock(item.get("fin") or item.get("debut"))
                stops = item.get("etapes") or []
                endpoint = stops[-1].get("localite", "") if stops and isinstance(stops[-1], dict) else ""
            else:
                # « debut » = heure d'arrivée à Reims ; « localite » = origine.
                minutes = parse_clock(item.get("debut") or item.get("fin"))
                endpoint = item.get("localite", "")
            if minutes is None:
                continue
            board[kind][number] = {
                "train": number,
                "minutes": minutes,
                "clock": clock_text(minutes),
                "track": str(item.get("platform") or "").strip().upper(),
                "endpoint": str(endpoint or "").strip(),
                "family": str(item.get("origine") or "").upper(),
                "line": str(item.get("rer") or ""),
                "arrived": bool(item.get("has_arrived")),
            }
    return board


def fetch_tchoo_board(uic=TCHOO_REIMS_UIC):
    """Télécharge le tableau Carto Tchoo d'une gare. Renvoie (tableau, statut)."""
    data, cause = http_get_json(
        TCHOO_API_URL,
        params={"action": "deparr", "uic": uic},
        headers={"Accept": "application/json", "User-Agent": "LogiReims/1.1"},
        timeout=15,
    )
    if data is None:
        return None, f"Carto Tchoo inaccessible ({cause})"
    try:
        return parse_tchoo_board(data), TCHOO_OK
    except Exception:
        return None, "Réponse Carto Tchoo illisible"


def fetch_live_board(uic=TCHOO_REIMS_UIC):
    """Tableau de la gare depuis la source en direct (Carto Tchoo)."""
    return fetch_tchoo_board(uic)


def live_map_url(uic=TCHOO_REIMS_UIC):
    """Page de la gare sur Carto Tchoo."""
    return TCHOO_MAP_URL if uic == TCHOO_REIMS_UIC else f"https://carto.tchoo.net/station/{uic[:7]}"


def reset_entries_for_new_day(settings, day):
    """Efface les saisies manuelles (retards, voies, annulations) d'un autre jour.

    Les saisies sont rattachées à la date du programme : en ouvrant le
    programme d'un nouveau jour, celles de la veille ne doivent pas
    réapparaître sur les mêmes trains. Renvoie True si des saisies ont été effacées.
    """
    day_text = day.isoformat()
    previous = settings.get("entries_day")
    settings["entries_day"] = day_text
    if previous == day_text:
        return False
    had_entries = bool(settings.get("delays") or settings.get("tracks") or settings.get("cancelled"))
    settings["delays"], settings["tracks"], settings["cancelled"] = {}, {}, []
    return had_entries


def comparison_programme(departure_source, rows):
    """Trains du programme Excel comparés à Carto Tchoo : tous les départs lus
    (« departure_source ») et toutes les arrivées du programme (« rows », lignes
    « occupations » de workbook_schedule_full), quelles que soient la voie (V
    comprise) et la gare d'origine (même hors des zones de convergence).
    Une seule arrivée par train et par heure (tête et queue d'un même train) et
    une seule ligne par départ (train formé de deux rames, voir departure_twins)."""
    programme = []
    twins = departure_twins(departure_source)
    for sheet, row_num, train_raw, raw_time, raw_track, raw_dest in departure_source:
        minutes = parse_clock(raw_time)
        if minutes is None or not normalize_train(train_raw):
            continue
        key = f"{sheet}:{row_num}:{parse_train_number(train_raw)[0]}"
        if twins.get(key, [key])[0] != key:
            continue
        programme.append({"kind": "Départ", "train": train_raw, "minutes": minutes, "track": str(raw_track or "").strip(), "endpoint": str(raw_dest or "").strip()})
    seen = set()
    for row in rows:
        if row.get("arrival") is None or (row["train"], row["arrival"]) in seen:
            continue
        seen.add((row["train"], row["arrival"]))
        programme.append({"kind": "Arrivée", "train": row["train"], "minutes": row["arrival"], "track": row["track"], "endpoint": row.get("origin", "")})
    return programme


def compare_with_tchoo(programme, board, now_minutes, tolerance=1, programme_loaded=True):
    """Compare les trains du programme Excel avec ceux publiés par la source en
    direct (Carto Tchoo).

    programme : liste de dicts {kind: "Départ"|"Arrivée", train, minutes, track, endpoint}.
    Seuls les trains situés dans la fenêtre horaire couverte par Carto Tchoo
    (en général les 4 à 5 prochaines heures) sont comparés.
    Les trains déjà passés (heure + retard dépassée, ou arrivée signalée par
    Carto Tchoo) ne sont plus listés.
    Sans programme chargé (programme_loaded=False), les circulations Carto
    Tchoo sont listées pour information (niveau « info ») sans être comptées
    comme des écarts.
    Renvoie (lignes, nombre de trains hors fenêtre, nombre de trains passés).
    """
    rows = []
    outside = 0
    passed = 0
    delays = board.get("delays", {}) if board else {}
    for kind, key in (("Départ", "departures"), ("Arrivée", "arrivals")):
        carto = dict(board.get(key, {})) if board else {}
        relative = [minutes_diff(item["minutes"], now_minutes) for item in carto.values()]
        low, high = (min(relative), max(relative)) if relative else (0, -1)
        seen = set()
        for prog in sorted((p for p in programme if p["kind"] == kind), key=lambda p: minutes_diff(p["minutes"], now_minutes)):
            number = normalize_train(prog["train"])
            if not number or number in seen:
                continue
            seen.add(number)
            rel = minutes_diff(prog["minutes"], now_minutes)
            match = carto.pop(number, None)
            if is_train_passed(kind, prog, match, delays.get(number), now_minutes):
                passed += 1
                continue
            if match is None:
                if low <= rel <= high:
                    rows.append(_comparison_row(kind, number, prog, None, delays.get(number), [f"Absent de {SRC_NAME}"], "warn", rel))
                else:
                    outside += 1
                continue
            issues, level = [], "ok"
            gap = minutes_diff(match["minutes"], prog["minutes"])
            if abs(gap) >= tolerance:
                issues.append(f"Horaire différent ({gap:+.0f} min)")
                level = "warn"
            prog_track = (parse_track(prog.get("track")) or str(prog.get("track") or "").strip().upper()[:1])
            if prog_track and match["track"] and prog_track != match["track"][:1]:
                issues.append(f"Voie différente ({prog_track} → {match['track']})")
                level = "alert"
            if not same_place(prog.get("endpoint"), match["endpoint"]):
                issues.append(("Terminus" if kind == "Départ" else "Origine") + " différent(e)")
                level = "alert" if level == "alert" else "warn"
            delay = delays.get(number)
            if delay:
                issues.insert(0, f"Retard +{delay['minutes']} min")
                if delay["minutes"] >= 5:
                    level = "alert"
                elif level == "ok":
                    level = "warn"
            rows.append(_comparison_row(kind, number, prog, match, delay, issues or ["Concordant"], level, rel))
        for number, match in carto.items():
            rel = minutes_diff(match["minutes"], now_minutes)
            delay = delays.get(number)
            if is_train_passed(kind, None, match, delay, now_minutes):
                passed += 1
                continue
            if not programme_loaded:
                issues = ([f"Retard +{delay['minutes']} min"] if delay else []) + [f"Publié sur {SRC_NAME}"]
                rows.append(_comparison_row(kind, number, None, match, delay, issues, "info", rel))
                continue
            issues = ([f"Retard +{delay['minutes']} min"] if delay else []) + ["Absent du programme Excel"]
            level = "alert" if delay and delay["minutes"] >= 5 else "warn"
            rows.append(_comparison_row(kind, number, None, match, delay, issues, level, rel))
    rows.sort(key=lambda r: (r["sort"], r["kind"]))
    return rows, outside, passed


def is_train_passed(kind, prog, match, delay, now_minutes):
    """Vrai si le train est déjà passé à Reims.

    Heure retenue : celle de Carto Tchoo (sinon celle du programme), retard
    connu compris. Le train disparaît dès la minute suivant cette heure.
    Une arrivée signalée « arrivée » par Carto Tchoo est aussi considérée passée.
    """
    if kind == "Arrivée" and match and match.get("arrived"):
        return True
    reference = match["minutes"] if match else (prog["minutes"] if prog else None)
    if reference is None:
        return False
    effective = reference + (delay["minutes"] if delay else 0)
    return minutes_diff(effective, now_minutes) < 0


def _comparison_row(kind, number, prog, match, delay, issues, level, rel):
    return {
        "kind": kind,
        "train": number,
        "prog_clock": clock_text(prog["minutes"]) if prog else "—",
        "prog_track": (str(prog.get("track") or "").strip() or "—") if prog else "—",
        "prog_endpoint": str(prog.get("endpoint") or "—") if prog else "—",
        "carto_clock": match["clock"] if match else "—",
        "carto_track": (match["track"] or "—") if match else "—",
        "carto_endpoint": (match["endpoint"] or "—") if match else "—",
        "delay": delay["minutes"] if delay else 0,
        "cause": delay["cause"] if delay else "",
        "verdict": " · ".join(issues),
        "level": level,
        "sort": rel,
    }


def _column_index(letter):
    text = str(letter or "").strip().upper()
    if not re.fullmatch(r"[A-Z]+", text):
        raise ValueError(f"Colonne Excel invalide : {letter}")
    value = 0
    for char in text:
        value = value * 26 + ord(char) - ord("A") + 1
    return value - 1


def _legacy_departures(path, config=None):
    """Read departures from either the labelled schedule or the legacy H00 layout."""
    config = config or {"col_train": "A", "col_heure": "D", "col_voie": "E", "col_destination": "G", "first_row": 6}
    config = config or {"col_train": "A", "col_heure": "D", "col_voie": "F", "col_destination": "H", "first_row": 5}
    wb = load_workbook(path, read_only=True, data_only=True)
    rows = []
    try:
        for sheet in wb.worksheets:
            header = None
            for row_num in range(1, min(sheet.max_row or 1, 12) + 1):
                vals = [plain(c.value) for c in next(sheet.iter_rows(min_row=row_num, max_row=row_num, max_col=min(sheet.max_column, 100)))]
                labels = {}
                for i, v in enumerate(vals):
                    if v in ("marche", "depart", "voie", "terminus", "destination"):
                        labels.setdefault(v, i)  # première colonne « Voie » : celle du train
                if "marche" in labels and "depart" in labels and "voie" in labels and ("terminus" in labels or "destination" in labels):
                    header = (row_num, labels)
                    break
            if header:
                row_start, cols = header
                ci = cols.get("terminus", cols.get("destination"))
                data_max_col = max(cols.values()) + 1
                for rn, row in enumerate(sheet.iter_rows(min_row=row_start + 1, max_col=data_max_col, values_only=True), row_start + 1):
                    get = lambda key, default=None: row[cols[key]] if key in cols and cols[key] < len(row) else default
                    rows.append((sheet.title, rn, get("marche"), get("depart"), get("voie"), row[ci] if ci < len(row) else None))
            else:
                # Legacy H00 default columns A, D, E, G; the old reader skipped five Excel rows.
                start_row = max(1, int(config.get("first_row", 5)))
                indexes = [_column_index(config[k]) for k in ("col_train", "col_departure", "col_track", "col_destination")]
                for rn, row in enumerate(sheet.iter_rows(min_row=start_row, max_col=max(indexes) + 1, values_only=True), start_row):
                    if len(row) > max(indexes):
                        rows.append((sheet.title, rn, *(row[i] for i in indexes)))
    finally:
        wb.close()
    return rows


# Charte graphique 1.4.0 (maquettes validées) : inspirée des tableaux
# d'affichage et des panneaux de quai, sans élément de charte SNCF. Chaque
# couleur a un sens ; l'appli Android utilise exactement les mêmes
# (mobile/lib/ecrans/commun.dart, vérifié par tests/test_charte.py).
CHARTE = {
    "bleu_nuit": "#0B1F3A",      # bandeaux, panneaux de voie, bouton principal
    "jaune_signal": "#FFC400",   # l'heure et le repère « maintenant », sur bleu nuit
    "bleu_quai": "#2952A3",      # train présent sur sa voie
    "rouge_alerte": "#B0122C",   # départ imminent, chevauchement : agir maintenant
    "orange_retard": "#9A4D00",  # retard, départ proche
    "gris_annule": "#E3E6EA",    # train annulé (barré)
    "sarcelle": "#0F766E",       # arrivée seule (terminus)
    "violet": "#6D28D9",         # départ seul (origine Reims)
    "vert_source": "#2FBF71",    # source à jour (point du bandeau)
    "fond": "#F2F3F5",           # fond de travail
    "encre": "#13171F",          # texte principal
    "encre_douce": "#5F6672",    # étiquettes et aides
}
C_BG = CHARTE["fond"]
C_CARD = "#FFFFFF"
C_NAVY = CHARTE["bleu_nuit"]
C_NAVY_2 = "#24395B"          # filets et survols dans le bandeau
C_NAVY_TEXT = "#A9B6CB"       # texte secondaire sur bleu nuit
C_SIGNAL = CHARTE["jaune_signal"]
C_TEXT = CHARTE["encre"]
C_MUTED = CHARTE["encre_douce"]
C_LABEL = "#4B5563"           # en-têtes de colonnes, étiquettes de champ
C_BORDER = "#E2E5EA"
C_FIELD_BORDER = "#CDD2DA"    # bord des boutons blancs et des champs
C_HEAD_BG = "#F6F7F9"         # en-têtes de tableaux
C_SOFT_LINE = "#EEF0F3"       # séparations internes
# Occupation des voies : une bande par voie, pour garder sa voie des yeux.
C_TRACK_BAND = "#ECF0F6"      # fond d'une voie sur deux
C_TRACK_SEPARATOR = "#98A4B5"  # trait entre deux voies
C_TRACK_LETTER = "#7F8CA0"    # lettre de la voie rappelée à chaque heure
C_TRACK_HOUR = "#C3CBD6"      # heures pleines
C_TRACK_QUARTER = "#DCE1E9"   # quarts d'heure
C_TAB_BORDER = "#98A4B5"      # cadre des onglets non choisis
C_TAB_HOVER = "#E6EBF3"       # onglet survolé
C_ACCENT = CHARTE["bleu_quai"]
C_ACCENT_DARK = "#1F3B66"     # texte des boutons légers, liens
C_GHOST_HOVER = "#EEF2F8"
C_OK = "#15803D"              # texte « concordant » (vert lisible sur blanc)
C_WARN = CHARTE["orange_retard"]
C_WARN_TEXT = "#7A3D00"
C_WARN_BG = "#FFE2BF"
C_WARN_ROW = "#FFF5E8"
C_WARN_ROW_TEXT = "#8A4500"
C_DANGER = CHARTE["rouge_alerte"]
C_DANGER_TEXT = "#A50E26"
C_DANGER_ROW = "#FDECEE"
C_CANCEL = CHARTE["gris_annule"]
C_CANCEL_ROW = "#F7F8FA"
C_CANCEL_TEXT = "#6B7280"
C_GREY = "#8A919C"
C_PAST = "#C9D4EA"            # séjour à quai déjà passé
C_TEAL = CHARTE["sarcelle"]
C_VIOLET = CHARTE["violet"]
C_SOURCE = {"ok": CHARTE["vert_source"], "warn": "#F5A524", "error": "#F0525F", "idle": "#8A9BB5"}

# Police de signalétique : Bahnschrift (fournie avec Windows 10 et 11), sinon
# Segoe UI. Fixée au démarrage de la fenêtre (pick_ui_font).
UI_FONT = "Segoe UI"
UI_FONT_SEMI = "Segoe UI"
# Facteur d'agrandissement de l'écran (1,0 à 100 % ; 1,25 à 125 % ; 1,5 à 150 %),
# lu au démarrage de la fenêtre (ui_scale_factor). Toute taille en pixels passe
# par px() ; les polices, en points, s'agrandissent déjà toutes seules.
UI_SCALE = 1.0


def track_band_color(index):
    """Fond d'une voie selon son rang : une sur deux en gris très clair."""
    return C_TRACK_BAND if index % 2 else C_CARD


def tab_colors(chosen, hover=False):
    """Couleurs d'un onglet : (fond, texte, cadre)."""
    if chosen:
        return C_NAVY, "#FFFFFF", C_NAVY
    if hover:
        return C_TAB_HOVER, C_NAVY, C_TAB_BORDER
    return C_CARD, C_LABEL, C_TAB_BORDER


def round_rect(canvas, x1, y1, x2, y2, r, **options):
    """Rectangle à coins arrondis sur un Canvas (polygone lissé)."""
    r = max(0, min(r, (x2 - x1) / 2, (y2 - y1) / 2))
    points = (x1 + r, y1, x2 - r, y1, x2, y1, x2, y1 + r, x2, y2 - r, x2, y2,
              x2 - r, y2, x1 + r, y2, x1, y2, x1, y2 - r, x1, y1 + r, x1, y1)
    return canvas.create_polygon(points, smooth=True, **options)


# Barres de l'occupation des voies : (fond, bord, texte dans la barre, texte à côté).
TRACK_BAR_COLORS = {
    "sejour": (C_ACCENT, "", "#FFFFFF", C_ACCENT_DARK),
    "passe": (C_PAST, "", C_ACCENT_DARK, C_ACCENT_DARK),
    "estime": (C_CARD, C_ACCENT, C_ACCENT_DARK, C_ACCENT_DARK),
    "conflit": (C_DANGER, "", "#FFFFFF", C_DANGER_TEXT),
    "annule": (C_CANCEL, "", C_LABEL, C_LABEL),
    "arrivee": (C_TEAL, "", C_TEAL, C_TEAL),
    "depart": (C_VIOLET, "", C_VIOLET, C_VIOLET),
}


def track_bar_kind(o, now_minutes):
    """Allure d'une barre d'occupation : annulé, déjà passé (si l'heure du
    programme est connue), chevauchement, durée estimée, séjour à quai ; trait
    sarcelle (arrivée seule) ou violet (départ seul)."""
    if o["cancelled"]:
        return "annule"
    if o["kind"] != "sejour":
        return "conflit" if o["conflict"] else ("arrivee" if o["kind"] == "arrivee" else "depart")
    if now_minutes is not None and o["end"] < now_minutes:
        return "passe"
    if o["conflict"]:
        return "conflit"
    return "estime" if o.get("estimated") else "sejour"


def fit_dialog_height(requested, screen, minimum=520, margin=80):
    """Hauteur d'une fenêtre secondaire : au moins « minimum », au plus la
    hauteur de l'écran moins « margin » (barre des tâches) ; l'écran l'emporte."""
    return min(max(minimum, requested), screen - margin)


def ui_scale_factor(pixels_per_inch):
    """Facteur d'agrandissement de l'écran : points par pouce ÷ 96 (96 = 100 %
    sous Windows), arrondi au centième et borné entre 1 et 3. Une valeur
    inexploitable donne 1 (tailles d'origine)."""
    try:
        ratio = float(pixels_per_inch) / 96
    except (TypeError, ValueError):
        return 1.0
    if not ratio > 0:  # zéro, négatif ou NaN
        return 1.0
    return min(3.0, max(1.0, round(ratio, 2)))


def scaled(value, factor):
    """Taille multipliée par le facteur d'écran. Entier : arrondi au plus proche
    (au moins 1 pour une taille positive, 0 reste 0) ; flottant (coordonnée,
    épaisseur de trait) : non arrondi ; tuple ou liste : chaque élément."""
    if isinstance(value, (tuple, list)):
        return tuple(scaled(v, factor) for v in value)
    if isinstance(value, float):
        return value * factor
    if value == 0:
        return 0
    size = max(1, int(abs(value) * factor + 0.5))
    return size if value > 0 else -size


def px(value):
    """Taille en pixels écrite pour un écran à 100 %, adaptée à l'écran réel."""
    return scaled(value, UI_SCALE)


def enable_dpi_awareness(os_name=None, windll=None):
    """Déclare à Windows que le logiciel gère lui-même la mise à l'échelle de
    l'écran : sans cela, Windows étire la fenêtre comme une image et le texte
    est flou à 125 % ou 150 %. Niveau « système » et non « par écran » : Tk 8.6
    ne redessine pas la fenêtre quand elle passe sur un écran d'une autre
    échelle, les tailles y seraient fausses. À appeler avant de créer la
    fenêtre. Renvoie True si la déclaration est en place ; aucune erreur ne
    sort (on garde alors l'affichage d'avant, flou mais utilisable)."""
    if (os.name if os_name is None else os_name) != "nt":
        return False
    windll = getattr(ctypes, "windll", None) if windll is None else windll
    if windll is None:
        return False
    try:
        result = windll.shcore.SetProcessDpiAwareness(1)
        # 0 : fait ; E_ACCESSDENIED : déjà déclaré (manifeste ou appel précédent).
        if result in (0, -2147024891):
            return True
    except (AttributeError, OSError):
        pass
    try:
        return bool(windll.user32.SetProcessDPIAware())  # Windows plus ancien
    except (AttributeError, OSError):
        return False


def fit_window_size(width, height, area_width, area_height):
    """Taille de fenêtre bornée à la zone utile de l'écran (si elle est connue)."""
    if area_width and area_width > 0:
        width = min(width, area_width)
    if area_height and area_height > 0:
        height = min(height, area_height)
    return width, height


def pick_ui_font(families):
    """Police principale de l'interface selon les polices installées."""
    return "Bahnschrift" if "Bahnschrift" in families else "Segoe UI"


def pick_semibold_font(families, base):
    """Variante semi-grasse de la police principale (titres, heures, numéros)."""
    for name in (f"{base} SemiBold", f"{base} Semibold"):
        if name in families:
            return name
    return base


class App(tk.Tk):
    def __init__(self):
        super().__init__()
        global UI_FONT, UI_FONT_SEMI, UI_SCALE
        UI_SCALE = ui_scale_factor(self.winfo_fpixels("1i"))
        families = set(tkfont.families(self))
        UI_FONT = pick_ui_font(families)
        UI_FONT_SEMI = pick_semibold_font(families, UI_FONT)
        self.title(f"Logi Reims {APP_VERSION} — départs, convergences et {SRC_NAME}")
        self._set_size(self, 1440, 880, 1120, 700)
        self.configure(bg=C_BG)
        try:
            self.iconbitmap(str(resource_path(Path("assets") / "logi_reims_icon.ico")))
        except tk.TclError:
            pass
        self.file_path = None
        self.schedule_date = None
        self.arrivals = []
        self.departures = []
        self.conflicts = []
        self.occupations = []
        self.occupation_rows = []  # lignes du programme, avant les saisies du jour
        self.programme_rows = []  # mêmes lignes, avant link_material (alertes voie V)
        self.track_zoom = 6  # pixels par minute dans l'onglet Occupation des voies
        self.alerted = set()
        self.departure_alerted = set()
        self.live_timer = None
        self.departure_refresh_timer = None
        self.convergence_error = None
        self.departure_rows = []
        self.departure_source = []
        self.departure_twins = {}  # clé d'un départ → clés de toutes ses lignes Excel
        self.live_delays = {}
        self.sncf_token = _load_sncf_token()
        self.api_status = tk.StringVar(value="Synchronisation SNCF Live en attente")
        self.api_last_refresh = None
        self.manual_delays = {}
        self.track_changes = {}
        self.cancelled = set()
        self.departure_zone = tk.StringVar(value="Toutes les zones")
        self.departure_status = tk.StringVar(value="Chargez le programme Excel pour surveiller les départs.")
        self.departure_count = tk.StringVar(value="—")
        self._load_departure_settings()
        self.sncf_station_id = self.departure_settings.get("sncf_station_id")
        self.popups_actives = []
        self.alarmes_actives = {}
        self.clignote_timer_id = None
        self.type_son = tk.StringVar(value=self.departure_settings.get("sound", "Standard (1000 Hz)"))
        self.var_touche = tk.StringVar(value=self.departure_settings.get("ack_key", "Return"))
        self.global_ack_enabled = tk.BooleanVar(value=self.departure_settings.get("global_ack", True))
        # Appui depuis une autre fenêtre : traité dans le fil de l'interface.
        self.global_ack = GlobalAckKeys(lambda: self.after(0, self._close_alarm_popups))
        self.sound_file = self.departure_settings.get("sound_file")
        self.check_updates = tk.BooleanVar(value=self.departure_settings.get("check_updates", True))
        self.max_gap = tk.StringVar(value="5")
        self.status = tk.StringVar(value="Sélectionnez le programme Excel du jour.")
        self.stat_conflicts = tk.StringVar(value="—")
        self.stat_arrivals = tk.StringVar(value="—")
        self.stat_departures = tk.StringVar(value="—")
        # Carto Tchoo : retards automatiques + comparaison avec le programme.
        self.tchoo_uic = str(self.departure_settings.get("tchoo_uic") or TCHOO_REIMS_UIC)
        self.tchoo_enabled = tk.BooleanVar(value=self.departure_settings.get("tchoo_enabled", True))
        self.tchoo_board = None
        self.tchoo_delays = {}
        self.tchoo_last_refresh = None
        self.tchoo_timer = None
        self.tchoo_status = tk.StringVar(value=f"{SRC_NAME} : connexion en attente")
        self.compare_rows = []
        self.compare_filter = tk.StringVar(value="Tous les trains")
        self.compare_status = tk.StringVar(value=f"La comparaison démarre dès que {SRC_NAME} répond.")
        self.stat_delayed = tk.StringVar(value="—")
        self.stat_max_delay = tk.StringVar(value="—")
        self.stat_gaps = tk.StringVar(value="—")
        self.stat_cmp_ok = tk.StringVar(value="—")
        self.stat_cmp_warn = tk.StringVar(value="—")
        self.stat_cmp_alert = tk.StringVar(value="—")
        self.stat_cmp_delay = tk.StringVar(value="—")
        self.clock_var = tk.StringVar(value="")
        self.date_var = tk.StringVar(value="")
        self._configure_style()
        self._build_ui()
        self.after(1000, self._monitor)
        self._tick_clock()
        self.after(1500, self._poll_tchoo)
        if self.check_updates.get():
            self.after(5000, lambda: self._check_update(quiet=True))

    # -- Mises à jour ------------------------------------------------------
    def _check_update(self, quiet=False):
        """Cherche une version plus récente sur GitHub (en arrière-plan).
        quiet : au démarrage, ne rien afficher s'il n'y a rien de neuf ou si
        le réseau ne répond pas."""
        def fetch():
            update, error = check_for_update()
            self.after(0, self._show_update_result, update, error, quiet)
        threading.Thread(target=fetch, daemon=True).start()

    def _show_update_result(self, update, error, quiet):
        if update:
            self._show_update_dialog(update)
        elif quiet:
            return
        elif error:
            messagebox.showwarning("Mise à jour", f"Impossible de vérifier les mises à jour : {error}.\n\nVous pouvez aussi regarder la page : {RELEASES_PAGE}")
        else:
            messagebox.showinfo("Mise à jour", f"Vous avez la dernière version de Logi Reims ({APP_VERSION}).")

    def _show_update_dialog(self, update):
        dlg = tk.Toplevel(self)
        dlg.title("Mise à jour disponible")
        dlg.configure(bg=C_BG)
        dlg.transient(self)
        dlg.resizable(False, False)
        body = ttk.Frame(dlg, style="Main.TFrame", padding=px((22, 18, 22, 14)))
        body.pack(fill="both", expand=True)
        tk.Label(body, text=f"Logi Reims {update['version']} est disponible", bg=C_BG, fg=C_TEXT, font=(UI_FONT_SEMI, 15)).pack(anchor="w")
        ttk.Label(body, text=f"Vous utilisez la version {APP_VERSION}.", style="BgMuted.TLabel").pack(anchor="w", pady=px((4, 10)))
        if update["notes"]:
            notes = update["notes"] if len(update["notes"]) < 900 else update["notes"][:900] + "…"
            ttk.Label(body, text=notes, wraplength=px(520), justify="left", style="BgMuted.TLabel").pack(anchor="w", pady=px((0, 10)))
        ttk.Label(body, wraplength=px(520), justify="left", style="BgMuted.TLabel", text=(
            "« Télécharger » ouvre le téléchargement du nouvel EXE dans votre navigateur. "
            "Fermez ensuite Logi Reims, remplacez l’ancien fichier EXE par le nouveau "
            "(même dossier, même nom) et relancez-le. Vos réglages sont conservés.")).pack(anchor="w")
        buttons = ttk.Frame(body, style="Main.TFrame")
        buttons.pack(fill="x", pady=px((16, 0)))

        def download():
            webbrowser.open(update["download"], new=2)
            dlg.destroy()
        ttk.Button(buttons, text="Télécharger", style="Primary.TButton", command=download).pack(side="right")
        ttk.Button(buttons, text="Plus tard", style="Secondary.TButton", command=dlg.destroy).pack(side="right", padx=px((0, 8)))
        ttk.Button(buttons, text="Voir la page", style="Secondary.TButton", command=lambda: webbrowser.open(update["page"], new=2)).pack(side="left")
        # Au centre de la fenêtre de Logi Reims.
        dlg.update_idletasks()
        x = self.winfo_rootx() + (self.winfo_width() - dlg.winfo_reqwidth()) // 2
        y = self.winfo_rooty() + (self.winfo_height() - dlg.winfo_reqheight()) // 3
        dlg.geometry(f"+{max(0, x)}+{max(0, y)}")
        dlg.lift()
        dlg.focus_force()

    def _configure_style(self):
        style = ttk.Style(self)
        try:
            style.theme_use("clam")
        except tk.TclError:
            pass
        f, fs = UI_FONT, UI_FONT_SEMI
        # Fenêtres secondaires (dialogues, aide) sur le fond de la charte.
        self.option_add("*Toplevel.background", C_BG)
        self.option_add("*Listbox.font", (f, 10))
        self.option_add("*Listbox.selectBackground", "#DCE5F5")
        self.option_add("*Listbox.selectForeground", C_NAVY)
        style.configure(".", font=(f, 10), background=C_BG, foreground=C_TEXT)
        style.configure("Main.TFrame", background=C_BG)
        style.configure("Card.TFrame", background=C_CARD, relief="solid", borderwidth=px(1), bordercolor=C_BORDER,
                        lightcolor=C_BORDER, darkcolor=C_BORDER)
        style.configure("Plain.TFrame", background=C_CARD)
        style.configure("Title.TLabel", background=C_NAVY, foreground="#FFFFFF", font=(fs, 18))
        style.configure("Subtitle.TLabel", background=C_NAVY, foreground=C_NAVY_TEXT, font=(f, 10))
        style.configure("Section.TLabel", background=C_CARD, foreground=C_NAVY, font=(fs, 14))
        style.configure("Muted.TLabel", background=C_CARD, foreground=C_MUTED, font=(f, 9))
        style.configure("BgMuted.TLabel", background=C_BG, foreground=C_MUTED, font=(f, 9))
        style.configure("Field.TLabel", background=C_CARD, foreground=C_LABEL, font=(f, 10))
        style.configure("StatLabel.TLabel", background=C_CARD, foreground=C_MUTED, font=(f, 8, "bold"))
        style.configure("StatValue.TLabel", background=C_CARD, foreground=C_TEXT, font=(fs, 22))
        # Bouton principal bleu nuit, bouton secondaire blanc bordé, bouton léger (texte bleu).
        style.configure("Primary.TButton", font=(fs, 10), padding=px((16, 8)), background=C_NAVY, foreground="#FFFFFF",
                        borderwidth=0, focuscolor=C_NAVY, lightcolor=C_NAVY, darkcolor=C_NAVY)
        style.map("Primary.TButton", background=[("disabled", "#AEB8C7"), ("active", "#16305A"), ("pressed", "#06142A")],
                  foreground=[("disabled", "#F4F6F9")])
        style.configure("Secondary.TButton", font=(fs, 10), padding=px((13, 7)), background=C_CARD, foreground=C_TEXT,
                        borderwidth=px(1), bordercolor=C_FIELD_BORDER, lightcolor=C_CARD, darkcolor=C_CARD, focuscolor=C_CARD)
        style.map("Secondary.TButton", background=[("active", "#F4F6F9"), ("pressed", "#E8EBEF")])
        style.configure("Ghost.TButton", font=(f, 10), padding=px((9, 6)), background=C_BG, foreground=C_ACCENT_DARK,
                        borderwidth=0, lightcolor=C_BG, darkcolor=C_BG, focuscolor=C_BG)
        style.map("Ghost.TButton", background=[("active", C_GHOST_HOVER), ("pressed", "#E1E7F1")])
        style.configure("CardGhost.TButton", font=(f, 10), padding=px((9, 6)), background=C_CARD, foreground=C_ACCENT_DARK,
                        borderwidth=0, lightcolor=C_CARD, darkcolor=C_CARD, focuscolor=C_CARD)
        style.map("CardGhost.TButton", background=[("active", C_GHOST_HOVER), ("pressed", "#E1E7F1")])
        style.configure("Map.TButton", font=(fs, 10), padding=px((13, 7)), background=C_CARD, foreground=C_TEXT,
                        borderwidth=px(1), bordercolor=C_FIELD_BORDER, lightcolor=C_CARD, darkcolor=C_CARD, focuscolor=C_CARD)
        style.map("Map.TButton", background=[("active", "#F4F6F9"), ("pressed", "#E8EBEF")])
        style.configure("TSpinbox", padding=px(5), font=(fs, 11), arrowsize=px(12), bordercolor=C_FIELD_BORDER,
                        lightcolor=C_CARD, darkcolor=C_CARD)
        style.configure("TCombobox", padding=px(5), bordercolor=C_FIELD_BORDER, lightcolor=C_CARD, darkcolor=C_CARD, arrowsize=px(13))
        style.map("TCombobox", fieldbackground=[("readonly", C_CARD)], background=[("readonly", C_CARD)],
                  selectbackground=[("readonly", C_CARD)], selectforeground=[("readonly", C_TEXT)])
        style.configure("TCheckbutton", background=C_CARD, foreground=C_TEXT, font=(f, 10))
        style.configure("Bg.TCheckbutton", background=C_BG, foreground=C_TEXT, font=(f, 10))
        style.map("Bg.TCheckbutton", background=[("active", C_BG)])
        style.configure("BgField.TLabel", background=C_BG, foreground=C_LABEL, font=(f, 10))
        style.configure("BgSection.TLabel", background=C_BG, foreground=C_NAVY, font=(fs, 15))
        style.configure("TEntry", padding=px(5), bordercolor=C_FIELD_BORDER, lightcolor=C_CARD, darkcolor=C_CARD)
        # Tableaux : en-têtes en capitales sur gris très clair, lignes hautes et aérées.
        style.configure("Treeview", background=C_CARD, fieldbackground=C_CARD, foreground=C_TEXT, font=(f, 11), rowheight=px(40),
                        borderwidth=0, relief="flat")
        style.configure("Treeview.Heading", background=C_HEAD_BG, foreground=C_LABEL, font=(f, 9, "bold"), padding=px((9, 9)),
                        relief="flat", borderwidth=0, lightcolor=C_HEAD_BG, darkcolor=C_BORDER)
        style.map("Treeview.Heading", background=[("active", "#ECEFF3")])
        style.map("Treeview", background=[("selected", "#DCE5F5")], foreground=[("selected", C_NAVY)])
        style.configure("Vertical.TScrollbar", background="#D9DDE3", troughcolor=C_CARD, borderwidth=0, arrowsize=px(12),
                        lightcolor="#D9DDE3", darkcolor="#D9DDE3")
        style.configure("Horizontal.TScrollbar", background="#D9DDE3", troughcolor=C_CARD, borderwidth=0, arrowsize=px(12),
                        lightcolor="#D9DDE3", darkcolor="#D9DDE3")
        style.configure("TNotebook", background=C_BG, borderwidth=0, tabmargins=(0, 0, 0, 0))
        style.configure("TNotebook.Tab", background=C_BG, foreground=C_LABEL, padding=px((18, 10)), font=(f, 11), borderwidth=0)
        style.map("TNotebook.Tab", background=[("selected", C_BG), ("active", "#E8EBEF")], foreground=[("selected", C_NAVY)])
        style.configure("Hidden.TNotebook", background=C_BG, borderwidth=0, tabmargins=0, padding=0,
                        bordercolor=C_BG, lightcolor=C_BG, darkcolor=C_BG)
        style.layout("Hidden.TNotebook.Tab", [])

    def _build_ui(self):
        menubar = tk.Menu(self)
        options = tk.Menu(menubar, tearoff=0)
        sounds = tk.Menu(options, tearoff=0)
        for label in ("Standard (1000 Hz)", "Aigu (1800 Hz)", "Grave (500 Hz)", "Son système Windows"):
            sounds.add_radiobutton(label=label, variable=self.type_son, value=label, command=self._save_departure_settings)
        sounds.add_separator()
        sounds.add_command(label="Choisir un fichier WAV…", command=self._choose_sound_file)
        options.add_cascade(label="Son de l’alarme", menu=sounds)
        keys = tk.Menu(options, tearoff=0)
        for label, value in (("Entrée", "Return"), ("Espace", "space"), ("F1", "F1"), ("F2", "F2"), ("F3", "F3"), ("F4", "F4"), ("F5", "F5"), ("Échap", "Escape")):
            keys.add_radiobutton(label=label, variable=self.var_touche, value=value, command=self._save_departure_settings)
        options.add_cascade(label="Touche d’acquittement", menu=keys)
        options.add_checkbutton(label="Acquitter avec Espace même hors de la fenêtre", variable=self.global_ack_enabled, command=self._save_departure_settings)
        options.add_checkbutton(label="Vérifier les mises à jour au démarrage", variable=self.check_updates, command=self._save_departure_settings)
        options.add_separator()
        options.add_command(label="Destinations et colonnes Excel…", command=self._open_data_settings)
        options.add_separator()
        options.add_checkbutton(label=f"Retards automatiques {SRC_NAME}", variable=self.tchoo_enabled, command=self._toggle_tchoo)
        options.add_command(label=f"Gare {SRC_NAME} (code UIC)…", command=self._edit_tchoo_uic)
        menubar.add_cascade(label="Options", menu=options)
        map_menu = tk.Menu(menubar, tearoff=0)
        map_menu.add_command(label=f"Ouvrir la carte {SRC_NAME}", command=self._open_tchoo_map, accelerator="F6")
        map_menu.add_command(label=f"Actualiser les données {SRC_NAME}", command=self._request_tchoo)
        menubar.add_cascade(label="Carte", menu=map_menu)
        self.bind_all("<F6>", lambda _event: self._open_tchoo_map())
        help_menu = tk.Menu(menubar, tearoff=0)
        help_menu.add_command(label="Mode d’emploi", command=self._open_user_manual, accelerator="F1")
        help_menu.add_command(label="Rechercher une mise à jour…", command=self._check_update)
        help_menu.add_separator()
        help_menu.add_command(label=f"Version {APP_VERSION}", state="disabled")
        menubar.add_cascade(label="Aide", menu=help_menu)
        self.configure(menu=menubar)
        self.bind_all("<F1>", lambda _event: self._open_user_manual())
        # Bandeau bleu nuit : repère LR, nom, sources de données, heure en jaune.
        header = tk.Frame(self, bg=C_NAVY, height=px(76))
        header.pack(fill="x")
        header.pack_propagate(False)
        mark = tk.Canvas(header, width=px(42), height=px(42), bg=C_NAVY, highlightthickness=0)
        round_rect(mark, 0, 0, px(42), px(42), px(6), fill=C_SIGNAL, outline="")
        mark.create_text(px(21), px(22), text="LR", fill=C_NAVY, font=(UI_FONT_SEMI, 14, "bold"))
        mark.pack(side="left", padx=px((28, 16)))
        title_block = tk.Frame(header, bg=C_NAVY)
        title_block.pack(side="left", padx=px((0, 18)))
        ttk.Label(title_block, text="LOGI REIMS", style="Title.TLabel").pack(anchor="w")
        ttk.Label(title_block, text="Gare de Reims · départs, convergences, occupation des voies",
                  style="Subtitle.TLabel").pack(anchor="w")

        # Heure + sources de données, à droite du bandeau.
        clock_block = tk.Frame(header, bg=C_NAVY)
        clock_block.pack(side="right", padx=px((0, 28)))
        tk.Frame(header, bg=C_NAVY_2, width=px(1), height=px(44)).pack(side="right", padx=px((0, 22)))
        tk.Label(clock_block, textvariable=self.clock_var, bg=C_NAVY, fg=C_SIGNAL, font=(UI_FONT_SEMI, 26),
                 borderwidth=0, pady=0).pack(anchor="e")
        tk.Label(clock_block, textvariable=self.date_var, bg=C_NAVY, fg=C_NAVY_TEXT, font=(UI_FONT, 9)).pack(anchor="e")
        pills = tk.Frame(header, bg=C_NAVY)
        pills.pack(side="right", padx=px((0, 4)))
        self.pill_sncf = self._status_pill(pills, "SNCF Live")
        self.pill_tchoo = self._status_pill(pills, f"{SRC_NAME}", separator=True)
        self.pill_excel = self._status_pill(pills, "Programme", separator=True)

        content = ttk.Frame(self, style="Main.TFrame", padding=px((24, 16, 24, 10)))
        content.pack(fill="both", expand=True)

        # Carte des commandes.
        controls = ttk.Frame(content, style="Card.TFrame", padding=px((11, 10)))
        controls.pack(fill="x", pady=px((0, 10)))
        ttk.Button(controls, text="Ouvrir le programme Excel", style="Primary.TButton", command=self.open_file).pack(side="left")
        ttk.Label(controls, text="Écart maximal arrivée / départ", style="Field.TLabel").pack(side="left", padx=px((20, 8)))
        ttk.Spinbox(controls, from_=0, to=60, width=4, textvariable=self.max_gap, command=self.reanalyze).pack(side="left")
        ttk.Label(controls, text="min", style="Field.TLabel").pack(side="left", padx=px((6, 14)))
        ttk.Button(controls, text="Actualiser", style="Secondary.TButton", command=self.reanalyze).pack(side="left")
        ttk.Button(controls, text=f"Carte {SRC_NAME}", style="Map.TButton", command=self._open_tchoo_map).pack(side="right")
        tk.Frame(controls, bg=C_BORDER, width=px(1), height=px(28)).pack(side="left", padx=px((16, 0)))
        self.file_label = ttk.Label(controls, text="Aucun programme sélectionné", style="Field.TLabel")
        self.file_label.pack(side="left", padx=px((12, 4)), fill="x", expand=True)

        # Onglets en boutons encadrés, au-dessus d'un Notebook sans onglets visibles.
        tab_bar = tk.Frame(content, bg=C_BG)
        tab_bar.pack(fill="x")
        notebook = ttk.Notebook(content, style="Hidden.TNotebook")
        notebook.pack(fill="both", expand=True)
        self.notebook = notebook
        convergence_tab = ttk.Frame(notebook, style="Main.TFrame", padding=px((0, 12, 0, 0)))
        departure_tab = ttk.Frame(notebook, style="Main.TFrame", padding=px((0, 12, 0, 0)))
        compare_tab = ttk.Frame(notebook, style="Main.TFrame", padding=px((0, 12, 0, 0)))
        tracks_tab = ttk.Frame(notebook, style="Main.TFrame", padding=px((0, 12, 0, 0)))
        devoiement_tab = ttk.Frame(notebook, style="Main.TFrame", padding=px((0, 12, 0, 0)))
        self.tab_buttons = []
        for frame, text in ((departure_tab, "Départs en direct"), (convergence_tab, "Convergences"),
                            (tracks_tab, "Occupation des voies"), (devoiement_tab, "Dévoiement"),
                            (compare_tab, f"Comparaison {SRC_NAME}")):
            notebook.add(frame, text=text)
            self.tab_buttons.append(self._tab_button(tab_bar, text, len(self.tab_buttons)))
        notebook.bind("<<NotebookTabChanged>>", lambda _e: self._refresh_tab_bar())
        self._refresh_tab_bar()
        self._build_convergence_tab(convergence_tab)
        self._build_departures_tab(departure_tab)
        self._build_tracks_tab(tracks_tab)
        self._build_devoiement_tab(devoiement_tab)
        self._build_compare_tab(compare_tab)
        self._set_pill(self.pill_excel, "idle", "aucun fichier")
        self._set_pill(self.pill_sncf, "idle", "en attente")
        self._set_pill(self.pill_tchoo, "idle", "en attente")

    # -- Bandeau : voyants et horloge ---------------------------------------
    def _status_pill(self, parent, label, separator=False):
        if separator:
            tk.Frame(parent, bg=C_NAVY_2, width=px(1), height=px(22)).pack(side="left")
        pill = tk.Frame(parent, bg=C_NAVY, padx=px(16))
        pill.pack(side="left")
        dot = tk.Canvas(pill, width=px(9), height=px(9), bg=C_NAVY, highlightthickness=0)
        dot.create_oval(0, 0, px(9) - 1, px(9) - 1, fill=C_SOURCE["idle"], outline="", tags=("dot",))
        dot.pack(side="left", pady=px((2, 0)))
        tk.Label(pill, text=label, bg=C_NAVY, fg="#FFFFFF", font=(UI_FONT, 10, "bold")).pack(side="left", padx=px((7, 0)))
        detail = tk.Label(pill, text="", bg=C_NAVY, fg=C_NAVY_TEXT, font=(UI_FONT, 9))
        detail.pack(side="left", padx=px((7, 0)))
        return dot, detail

    def _set_pill(self, pill, state, detail=""):
        dot, label = pill
        dot.itemconfigure("dot", fill=C_SOURCE.get(state, C_SOURCE["idle"]))
        label.configure(text=detail)

    def _tab_button(self, bar, text, index):
        """Onglet : bouton encadré, bleu nuit quand il est choisi (tab_colors)."""
        cell = tk.Frame(bar, highlightthickness=px(1), cursor="hand2")
        cell.pack(side="left", padx=px((0, 6)))
        label = tk.Label(cell, text=text, font=(UI_FONT, 11), padx=px(18), pady=px(9), cursor="hand2")
        label.pack()
        for widget in (cell, label):
            widget.bind("<Button-1>", lambda _e, i=index: self.select_tab(i))
            widget.bind("<Enter>", lambda _e, i=index: self._paint_tab(i, hover=True))
            widget.bind("<Leave>", lambda _e, i=index: self._paint_tab(i))
        return label, cell

    def _paint_tab(self, index, hover=False):
        label, cell = self.tab_buttons[index]
        chosen = index == self._current_tab()
        background, foreground, border = tab_colors(chosen, hover)
        cell.configure(bg=background, highlightbackground=border, highlightcolor=border)
        label.configure(bg=background, fg=foreground, font=(UI_FONT_SEMI if chosen else UI_FONT, 11))

    def _set_size(self, window, width, height, min_width=None, min_height=None):
        """Taille d'une fenêtre donnée pour un écran à 100 % : agrandie au facteur
        de l'écran, puis bornée à la zone utile de l'écran principal."""
        _left, _top, area_width, area_height = monitor_work_areas(self)[0]
        width, height = fit_window_size(px(width), px(height), area_width, area_height)
        window.geometry(f"{width}x{height}")
        if min_width is not None and min_height is not None:
            window.minsize(*fit_window_size(px(min_width), px(min_height), area_width, area_height))

    def _current_tab(self):
        try:
            return self.notebook.index(self.notebook.select())
        except (tk.TclError, AttributeError):
            return 0

    def select_tab(self, index):
        self.notebook.select(index)
        self._refresh_tab_bar()

    def _refresh_tab_bar(self):
        current = self._current_tab()
        if current == 2 and getattr(self, "_tracks_scroll_pending", False):
            self.after(30, self._scroll_tracks_to_now)
        for i in range(len(getattr(self, "tab_buttons", []))):
            self._paint_tab(i)

    def _tick_clock(self):
        now = datetime.now()
        jours = ("lundi", "mardi", "mercredi", "jeudi", "vendredi", "samedi", "dimanche")
        mois = ("janvier", "février", "mars", "avril", "mai", "juin", "juillet", "août", "septembre", "octobre", "novembre", "décembre")
        self.clock_var.set(now.strftime("%H:%M:%S"))
        self.date_var.set(f"{jours[now.weekday()]} {now.day} {mois[now.month - 1]} {now.year}")
        self.after(1000 - now.microsecond // 1000, self._tick_clock)

    def _build_convergence_tab(self, content):

        stats = ttk.Frame(content, style="Card.TFrame")
        stats.pack(fill="x", pady=px((0, 12)))
        for column in range(3):
            stats.columnconfigure(column, weight=1, uniform="stats")
        self._stat_card(stats, 0, "Paires à examiner", self.stat_conflicts, C_WARN)
        self._stat_card(stats, 1, "Arrivées prises en compte", self.stat_arrivals, C_TEXT)
        self._stat_card(stats, 2, "Départs pris en compte", self.stat_departures, C_TEXT)

        results_card = ttk.Frame(content, style="Card.TFrame", padding=px((14, 12, 14, 10)))
        results_card.pack(fill="both", expand=True)
        results_head = ttk.Frame(results_card, style="Plain.TFrame")
        results_head.pack(fill="x", pady=px((0, 9)))
        ttk.Label(results_head, text="Résultats de l’analyse", style="Section.TLabel").pack(side="left")
        ttk.Label(results_head, text="Croix de la matrice + zones opposées + horaires rapprochés", style="Muted.TLabel").pack(side="right")

        table_wrap = ttk.Frame(results_card, style="Plain.TFrame")
        table_wrap.pack(fill="both", expand=True)
        columns = ("heure", "train_arrivee", "zone_arrivee", "voie_arrivee", "retard_arrivee", "train_depart", "zone_depart", "voie_depart", "retard_depart", "ecart", "ecart_estime", "matrice")
        self.results = ttk.Treeview(table_wrap, columns=columns, show="headings")
        headings = {
            "heure": "Heure arrivée", "train_arrivee": "Train à l'arrivée", "zone_arrivee": "Zone origine",
            "voie_arrivee": "Voie", "retard_arrivee": "Retard", "train_depart": "Train au départ", "zone_depart": "Zone terminus",
            "voie_depart": "Voie", "retard_depart": "Retard", "ecart": "Écart prévu", "ecart_estime": "Écart estimé",
            "matrice": "Croix relevée dans",
        }
        widths = {"heure": 112, "train_arrivee": 115, "zone_arrivee": 105, "voie_arrivee": 52, "retard_arrivee": 70, "train_depart": 115, "zone_depart": 112, "voie_depart": 52, "retard_depart": 70, "ecart": 100, "ecart_estime": 105, "matrice": 200}
        for col in columns:
            self.results.heading(col, text=headings[col].upper())
            self.results.column(col, width=px(widths[col]), anchor="center", stretch=(col in ("train_arrivee", "train_depart", "matrice")))
        self.results.tag_configure("conflict", background=C_WARN_ROW, foreground=C_WARN_ROW_TEXT)
        self.results.tag_configure("alternate", background="#FFFFFF", foreground=C_TEXT)
        self.results.tag_configure("retard", background=C_DANGER_ROW, foreground=C_DANGER_TEXT)
        self.results.pack(side="left", fill="both", expand=True)
        scrollbar = ttk.Scrollbar(table_wrap, orient="vertical", command=self.results.yview)
        scrollbar.pack(side="right", fill="y")
        self.results.configure(yscrollcommand=scrollbar.set)
        self.empty_label = ttk.Label(table_wrap, text="Charge un programme Excel pour afficher les résultats.", style="Muted.TLabel", anchor="center")
        self.empty_label.place(relx=0.5, rely=0.5, anchor="center")

        footer = ttk.Frame(content, style="Main.TFrame", padding=px((2, 10, 2, 0)))
        footer.pack(fill="x", side="bottom", before=results_card)  # toujours visible, même fenêtre réduite
        ttk.Label(footer, textvariable=self.status, style="BgMuted.TLabel").pack(side="left", fill="x", expand=True)
        ttk.Label(footer, text="Alerte T−5 min sur horaires planifiés · « Écart estimé » tient compte des retards connus", style="BgMuted.TLabel").pack(side="right")

    # -- Onglet Occupation des voies ----------------------------------------
    # Tailles de la frise pour un écran à 100 % (px() au moment du dessin).
    TRACK_ROW_H = 52
    TRACK_AXIS_H = 32
    TRACK_ZOOMS = (2, 3, 4, 6, 8, 12)

    def _build_tracks_tab(self, content):
        bar = tk.Frame(content, bg=C_BG)
        bar.pack(fill="x", pady=px((0, 10)))
        ttk.Label(bar, text="Occupation théorique des voies", style="BgSection.TLabel").pack(side="left")
        ttk.Label(bar, text="  de l’arrivée au départ, d’après le programme Excel", style="BgMuted.TLabel").pack(side="left", pady=px((3, 0)))
        ttk.Button(bar, text="Maintenant", style="Secondary.TButton", command=self._scroll_tracks_to_now).pack(side="right")
        ttk.Button(bar, text="＋", width=3, style="Secondary.TButton", command=lambda: self._zoom_tracks(1)).pack(side="right", padx=px((0, 10)))
        ttk.Button(bar, text="－", width=3, style="Secondary.TButton", command=lambda: self._zoom_tracks(-1)).pack(side="right")
        ttk.Label(bar, text="Zoom", style="BgMuted.TLabel").pack(side="right", padx=px((0, 6)))
        self.track_conflicts = tk.Label(bar, text="", bg=C_DANGER_ROW, fg=C_DANGER_TEXT, font=(UI_FONT, 10, "bold"), padx=px(10), pady=px(2))
        self.track_count = ttk.Label(bar, text="", style="BgField.TLabel")
        self.track_count.pack(side="right", padx=px((0, 16)))

        card = tk.Frame(content, bg=C_CARD, highlightthickness=px(1), highlightbackground=C_BORDER)
        card.pack(fill="both", expand=True)
        legend = tk.Frame(card, bg=C_CARD, padx=px(16), pady=px(9))
        legend.pack(fill="x")
        for kind, text in (("sejour", "Séjour à quai"), ("passe", "Déjà passé"), ("estime", "Durée estimée (10 min)"),
                           ("conflit", "Chevauchement"), ("annule", "Annulé (barré)"),
                           ("arrivee", "Arrivée seule"), ("depart", "Départ seul")):
            fill, outline, _inside, _outside = TRACK_BAR_COLORS[kind]
            tick = kind in ("arrivee", "depart")
            swatch = tk.Canvas(legend, width=px(6 if tick else 22), height=px(14), bg=C_CARD, highlightthickness=0)
            if tick:
                round_rect(swatch, px(1), 0, px(5), px(14), px(2), fill=fill, outline="")
            else:
                round_rect(swatch, px(1), px(1), px(21), px(13), px(3), fill=fill, outline=outline or "", width=px(1.5),
                           dash="-" if kind == "estime" else None)
            swatch.pack(side="left", padx=px((0, 6)))
            tk.Label(legend, text=text, bg=C_CARD, fg="#374151", font=(UI_FONT, 9)).pack(side="left", padx=px((0, 18)))
        tk.Label(legend, text="⇄ voie modifiée à la main", bg=C_CARD, fg=C_ACCENT_DARK, font=(UI_FONT, 9, "bold")).pack(side="left")
        tk.Frame(card, bg=C_SOFT_LINE, height=px(1)).pack(fill="x")

        # Bande « train sélectionné » : panneau de la voie + texte d'information.
        strip = tk.Frame(card, bg="#FAFBFC", padx=px(18), pady=px(10))
        strip.pack(side="bottom", fill="x")
        tk.Frame(card, bg=C_BORDER, height=px(1)).pack(side="bottom", fill="x")
        self.track_sign = tk.Canvas(strip, width=px(34), height=px(34), bg="#FAFBFC", highlightthickness=0)
        self.track_sign.pack(side="left", padx=px((0, 14)))
        self.track_info = tk.StringVar(value="Chargez un programme Excel pour afficher l’occupation des voies.")
        # L'aide est placée d'abord (elle garde sa place) ; un détail long passe à la ligne.
        tk.Label(strip, text="Clic : détail · clic droit ou double-clic : changer de voie ou annuler · Ctrl + molette : zoom",
                 bg="#FAFBFC", fg=C_MUTED, font=(UI_FONT, 9), wraplength=px(300), justify="right").pack(side="right", padx=px((16, 0)))
        info = tk.Label(strip, textvariable=self.track_info, bg="#FAFBFC", fg=C_TEXT, font=(UI_FONT_SEMI, 11),
                        anchor="w", justify="left")
        info.pack(side="left", fill="x", expand=True)
        info.bind("<Configure>", lambda event: info.configure(wraplength=max(px(200), event.width - px(4))))
        scroll = ttk.Scrollbar(card, orient="horizontal")
        scroll.pack(side="bottom", fill="x", padx=px((78, 6)), pady=px((2, 2)))
        area = tk.Frame(card, bg=C_CARD)
        area.pack(fill="both", expand=True)
        height = px(self.TRACK_AXIS_H) + px(self.TRACK_ROW_H) * len(track_rows(self.occupations)) + px(2)
        self.track_labels = tk.Canvas(area, width=px(72), height=height, bg=C_CARD, highlightthickness=0)
        self.track_labels.pack(side="left", fill="y")
        tk.Frame(area, bg=C_BORDER, width=px(1)).pack(side="left", fill="y")
        self.track_canvas = tk.Canvas(area, height=height, bg=C_CARD, highlightthickness=0)
        self.track_canvas.pack(side="top", fill="both", expand=True)
        # Barre verticale, montrée seulement si la fenêtre est trop basse pour
        # toutes les voies : elle fait défiler les panneaux et la frise ensemble.
        self.track_vscroll = ttk.Scrollbar(area, orient="vertical", command=self._tracks_yview)
        self._track_vscroll_shown = False
        self.track_canvas.configure(xscrollcommand=scroll.set, yscrollcommand=self.track_vscroll.set)
        scroll.configure(command=self.track_canvas.xview)
        self.track_canvas.bind("<Configure>", lambda e: self._update_tracks_vscroll(), add="+")
        self.track_canvas.bind("<MouseWheel>", self._tracks_wheel)
        self.track_canvas.bind("<Shift-MouseWheel>", self._tracks_wheel)
        self.track_canvas.bind("<Control-MouseWheel>", lambda e: self._zoom_tracks(1 if e.delta > 0 else -1))

        self._track_selected = None
        self._render_tracks()

    def _tracks_yview(self, *args):
        self.track_canvas.yview(*args)
        self.track_labels.yview(*args)

    def _update_tracks_vscroll(self):
        """Montre la barre verticale des voies seulement quand elles ne tiennent
        pas dans la hauteur visible ; cachée, la vue revient en haut."""
        geometry = getattr(self, "_track_geometry", None)
        visible = self.track_canvas.winfo_height()
        if not geometry or visible <= 1:  # onglet pas encore affiché
            return
        needed = visible < geometry[2] + px(2)
        if needed and not self._track_vscroll_shown:
            self.track_vscroll.pack(side="right", fill="y", before=self.track_canvas)
        elif not needed and self._track_vscroll_shown:
            self.track_vscroll.pack_forget()
            self._tracks_yview("moveto", 0)
        self._track_vscroll_shown = needed

    def _tracks_wheel(self, event):
        self.track_canvas.xview_scroll(-1 if event.delta > 0 else 1, "units")

    def _zoom_tracks(self, step):
        zooms = self.TRACK_ZOOMS
        index = zooms.index(self.track_zoom) if self.track_zoom in zooms else 3
        new = zooms[max(0, min(len(zooms) - 1, index + step))]
        if new != self.track_zoom:
            self.track_zoom = new
            self._render_tracks(scroll_to_now=True)

    def _track_range(self):
        starts = [o["start"] for o in self.occupations]
        ends = [o["end"] for o in self.occupations]
        first = int(min(starts) // 60) * 60
        last = int(-(-max(ends) // 60)) * 60
        return first, max(last, first + 60)

    def _track_px_per_minute(self):
        return track_px_per_minute(self.track_zoom, UI_SCALE)

    def _scroll_tracks_to_now(self):
        if not self.occupations:
            return
        first, last = self._track_range()
        now = datetime.now()
        minute = now.hour * 60 + now.minute
        if minute < first and minute + 1440 <= last:
            minute += 1440
        zoom = self._track_px_per_minute()
        width = max(1, (last - first) * zoom)
        visible = self.track_canvas.winfo_width()
        if visible <= 1:  # onglet pas encore affiché : on recommencera à son ouverture
            self._tracks_scroll_pending = True
            return
        self._tracks_scroll_pending = False
        target = (minute - first) * zoom - visible / 3
        self.track_canvas.xview_moveto(max(0.0, min(1.0, target / width)))

    def _track_sign(self, canvas, x, y, track, size=36, alert=False, bg=C_CARD):
        """Panneau de voie : carré bleu nuit (voies A à G) ou contour (autres voies, ex. V)."""
        planned = track in TRACKS
        font_size = 15 if size >= 34 else 12
        size = px(size)  # « size » : côté du panneau pour un écran à 100 %
        round_rect(canvas, x, y, x + size, y + size, px(5), fill=C_NAVY if planned else C_CARD, outline=C_NAVY, width=px(2))
        canvas.create_text(x + size / 2, y + size / 2 + px(1), text=track, fill="#FFFFFF" if planned else C_NAVY,
                           font=(UI_FONT_SEMI, font_size))
        if alert:
            canvas.create_oval(x + size - px(9), y - px(6), x + size + px(7), y + px(10), fill=C_DANGER, outline=bg, width=px(2))
            canvas.create_text(x + size - px(1), y + px(2), text="!", fill="#FFFFFF", font=(UI_FONT, 8, "bold"))

    def _track_now_minutes(self, first=None, last=None):
        """Heure actuelle en minutes sur la frise (None si le programme n'est pas celui du jour)."""
        if self.schedule_date != date.today():
            return None
        now = datetime.now()
        minute = now.hour * 60 + now.minute + now.second / 60
        if first is not None and minute < first and minute + 1440 <= last:
            minute += 1440
        return minute

    def _render_tracks(self, scroll_to_now=False):
        labels, canvas = self.track_labels, self.track_canvas
        labels.delete("all")
        canvas.delete("all")
        tracks = track_rows(self.occupations)  # A à G, puis les voies hors plan (ex. V)
        top, row_h, zoom = px(self.TRACK_AXIS_H), px(self.TRACK_ROW_H), self._track_px_per_minute()
        labels.create_rectangle(0, 0, px(72), top, fill=C_NAVY, outline="")
        for i, track in enumerate(tracks):
            y = top + i * row_h
            self._track_sign(labels, px(18), y + (row_h - px(36)) // 2, track)
            labels.create_line(0, y + row_h - 1, px(72), y + row_h - 1, fill=C_SOFT_LINE, width=px(1))
        if not self.occupations:
            self.track_count.configure(text="")
            self.track_conflicts.pack_forget()
            canvas.configure(scrollregion=(0, 0, 1, 1))
            canvas.create_rectangle(0, 0, px(4000), top, fill=C_NAVY, outline="")
            canvas.create_text(px(20), top + row_h * 2, anchor="w", fill=C_MUTED, font=(UI_FONT, 11),
                               text="Aucune occupation de voie : chargez un programme Excel.")
            return
        first, last = self._track_range()
        width = (last - first) * zoom
        now_minutes = self._track_now_minutes(first, last)

        def x(minutes):
            return (minutes - first) * zoom

        # Mise en page : les trains qui se toucheraient (numéros compris) sont
        # dessinés l'un sous l'autre ; une voie très chargée s'agrandit.
        label_font = tkfont.Font(family=UI_FONT_SEMI, size=10)
        cancelled_font = tkfont.Font(family=UI_FONT_SEMI, size=10, overstrike=1)
        self.track_items = {}
        layouts, y = [], top
        for track in tracks:
            items = [o for o in self.occupations if o["track"] == track]
            placed, count = layout_track(items, first, zoom, label_font.measure, UI_SCALE)
            h = max(row_h, count * px(22) + px(12))
            layouts.append((track, y, h, placed, count))
            y += h
        height = y
        canvas.configure(scrollregion=(0, 0, width + px(60), height + px(2)))
        labels.delete("all")
        labels.configure(height=height + px(2), scrollregion=(0, 0, px(72), height + px(2)))
        canvas.configure(height=height + px(2))
        labels.create_rectangle(0, 0, px(72), top, fill=C_NAVY, outline="")
        # Une bande par voie, de son panneau jusqu'au bout de la frise.
        for i, (track, ty, h, placed, _count) in enumerate(layouts):
            band = track_band_color(i)
            labels.create_rectangle(0, ty, px(72), ty + h, fill=band, outline="")
            canvas.create_rectangle(0, ty, width + px(60), ty + h, fill=band, outline="")
        # Axe des heures sur bleu nuit ; graduations (toutes les heures, et 15 ou 30 min).
        canvas.create_rectangle(0, 0, width + px(60), top, fill=C_NAVY, outline="")
        step = 15 if zoom >= 4 * UI_SCALE else 30
        for minute in range(first, last + 1, step):
            major = minute % 60 == 0
            canvas.create_line(x(minute), top, x(minute), height, fill=C_TRACK_HOUR if major else C_TRACK_QUARTER, width=px(1))
            canvas.create_line(x(minute), top - px(8 if major else 5), x(minute), top, fill="#5A7196", width=px(1))
            if major or zoom >= 6 * UI_SCALE:
                canvas.create_text(x(minute), top / 2, text=clock_text(minute), fill="#FFFFFF" if major else C_NAVY_TEXT,
                                   font=(UI_FONT_SEMI, 10))
        # Trait entre deux voies et lettre de la voie rappelée à chaque heure.
        letter_font = tkfont.Font(family=UI_FONT_SEMI, size=10)
        for i, (track, ty, h, placed, _count) in enumerate(layouts):
            alert = any(p["item"]["conflict"] and not p["item"]["cancelled"] for p in placed)
            self._track_sign(labels, px(18), ty + (h - px(36)) // 2, track, alert=alert, bg=track_band_color(i))
            labels.create_line(0, ty + h - 1, px(72), ty + h - 1, fill=C_TRACK_SEPARATOR, width=px(1))
            canvas.create_line(0, ty + h - 1, width + px(60), ty + h - 1, fill=C_TRACK_SEPARATOR, width=px(1))
            for xl in track_letter_positions(first, last, zoom, placed, letter_font.measure(track), px(6)):
                canvas.create_text(xl, ty + px(4), anchor="nw", text=track, fill=C_TRACK_LETTER, font=letter_font)

        for track, ty, h, placed, count in layouts:
            lane_h = (h - px(12)) / count
            for p in placed:
                o = p["item"]
                ya = ty + px(6) + p["lane"] * lane_h + px(1)
                yb = ya + lane_h - px(2)
                ym = (ya + yb) / 2
                xa = x(o["start"])
                tag = f"occ{id(o)}"
                self.track_items[tag] = o
                font = cancelled_font if o["cancelled"] else label_font
                kind = track_bar_kind(o, now_minutes)
                fill, outline, inside, outside = TRACK_BAR_COLORS[kind]
                selected = self._track_selected is not None and occupation_keys(o) == self._track_selected
                if o["kind"] == "sejour":
                    xb = max(xa + px(4), x(o["end"]))
                    if selected:
                        round_rect(canvas, xa - px(4), ya - px(4), xb + px(4), yb + px(4), px(6), fill="", outline=C_NAVY, width=px(2), tags=(tag,))
                    # Pointillés : durée estimée (manœuvre de garage sans heure). Motif « - » :
                    # seul rendu fiable à 1,5 px sous Windows et Linux.
                    round_rect(canvas, xa, ya, xb, yb, px(4), fill=fill, outline=outline or "", width=px(1.5),
                               dash="-" if outline else None, tags=(tag,))
                    if p["inside"]:
                        canvas.create_text((xa + xb) / 2, ym, text=track_label(o), fill=inside, font=font, tags=(tag,))
                    else:
                        canvas.create_text(xb + px(6), ym, anchor="w", text=track_label(o), fill=outside, font=font, tags=(tag,))
                else:
                    if selected:
                        canvas.create_rectangle(xa - px(5), ya - px(3), xa + px(5), yb + px(3), outline=C_NAVY, width=px(2), tags=(tag,))
                    round_rect(canvas, xa - px(2), ya, xa + px(2), yb, px(2), fill=fill, outline="", tags=(tag,))
                    if o["kind"] == "arrivee":
                        canvas.create_text(xa + px(7), ym, anchor="w", text=track_label(o), fill=outside, font=font, tags=(tag,))
                    else:
                        canvas.create_text(xa - px(7), ym, anchor="e", text=track_label(o), fill=outside, font=font, tags=(tag,))
                canvas.tag_bind(tag, "<Enter>", lambda _e, t=tag: self._show_track_item(t))
                canvas.tag_bind(tag, "<Button-1>", lambda _e, t=tag: self._select_track_item(t))
                canvas.tag_bind(tag, "<Button-3>", lambda e, t=tag: self._track_menu(t, e))
                canvas.tag_bind(tag, "<Double-Button-1>", lambda e, t=tag: self._track_menu(t, e))

        self._track_geometry = (first, last, height)
        self._update_tracks_vscroll()
        self._track_passed = sum(1 for o in self.occupations if track_bar_kind(o, now_minutes) == "passe")
        self._draw_track_now()
        overlaps = sum(1 for o in self.occupations if o["conflict"] and not o["cancelled"])
        self.track_count.configure(text=f"{len(self.occupations)} trains")
        if overlaps:
            self.track_conflicts.configure(text=f"{overlaps} chevauchement" + ("s" if overlaps > 1 else ""))
            self.track_conflicts.pack(side="right", padx=px((0, 10)), before=self.track_count)
        else:
            self.track_conflicts.pack_forget()
        if self._track_selected is None:
            self.track_info.set(
                f"{len(self.occupations)} train(s) sur {len(tracks)} voies · "
                + (f"{overlaps} occupation(s) en chevauchement (en rouge)" if overlaps else "aucun chevauchement")
                + " · cliquez sur un train pour le détail")
            self.track_sign.delete("all")
        if scroll_to_now:
            self.after(50, self._scroll_tracks_to_now)

    def _draw_track_now(self):
        """Trait « maintenant » bleu nuit et pastille jaune de l'heure (redessinés seuls, toutes les 10 s)."""
        canvas = getattr(self, "track_canvas", None)
        geometry = getattr(self, "_track_geometry", None)
        if canvas is None or not geometry or not self.occupations:
            return
        canvas.delete("now")
        first, last, height = geometry
        minute = self._track_now_minutes(first, last)
        if minute is None:
            return
        passed = sum(1 for o in self.occupations if track_bar_kind(o, minute) == "passe")
        if passed != getattr(self, "_track_passed", passed):
            # Un train vient de quitter sa voie : il passe en « déjà passé ».
            view = canvas.xview()[0]
            self._render_tracks()
            canvas.xview_moveto(view)
            return
        top, zoom = px(self.TRACK_AXIS_H), self._track_px_per_minute()
        if first <= minute <= last:
            xn = (minute - first) * zoom
            canvas.create_line(xn, top, xn, height, fill=C_NAVY, width=px(2), tags=("now",))
            canvas.create_rectangle(xn - px(48), 0, xn + px(48), top - 1, fill=C_NAVY, outline="", tags=("now",))  # cache l'heure voisine
            round_rect(canvas, xn - px(26), px(5), xn + px(26), top - px(5), px(11), fill=C_SIGNAL, outline="", tags=("now",))
            canvas.create_text(xn, top / 2, text=clock_text(int(minute) % 1440), fill=C_NAVY,
                               font=(UI_FONT_SEMI, 10, "bold"), tags=("now",))

    def _compute_occupations(self):
        """Occupation des voies avec les saisies du jour (voies modifiées,
        trains annulés), les mêmes que l'onglet Départs."""
        return track_occupations(apply_track_entries(self.occupation_rows, self.track_changes, self.cancelled))

    def _tracks_changed(self, message=None):
        """Après un changement de voie ou une annulation : recalcule et redessine
        (occupation des voies et convergences)."""
        self.reanalyze(quiet=True)
        self.occupations = self._compute_occupations()
        view = self.track_canvas.xview()[0]
        self._render_tracks()
        self.track_canvas.xview_moveto(view)
        if message:
            self.track_info.set(message)
        self._refresh_devoiement()

    def _track_menu(self, tag, event):
        """Menu d'un train de l'occupation des voies : changer sa voie ou l'annuler."""
        o = self.track_items.get(tag)
        if not o:
            return
        self._show_track_item(tag)
        menu = tk.Menu(self, tearoff=0)
        menu.add_command(label=f"Train {o['train']} · voie {o['track']} (programme : {o['planned_track']})", state="disabled")
        menu.add_separator()
        move = tk.Menu(menu, tearoff=0)
        self._track_menu_var = tk.StringVar(value=o["track"])  # gardée : coche de la voie actuelle
        for track in CHOOSABLE_TRACKS:
            label = f"Voie {track}" + ("  (programme)" if track == o["planned_track"] else "")
            move.add_radiobutton(label=label, value=track, variable=self._track_menu_var,
                                 command=lambda t=track: self._set_train_track(o, t))
        menu.add_cascade(label="Déplacer sur la voie", menu=move)
        if o.get("track_changed") or o.get("requested_track"):
            menu.add_command(label=f"Revenir à la voie du programme ({o['planned_track']})",
                             command=lambda: self._set_train_track(o, o["planned_track"]))
        menu.add_separator()
        menu.add_command(label="Rétablir le train" if o["cancelled"] else "Annuler le train (libère la voie)",
                         command=lambda: self._toggle_train_cancelled(o))
        try:
            menu.tk_popup(event.x_root, event.y_root)
        finally:
            menu.grab_release()

    def _set_train_track(self, o, track):
        """Voie modifiée à la main, partagée avec l'onglet Départs (sur toutes
        les lignes Excel du train, ses deux rames comprises)."""
        if not occupation_keys(o):
            return
        bars = same_train_bars(self.occupations, o)
        for bar in bars:
            set_track_entry(self.track_changes, bar, track)
        several = len(bars) > 1
        who = f"Train{'s' if several else ''} " + " et ".join(bar["train"] for bar in bars)
        if track == o["planned_track"]:
            message = f"{who} remis sur {'leur' if several else 'sa'} voie du programme ({track})."
        else:
            message = f"{who} déplacé{'s' if several else ''} sur la voie {track} (programme : {o['planned_track']})."
        self._save_departure_settings()
        self._refresh_departures()
        self._tracks_changed(message)

    def _toggle_train_cancelled(self, o):
        if not occupation_keys(o):
            return
        if toggle_cancelled_entry(self.cancelled, o):
            message = f"Train {o['train']} annulé : sa voie est libérée."
        else:
            message = f"Train {o['train']} rétabli."
        self._save_departure_settings()
        self._refresh_departures()
        self._tracks_changed(message)

    def _show_track_item(self, tag):
        o = self.track_items.get(tag)
        if o:
            self.track_info.set(track_occupation_text(o))
            self.track_sign.delete("all")
            self._track_sign(self.track_sign, 0, 0, o["track"], size=34, bg="#FAFBFC")

    def _select_track_item(self, tag):
        """Clic sur un train : il reste affiché dans la bande du bas, entouré."""
        o = self.track_items.get(tag)
        if not o:
            return
        self._track_selected = occupation_keys(o) or None
        view = self.track_canvas.xview()[0]
        self._render_tracks()
        self.track_canvas.xview_moveto(view)
        for new_tag, item in self.track_items.items():
            if occupation_keys(item) == self._track_selected:
                self._show_track_item(new_tag)
                break

    # -- Onglet Dévoiement (1.5.0) ------------------------------------------
    def _caps_title(self, parent, title, note=""):
        """Titre de bloc en petites capitales (charte 1.4.0), note grise à côté."""
        tk.Label(parent, text=title.upper(), bg=C_CARD, fg=C_NAVY, font=(UI_FONT_SEMI, 10)).pack(side="left")
        if note:
            tk.Label(parent, text=note, bg=C_CARD, fg=C_MUTED, font=(UI_FONT, 9)).pack(side="left", padx=px((6, 0)))

    def _auto_vscroll(self, wrap, tree):
        """Barre verticale d'une liste, montrée seulement quand toutes ses lignes
        ne tiennent pas dans la hauteur visible (comme l'onglet Voies)."""
        scroll = ttk.Scrollbar(wrap, orient="vertical", command=tree.yview)

        def update(first, last):
            scroll.set(first, last)
            needed = float(first) > 0 or float(last) < 1
            if needed and not scroll.winfo_manager():
                scroll.pack(side="right", fill="y", before=tree)
            elif not needed and scroll.winfo_manager():
                scroll.pack_forget()
        tree.configure(yscrollcommand=update)

    def _build_devoiement_tab(self, content):
        self.devoiement_proposal = None
        self.devoiement_note = ""  # dernière action (proposition, dévoiement appliqué), rappelée dans la ligne d'état
        self.devoiement_status = tk.StringVar(value="")
        self.devoiement_problem_items, self.devoiement_unit_items = {}, {}

        footer = ttk.Frame(content, style="Main.TFrame", padding=px((2, 10, 2, 0)))
        footer.pack(fill="x", side="bottom")  # placé d'abord : toujours visible, même fenêtre réduite
        ttk.Label(footer, textvariable=self.devoiement_status, style="BgMuted.TLabel").pack(side="left", fill="x", expand=True)
        ttk.Label(footer, text=f"Heures réelles : retards SNCF Live, {SRC_NAME} et saisis · rien n’est changé sans « Appliquer »",
                  style="BgMuted.TLabel").pack(side="right")

        # 1. Voies occupées par deux trains, retards compris.
        card = ttk.Frame(content, style="Card.TFrame", padding=px((14, 12, 14, 10)))
        card.pack(fill="x", pady=px((0, 12)))
        head = ttk.Frame(card, style="Plain.TFrame")
        head.pack(fill="x", pady=px((0, 9)))
        self._caps_title(head, "Problèmes à venir", "(retards compris)")
        ttk.Button(head, text="Proposer", style="Primary.TButton", command=self._propose_devoiement).pack(side="right")
        self.devoiement_count = tk.Label(head, text="", bg=C_CARD, fg=C_MUTED, font=(UI_FONT_SEMI, 10))
        self.devoiement_count.pack(side="right", padx=px((0, 14)))
        wrap = ttk.Frame(card, style="Plain.TFrame")
        wrap.pack(fill="x")
        tree = ttk.Treeview(wrap, columns=("heure", "voie", "probleme"), show="headings", selectmode="browse", height=4)
        for col, label, width in (("heure", "Heure", 80), ("voie", "Voie", 60), ("probleme", "Problème", 760)):
            tree.heading(col, text=label.upper())
            tree.column(col, width=px(width), anchor="w" if col == "probleme" else "center", stretch=col == "probleme")
        tree.tag_configure("probleme", background=C_DANGER_ROW, foreground=C_DANGER_TEXT)
        tree.tag_configure("vide", background="#FFFFFF", foreground=C_MUTED)
        tree.pack(side="left", fill="both", expand=True)
        self._auto_vscroll(wrap, tree)
        tree.bind("<ButtonRelease-1>", lambda e: self._devoiement_click(e, tree, self.devoiement_problem_items))
        self.devoiement_problems_tree = tree

        # 2. Proposition (Proposer), appliquée seulement par « Appliquer ».
        card = ttk.Frame(content, style="Card.TFrame", padding=px((14, 12, 14, 12)))
        card.pack(fill="x", pady=px((0, 12)))
        head = ttk.Frame(card, style="Plain.TFrame")
        head.pack(fill="x", pady=px((0, 6)))
        self._caps_title(head, "Proposition", "(le moins de changements de voie, sans créer de convergence)")
        self.devoiement_apply = ttk.Button(head, text="Appliquer", style="Primary.TButton", state="disabled",
                                           command=self._apply_devoiement_proposal)
        self.devoiement_apply.pack(side="right")
        self.devoiement_text = tk.Label(card, text="Cliquez sur « Proposer » pour chercher les changements de voie.",
                                        bg=C_CARD, fg=C_MUTED, font=(UI_FONT_SEMI, 11), anchor="w", justify="left")
        self.devoiement_text.pack(fill="x")
        self.devoiement_lines = tk.Label(card, text="", bg=C_CARD, fg=C_TEXT, font=(UI_FONT, 10), anchor="w", justify="left")
        for label in (self.devoiement_text, self.devoiement_lines):
            label.bind("<Configure>", lambda e, w=label: w.configure(wraplength=max(px(200), e.width - px(4))))

        # 3. Trains à venir : clic → fiche du train (essai d'une voie ou d'un retard).
        card = ttk.Frame(content, style="Card.TFrame", padding=px((14, 12, 14, 10)))
        card.pack(fill="both", expand=True)
        head = ttk.Frame(card, style="Plain.TFrame")
        head.pack(fill="x", pady=px((0, 9)))
        self._caps_title(head, "Trains à venir")
        ttk.Label(head, text="Clic sur un train ou un problème : essayer une autre voie ou un retard", style="Muted.TLabel").pack(side="right")
        wrap = ttk.Frame(card, style="Plain.TFrame")
        wrap.pack(fill="both", expand=True)
        cols = (("heure", "Heure réelle", 100), ("train", "Train", 170), ("voie", "Voie", 70),
                ("retard", "Retard", 90), ("trajet", "Trajet", 420))
        tree = ttk.Treeview(wrap, columns=[c[0] for c in cols], show="headings", selectmode="browse")
        for col, label, width in cols:
            tree.heading(col, text=label.upper())
            tree.column(col, width=px(width), anchor="w" if col == "trajet" else "center", stretch=col in ("train", "trajet"))
        tree.tag_configure("probleme", background=C_DANGER_ROW, foreground=C_DANGER_TEXT)
        tree.tag_configure("quai", background="#FFFFFF", foreground=C_MUTED)
        tree.tag_configure("normal", background="#FFFFFF", foreground=C_TEXT)
        tree.tag_configure("normal_alt", background="#FAFBFC", foreground=C_TEXT)
        tree.pack(side="left", fill="both", expand=True)
        self._auto_vscroll(wrap, tree)
        tree.bind("<ButtonRelease-1>", lambda e: self._devoiement_click(e, tree, self.devoiement_unit_items))
        self.devoiement_units_tree = tree
        self._refresh_devoiement()

    def _devoiement_now(self):
        """Heure actuelle en minutes, ou None si le programme n'est pas celui du jour."""
        if self.schedule_date != date.today():
            return None
        now = datetime.now()
        return now.hour * 60 + now.minute

    def _devoiement_gap(self):
        """Écart des convergences réglé en haut de la fenêtre (5 min si illisible)."""
        try:
            gap = float(self.max_gap.get().replace(",", "."))
        except ValueError:
            return 5
        return gap if 0 <= gap <= 60 else 5

    def _devoiement_bars(self, extra=None):
        """Barres de l'onglet Voies aux heures réelles. Retard d'une ligne Excel :
        le plus grand entre le retard automatique et la saisie manuelle (règle
        de l'onglet Départs). « extra » : retards d'essai {clé: minutes} de la
        fiche d'un train, à la place des saisies."""
        trial = {k: minutes for key, minutes in (extra or {}).items() for k in self.departure_twins.get(key, [key])}
        manual = {**self.manual_delays, **trial}

        def delay_of(part):
            try:
                typed = int(manual.get(part["key"], 0) or 0)
            except (TypeError, ValueError):
                typed = 0
            return self._effective_delay(part["train"], typed)[0]
        return effective_bars(self.occupations, delay_of, self._devoiement_now())

    @staticmethod
    def _unit_route(unit):
        """« SEDAN → EPERNAY », « de SEDAN » ou « vers EPERNAY »."""
        origin = next((b.get("origin") for b in unit["bars"] if b.get("arrival_part") and b.get("origin")), "")
        destination = next((b.get("destination") for b in unit["bars"]
                            if b.get("departure_part") and b.get("destination")), "")
        if origin and destination:
            return f"{origin} → {destination}"
        if origin:
            return f"de {origin}"
        if destination:
            return f"vers {destination}"
        return next((b.get("placement_text") for b in unit["bars"] if b.get("placement_text")), "")

    def _refresh_devoiement(self):
        """Recalcule l'onglet Dévoiement : voies occupées, trains à venir, et
        proposition périmée si les voies, retards ou annulations ont changé."""
        if not hasattr(self, "devoiement_problems_tree"):
            return
        bars = self._devoiement_bars() if self.occupations else []
        problems = track_problems(bars)
        units = devoiement_units(bars)
        in_problem = {b["key"] for p in problems for b in (p["later"], p["earlier"])}

        tree = self.devoiement_problems_tree
        view = tree.yview()[0]
        tree.delete(*tree.get_children())
        self.devoiement_problem_items = {}
        for i, p in enumerate(problems):
            iid = f"p{i}"
            tree.insert("", "end", iid=iid, values=(clock_text(p["time"]), p["track"], problem_text(p)), tags=("probleme",))
            self.devoiement_problem_items[iid] = p["later"]["key"]
        if not problems:
            empty = "Aucune voie occupée à venir" if self.occupations else "Chargez un programme Excel pour afficher les voies occupées."
            tree.insert("", "end", values=("", "", empty), tags=("vide",))
        tree.yview_moveto(view)
        count = len(problems)
        self.devoiement_count.configure(text=_plural(count, "voie occupée", "voies occupées") if count else "",
                                        fg=C_DANGER_TEXT)

        tree = self.devoiement_units_tree
        view = tree.yview()[0]
        tree.delete(*tree.get_children())
        self.devoiement_unit_items = {}
        shown = [u for u in units if not all(b.get("passed") for b in u["bars"])
                 and not all(b.get("cancelled") for b in u["bars"])]
        for i, u in enumerate(shown):
            iid = f"u{i}"
            changed = any(b.get("track_changed") for b in u["bars"])
            if any(b["key"] in in_problem for b in u["bars"]):
                tag = "probleme"
            elif u["frozen"]:
                tag = "quai"
            else:
                tag = "normal_alt" if i % 2 else "normal"
            tree.insert("", "end", iid=iid, tags=(tag,), values=(
                clock_text(u["real_start"]) + ("  à quai" if u["frozen"] else ""), u["train"],
                u["track"] + (" ⇄" if changed else ""), f"+{u['delay']} min" if u["delay"] else "à l’heure",
                self._unit_route(u)))
            self.devoiement_unit_items[iid] = u["id"]
        tree.yview_moveto(view)
        if not self.occupations:
            self.devoiement_status.set("Chargez un programme Excel pour rechercher les voies occupées.")
        else:
            clock = "" if self._devoiement_now() is None else f"Heures réelles actualisées à {datetime.now():%H:%M:%S}"
            self.devoiement_status.set(" · ".join(t for t in (clock or "Programme d’un autre jour : aucun train n’est à quai",
                                                               self.devoiement_note) if t))

        proposal = self.devoiement_proposal
        if proposal is not None:
            frozen = {u["id"] for u in units if u["frozen"]}
            if devoiement_signature(bars) != proposal["signature"] or \
                    any(c["unit"]["id"] in frozen for c in proposal["changes"]):
                self.devoiement_proposal = None
                self.devoiement_text.configure(text="Les données ont changé : cliquez à nouveau sur Proposer", fg=C_WARN_TEXT)
                self.devoiement_lines.pack_forget()
                self.devoiement_apply.configure(state="disabled")

    def _propose_devoiement(self):
        if not self.occupations:
            return
        self._refresh_devoiement()
        proposal = propose_devoiement(self._devoiement_bars(), self._devoiement_gap())
        self.devoiement_proposal = proposal
        if proposal["remaining"]:
            color = C_DANGER_TEXT
        else:
            color = C_OK if proposal["changes"] else C_TEXT
        self.devoiement_text.configure(text=proposal["text"], fg=color)
        details = []
        if proposal["remaining"]:
            details = [f"• {line}" for line in proposal["lines"]]
            details += [f"• Reste : {problem_text(p)}" for g in proposal["groups"] for p in g["remaining"]]
        self.devoiement_lines.configure(text="\n".join(details))
        if details:
            self.devoiement_lines.pack(fill="x", pady=px((6, 0)))
        else:
            self.devoiement_lines.pack_forget()
        self.devoiement_apply.configure(state="normal" if proposal["changes"] else "disabled")
        self.devoiement_note = f"proposition calculée à {datetime.now():%H:%M:%S}"
        self._refresh_devoiement()

    def _apply_devoiement_proposal(self):
        proposal = self.devoiement_proposal
        self._refresh_devoiement()  # périmée entre-temps ? (le texte le dit alors)
        if proposal is None or self.devoiement_proposal is not proposal or not proposal["changes"]:
            return
        self._apply_devoiement_changes(proposal["changes"])

    def _apply_devoiement_changes(self, changes, delay=None):
        """Écrit les voies (et le retard de la fiche, (clé, minutes)) dans les
        saisies du jour, partagées avec les onglets Départs et Voies."""
        apply_devoiement(self.track_changes, changes)
        notes = [f"{c['unit']['train']} voie {c['to']}" for c in changes]
        if delay:
            key, minutes = delay
            for k in self.departure_twins.get(key, [key]):
                if minutes:
                    self.manual_delays[k] = minutes
                else:
                    self.manual_delays.pop(k, None)
        if notes:
            message = "Dévoiement appliqué : " + " · ".join(notes)
        elif delay:
            message = f"Retard saisi : +{delay[1]} min" if delay[1] else "Retard saisi effacé"
        else:
            return
        self.devoiement_proposal = None
        self.devoiement_text.configure(text=message, fg=C_OK)
        self.devoiement_lines.pack_forget()
        self.devoiement_apply.configure(state="disabled")
        self.devoiement_note = message
        self._save_departure_settings()
        self._refresh_departures()
        self._tracks_changed(message)

    def _devoiement_click(self, event, tree, items):
        """Clic sur un problème (train qui arrive le plus tard) ou sur un train."""
        iid = tree.identify_row(event.y)
        if iid not in items:
            return
        if tree is self.devoiement_problems_tree:
            later_key = items[iid]
            unit = next((u for u in devoiement_units(self._devoiement_bars())
                         if any(b["key"] == later_key for b in u["bars"])), None)
            if unit:
                self._open_devoiement_sheet(unit["id"])
        else:
            self._open_devoiement_sheet(items[iid])

    def _open_devoiement_sheet(self, unit_id):
        """Fiche d'un train : essayer une voie ou un retard, voir l'effet, appliquer."""
        unit = next((u for u in devoiement_units(self._devoiement_bars()) if u["id"] == unit_id), None)
        if unit is None:
            return
        part = next((b["arrival_part"] for b in unit["bars"] if b.get("arrival_part")), None) or \
            next((b["departure_part"] for b in unit["bars"] if b.get("departure_part")), None)
        key = part["key"] if part else None
        try:
            typed = int(self.manual_delays.get(key, 0) or 0) if key else 0
        except (TypeError, ValueError):
            typed = 0
        current, planned = unit["track"], unit["planned_track"]
        chosen = tk.StringVar(value=current)

        dlg = tk.Toplevel(self)
        dlg.title(f"Dévoiement · train {unit['train']}")
        dlg.configure(bg=C_CARD)
        dlg.resizable(False, False)
        dlg.transient(self)
        dlg.grab_set()
        body = tk.Frame(dlg, bg=C_CARD, padx=px(20), pady=px(16))
        body.pack(fill="both", expand=True)
        tk.Label(body, text=f"Train {unit['train']} · voie {current} (programme : {planned})", bg=C_CARD, fg=C_NAVY,
                 font=(UI_FONT_SEMI, 13)).pack(anchor="w")
        route = self._unit_route(unit)
        tk.Label(body, text=f"{clock_text(unit['real_start'])} – {clock_text(unit['real_end'])} (heures réelles)"
                 + (f" · {route}" if route else ""), bg=C_CARD, fg=C_MUTED, font=(UI_FONT, 9)).pack(anchor="w", pady=px((2, 12)))

        row = tk.Frame(body, bg=C_CARD)
        row.pack(fill="x", pady=px((0, 12)))
        tk.Label(row, text="Retard (minutes)", bg=C_CARD, fg=C_LABEL, font=(UI_FONT, 10)).pack(side="left")
        delay_var = tk.StringVar(value=str(typed))
        entry = ttk.Entry(row, textvariable=delay_var, width=6, justify="center")
        entry.pack(side="left", padx=px((10, 10)))
        retained = tk.Label(row, text="", bg=C_CARD, fg=C_MUTED, font=(UI_FONT, 9))
        retained.pack(side="left")
        if key is None:
            entry.configure(state="disabled")

        tk.Label(body, text="VOIE", bg=C_CARD, fg=C_MUTED, font=(UI_FONT, 8, "bold")).pack(anchor="w")
        buttons = tk.Frame(body, bg=C_CARD)
        buttons.pack(fill="x", pady=px((4, 6)))
        track_buttons = {}
        for track in CHOOSABLE_TRACKS:
            b = ttk.Button(buttons, text=track, width=3, command=lambda t=track: choose(t))
            b.pack(side="left", padx=px((0, 4)))
            track_buttons[track] = b
        program = ttk.Button(buttons, text=f"Programme (voie {planned})", style="CardGhost.TButton",
                             command=lambda: choose(planned))
        program.pack(side="left", padx=px((8, 0)))
        if unit["frozen"]:
            for b in (*track_buttons.values(), program):
                b.configure(state="disabled")
            tk.Label(body, text="Train à quai : voie non modifiable", bg=C_CARD, fg=C_WARN_TEXT,
                     font=(UI_FONT_SEMI, 10)).pack(anchor="w", pady=px((0, 4)))
        effect = tk.Label(body, text="", bg=C_CARD, fg=C_TEXT, font=(UI_FONT_SEMI, 10), anchor="w", justify="left",
                          wraplength=px(520))
        effect.pack(fill="x", pady=px((6, 0)))

        def trial_delay():
            try:
                minutes = int(delay_var.get().strip() or 0)
            except ValueError:
                return None
            return minutes if minutes >= 0 else None

        def update(*_args):
            for track, b in track_buttons.items():
                b.configure(style="Primary.TButton" if track == chosen.get() else "Secondary.TButton")
            minutes = trial_delay()
            if minutes is None:
                effect.configure(text="Le retard doit être un nombre entier positif.", fg=C_DANGER_TEXT)
                return
            bars = self._devoiement_bars({key: minutes} if key else None)
            unit_now = next((u for u in devoiement_units(bars) if u["id"] == unit_id), unit)
            retained.configure(text=f"retard retenu : +{unit_now['delay']} min" if unit_now["delay"] else "retard retenu : aucun")
            track = chosen.get()
            if track == current:
                keys = {b["key"] for b in unit_now["bars"]}
                count = sum(1 for p in track_problems(bars) if p["later"]["key"] in keys or p["earlier"]["key"] in keys)
                text = f"Voie {track} (actuelle) : " + (_plural(count, "voie occupée", "voies occupées") if count
                                                         else "aucune voie occupée")
                effect.configure(text=text, fg=C_DANGER_TEXT if count else C_OK)
                return
            result = devoiement_effect(bars, unit_id, track, self._devoiement_gap())
            created = result["new_problems"] or result["new_convergences"]
            effect.configure(text=result["text"], fg=C_DANGER_TEXT if created else C_OK)

        def choose(track):
            chosen.set(track)
            update()

        def apply():
            minutes = trial_delay()
            if minutes is None:
                messagebox.showerror("Valeur invalide", "Le retard doit être un nombre entier positif.", parent=dlg)
                return
            changes = [] if chosen.get() == current else [{"unit": unit, "from": current, "to": chosen.get()}]
            delay = (key, minutes) if key and minutes != typed else None
            dlg.destroy()
            self._apply_devoiement_changes(changes, delay)

        delay_var.trace_add("write", update)
        actions = tk.Frame(dlg, bg=C_CARD, padx=px(20), pady=px(14))
        actions.pack(fill="x")
        ttk.Button(actions, text="Fermer", style="Secondary.TButton", command=dlg.destroy).pack(side="right", padx=px((8, 0)))
        ttk.Button(actions, text="Appliquer", style="Primary.TButton", command=apply).pack(side="right")
        update()
        return dlg

    def _open_user_manual(self):
        dlg = tk.Toplevel(self)
        dlg.title("Mode d’emploi — Logi Reims")
        self._set_size(dlg, 780, 660, 620, 480)
        dlg.configure(bg=C_BG)
        dlg.transient(self)

        header = ttk.Frame(dlg, style="Main.TFrame", padding=px((20, 16, 20, 10)))
        header.pack(fill="x")
        ttk.Label(header, text="Mode d’emploi", style="BgSection.TLabel", font=(UI_FONT_SEMI, 17)).pack(anchor="w")
        ttk.Label(header, text="Départs en direct, alertes, convergences, occupation des voies et dévoiement", style="BgMuted.TLabel").pack(anchor="w", pady=px((4, 0)))

        frame = ttk.Frame(dlg, padding=px((20, 0, 20, 12)))
        frame.pack(fill="both", expand=True)
        manual = tk.Text(frame, wrap="word", font=(UI_FONT, 10), bg="white", fg=C_TEXT, relief="flat", padx=px(18), pady=px(14), spacing3=px(4))
        scroll = ttk.Scrollbar(frame, orient="vertical", command=manual.yview)
        manual.configure(yscrollcommand=scroll.set)
        manual.pack(side="left", fill="both", expand=True)
        scroll.pack(side="right", fill="y")
        manual.tag_configure("title", font=(UI_FONT_SEMI, 12), foreground=C_NAVY, spacing1=px(10), spacing3=px(4))
        manual.tag_configure("body", font=(UI_FONT, 10), foreground=C_TEXT, lmargin1=px(4), lmargin2=px(4), spacing3=px(5))

        sections = [
            ("1. Charger le programme", "Cliquez sur « Ouvrir le programme Excel » et choisissez le classeur du jour. Le même fichier alimente les onglets Départs en direct, Convergences et Occupation des voies. Le programme de départs est relu automatiquement toutes les 10 secondes."),
            ("2. Départs en direct", "Choisissez « Toutes les zones », « Zone 1 » ou « Zone 2 ». Le suivi SNCF Live est actualisé environ toutes les 30 secondes lorsque le réseau et le service sont accessibles. Double-cliquez sur un train, ou faites un clic droit, pour saisir un retard, modifier la voie ou annuler/rétablir le train. Ces saisies sont gardées pour la journée du programme, puis effacées automatiquement à l’ouverture du programme d’un autre jour."),
            ("3. Convergences", "La liste signale les paires qui correspondent à la matrice A–G, aux sens pair/impair et aux destinations de zones opposées. L’écart maximal arrivée/départ se règle en haut de la fenêtre (5 minutes par défaut). Les alertes sont prévues cinq minutes avant l’arrivée planifiée. Les voies modifiées (onglets Départs, Voies et Dévoiement) et les trains annulés sont pris en compte ; les heures restent celles du programme. Une voie modifiée est marquée « ⇄ »."),
            ("4. Occupation des voies", "L’onglet « Occupation des voies » dessine une ligne par voie (A à G, plus les autres voies du programme) avec l’heure en abscisse. Chaque train qui a une arrivée et un départ au programme occupe sa voie de l’une à l’autre (barre bleue) : c’est la durée d’occupation théorique. Un train qui n’a qu’une arrivée (terminus) ou qu’un départ (origine Reims) est repéré par un trait à son heure, sans durée. Si le programme a les colonnes « Evo Voie » et « Réutilisation », le matériel est suivi : une arrivée SP et le départ EP du même matériel forment une seule barre (ex. « 839608 → 839256 », de l’arrivée au départ) ; une mise en place depuis un garage (« de GRIL », « de 27B »…) occupe la voie depuis l’heure de la manœuvre (« de GRIL ▸ 839855 ») ; une arrivée qui part au garage occupe la voie jusqu’à l’heure écrite, sinon 10 minutes (estimation, contour en pointillés) ; la tête (T PASS) et la queue (Q SP) d’un même train ne déclenchent pas d’alerte entre elles ; un train formé de deux rames (deux lignes de départ, « du 839762 » et « du 839671 ») compte pour un seul train, et changer sa voie déplace ses deux rames ; une voie notée « FOQP » annonce un raccordement prévu sur la voie F occupée : pas d’alerte avec le train à quai, le détail indique « raccordement prévu (OQP) » ; le matériel et la colonne Divers sont rappelés dans le détail ; les voies hors A à G (ex. V) sont ajoutées en bas du tableau. Une barre ou un repère en rouge signale deux trains prévus sur la même voie en même temps. Survolez ou cliquez un train pour lire son détail sous le graphique. Boutons « − » et « + » (ou Ctrl + molette) pour zoomer, « Maintenant » pour revenir à l’heure actuelle (trait bleu nuit, heure en jaune). Changement de voie ou suppression : faites un clic droit (ou un double-clic) sur un train, puis « Déplacer sur la voie » (A à G ou V), « Revenir à la voie du programme » ou « Annuler le train ». Le changement vaut pour tout le train (arrivée et départ) : le train est redessiné sur sa nouvelle voie, marqué « ⇄ », et les chevauchements sont recalculés. Un train annulé reste visible, barré et en gris, mais libère la voie. Ces saisies sont les mêmes que dans l’onglet Départs en direct (une voie modifiée ou un train annulé là-bas apparaît ici, et inversement) et s’effacent au changement de jour. Les retards ne sont pas pris en compte : c’est le programme théorique. Une voie sur deux est sur fond gris et la lettre de la voie est rappelée à chaque heure pleine : on garde sa voie des yeux jusqu’au bout de la frise."),
            ("5. Dévoiement", f"L’onglet « Dévoiement » liste les voies qui seront occupées par deux trains en même temps, retards compris (le plus grand entre SNCF Live, {SRC_NAME} et votre saisie) : un train en retard qui bloque le suivant, ou qui arrive sur une voie déjà prise. « Proposer » cherche les changements de voie qui règlent ces problèmes en déplaçant le moins de trains possible (trois au plus par groupe de problèmes), sans créer d’autre voie occupée ni de convergence, en évitant la voie V et en préférant déplacer les trains en retard ; un train déjà à quai n’est jamais déplacé. Un clic sur un train ou un problème ouvre sa fiche : essayez une voie ou un retard, la ligne du bas dit ce que cela règle ou crée (en rouge si une voie occupée ou une convergence est créée). Rien n’est changé avant « Appliquer » : la voie est alors modifiée comme dans les onglets Départs et Voies (marquée « ⇄ »), et la proposition devient périmée si les retards ou les voies changent entre-temps."),
            ("6. Alarmes et acquittement", "Les alertes Départ sont placées en haut de chaque écran détecté, les alertes Voie V (itinéraire à ouvrir à la main, 5 minutes avant chaque arrivée prévue sur la voie V, voie saisie à la main comprise) au milieu, les alertes Convergence en bas, avec des couleurs et titres différents. Chaque écran dispose de son bouton d’acquittement. Acquitter une catégorie ferme ses copies sur les écrans sans fermer une alerte de l’autre catégorie. La touche d’acquittement et le son se règlent dans Options. Même si vous travaillez dans une autre application, la touche Espace (ou la touche d’acquittement choisie) acquitte toutes les alarmes affichées : pendant l’alarme, ces touches sont réservées à Logi Reims, puis rendues dès l’acquittement. Option « Acquitter avec Espace même hors de la fenêtre » dans le menu Options."),
            ("7. Destinations et colonnes Excel", "Ouvrez « Options > Destinations et colonnes Excel… » ou utilisez le bouton « Destinations & colonnes ». Les destinations par zone sont modifiables. Les colonnes servent de secours si le format du classeur change et que les en-têtes ne sont plus reconnus."),
            ("8. SNCF Live et SSO", "« Se connecter à SNCF Live » ouvre le site dans le navigateur par défaut. Une session SSO ouverte dans le navigateur ne donne pas automatiquement au logiciel l’autorisation d’interroger le service. Si le statut indique que SNCF Live est inaccessible, le réseau du poste peut bloquer la connexion ou nécessiter une autorisation informatique."),
            (f"9. {SRC_NAME} : retards automatiques", f"Logi Reims interroge {SRC_SITE} environ toutes les 60 secondes pour la gare de Reims (code UIC modifiable dans Options). Les retards publiés (minutes, et cause quand la source la donne) sont appliqués automatiquement à la liste des départs : le retard retenu est le plus grand entre SNCF Live, {SRC_NAME} et votre saisie manuelle ; la colonne « Origine du retard » indique sa provenance. L’option « Retards automatiques {SRC_NAME} » (menu Options ou onglet Comparaison) permet de couper cette source. Dans l’onglet Comparaison, les trains déjà passés (heure + retard dépassée, ou arrivée signalée) sont retirés automatiquement. Sur un poste d’entreprise, si l’accès direct échoue, le logiciel passe par Windows (proxy de l’entreprise, certificats Windows). En cas d’échec, la ligne d’état de l’onglet Comparaison indique la cause : certificat refusé, proxy (HTTP 407), site filtré (HTTP 403, page de blocage) ou absence d’accès Internet."),
            (f"10. Comparaison avec {SRC_NAME}", f"L’onglet « Comparaison {SRC_NAME} » met côte à côte chaque train du programme Excel et le même train sur {SRC_NAME} : heure, voie, terminus ou origine, retard. Le constat signale « Concordant », « Horaire différent », « Voie différente », « Absent de {SRC_NAME} » ou « Absent du programme Excel ». Seules les prochaines heures publiées par {SRC_NAME} sont comparées. Le filtre « Écarts et retards uniquement » masque les trains concordants."),
            (f"11. Carte {SRC_NAME}", f"Le bouton « Carte {SRC_NAME} » (ou F6) ouvre la page de la gare (un double-clic dans la comparaison aussi) dans une fenêtre dédiée si le composant pywebview est présent, sinon dans le navigateur. Les données {SRC_NAME} sont publiques et indicatives : en cas de doute, la source officielle fait foi."),
            ("12. Limites de l’analyse convergence", "L’alerte est indicative et fondée sur le planning Excel. L’application ne lit ni les itinéraires formés, ni les indications LITAG, ni l’occupation des zones du PAI. Vérifiez toujours l’IHM et la consigne ferroviaire en vigueur. Le logiciel ne commande aucun itinéraire et ne remplace pas les enclenchements ni les procédures de sécurité."),
            ("13. Mises à jour", f"Au démarrage, Logi Reims regarde sur GitHub si une version plus récente est publiée (option « Vérifier les mises à jour au démarrage » du menu Options). Si c’est le cas, une fenêtre propose de la télécharger : fermez Logi Reims, remplacez l’ancien fichier EXE par le nouveau et relancez-le ; vos réglages sont conservés. Menu Aide › « Rechercher une mise à jour… » pour vérifier à tout moment. Version installée : {APP_VERSION}. Sur un poste d’entreprise, la vérification peut être bloquée par le réseau : rien ne s’affiche alors au démarrage."),
        ]
        for title, body in sections:
            manual.insert("end", title + "\n", "title")
            manual.insert("end", body + "\n\n", "body")
        manual.configure(state="disabled")

        actions = ttk.Frame(dlg, style="Main.TFrame", padding=px((20, 0, 20, 16)))
        actions.pack(fill="x")
        ttk.Button(actions, text="Fermer", style="Primary.TButton", command=dlg.destroy).pack(side="right")

    def _open_sncf_live_sso(self):
        """Open SNCF Live in the default browser so the company SSO can run there."""
        url = "https://live.sncf.fr/iv/plan-transport/gare/02905"
        try:
            webbrowser.open(url, new=2)
            messagebox.showinfo(
                "Connexion SNCF Live",
                "SNCF Live a été ouvert dans votre navigateur.\n\n"
                "Si votre session SSO est active, le site devrait s’ouvrir automatiquement.\n\n"
                "Important : cette connexion navigateur ne transmet pas, à elle seule, "
                "l’autorisation à l’API utilisée par Logi Reims. L’intégration complète "
                "nécessite un mécanisme SSO/API autorisé par SNCF."
            )
        except Exception as exc:
            messagebox.showerror("Ouverture impossible", f"Impossible d’ouvrir SNCF Live : {exc}")

    def _build_departures_tab(self, content):
        bar = ttk.Frame(content, style="Main.TFrame", padding=px((0, 0, 0, 2)))
        bar.pack(fill="x", pady=px((0, 10)))
        ttk.Label(bar, text="Destinations", style="BgField.TLabel").pack(side="left")
        zone = ttk.Combobox(bar, textvariable=self.departure_zone, values=("Toutes les zones", "Zone 1", "Zone 2"), state="readonly", width=19)
        zone.pack(side="left", padx=px((8, 18)))
        zone.bind("<<ComboboxSelected>>", lambda _e: self._refresh_departures())
        ttk.Button(bar, text="↻  Actualiser maintenant", style="Ghost.TButton", command=self._refresh_departures).pack(side="left")
        ttk.Button(bar, text="🔐  Se connecter à SNCF Live", style="Ghost.TButton", command=self._open_sncf_live_sso).pack(side="left", padx=px(8))
        ttk.Button(bar, text="ℹ  Source SNCF Live", style="Ghost.TButton", command=lambda: messagebox.showinfo("SNCF Live", "Source : live.sncf.fr · Gare de Reims (02905)\nSynchronisation automatique toutes les 30 secondes.\n\nLa connexion SSO dans Chrome ne donne pas automatiquement accès à l’API interne depuis Logi Reims.")).pack(side="left", padx=px(8))
        ttk.Button(bar, text="⚙  Destinations & colonnes", style="Ghost.TButton", command=self._open_data_settings).pack(side="left", padx=px(8))
        ttk.Button(bar, text="🧪  Tester l’alerte", style="Ghost.TButton", command=self._test_departure_alert).pack(side="left", padx=px(8))
        self._status_line(bar, self.api_status)
        stats = ttk.Frame(content, style="Card.TFrame")
        stats.pack(fill="x", pady=px((0, 12)))
        for column in range(4):
            stats.columnconfigure(column, weight=1, uniform="dep_stats")
        self._stat_card(stats, 0, "Départs à surveiller", self.departure_count, C_TEXT, last=3)
        self._stat_card(stats, 1, "Trains en retard", self.stat_delayed, C_DANGER, last=3)
        self._stat_card(stats, 2, "Retard maximal", self.stat_max_delay, C_WARN, last=3)
        self._stat_card(stats, 3, f"Écarts avec {SRC_NAME}", self.stat_gaps, C_TEXT, last=3)
        card = ttk.Frame(content, style="Card.TFrame", padding=px((14, 12, 14, 10)))
        card.pack(fill="both", expand=True)
        head = ttk.Frame(card, style="Plain.TFrame")
        head.pack(fill="x", pady=px((0, 9)))
        ttk.Label(head, text="Prochains départs", style="Section.TLabel").pack(side="left")
        ttk.Label(head, text=f"Retards SNCF Live / {SRC_NAME} appliqués automatiquement · double-clic ou clic droit pour un retard manuel, la voie ou une annulation", style="Muted.TLabel").pack(side="right")
        wrap = ttk.Frame(card, style="Plain.TFrame")
        wrap.pack(fill="both", expand=True)
        cols = ("heure", "prevu", "retard", "train", "voie", "destination", "statut", "source")
        self.departure_tree = ttk.Treeview(wrap, columns=cols, show="headings", selectmode="browse")
        for col, label, width in (("heure", "Départ estimé", 115), ("prevu", "Prévu", 80), ("retard", "Retard", 90), ("train", "Train", 95), ("voie", "Voie", 70), ("destination", "Terminus", 220), ("statut", "État", 150), ("source", "Origine du retard", 260)):
            self.departure_tree.heading(col, text=label.upper())
            self.departure_tree.column(col, width=px(width), anchor="w" if col in ("destination", "source") else "center", stretch=col in ("destination", "statut", "source"))
        self.departure_tree.tag_configure("URGENT", background=C_DANGER_ROW, foreground=C_DANGER_TEXT)
        self.departure_tree.tag_configure("APPROCHE", background=C_WARN_ROW, foreground=C_WARN_ROW_TEXT)
        self.departure_tree.tag_configure("RETARD", background="#FFFFFF", foreground=C_WARN_ROW_TEXT)
        self.departure_tree.tag_configure("NORMAL", background="#FFFFFF", foreground=C_TEXT)
        self.departure_tree.tag_configure("NORMAL_ALT", background="#FAFBFC", foreground=C_TEXT)
        self.departure_tree.tag_configure("ANNULE", background=C_CANCEL_ROW, foreground=C_CANCEL_TEXT)
        scroll = ttk.Scrollbar(wrap, orient="vertical", command=self.departure_tree.yview)
        self.departure_tree.configure(yscrollcommand=scroll.set)
        self.departure_tree.pack(side="left", fill="both", expand=True)
        scroll.pack(side="right", fill="y")
        self.departure_tree.bind("<Double-1>", lambda _e: self._edit_departure())
        self.departure_tree.bind("<Button-3>", self._departure_context)
        menu = tk.Menu(self, tearoff=0)
        menu.add_command(label="⏱️ Retard / voie", command=self._edit_departure)
        menu.add_command(label="🚫 Annuler / rétablir le train", command=self._toggle_cancelled)
        self.departure_menu = menu
        menu.add_command(label=f"🗺 Voir la gare sur {SRC_NAME}", command=self._open_tchoo_map)
        footer = ttk.Frame(content, style="Main.TFrame", padding=px((2, 10, 2, 0)))
        footer.pack(fill="x", side="bottom", before=card)  # toujours visible, même fenêtre réduite
        ttk.Label(footer, textvariable=self.departure_status, style="BgMuted.TLabel").pack(side="left", fill="x", expand=True)
        ttk.Label(footer, text=f"SNCF Live ~30 s · {SRC_NAME} ~60 s · selon disponibilité du réseau", style="BgMuted.TLabel").pack(side="right")

    def _status_line(self, bar, variable):
        """Ligne d'état sous les boutons d'une barre : message complet, renvoyé à la ligne si besoin."""
        label = ttk.Label(bar, textvariable=variable, style="BgMuted.TLabel", anchor="w", justify="left")
        label.pack(side="bottom", fill="x", pady=px((8, 0)), before=bar.winfo_children()[0])
        label.bind("<Configure>", lambda event: label.configure(wraplength=max(px(200), event.width - px(4))))
        return label

    # -- Onglet « Comparaison Carto Tchoo » ---------------------------------
    def _build_compare_tab(self, content):
        bar = ttk.Frame(content, style="Main.TFrame", padding=px((0, 0, 0, 2)))
        bar.pack(fill="x", pady=px((0, 10)))
        ttk.Label(bar, text="Afficher", style="BgField.TLabel").pack(side="left")
        flt = ttk.Combobox(bar, textvariable=self.compare_filter, values=("Tous les trains", "Écarts et retards uniquement", "Départs", "Arrivées"), state="readonly", width=28)
        flt.pack(side="left", padx=px((8, 18)))
        flt.bind("<<ComboboxSelected>>", lambda _e: self._render_comparison())
        ttk.Button(bar, text=f"↻  Actualiser {SRC_NAME}", style="Ghost.TButton", command=self._request_tchoo).pack(side="left")
        ttk.Button(bar, text="🗺  Ouvrir la carte", style="Ghost.TButton", command=self._open_tchoo_map).pack(side="left", padx=px(8))
        ttk.Checkbutton(bar, text="Appliquer les retards automatiquement", variable=self.tchoo_enabled, command=self._toggle_tchoo, style="Bg.TCheckbutton").pack(side="left", padx=px(8))
        self._status_line(bar, self.tchoo_status)

        stats = ttk.Frame(content, style="Card.TFrame")
        stats.pack(fill="x", pady=px((0, 12)))
        for column in range(4):
            stats.columnconfigure(column, weight=1, uniform="cmp_stats")
        self._stat_card(stats, 0, "Trains concordants", self.stat_cmp_ok, C_OK, last=3)
        self._stat_card(stats, 1, "Écarts à vérifier", self.stat_cmp_warn, C_WARN, last=3)
        self._stat_card(stats, 2, "Alertes (voie / retard ≥ 5 min)", self.stat_cmp_alert, C_DANGER, last=3)
        self._stat_card(stats, 3, f"Trains en retard ({SRC_NAME})", self.stat_cmp_delay, C_TEXT, last=3)

        card = ttk.Frame(content, style="Card.TFrame", padding=px((14, 12, 14, 10)))
        card.pack(fill="both", expand=True)
        head = ttk.Frame(card, style="Plain.TFrame")
        head.pack(fill="x", pady=px((0, 9)))
        ttk.Label(head, text=f"Programme Excel ↔ {SRC_NAME}", style="Section.TLabel").pack(side="left")
        ttk.Label(head, text=f"Gauche : programme du jour · droite : données publiées sur {SRC_SITE} · double-clic : ouvrir la carte", style="Muted.TLabel").pack(side="right")
        wrap = ttk.Frame(card, style="Plain.TFrame")
        wrap.pack(fill="both", expand=True)
        cols = ("sens", "train", "p_heure", "p_voie", "p_lieu", "c_heure", "c_voie", "c_lieu", "retard", "constat")
        self.compare_tree = ttk.Treeview(wrap, columns=cols, show="tree headings", selectmode="browse")
        self.compare_tree.column("#0", width=0, stretch=False)
        for col, label, width in (
            ("sens", "Sens", 80), ("train", "Train", 85),
            ("p_heure", "Prog. heure", 104), ("p_voie", "Prog. voie", 90), ("p_lieu", "Prog. terminus / origine", 190),
            ("c_heure", f"{SRC_SHORT} heure", 104), ("c_voie", f"{SRC_SHORT} voie", 90), ("c_lieu", f"{SRC_SHORT} terminus / origine", 190),
            ("retard", "Retard", 75), ("constat", "Constat", 330),
        ):
            self.compare_tree.heading(col, text=label.upper())
            self.compare_tree.column(col, width=px(width), anchor="w" if col in ("p_lieu", "c_lieu", "constat") else "center", stretch=col in ("p_lieu", "c_lieu", "constat"))
        self.compare_tree.tag_configure("ok", background="#FFFFFF", foreground=C_TEXT)
        self.compare_tree.tag_configure("warn", background=C_WARN_ROW, foreground=C_WARN_ROW_TEXT)
        self.compare_tree.tag_configure("alert", background=C_DANGER_ROW, foreground=C_DANGER_TEXT)
        self.compare_tree.tag_configure("info", background="#FFFFFF", foreground=C_TEXT)
        scroll = ttk.Scrollbar(wrap, orient="vertical", command=self.compare_tree.yview)
        self.compare_tree.configure(yscrollcommand=scroll.set)
        self.compare_tree.pack(side="left", fill="both", expand=True)
        scroll.pack(side="right", fill="y")
        self.compare_tree.bind("<Double-1>", lambda _e: self._open_compare_selection())
        self.compare_empty = ttk.Label(wrap, text=f"En attente des données {SRC_NAME}…", style="Muted.TLabel", anchor="center")
        self.compare_empty.place(relx=0.5, rely=0.5, anchor="center")
        footer = ttk.Frame(content, style="Main.TFrame", padding=px((2, 10, 2, 0)))
        footer.pack(fill="x", side="bottom", before=card)  # toujours visible, même fenêtre réduite
        ttk.Label(footer, textvariable=self.compare_status, style="BgMuted.TLabel").pack(side="left", fill="x", expand=True)
        ttk.Label(footer, text=f"Source : {SRC_SITE} (données publiques, à titre indicatif)", style="BgMuted.TLabel").pack(side="right")

    def _load_departure_settings(self):
        try:
            self.departure_settings = json.loads(_settings_path().read_text(encoding="utf-8"))
        except Exception:
            self.departure_settings = {"delays": {}, "tracks": {}, "cancelled": []}
        self.manual_delays = self.departure_settings.get("delays", {})
        self.track_changes = self.departure_settings.get("tracks", {})
        self.cancelled = set(self.departure_settings.get("cancelled", []))
        self.departure_settings.setdefault("columns", {"col_train": "A", "col_departure": "D", "col_track": "F", "col_destination": "H", "first_row": 5, "col_arrival": "B", "col_origin": "G"})
        self.departure_settings.setdefault("destinations", {zone: list(values) for zone, values in DEPARTURE_DESTINATIONS.items()})
        for zone, defaults in DEPARTURE_DESTINATIONS.items():
            self.departure_settings["destinations"].setdefault(zone, list(defaults))
        self.destinations_by_zone = self.departure_settings["destinations"]

    def _open_sncf_settings(self):
        dlg = tk.Toplevel(self)
        dlg.title("Connexion à l’API SNCF")
        self._set_size(dlg, 560, 300)
        dlg.resizable(False, False)
        dlg.transient(self)
        dlg.grab_set()
        ttk.Label(dlg, text="Données temps réel SNCF", font=(UI_FONT_SEMI, 15), foreground=C_NAVY).pack(anchor="w", padx=px(22), pady=px((20, 8)))
        ttk.Label(dlg, text="La clé est chiffrée dans le profil Windows de cet utilisateur. Elle n’est pas intégrée au code source ni à l’EXE.", wraplength=px(500), justify="left").pack(anchor="w", padx=px(22), pady=px((0, 14)))
        form = ttk.Frame(dlg, padding=px((22, 4)))
        form.pack(fill="x")
        ttk.Label(form, text="Clé API SNCF").grid(row=0, column=0, sticky="w", pady=px((0, 6)))
        token_var = tk.StringVar()
        token_entry = ttk.Entry(form, textvariable=token_var, show="•", width=56)
        token_entry.grid(row=1, column=0, sticky="ew")
        form.columnconfigure(0, weight=1)
        status = tk.StringVar(value="Clé enregistrée" if self.sncf_token else "Aucune clé enregistrée")
        ttk.Label(dlg, textvariable=status, style="Muted.TLabel").pack(anchor="w", padx=px(22), pady=px((10, 0)))
        forget = tk.BooleanVar(value=False)
        ttk.Checkbutton(dlg, text="Supprimer la clé enregistrée", variable=forget).pack(anchor="w", padx=px(22), pady=px((10, 0)))
        def test_connection():
            token = token_var.get().strip() or self.sncf_token
            if not token:
                status.set("Saisis d’abord la clé API.")
                return
            status.set("Connexion à l’API SNCF…")
            def worker():
                _delays, _station, result, count = _live_delays(token, self.sncf_station_id)
                self.after(0, lambda: status.set(f"{result} · {count} départ(s) marqués temps réel" if result == "Données SNCF actualisées" else result))
            threading.Thread(target=worker, daemon=True).start()
        buttons = ttk.Frame(dlg, padding=px((22, 16)))
        buttons.pack(fill="x", side="bottom")
        ttk.Button(buttons, text="Tester la connexion", command=test_connection).pack(side="left")
        def save_token():
            new_token = token_var.get().strip()
            try:
                if forget.get():
                    _save_sncf_token("")
                    self.sncf_token = ""
                    self.live_delays = {}
                    self.api_status.set("Clé API supprimée")
                elif new_token:
                    _save_sncf_token(new_token)
                    self.sncf_token = new_token
                    self.api_status.set("Clé enregistrée · attente des données SNCF")
                self.departure_settings["sncf_station_id"] = self.sncf_station_id
                self._save_departure_settings()
            except Exception as exc:
                messagebox.showerror("Enregistrement impossible", f"La clé n’a pas pu être enregistrée de façon protégée. {exc}", parent=dlg)
                return
            dlg.destroy()
            if self.file_path and self.sncf_token:
                self._request_live_data()
        ttk.Button(buttons, text="Enregistrer", style="Primary.TButton", command=save_token).pack(side="right")
        ttk.Button(buttons, text="Fermer", command=dlg.destroy).pack(side="right", padx=px(8))

    def _save_departure_settings(self):
        try:
            self.departure_settings.update({"delays": self.manual_delays, "tracks": self.track_changes, "cancelled": sorted(self.cancelled), "destinations": self.destinations_by_zone, "sound": self.type_son.get(), "ack_key": self.var_touche.get(), "global_ack": self.global_ack_enabled.get(), "sound_file": self.sound_file, "check_updates": self.check_updates.get()})
            _settings_path().write_text(json.dumps(self.departure_settings, ensure_ascii=False, indent=2), encoding="utf-8")
        except OSError:
            self.departure_status.set("Impossible d’enregistrer les réglages dans le profil Windows.")

    def _open_data_settings(self):
        dlg = tk.Toplevel(self)
        dlg.title("Réglages du programme Excel")
        self._set_size(dlg, 610, 520, 580, 480)
        dlg.transient(self)
        dlg.grab_set()
        ttk.Label(dlg, text="Adapter Logi Reims à votre programme", font=(UI_FONT_SEMI, 15), foreground=C_NAVY).pack(anchor="w", padx=px(20), pady=px((18, 4)))
        ttk.Label(dlg, text="Les en-têtes reconnus sont détectés automatiquement. Ces colonnes servent de secours si leur nom ou leur emplacement change.", wraplength=px(560), justify="left").pack(anchor="w", padx=px(20), pady=px((0, 12)))
        tabs = ttk.Notebook(dlg)
        tabs.pack(fill="both", expand=True, padx=px(16), pady=px((0, 10)))
        dest_tab = ttk.Frame(tabs, padding=px(14))
        cols_tab = ttk.Frame(tabs, padding=px(14))
        tabs.add(dest_tab, text="Destinations par zone")
        tabs.add(cols_tab, text="Colonnes Excel")

        zone_var = tk.StringVar(value="Zone 1")
        dest_frame = ttk.Frame(dest_tab)
        dest_frame.pack(fill="both", expand=True)
        ttk.Label(dest_frame, text="Zone concernée").pack(anchor="w")
        zone_combo = ttk.Combobox(dest_frame, textvariable=zone_var, values=("Zone 1", "Zone 2"), state="readonly", width=20)
        zone_combo.pack(anchor="w", pady=px((4, 10)))
        list_frame = ttk.Frame(dest_frame)
        list_frame.pack(fill="both", expand=True)
        dest_list = tk.Listbox(list_frame, font=(UI_FONT, 10), activestyle="dotbox", selectmode="browse", height=10)
        dest_scroll = ttk.Scrollbar(list_frame, orient="vertical", command=dest_list.yview)
        dest_list.configure(yscrollcommand=dest_scroll.set)
        dest_list.pack(side="left", fill="both", expand=True)
        dest_scroll.pack(side="right", fill="y")
        new_frame = ttk.Frame(dest_frame)
        new_frame.pack(fill="x", pady=px((10, 0)))
        new_dest = tk.StringVar()
        ttk.Entry(new_frame, textvariable=new_dest).pack(side="left", fill="x", expand=True, padx=px((0, 8)))
        def refresh_destinations():
            dest_list.delete(0, tk.END)
            for item in sorted(self.destinations_by_zone.get(zone_var.get(), []), key=plain):
                dest_list.insert(tk.END, item)
        def add_destination():
            value = new_dest.get().strip()
            if value and not any(plain(value) == plain(item) for item in self.destinations_by_zone[zone_var.get()]):
                self.destinations_by_zone[zone_var.get()].append(value)
                new_dest.set("")
                refresh_destinations()
                self._save_departure_settings()
        def remove_destination():
            selected = dest_list.curselection()
            if selected:
                del self.destinations_by_zone[zone_var.get()][self.destinations_by_zone[zone_var.get()].index(dest_list.get(selected[0]))]
                refresh_destinations()
                self._save_departure_settings()
                self._refresh_departures()
        ttk.Button(new_frame, text="Ajouter", command=add_destination).pack(side="left")
        ttk.Button(dest_frame, text="Supprimer la destination sélectionnée", command=remove_destination).pack(anchor="e", pady=px((8, 0)))
        zone_combo.bind("<<ComboboxSelected>>", lambda _e: refresh_destinations())
        refresh_destinations()

        config = self.departure_settings["columns"]
        col_fields = [
            ("Numéro du train", "col_train"),
            ("Heure d’arrivée (convergences)", "col_arrival"),
            ("Heure de départ", "col_departure"),
            ("Voie", "col_track"),
            ("Origine du train à l’arrivée", "col_origin"),
            ("Terminus / destination", "col_destination"),
            ("Première ligne de données", "first_row"),
        ]
        col_vars = {}
        for i, (label, key) in enumerate(col_fields):
            ttk.Label(cols_tab, text=label).grid(row=i, column=0, sticky="w", pady=px(8), padx=px((0, 14)))
            value = str(config.get(key, "5" if key == "first_row" else "A"))
            var = tk.StringVar(value=value)
            ttk.Entry(cols_tab, textvariable=var, width=12, justify="center").grid(row=i, column=1, sticky="e", pady=px(8))
            col_vars[key] = var
        ttk.Label(cols_tab, text="Exemple : A, B, D… Les lignes d’en-tête reconnues passent avant cette configuration.", style="Muted.TLabel", wraplength=px(480), justify="left").grid(row=len(col_fields), column=0, columnspan=2, sticky="w", pady=px((14, 0)))

        def save_close():
            columns = dict(config)
            try:
                for key, var in col_vars.items():
                    value = var.get().strip().upper()
                    if key == "first_row":
                        row_number = int(value)
                        if row_number < 1:
                            raise ValueError("La première ligne doit être au moins 1.")
                        columns[key] = row_number
                    else:
                        _column_index(value)
                        columns[key] = value
            except ValueError as exc:
                messagebox.showerror("Réglage invalide", str(exc) or "Vérifiez les lettres de colonnes et le numéro de ligne.", parent=dlg)
                return
            self.departure_settings["columns"] = columns
            self._save_departure_settings()
            self.departure_alerted.clear()
            dlg.destroy()
            if self.file_path:
                self._reload_workbook()
        actions = ttk.Frame(dlg, padding=px((16, 0, 16, 14)))
        # En bas, placés avant les onglets : les boutons restent visibles même
        # si la police ou la mise à l'échelle de Windows agrandit le contenu.
        actions.pack(fill="x", side="bottom", before=tabs)
        ttk.Button(actions, text="Fermer", command=dlg.destroy).pack(side="right", padx=px((8, 0)))
        ttk.Button(actions, text="Enregistrer et actualiser", style="Primary.TButton", command=save_close).pack(side="right")
        dlg.update_idletasks()
        height = fit_dialog_height(dlg.winfo_reqheight(), dlg.winfo_screenheight(), px(520), px(80))
        dlg.geometry(f"{px(610)}x{height}")

    def _reload_workbook(self):
        try:
            skipped = self._load_schedule(self.file_path)
            self.convergence_error = None
        except Exception as exc:
            self.schedule_date, self.arrivals, self.departures, skipped = None, [], [], 0
            self.occupations, self.occupation_rows, self.programme_rows = [], [], []
            self.convergence_error = str(exc)
        self.alerted.clear()
        self._analyze(skipped)
        self._refresh_departures()
        self._render_tracks()
        self._refresh_devoiement()

    def _departure_context(self, event):
        row = self.departure_tree.identify_row(event.y)
        if row:
            self.departure_tree.selection_set(row)
            self.departure_menu.tk_popup(event.x_root, event.y_root)

    def _selected_departure(self):
        selected = self.departure_tree.selection()
        if not selected:
            messagebox.showinfo("Départs", "Sélectionnez d’abord un train dans la liste.", parent=self)
            return None
        return self.departure_tree.item(selected[0], "values")

    def _edit_departure(self):
        values = self._selected_departure()
        if not values:
            return
        key, train, dest, planned_track = self.departure_tree.selection()[0], values[3], values[5], values[4]
        dlg = tk.Toplevel(self)
        dlg.title(f"Options du train {train}")
        self._set_size(dlg, 390, 255)
        dlg.resizable(False, False)
        dlg.transient(self)
        dlg.grab_set()
        ttk.Label(dlg, text=f"Train {train} · {dest}\nVoie prévue : {planned_track}", font=(UI_FONT_SEMI, 12), foreground=C_NAVY, justify="center").pack(pady=px((18, 12)))
        form = ttk.Frame(dlg, padding=px(16))
        form.pack(fill="both", expand=True)
        ttk.Label(form, text="Retard manuel (minutes)").grid(row=0, column=0, sticky="w", pady=px(8))
        keys = self.departure_twins.get(key, [key])
        typed_delay, typed_track, _cancelled = departure_entries(keys, self.manual_delays, self.track_changes, self.cancelled)
        delay = tk.StringVar(value=str(typed_delay))
        ttk.Entry(form, textvariable=delay, width=10).grid(row=0, column=1, sticky="e")
        ttk.Label(form, text="Voie modifiée (facultatif)").grid(row=1, column=0, sticky="w", pady=px(8))
        track = tk.StringVar(value=typed_track)
        ttk.Entry(form, textvariable=track, width=10).grid(row=1, column=1, sticky="e")
        def save():
            try:
                mins = int(delay.get())
                if mins < 0:
                    raise ValueError
            except ValueError:
                messagebox.showerror("Valeur invalide", "Le retard doit être un nombre entier positif.", parent=dlg)
                return
            new_track = track.get().strip()
            for k in keys:
                if mins:
                    self.manual_delays[k] = mins
                else:
                    self.manual_delays.pop(k, None)
                if new_track:
                    self.track_changes[k] = new_track
                else:
                    self.track_changes.pop(k, None)
            self._save_departure_settings()
            dlg.destroy()
            self._refresh_departures()
            self._tracks_changed()
        buttons = ttk.Frame(dlg, padding=px(12))
        buttons.pack(fill="x")
        ttk.Button(buttons, text="Annuler", command=dlg.destroy).pack(side="right", padx=px(5))
        ttk.Button(buttons, text="Enregistrer", style="Primary.TButton", command=save).pack(side="right")

    def _toggle_cancelled(self):
        values = self._selected_departure()
        if not values:
            return
        key = self.departure_tree.selection()[0]
        keys = self.departure_twins.get(key, [key])
        if all(k in self.cancelled for k in keys):
            self.cancelled.difference_update(keys)
        else:
            self.cancelled.update(keys)
        self._save_departure_settings()
        self._refresh_departures()
        self._tracks_changed()

    def _test_departure_alert(self):
        self._show_alert("TEST D’ALERTE DÉPART", "Train 12345 · Voie B · Terminus Paris Est · départ dans 5 min", "departure")

    def _choose_sound_file(self):
        path = filedialog.askopenfilename(title="Choisir le son d’alarme", filetypes=[("Fichier audio WAV", "*.wav")], parent=self)
        if path:
            self.sound_file = path
            self.type_son.set("Fichier WAV personnalisé")
            self._save_departure_settings()

    def _show_alert(self, title, message, category="departure"):
        self._create_alarm_popup(title, message, category)

    def _close_alarm_popups(self, category=None):
        categories = list(self.alarmes_actives) if category is None else [category]
        for name in categories:
            group = self.alarmes_actives.pop(name, None)
            if not group:
                continue
            for popup, _header, _body in group["widgets"]:
                try:
                    if popup.winfo_exists():
                        popup.destroy()
                except tk.TclError:
                    pass
        self.popups_actives = [popup for group in self.alarmes_actives.values() for popup, _header, _body in group["widgets"]]
        if not self.alarmes_actives:
            self.global_ack.stop()
            if self.clignote_timer_id:
                try:
                    self.after_cancel(self.clignote_timer_id)
                except tk.TclError:
                    pass
                self.clignote_timer_id = None
            if winsound and self.type_son.get() == "Fichier WAV personnalisé":
                try:
                    winsound.PlaySound(None, winsound.SND_PURGE)
                except Exception:
                    pass

    def _play_alarm_sound(self):
        if not winsound:
            try:
                self.bell()
            except tk.TclError:
                pass
            return
        try:
            choice = self.type_son.get()
            if choice == "Fichier WAV personnalisé" and self.sound_file and Path(self.sound_file).exists():
                winsound.PlaySound(self.sound_file, winsound.SND_FILENAME | winsound.SND_ASYNC | winsound.SND_LOOP)
            elif choice == "Son système Windows":
                winsound.MessageBeep(winsound.MB_ICONEXCLAMATION)
            else:
                frequency = 1800 if choice == "Aigu (1800 Hz)" else 500 if choice == "Grave (500 Hz)" else 1000
                threading.Thread(target=winsound.Beep, args=(frequency, 220), daemon=True).start()
        except Exception:
            try:
                self.bell()
            except tk.TclError:
                pass

    def _create_alarm_popup(self, title, message, category="departure"):
        group = self.alarmes_actives.get(category)
        if group:
            if message not in group["messages"]:
                group["messages"].append(message)
                group["title"] = title
                label = f"⚠  {title}" if len(group["messages"]) == 1 else f"⚠  {title} · {len(group['messages'])} alertes à acquitter"
                body_text = "\n\n──────────────\n\n".join(group["messages"])
                for _popup, header, body in group["widgets"]:
                    header.configure(text=label)
                    body.configure(text=body_text)
            if self.type_son.get() == "Fichier WAV personnalisé":
                self._play_alarm_sound()
            return

        colors = ALARM_COLORS.get(category, ALARM_COLORS["departure"])
        group = {"title": title, "messages": [message], "widgets": [], "colors": colors}
        self.alarmes_actives[category] = group
        monitors = monitor_work_areas(self)
        key_label = {"Return": "ENTRÉE", "space": "ESPACE", "Escape": "ÉCHAP"}.get(self.var_touche.get(), self.var_touche.get().upper())
        for left, top, screen_width, screen_height in monitors:
            width, height, x, y = alarm_popup_geometry(category, left, top, screen_width, screen_height, UI_SCALE)
            body_size = 15 if height >= px(400) else 13
            geometry = f"{width}x{height}{x:+d}{y:+d}"
            popup = tk.Toplevel(self)
            popup.title(title)
            popup.geometry(geometry)
            popup.resizable(False, False)
            popup.configure(bg=colors[0])
            popup.attributes("-topmost", True)
            popup.protocol("WM_DELETE_WINDOW", lambda cat=category: self._close_alarm_popups(cat))
            header = tk.Label(popup, text=f"⚠  {title}", font=(UI_FONT_SEMI, 20), fg="white", bg=colors[0], pady=px(12))
            header.pack(fill="x")
            body = tk.Label(popup, text=message, font=(UI_FONT_SEMI, body_size), fg="white", bg=colors[0], wraplength=width - px(52), justify="center", padx=px(20), pady=px(12))
            acknowledge = tk.Button(popup, text=f"ACQUITTER L’ALARME  ·  {key_label}", font=(UI_FONT_SEMI, 12), fg=C_NAVY, bg="white", activebackground="#E5E7EB", relief="flat", padx=px(18), pady=px(9), command=lambda cat=category: self._close_alarm_popups(cat))
            # Bouton placé avant le message : il reste visible même si le texte est long.
            acknowledge.pack(side="bottom", pady=px((0, 14)))
            body.pack(fill="both", expand=True)
            for key in {f"<{self.var_touche.get()}>", "<Return>", "<space>", "<Escape>"}:
                popup.bind(key, lambda _event, cat=category: self._close_alarm_popups(cat))
            group["widgets"].append((popup, header, body))

        self.popups_actives = [popup for item in self.alarmes_actives.values() for popup, _header, _body in item["widgets"]]
        if self.global_ack_enabled.get():
            self.global_ack.start(global_ack_codes(self.var_touche.get()))
        if self.type_son.get() == "Fichier WAV personnalisé":
            self._play_alarm_sound()
        if not self.clignote_timer_id:
            self._blink_alarm_popups()

    def _blink_alarm_popups(self, index=0):
        active = False
        for group in self.alarmes_actives.values():
            color = group["colors"][index % 2]
            for popup, header, body in group["widgets"]:
                try:
                    if popup.winfo_exists():
                        active = True
                        popup.configure(bg=color)
                        header.configure(bg=color)
                        body.configure(bg=color)
                except tk.TclError:
                    pass
        if not active:
            self.clignote_timer_id = None
            return
        self._play_alarm_sound()
        self.clignote_timer_id = self.after(500, self._blink_alarm_popups, index + 1)

    def _refresh_departures(self):
        if not self.file_path:
            return
        try:
            source = _legacy_departures(self.file_path, self.departure_settings["columns"])
        except Exception as exc:
            self.departure_status.set(f"Classeur momentanément inaccessible : {exc}")
            self._set_pill(self.pill_excel, "error", "illisible")
            return
        self.departure_source = source
        self.departure_twins = departure_twins(source)
        self._set_pill(self.pill_excel, "ok", self.file_path.name if len(self.file_path.name) <= 28 else self.file_path.name[:25] + "…")
        selected_zone = self.departure_zone.get()
        wanted = self.destinations_by_zone.get(selected_zone) if selected_zone in self.destinations_by_zone else None
        now = datetime.now()
        if self.schedule_date and self.schedule_date != now.date():
            self.departure_rows = []
            for node in self.departure_tree.get_children():
                self.departure_tree.delete(node)
            self.departure_count.set("0")
            self.departure_status.set(
                f"Programme du {self.schedule_date:%d/%m/%Y} · aucun départ affiché : "
                f"seule la journée du {now:%d/%m/%Y} est surveillée."
            )
            return
        parsed = []
        for departure in shown_departures(source, wanted):
            key, train, dest, minutes, raw_track = (departure[k] for k in ("key", "train", "dest", "minutes", "track"))
            typed_delay, typed_track, cancelled = departure_entries(departure["keys"], self.manual_delays, self.track_changes, self.cancelled)
            hour = datetime.combine(now.date(), time()) + timedelta(minutes=minutes)
            # Retard retenu = le plus grand entre SNCF Live, Carto Tchoo et la saisie manuelle.
            delay, origin = self._effective_delay(train, typed_delay)
            estimated = hour + timedelta(minutes=delay)
            track = typed_track or str(raw_track or "—")
            if cancelled:
                tag, state = "ANNULE", "ANNULÉ"
            else:
                left = (estimated - now).total_seconds() / 60
                if left < 0:
                    continue
                tag = "URGENT" if left <= 5 else "APPROCHE" if left <= 15 else "RETARD" if delay else "NORMAL"
                state = f"Départ dans {int(left)} min"
                alert_key = f"{key}:{estimated.isoformat()}"
                if 0 <= left <= 5 and alert_key not in self.departure_alerted:
                    self.departure_alerted.add(alert_key)
                    delay_note = f"\nRetard +{delay} min · {origin}" if delay else ""
                    self._show_alert("DÉPART DANS 5 MINUTES", f"Train {train} · Voie {track} · Terminus {dest} · prévu à {estimated:%H:%M}{delay_note}", "departure")
            parsed.append((estimated, key, train, estimated.strftime("%H:%M"), hour.strftime("%H:%M"), f"+{delay} min" if delay else "—", str(track), dest, state, tag, origin if delay else "", delay if not cancelled else 0))
        parsed.sort(key=lambda x: x[0])
        self.departure_rows = parsed
        for node in self.departure_tree.get_children():
            self.departure_tree.delete(node)
        for index, (_dt, key, train, hour, planned, delay, track, dest, state, tag, origin, _mins) in enumerate(parsed):
            if tag == "NORMAL" and index % 2:
                tag = "NORMAL_ALT"
            self.departure_tree.insert("", "end", iid=key, values=(hour, planned, delay, train, track, dest, state, origin), tags=(tag,))
        delayed = [row[-1] for row in parsed if row[-1]]
        self.departure_count.set(str(len(parsed)))
        self.stat_delayed.set(str(len(delayed)))
        self.stat_max_delay.set(f"+{max(delayed)} min" if delayed else "—")
        self.departure_status.set(f"{selected_zone} · Actualisation {now:%H:%M:%S} · {len(parsed)} départ(s) affiché(s) · actualisation automatique toutes les 10 s{getattr(self, 'entries_note', '')}.")
        self._update_comparison()

    def _poll_departures(self):
        self.departure_refresh_timer = None
        if self.file_path:
            self._refresh_departures()
            self._draw_track_now()
            self.departure_refresh_timer = self.after(10000, self._poll_departures)

    def _poll_live_data(self):
        if self.file_path:
            self._request_live_data()
        self.live_timer = self.after(30000, self._poll_live_data)

    def _request_live_data(self):
        def fetch():
            result = _live_delays()
            self.after(0, self._apply_live_data, *result)
        threading.Thread(target=fetch, daemon=True).start()

    def _apply_live_data(self, data, station_id, status, realtime_count):
        if status == "Données SNCF Live actualisées":
            self.live_delays = data
            self.sncf_station_id = station_id
            self.departure_settings["sncf_station_id"] = station_id
            self._save_departure_settings()
            self.api_last_refresh = datetime.now()
            self.api_status.set(f"SNCF Live actualisée à {self.api_last_refresh:%H:%M:%S} · {realtime_count} horaire(s) estimé(s) modifié(s)")
            self._set_pill(self.pill_sncf, "ok", f"{self.api_last_refresh:%H:%M}")
            self._refresh_departures()
            self._refresh_devoiement()
        else:
            self.api_status.set(status)
            self._set_pill(self.pill_sncf, "error", "inaccessible")

    # -- Retards automatiques ------------------------------------------------
    def _auto_delay(self, train):
        """Retard connu automatiquement pour un train : (minutes, origine du retard)."""
        number = normalize_train(train)
        if not number:
            return 0, ""
        best, origin = 0, ""
        sncf = 0
        for candidate in (str(train).strip(), number):
            try:
                sncf = max(sncf, int(self.live_delays.get(candidate, 0) or 0))
            except (TypeError, ValueError):
                pass
        if sncf > best:
            best, origin = sncf, "SNCF Live"
        if self.tchoo_enabled.get():
            info = self.tchoo_delays.get(number)
            if info and info["minutes"] > best:
                best = info["minutes"]
                origin = delay_origin_text(SRC_NAME, info["cause"])
        return best, origin

    def _effective_delay(self, train, manual=0):
        best, origin = self._auto_delay(train)
        if manual > best:
            return manual, "Saisie manuelle"
        return best, origin

    # -- Carto Tchoo -----------------------------------------------------------
    def _poll_tchoo(self):
        ""f"Interroge {SRC_NAME} toutes les 60 s (même sans programme chargé)."""
        self.tchoo_timer = None
        if self.tchoo_enabled.get():
            self._request_tchoo()
        self.tchoo_timer = self.after(TCHOO_REFRESH_MS, self._poll_tchoo)

    def _request_tchoo(self):
        if getattr(self, "_tchoo_busy", False):
            return
        self._tchoo_busy = True
        self.tchoo_status.set(f"{SRC_NAME} : interrogation en cours…")
        uic = self.tchoo_uic

        def fetch():
            board, status = fetch_live_board(uic)
            self.after(0, self._apply_tchoo, board, status)
        threading.Thread(target=fetch, daemon=True).start()

    def _apply_tchoo(self, board, status):
        self._tchoo_busy = False
        if board is None:
            self.tchoo_status.set(f"{status} · retards {SRC_NAME} conservés du dernier relevé" if self.tchoo_board else status)
            self._set_pill(self.pill_tchoo, "error", "inaccessible")
            return
        self.tchoo_board = board
        self.tchoo_delays = board["delays"]
        self.tchoo_last_refresh = datetime.now()
        count = len(board["departures"]) + len(board["arrivals"])
        self.tchoo_status.set(f"{SRC_NAME} actualisé à {self.tchoo_last_refresh:%H:%M:%S} · {count} circulation(s) · {len(self.tchoo_delays)} retard(s)")
        self._set_pill(self.pill_tchoo, "warn" if self.tchoo_delays else "ok", f"{self.tchoo_last_refresh:%H:%M} · {len(self.tchoo_delays)} retard(s)")
        self.stat_cmp_delay.set(str(len(self.tchoo_delays)))
        if self.file_path:
            self._refresh_departures()
            self._analyze(0, quiet=True)
            self._refresh_devoiement()
        else:
            self._update_comparison()

    def _toggle_tchoo(self):
        self.departure_settings["tchoo_enabled"] = bool(self.tchoo_enabled.get())
        self._save_departure_settings()
        if self.tchoo_enabled.get():
            self._request_tchoo()
        else:
            self.tchoo_status.set(f"Retards {SRC_NAME} désactivés (Options)")
            self._set_pill(self.pill_tchoo, "idle", "désactivé")
        if self.file_path:
            self._refresh_departures()
            self._analyze(0, quiet=True)
            self._refresh_devoiement()

    def _edit_tchoo_uic(self):
        dlg = tk.Toplevel(self)
        dlg.title(f"Gare {SRC_NAME}")
        self._set_size(dlg, 440, 220)
        dlg.resizable(False, False)
        dlg.transient(self)
        dlg.grab_set()
        ttk.Label(dlg, text="Code UIC de la gare surveillée", font=(UI_FONT_SEMI, 13), foreground=C_NAVY).pack(anchor="w", padx=px(20), pady=px((18, 4)))
        ttk.Label(dlg, text=f"Reims = {TCHOO_REIMS_UIC} (8 chiffres). Le code UIC d'une gare est indiqué sur {SRC_SITE}.", wraplength=px(400), justify="left").pack(anchor="w", padx=px(20))
        var = tk.StringVar(value=self.tchoo_uic)
        ttk.Entry(dlg, textvariable=var, width=16, justify="center").pack(anchor="w", padx=px(20), pady=px(12))

        def save():
            value = var.get().strip()
            if not re.fullmatch(r"\d{7,8}", value):
                messagebox.showerror("Code invalide", "Le code UIC doit contenir 7 ou 8 chiffres.", parent=dlg)
                return
            self.tchoo_uic = value
            self.departure_settings["tchoo_uic"] = value
            self._save_departure_settings()
            dlg.destroy()
            self._request_tchoo()
        buttons = ttk.Frame(dlg, padding=px((20, 0)))
        buttons.pack(fill="x")
        ttk.Button(buttons, text="Enregistrer", style="Primary.TButton", command=save).pack(side="right")
        ttk.Button(buttons, text="Annuler", command=dlg.destroy).pack(side="right", padx=px(8))

    def _programme_for_comparison(self):
        """Trains du programme Excel du jour : départs (toutes destinations) + arrivées."""
        programme = []
        if self.schedule_date and self.schedule_date != date.today():
            return programme
        return comparison_programme(self.departure_source, self.programme_rows)

    def _update_comparison(self):
        if not self.tchoo_board:
            return
        now = datetime.now()
        loaded = bool(self.file_path)
        rows, outside, passed = compare_with_tchoo(self._programme_for_comparison(), self.tchoo_board, now.hour * 60 + now.minute, programme_loaded=loaded)
        self.compare_rows = rows
        self.compare_outside = outside
        self.compare_passed = passed
        counts = {"ok": 0, "warn": 0, "alert": 0, "info": 0}
        for row in rows:
            counts[row["level"]] += 1
        # Sans programme, rien n'est comparé : pas de compteur d'écarts.
        for var, value in ((self.stat_cmp_ok, counts["ok"]), (self.stat_cmp_warn, counts["warn"]), (self.stat_cmp_alert, counts["alert"]), (self.stat_gaps, counts["warn"] + counts["alert"])):
            var.set(str(value) if loaded else "—")
        self._render_comparison()

    def _render_comparison(self):
        for node in self.compare_tree.get_children():
            self.compare_tree.delete(node)
        flt = self.compare_filter.get()
        shown = 0
        for index, row in enumerate(self.compare_rows):
            if flt.startswith("Écarts") and row["level"] in ("ok", "info"):
                continue
            if flt == "Départs" and row["kind"] != "Départ":
                continue
            if flt == "Arrivées" and row["kind"] != "Arrivée":
                continue
            icon = {"ok": "✔ ", "warn": "⚠ ", "alert": "⛔ ", "info": "• "}[row["level"]]
            self.compare_tree.insert("", "end", iid=f"cmp{index}", values=(
                row["kind"], row["train"], row["prog_clock"], row["prog_track"], row["prog_endpoint"],
                row["carto_clock"], row["carto_track"], row["carto_endpoint"],
                f"+{row['delay']} min" if row["delay"] else "—",
                icon + row["verdict"] + (f" ({row['cause']})" if row["cause"] else ""),
            ), tags=(row["level"],))
            shown += 1
        if shown:
            self.compare_empty.place_forget()
        else:
            message = f"Aucun écart : le programme et {SRC_NAME} concordent." if self.compare_rows else "Aucune circulation à comparer pour le moment."
            self.compare_empty.configure(text=message)
            self.compare_empty.place(relx=0.5, rely=0.5, anchor="center")
        programme = "programme chargé" if self.file_path else f"aucun programme chargé : les circulations {SRC_NAME} sont listées pour information, sans comparaison"
        outside = getattr(self, "compare_outside", 0)
        passed = getattr(self, "compare_passed", 0)
        self.compare_status.set(
            f"{shown} ligne(s) affichée(s) · {programme}"
            + (f" · {passed} train(s) passé(s) retiré(s)" if passed else "")
            + (f" · {outside} train(s) du programme hors de la fenêtre {SRC_NAME} (prochaines heures)" if outside else "")
        )

    def _open_tchoo_map(self):
        """Ouvre la page de la gare sur Carto Tchoo dans une fenêtre intégrée
        (pywebview / WebView2) ou, à défaut, dans le navigateur."""
        self._open_live_page(live_map_url(self.tchoo_uic))

    def _open_compare_selection(self):
        """Double-clic dans la comparaison : carte de la gare sur Carto Tchoo
        (le site n'a pas de page par train)."""
        self._open_live_page(live_map_url(self.tchoo_uic))

    def _open_live_page(self, url):
        if _webview_available():
            command = [sys.executable, "--carte", url] if getattr(sys, "frozen", False) else [sys.executable, str(Path(__file__).resolve()), "--carte", url]
            try:
                process = subprocess.Popen(command)
            except OSError:
                process = None
            if process is not None:
                # Si la fenêtre intégrée échoue au démarrage, on bascule sur le navigateur.
                self.after(4000, lambda: process.poll() not in (None, 0) and webbrowser.open(url, new=2))
                return
        webbrowser.open(url, new=2)

    def _stat_card(self, parent, column, label, value, accent, last=2):
        """Case d'une bande de compteurs : étiquette en capitales, valeur grande."""
        cell = tk.Frame(parent, bg=C_CARD)
        cell.grid(row=0, column=column, sticky="nsew")
        if column:
            tk.Frame(cell, bg=C_SOFT_LINE, width=px(1)).pack(side="left", fill="y")
        inner = tk.Frame(cell, bg=C_CARD, padx=px(22), pady=px(11))
        inner.pack(side="left", fill="both", expand=True)
        tk.Label(inner, text=label.upper(), bg=C_CARD, fg=C_MUTED, font=(UI_FONT, 8, "bold")).pack(anchor="w")
        tk.Label(inner, textvariable=value, bg=C_CARD, fg=accent, font=(UI_FONT_SEMI, 21)).pack(anchor="w")

    def open_file(self):
        path = filedialog.askopenfilename(
            title="Sélectionner le programme de circulation",
            filetypes=[("Fichiers Excel", "*.xlsx *.xlsm")],
        )
        if not path:
            return
        try:
            skipped = self._load_schedule(path)
        except Exception as exc:
            if Path(path).suffix.lower() not in (".xlsx", ".xlsm"):
                messagebox.showerror("Lecture du classeur impossible", str(exc))
                return
            self.schedule_date, self.arrivals, self.departures, skipped = None, [], [], 0
            self.occupations, self.occupation_rows, self.programme_rows = [], [], []
            self.convergence_error = str(exc)
        else:
            self.convergence_error = None
        if reset_entries_for_new_day(self.departure_settings, self.schedule_date or date.today()):
            self.entries_note = " · saisies manuelles d'un autre jour effacées"
        else:
            self.entries_note = ""
        self.manual_delays = self.departure_settings["delays"]
        self.track_changes = self.departure_settings["tracks"]
        self.cancelled = set(self.departure_settings["cancelled"])
        self.occupations = self._compute_occupations()  # saisies du jour (ou effacées)
        self._save_departure_settings()
        self.file_path = Path(path)
        self.file_label.configure(text=self.file_path.name)
        self.alerted.clear()
        self.departure_alerted.clear()
        self._analyze(skipped)
        self._refresh_departures()
        self._render_tracks(scroll_to_now=True)
        self.devoiement_proposal = None
        self._refresh_devoiement()
        if self.departure_refresh_timer:
            try:
                self.after_cancel(self.departure_refresh_timer)
            except tk.TclError:
                pass
        self.departure_refresh_timer = self.after(10000, self._poll_departures)
        if self.live_timer:
            try:
                self.after_cancel(self.live_timer)
            except tk.TclError:
                pass
        self.live_timer = None
        self._poll_live_data()

    def _load_schedule(self, path):
        """Lit le programme (convergences + occupation des voies) ; renvoie le
        nombre de lignes ignorées."""
        data = workbook_schedule_full(path, self.departure_settings["columns"])
        self.schedule_date, self.arrivals, self.departures = data["date"], data["arrivals"], data["departures"]
        # Barres de matériel (réutilisation, mises en place, garage) : une fois
        # au chargement ; les saisies du jour sont appliquées ensuite.
        self.programme_rows = data["occupations"]
        self.occupation_rows = link_material(data["occupations"])
        self.occupations = self._compute_occupations()
        return data["skipped"]

    def reanalyze(self, quiet=False):
        if self.programme_rows:
            self._analyze(getattr(self, "last_skipped", 0), quiet=quiet)

    def _analyze(self, skipped, quiet=False):
        if quiet:
            skipped = getattr(self, "last_skipped", 0)
        else:
            self.last_skipped = skipped
        try:
            gap = float(self.max_gap.get().replace(",", "."))
            if gap < 0 or gap > 60:
                raise ValueError
        except ValueError:
            if not quiet:
                messagebox.showwarning("Valeur invalide", "Saisissez un écart compris entre 0 et 60 minutes.")
            return
        # Voies retenues (saisies des onglets Départs, Voies et Dévoiement) et
        # trains annulés comptent ; les heures restent celles du programme.
        self.arrivals, self.departures = convergence_endpoints(self.programme_rows, self.track_changes, self.cancelled)
        self.conflicts = find_conflicts(self.arrivals, self.departures, gap)
        for item in self.results.get_children():
            self.results.delete(item)
        for index, item in enumerate(self.conflicts):
            # Retards connus (SNCF Live / Carto Tchoo) : affichés à titre indicatif,
            # l'alerte reste calculée sur les horaires planifiés.
            arr_delay, _ = self._auto_delay(item["arrival"]["train"])
            dep_delay, _ = self._auto_delay(item["departure"]["train"])
            estimated_gap = abs((item["arrival"]["minutes"] + arr_delay) - (item["departure"]["minutes"] + dep_delay))
            tag = "retard" if (arr_delay or dep_delay) else "conflict" if index % 2 == 0 else "alternate"
            self.results.insert("", "end", tags=(tag,), values=(
                item["arrival"]["clock"], item["arrival"]["train"], item["arrival"]["zone"],
                _shown_track(item["arrival"]), f"+{arr_delay} min" if arr_delay else "—",
                item["departure"]["train"], item["departure"]["zone"],
                _shown_track(item["departure"]), f"+{dep_delay} min" if dep_delay else "—",
                f"{item['gap']:.0f} min", f"{estimated_gap:.0f} min" if (arr_delay or dep_delay) else "=",
                item["reason"],
            ))
        day = self.schedule_date.strftime("%d/%m/%Y") if self.schedule_date else "date non indiquée"
        note = f" {skipped} ligne(s) ignorée(s) (heure, numéro ou voie non exploitable)." if skipped else ""
        prefix = f"Analyse des convergences indisponible : {self.convergence_error}. " if self.convergence_error else ""
        self.status.set(prefix + f"Programme du {day} — {len(self.arrivals)} arrivée(s), {len(self.departures)} départ(s) exploitables — {len(self.conflicts)} paire(s) à examiner.{note}")
        self.stat_conflicts.set(str(len(self.conflicts)))
        self.stat_arrivals.set(str(len(self.arrivals)))
        self.stat_departures.set(str(len(self.departures)))
        if self.conflicts:
            self.empty_label.place_forget()
        else:
            self.empty_label.configure(text="Aucune paire ne correspond aux critères de convergence pour ce programme.")
            self.empty_label.place(relx=0.5, rely=0.5, anchor="center")

    def _monitor(self):
        if self.schedule_date == date.today():
            self._monitor_voie_v(datetime.now())
        if self.schedule_date == date.today() and self.conflicts:
            now = datetime.now()
            for item in self.conflicts:
                due = datetime.combine(self.schedule_date, time()) + timedelta(minutes=item["alert_at"])
                end = datetime.combine(self.schedule_date, time()) + timedelta(minutes=item["arrival"]["minutes"])
                key = ("convergence",) + convergence_alarm_key(item)
                if key not in self.alerted and due <= now <= end:
                    self.alerted.add(key)
                    self._show_alert(
                        "CONVERGENCE POTENTIELLE — À VÉRIFIER",
                        f"Arrivée prévue à {item['arrival']['clock']}\n"
                        f"Train à l'arrivée {item['arrival']['train']} (sens {item['arrival']['parity']}, {item['arrival']['zone']} depuis {item['arrival']['endpoint']}) voie {item['arrival']['track']}\n"
                        f"Train au départ {item['departure']['train']} ({item['departure']['zone']} vers {item['departure']['endpoint']}) voie {item['departure']['track']}\n"
                        f"Croix : {item['reason']}\n\n"
                        "Fiche 111 / art. 306.2 : alerte basée sur le planning. Vérifier les itinéraires, indications LITAG et zones de transit selon la consigne en vigueur; l’application ne lit pas les états du PAI."
                        , "convergence"
                    )
        self._refresh_devoiement()  # retards et heure qui avancent : problèmes et proposition périmée
        self.after(15000, self._monitor)

    def _monitor_voie_v(self, now):
        """Alarme « itinéraire manuel » : 5 minutes avant chaque arrivée prévue
        sur la voie V (saisies du jour comprises), une seule fois par train."""
        alerts = voie_v_alerts(self.programme_rows, self.track_changes, self.cancelled)
        for alert in voie_v_due(alerts, self.schedule_date, now):
            key = ("voie_v", alert["id"])
            if key not in self.alerted:
                self.alerted.add(key)
                self._show_alert("ITINÉRAIRE MANUEL · VOIE V", voie_v_message(alert), "voie_v")


def _webview_available():
    """pywebview (fenêtre WebView2 de Windows) est-il installé ?"""
    try:
        return importlib.util.find_spec("webview") is not None
    except (ImportError, ValueError):
        return False


def run_map_window(url):
    """Fenêtre « Carte » (Carto Tchoo) : lancée dans un processus séparé car
    pywebview doit occuper le fil principal (incompatible avec Tkinter)."""
    import webview  # dépendance facultative : pip install pywebview
    webview.create_window(f"{SRC_NAME} — Logi Reims", url, width=1320, height=860, min_size=(800, 560))
    webview.start()


def main():
    if len(sys.argv) >= 3 and sys.argv[1] == "--carte":
        run_map_window(sys.argv[2])
    else:
        enable_dpi_awareness()  # avant la fenêtre : texte net sur un écran agrandi
        App().mainloop()


if __name__ == "__main__":
    main()
