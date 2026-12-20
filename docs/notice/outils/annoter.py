"""Ajoute les repères numérotés (cadre + pastille) sur les captures de la notice.

python annoter.py <dossier_captures> <dossier_sortie> [échelle]
Les cadres viennent de reperes.json (écrit par captures.py pour le PC, par
captures_android.js pour le téléphone), en pixels de l'écran capturé ; ils
sont ramenés à chaque capture recadrée. « échelle » : pixels de l'image par
pixel d'écran (2 pour les captures du téléphone en haute définition).
Style de la charte 1.4.0 : pastille jaune signal à chiffre bleu nuit, cadre
jaune cerclé de bleu nuit (lisible sur fond clair comme sur le bandeau).
"""
import json
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

SRC, OUT = Path(sys.argv[1]), Path(sys.argv[2])
SCALE = float(sys.argv[3]) if len(sys.argv) > 3 else 1.0
OUT.mkdir(parents=True, exist_ok=True)
REP = json.loads((SRC / "reperes.json").read_text(encoding="utf-8"))
JAUNE, NUIT = (255, 196, 0), (11, 31, 58)
POLICE = Path(__file__).resolve().parents[3] / "mobile" / "assets" / "polices" / "BarlowSemiCondensed-Bold.ttf"
FONT = ImageFont.truetype(str(POLICE), round(21 * SCALE))
R = 15 * SCALE


def badge(d, x, y, n, width, height):
    x = min(max(x, R + 2), width - R - 2)
    y = min(max(y, R + 2), height - R - 2)
    d.ellipse([x - R, y - R, x + R, y + R], fill=JAUNE, outline=NUIT, width=round(2.5 * SCALE))
    t = str(n)
    left, top, right, bottom = d.textbbox((0, 0), t, font=FONT)
    d.text((x - (left + right) / 2, y - (top + bottom) / 2), t, font=FONT, fill=NUIT)


for path in sorted(SRC.glob("*.png")):
    img = Image.open(path).convert("RGB")
    name = path.stem
    marks = REP.get(name, {}).get("marks", [])
    if marks:
        ox, oy = REP[name]["region"][:2]
        d = ImageDraw.Draw(img)
        for n, box, side in marks:
            x, y = (box[0] - ox) * SCALE, (box[1] - oy) * SCALE
            w, h = box[2] * SCALE, box[3] * SCALE
            p = 3 * SCALE
            frame = [x - p, y - p, x + w + p, y + h + p]
            d.rounded_rectangle(frame, radius=6 * SCALE, outline=NUIT, width=round(5 * SCALE))
            d.rounded_rectangle(frame, radius=6 * SCALE, outline=JAUNE, width=round(3 * SCALE))
            if side == "droite":
                bx, by = x + w + p + R + 4 * SCALE, y + h / 2
            elif side == "gauche":
                bx, by = x - p - R - 4 * SCALE, y + h / 2
            else:
                bx, by = x - p, y - p
            badge(d, bx, by, n, img.width, img.height)
    img.save(OUT / path.name, optimize=True)
    print(name, len(marks))
