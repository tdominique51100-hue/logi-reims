"""Polices de remplacement pour les captures sous Linux.

Sous Windows, Logi Reims utilise Bahnschrift (police de Windows, non
redistribuable). Pour des captures fidèles, on renomme ici Barlow (police
libre OFL, déjà fournie avec l'appli Android, de dessin très proche) en
« Bahnschrift » et « Bahnschrift SemiBold ».

python polices_remplacement.py <dossier_sortie>
"""
import sys
from pathlib import Path

from fontTools.ttLib import TTFont

SRC = Path(__file__).resolve().parents[3] / "mobile" / "assets" / "polices"
OUT = Path(sys.argv[1])
OUT.mkdir(parents=True, exist_ok=True)
# (police Barlow, famille, style, graisse)
POLICES = [
    ("Barlow-Regular.ttf", "Bahnschrift", "Regular", 400),
    ("Barlow-Bold.ttf", "Bahnschrift", "Bold", 700),
    ("BarlowSemiCondensed-SemiBold.ttf", "Bahnschrift SemiBold", "Regular", 400),
    ("BarlowSemiCondensed-Bold.ttf", "Bahnschrift SemiBold", "Bold", 700),
]
for source, family, style, weight in POLICES:
    font = TTFont(SRC / source)
    names = font["name"]
    full = f"{family} {style}"
    postscript = f"{family.replace(' ', '')}-{style}"
    for record in list(names.names):
        if record.nameID in (16, 17, 21, 22):  # familles typographiques : retirées
            names.removeNames(nameID=record.nameID)
    for name_id, value in ((1, family), (2, style), (3, postscript), (4, full), (6, postscript)):
        names.setName(value, name_id, 3, 1, 0x409)
        names.setName(value, name_id, 1, 0, 0)
    font["OS/2"].usWeightClass = weight
    font.save(OUT / f"{postscript}.ttf")
    print(OUT / f"{postscript}.ttf")
