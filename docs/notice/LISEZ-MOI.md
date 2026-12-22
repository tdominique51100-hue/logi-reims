# Notices illustrées de Logi Reims

| Notice | Résultat | Page source | Captures |
|---|---|---|---|
| Logiciel PC | `docs/Notice_Logi_Reims.pdf` | `notice.html` | `img/` (brutes), `annot/` (avec repères) |
| Appli Android | `docs/Notice_Logi_Reims_Android.pdf` | `android.html` | `tel/img/` (brutes), `tel/annot/` (avec repères) |

Les deux pages partagent la feuille de style `charte.css` (charte 1.4.0, police Barlow
de `mobile/assets/polices`). Les deux PDF sont joints à chaque version publiée
(`.github/workflows/publication.yml`) ; la notice Android est aussi copiée à côté de l'APK
(`.github/workflows/appli-android.yml`).

Les captures sont faites sur une **journée de démonstration** : le 2 décembre 2026, avec un
relevé Carto Tchoo réel enregistré ce jour-là (`donnees/`) et un programme Excel fabriqué
d'après lui (`outils/programme_demo.py`). Le PC et le téléphone montrent donc les mêmes trains.

## Ce qu'il faut (Linux)

- Python 3 avec tkinter, openpyxl, Pillow et fontTools ;
- xvfb, faketime (libfaketime), ImageMagick, poppler-utils (contrôle des pages) ;
- police Symbola (pictogrammes des captures PC) ;
- Node.js avec Playwright (Chromium) ;
- Flutter 3.47.9 (notice Android seulement).

Toutes les commandes se lancent depuis `docs/notice`, sauf mention contraire.

## 1. Programme de démonstration (commun aux deux notices)

```bash
cd docs/notice
python3 outils/programme_demo.py donnees/carto_tchoo_reims_2026-12-02.json /tmp/notice_demo.xlsx 2026-12-02
```

## 2. Notice PC

Le vrai logiciel est lancé sur un écran virtuel, horloge figée au 2 décembre 2026 à 8 h 30 ;
Carto Tchoo est rejoué depuis le relevé, SNCF Live et la recherche de mise à jour sont simulés.
Sous Windows le logiciel utilise la police Bahnschrift (non redistribuable) : on la remplace
par Barlow renommée (`outils/polices/`, non versionné).

```bash
python3 outils/polices_remplacement.py outils/polices
echo "@2026-12-02 08:30:00" > /tmp/horloge.txt
rm -rf /tmp/profil && mkdir -p /tmp/profil
TZ=Europe/Paris LOCALAPPDATA=/tmp/profil FONTCONFIG_FILE=$PWD/outils/fonts.conf \
  LD_PRELOAD=/usr/lib/x86_64-linux-gnu/faketime/libfaketimeMT.so.1 \
  FAKETIME_TIMESTAMP_FILE=/tmp/horloge.txt FAKETIME_NO_CACHE=1 \
  xvfb-run -a -s "-screen 0 1440x1000x24 -dpi 96" \
  python3 -I outils/captures.py ../.. img donnees/carto_tchoo_reims_2026-12-02.json /tmp/notice_demo.xlsx /tmp/horloge.txt
python3 -I outils/annoter.py img annot
node outils/carte.js img/16_carte.png        # page Carto Tchoo (réseau nécessaire)
node outils/pdf.js "$PWD/notice.html" ../Notice_Logi_Reims.pdf "Logi Reims 1.5.0 — notice d'utilisation du logiciel PC"
```

`captures.py` écrit `img/reperes.json` : les cadres des repères numérotés sont calculés
d'après la position réelle des boutons, puis dessinés par `annoter.py`.

## 3. Notice Android

On capture l'**aperçu web** de l'appli (`mobile/tool/apercu.dart`, jamais inclus dans l'APK) :
mêmes écrans que sur le téléphone, horloge figée, programme et relevé servis à côté de la page.

```bash
cd ../../mobile                               # depuis docs/notice
flutter build web -t tool/apercu.dart --no-web-resources-cdn
cp /tmp/notice_demo.xlsx build/web/notice_demo.xlsx
python3 - <<'EOF'
import json
d = json.load(open("../docs/notice/donnees/carto_tchoo_reims_2026-12-02.json", encoding="utf-8"))
d["delayed"]["2716"]["cause"] = "Réutilisation d'un train"   # cause de démonstration (comme sur PC)
json.dump(d, open("build/web/carto_tchoo.json", "w", encoding="utf-8"), ensure_ascii=False)
EOF
(cd build/web && python3 -m http.server 8765 --bind 127.0.0.1) &
cd ../docs/notice
node outils/captures_android.js http://127.0.0.1:8765/ tel/img
python3 -I outils/annoter.py tel/img tel/annot 2
node outils/pdf.js "$PWD/android.html" ../Notice_Logi_Reims_Android.pdf "Logi Reims 1.5.0 — notice d'utilisation de l'appli Android"
kill %1                                       # arrête le petit serveur web
```

`captures_android.js` fait les 20 écrans (390 × 844 points, en haute définition ×2) et
écrit `tel/img/reperes.json`. Les repères sont trouvés par le texte des boutons (arbre
d'accessibilité de l'appli) ; la frise des voies, dessinée, a des cadres fixes.

Réglages de l'aperçu utiles (adresse de la page) : `?heure=2026-12-02T09:12:00`,
`?alarme=depart,voieV,convergence`, `?horsservice=1`, `?maj=1.6.0`,
`?voie=Programme:18:2709=C`, `?annule=Programme:23:839607`, `?ligne=21`,
`?retard=Programme:16:839714=21` (dévoiement),
`?semantique=0` (voir l'en-tête de `mobile/tool/apercu.dart`).

## 4. Contrôler les pages

```bash
mkdir -p /tmp/pages && pdftoppm -r 50 -png ../Notice_Logi_Reims_Android.pdf /tmp/pages/a
montage /tmp/pages/a-*.png -tile 8x2 -geometry +3+3 /tmp/planche.png
```

Regarder chaque page : pas d'image ni de tableau coupé, chaque repère à côté de sa cible.

## Si l'interface change

- Un libellé cité dans une notice doit exister dans le logiciel : le vérifier avec `grep`
  dans `logi_convergences.py` (PC) ou `mobile/lib` (téléphone).
- PC : les étapes et les repères sont dans `outils/captures.py`.
- Téléphone : les écrans et leurs repères sont en tête de `outils/captures_android.js`.
  `NOEUDS=1` affiche les textes trouvés à chaque écran (pour régler un repère) ;
  `SEUL=t03_saisie,t05_voies` ne refait que ces écrans.
