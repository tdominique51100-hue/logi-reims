"""Ajoute des repères numérotés (cadre + pastille) sur les captures de la notice.

python annoter.py <dossier_captures> <dossier_sortie>
Coordonnées en pixels de l'écran 1440×900 ; elles sont ramenées à chaque capture recadrée.
"""
import json
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

SRC, OUT = Path(sys.argv[1]), Path(sys.argv[2])
OUT.mkdir(parents=True, exist_ok=True)
REP = json.loads((SRC / "reperes.json").read_text(encoding="utf-8"))
ROUGE = (225, 29, 72)
FONT = ImageFont.truetype("/usr/share/fonts/opentype/inter/Inter-Bold.otf", 22) if Path("/usr/share/fonts/opentype/inter/Inter-Bold.otf").exists() else ImageFont.load_default()


def m(img, name):
    return REP[img]["marks"].get(name)


SPECS = {
    "01_accueil": [([0, 0, 150, 30], 1, "droite"), ([615, 60, 622, 36], 2), ([1255, 45, 170, 66], 3), ([20, 40, 560, 80], 4),
                   ([32, 149, 225, 37], 5), ([273, 150, 420, 36], 6), ([1245, 151, 163, 33], 7), ([18, 209, 592, 42], 8)],
    "02_departs": [([30, 278, 282, 30], 1), ([327, 276, 167, 33], 2), ([502, 276, 348, 33], 3), ([864, 276, 180, 33], 4),
                   ([1059, 276, 118, 33], 5), ([22, 361, 1397, 78], 6), (lambda: m("02_departs", "ligne_carto"), 7),
                   (lambda: m("02_departs", "ligne_sncf"), 8), (lambda: m("02_departs", "ligne_annule"), 9),
                   (lambda: m("02_departs", "ligne_manuel"), 10), ([30, 312, 470, 28], 11, "droite")],
    "04_menu_clic_droit": [(lambda: m("04_menu_clic_droit", "menu"), 1)],
    "06_convergences": [([22, 262, 1397, 68], 1), ([273, 150, 300, 36], 2), (lambda: m("06_convergences", "ligne"), 3),
                        ([1040, 412, 122, 112], 4), ([18, 874, 920, 26], 5)],
    "07_comparaison": [([30, 278, 340, 30], 1), ([384, 276, 174, 33], 2), ([702, 278, 256, 28], 3), ([30, 312, 420, 28], 4, "droite"),
                       ([22, 361, 1397, 78], 5), (lambda: m("07_comparaison", "voie"), 6), (lambda: m("07_comparaison", "absent_carto"), 7),
                       ([18, 874, 520, 26], 8)],
    "08_comparaison_ecarts": [([30, 278, 340, 30], 1)],
    "09_menu_options": [([8, 24, 364, 90], 1), ([8, 118, 364, 26], 2), ([8, 146, 364, 50], 3)],
    "10_menu_touche": [(lambda: m("10_menu_touche", "sub"), 1)],
    "14_erreur_reseau": [([797, 60, 195, 34], 1), ([30, 312, 1060, 28], 2, "droite")],
    "15_alarmes": [([340, 12, 760, 430], 1), ([340, 458, 760, 430], 2), ([606, 375, 230, 40], 3)],
}


def badge(d, x, y, n):
    r = 17
    d.ellipse([x - r, y - r, x + r, y + r], fill=ROUGE, outline="white", width=3)
    t = str(n)
    w = d.textlength(t, font=FONT)
    d.text((x - w / 2, y - 14), t, font=FONT, fill="white")


for path in sorted(SRC.glob("*.png")):
    img = Image.open(path).convert("RGB")
    name = path.stem
    spec = SPECS.get(name, [])
    if spec:
        ox, oy = REP.get(name, {}).get("region", [0, 0])[:2]
        d = ImageDraw.Draw(img)
        for box, n, *opt in spec:
            box = box() if callable(box) else box
            if not box:
                continue
            x, y, w, h = box[0] - ox, box[1] - oy, box[2], box[3]
            d.rounded_rectangle([x - 3, y - 3, x + w + 3, y + h + 3], radius=6, outline=ROUGE, width=3)
            if opt and opt[0] == "droite":
                badge(d, x + w + 24, y + h // 2, n)
            else:
                badge(d, max(18, x - 3), max(18, y - 3), n)
    img.save(OUT / path.name, optimize=True)
    print(name, len(spec))
