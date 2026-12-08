"""Fabrique traintracker/notice.html (version TrainTracker24) à partir de notice.html.

python notice_traintracker.py   (depuis docs/notice)
Remplacements généraux Carto Tchoo → TrainTracker24, puis adaptations des
passages propres à chaque site (pas de cause publiée, trains supprimés,
page du train au double-clic, pas de capture du site).
"""
from pathlib import Path

ici = Path(__file__).resolve().parents[1]
texte = (ici / "notice.html").read_text(encoding="utf-8")

PASSAGES = [
    ("<title>Logi Reims — Notice d'utilisation illustrée</title>",
     "<title>Logi Reims (version TrainTracker24) — Notice d'utilisation illustrée</title>"),
    ('<div class="sur">Notice d\'utilisation illustrée</div>',
     '<div class="sur">Notice d\'utilisation illustrée · version TrainTracker24</div>'),
    ("Version du logiciel : décembre 2026 (Carto Tchoo sur poste d'entreprise, acquittement par Espace, trains passés retirés, saisies remises à zéro chaque jour)",
     "Version TrainTracker24 du logiciel : décembre 2026 (fichier Logi_Reims_TrainTracker_Portable.exe ; la version Carto Tchoo reste disponible séparément)"),
    ("comparé à de vraies données Carto Tchoo de ce jour-là.",
     "comparé aux circulations réelles de ce jour-là, présentées comme TrainTracker24 les publie."),
    ("(avec la cause publiée quand il y en a une)", "(TrainTracker24 ne publie pas la cause du retard)"),
    ("Carto Tchoo publie un retard ; la cause est indiquée quand elle est connue. À partir",
     "TrainTracker24 publie un retard (sans cause). À partir"),
    ('    <tr><td>Voie différente (B → A)</td>',
     '    <tr><td>Supprimé</td><td>TrainTracker24 annonce le train supprimé : vérifiez et, si besoin, annulez-le dans les départs (clic droit).</td><td><span class="couleur" style="background:#FEF2F2;color:#991B1B">rouge</span></td></tr>\n    <tr><td>Voie différente (B → A)</td>'),
    ("Carto Tchoo ne publie que les prochaines heures.",
     "Logi Reims ne garde que les trains des 3 dernières et des 5 prochaines heures publiés par TrainTracker24 (le soir, ceux du lendemain matin sont ajoutés)."),
    (" Une arrivée disparaît aussi dès que Carto Tchoo la signale arrivée.", ""),
    ("<b>Voie vide côté Carto Tchoo</b> : Carto Tchoo ne publie pas toujours la voie.",
     "<b>Voie vide côté TrainTracker24</b> : la voie n'est pas toujours publiée (train supprimé, voie pas encore affichée)."),
    ("<b>Double-clic</b> sur une ligne : ouvre la carte Carto Tchoo.",
     "<b>Double-clic</b> sur une ligne : ouvre la page de ce train sur traintracker24.com (position, arrêts, retard)."),
]

CARTE_DEBUT = "  <h2>10. La carte Carto Tchoo</h2>"
CARTE_FIN = "</section>"
CARTE = """  <h2>10. Les pages TrainTracker24</h2>
  <p>Le bouton <b>« Carte TrainTracker24 »</b>, la touche <kbd>F6</kbd> ou le menu <b>Carte › Ouvrir la carte TrainTracker24</b> ouvrent la page de la gare de Reims sur traintracker24.com (départs, arrivées, retards, voies). Un <b>double-clic</b> sur un train de l'onglet Comparaison ouvre directement la page de ce train, par exemple <b>traintracker24.com/?train=839277&amp;op=sncf</b> : position sur la carte, arrêts desservis et retard. La page s'ouvre dans une fenêtre dédiée, ou dans le navigateur si cette fenêtre ne peut pas s'ouvrir.</p>
  <ul>
    <li>À la première ouverture, le site peut afficher quelques secondes « Un instant… » : c'est une vérification anti-robot du site, elle se termine seule.</li>
    <li>Le menu <b>Carte › Actualiser les données TrainTracker24</b> relance un relevé dans Logi Reims, comme le bouton de l'onglet Comparaison.</li>
    <li>Pour une autre gare que Reims (code UIC modifié), le bouton ouvre la carte générale du site.</li>
  </ul>
  <div class="encadre"><b class="titre">Source indicative</b>TrainTracker24 est un site public non officiel. En cas de doute, l'information officielle fait foi. Les retards de la page et ceux de Logi Reims peuvent différer de quelques instants, le temps du prochain relevé (60 s environ).</div>
"""

for avant, apres in PASSAGES:
    assert texte.count(avant) == 1, avant[:70]
    texte = texte.replace(avant, apres)
debut = texte.index(CARTE_DEBUT)
fin = texte.index(CARTE_FIN, debut)
texte = texte[:debut] + CARTE + texte[fin:]

texte = (texte.replace("Double-clic dans la comparaison</td><td>Ouvrir la carte Carto Tchoo.",
                       "Double-clic dans la comparaison</td><td>Ouvrir la page du train sur TrainTracker24.")
              .replace("Seul le service informatique peut autoriser <b>api.tchoo.net</b>.",
                       "Seul le service informatique peut autoriser <b>www.traintracker24.com</b>.")
              .replace("le code d'une gare figure sur carto.tchoo.net.",
                       "le code UIC d'une gare figure par exemple sur les fiches gares de la SNCF (8 chiffres).")
              .replace("Logi_Reims_Complet_Portable", "Logi_Reims_TrainTracker_Portable")
              .replace("Carto Tchoo", "TrainTracker24")
              .replace("carto.tchoo.net", "traintracker24.com"))
assert "tchoo" not in texte.lower(), "reste une mention de Carto Tchoo"
(ici / "traintracker" / "notice.html").write_text(texte, encoding="utf-8")
print("traintracker/notice.html écrit")
