# Notice illustrée de Logi Reims

Résultat : `docs/Notice_Logi_Reims.pdf` (A4, à imprimer ou à projeter).
Source : `notice.html` ; captures : `img/` (brutes) et `annot/` (avec repères numérotés).

## Refaire la notice après une évolution du logiciel (Linux)

Les captures sont faites en lançant le vrai logiciel sur un écran virtuel :
- horloge figée au 2 décembre 2026, 8 h 30 (libfaketime) ;
- Carto Tchoo rejoué depuis un relevé réel enregistré (`donnees/`) ;
- SNCF Live simulé ;
- programme Excel de démonstration fabriqué par `outils/programme_demo.py`.

Paquets nécessaires : Python 3 avec tkinter, openpyxl et Pillow ; xvfb ; ImageMagick ; faketime ;
polices Inter, JetBrains Mono et Symbola ; Node.js avec Playwright (Chromium) ; poppler-utils (contrôle).

```bash
cd docs/notice
python3 outils/programme_demo.py donnees/carto_tchoo_reims_2026-12-02.json /tmp/programme_demo.xlsx 2026-12-02
echo "@2026-12-02 08:30:00" > /tmp/horloge.txt
mkdir -p /tmp/profil
TZ=Europe/Paris LOCALAPPDATA=/tmp/profil FONTCONFIG_FILE=outils/fonts.conf \
  LD_PRELOAD=/usr/lib/x86_64-linux-gnu/faketime/libfaketimeMT.so.1 \
  FAKETIME_TIMESTAMP_FILE=/tmp/horloge.txt FAKETIME_NO_CACHE=1 \
  xvfb-run -a -s "-screen 0 1440x900x24 -dpi 96" \
  python3 -I outils/captures.py ../.. img donnees/carto_tchoo_reims_2026-12-02.json /tmp/programme_demo.xlsx /tmp/horloge.txt
python3 -I outils/annoter.py img annot
node outils/carte.js img/16_carte.png        # page Carto Tchoo (réseau nécessaire)
node outils/pdf.js "$PWD/notice.html" ../Notice_Logi_Reims.pdf
```

## Notice de la version TrainTracker24

Résultat : `docs/Notice_Logi_Reims_TrainTracker.pdf` ; source générée : `traintracker/notice.html`
(fabriquée à partir de `notice.html` par `outils/notice_traintracker.py`), captures dans `traintracker/img` et `traintracker/annot`.
Le relevé de démonstration est converti au format TrainTracker24 pour montrer les mêmes trains.
Le site TrainTracker24 refuse les navigateurs automatisés : cette notice n'a pas de capture du site.

```bash
TZ=Europe/Paris python3 outils/tchoo_vers_tt24.py donnees/carto_tchoo_reims_2026-12-02.json donnees/traintracker24_reims_2026-12-02.json 2026-12-02
echo "@2026-12-02 08:30:00" > /tmp/horloge.txt   # à remettre avant chaque passage
LOGI_SOURCE=tt24 TZ=Europe/Paris LOCALAPPDATA=/tmp/profil_tt FONTCONFIG_FILE=outils/fonts.conf \
  LD_PRELOAD=/usr/lib/x86_64-linux-gnu/faketime/libfaketimeMT.so.1 \
  FAKETIME_TIMESTAMP_FILE=/tmp/horloge.txt FAKETIME_NO_CACHE=1 \
  xvfb-run -a -s "-screen 0 1440x900x24 -dpi 96" \
  python3 -I outils/captures.py ../.. traintracker/img donnees/traintracker24_reims_2026-12-02.json /tmp/programme_demo.xlsx /tmp/horloge.txt
python3 -I outils/annoter.py traintracker/img traintracker/annot
python3 outils/notice_traintracker.py
node outils/pdf.js "$PWD/traintracker/notice.html" ../Notice_Logi_Reims_TrainTracker.pdf
```

Si l'interface change, ajuster les coordonnées des repères dans `outils/annoter.py`.
