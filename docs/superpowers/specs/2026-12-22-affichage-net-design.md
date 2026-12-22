# Version 1.5.0 : texte net, voies lisibles, onglets délimités (logiciel PC)

## Pourquoi

Le logiciel sert au bureau, en poste : on doit lire le tableau d'un coup
d'œil sans se tromper de voie. Trois gênes ont été signalées :

- le texte du logiciel est flou ;
- dans « Occupation des voies », quand on regarde loin vers la droite, on perd
  sa voie des yeux, car les traits entre les voies sont trop clairs ;
- les onglets se voient mal : rien ne marque où l'un commence et l'autre finit.

## Décidé par l'utilisateur

- Les trois corrections, sur le **logiciel PC** seulement.
- Pour le texte flou : la **solution complète** (le logiciel gère lui-même la
  mise à l'échelle de Windows et agrandit toutes ses tailles).
- Proposé sans objection : tout va dans la **version 1.5.0**, sur la même
  branche que le dévoiement (`claude/alerte-voie-v`, PR 15 pas encore
  fusionnée). L'utilisateur essaie l'EXE fabriqué automatiquement avant de
  fusionner.

## Cause du flou (constat)

Le logiciel ne déclare pas à Windows qu'il sait s'afficher sur un écran
agrandi. Quand Windows est réglé au-dessus de 100 % (125 %, 150 %, courant
sur les portables), il dessine la fenêtre à 100 % puis l'étire comme une
image : le texte devient flou. Hypothèse retenue : l'écran de l'utilisateur
est réglé au-dessus de 100 % (il n'a pas donné la valeur ; l'essai de l'EXE
le confirmera). À 100 %, rien ne change pour lui.

## Objectifs

1. **Texte net** à 125 %, 150 % et plus.
2. **Même aspect qu'aujourd'hui, en plus net** : à chaque réglage, les
   proportions restent celles de 100 % (texte, marges, lignes, frise).
3. **Voies faciles à suivre** jusqu'au bout de la frise.
4. **Onglets clairement délimités.**

## Hors champ

- L'appli Android (inchangée).
- La fenêtre « Carte Carto Tchoo » (`--carte`, pywebview gère déjà son
  affichage).
- Un écran secondaire réglé à une autre échelle que l'écran principal :
  Windows y étire encore la fenêtre (flou, mais tailles justes).
- Un réglage manuel de la taille dans les Options.
- Aucun changement de calcul, de couleurs des barres ou de fonctionnement.

## À éviter absolument (échec même si « ça marche »)

- Du texte coupé, qui déborde ou se chevauche à 125 % ou 150 %.
- Une fenêtre principale ou une boîte de dialogue plus grande que l'écran.
- Un logiciel différent d'aujourd'hui à 100 %, en dehors des changements
  voulus (voies, onglets).
- Un logiciel qui ne démarre plus si Windows refuse la déclaration : il doit
  alors fonctionner comme aujourd'hui (flou mais utilisable).

## Façons de faire envisagées

1. **Solution complète — retenue par l'utilisateur.** Le logiciel déclare à
   Windows qu'il gère l'échelle, puis agrandit du même facteur toutes ses
   tailles en pixels. Texte net partout (EXE et fichier Python) ; mise en
   page vérifiable ici à 125 % et 150 % ; plus de travail (environ 150
   réglages de taille) ; rendu réel de Windows à confirmer par l'utilisateur.
2. **Solution légère.** Un réglage dans l'EXE demande à Windows de redessiner
   le texte plus finement (« GDI scaling »). Peu de code, mais incertain avec
   l'EXE PyInstaller, invérifiable ici, sans effet quand le logiciel est
   lancé depuis le fichier Python.
3. **Écartée : net mais plus petit.** Déclarer l'échelle sans agrandir :
   tout le logiciel rapetisse sur un écran agrandi, plus dur à lire.

## Conception

### 1. Texte net : déclaration et facteur d'échelle

- **Déclaration**, au démarrage du logiciel (pas en mode `--carte`), avant la
  création de la fenêtre Tk : « conscient de l'échelle du système »
  (`shcore.SetProcessDpiAwareness(1)`, à défaut `user32.SetProcessDPIAware()`).
  Sans effet hors Windows. Toute erreur est ignorée : on garde alors le
  comportement d'aujourd'hui.
  - Choix de l'exécutant : niveau « système » plutôt que « par écran »,
    car Tk 8.6 ne redessine pas la fenêtre quand elle change d'écran ; en
    « par écran », les tailles seraient fausses sur un 2ᵉ écran.
- **Facteur** = points par pouce de l'écran ÷ 96, lu dans Tk après la
  création de la fenêtre (`winfo_fpixels("1i")`). 96 → 1,0 ; 120 → 1,25 ;
  144 → 1,5. Borné entre 1,0 et 3,0. Si la déclaration a échoué, Windows
  annonce 96 et le facteur vaut 1,0 : tout reste cohérent.
- **Les polices** sont en points : Tk les agrandit déjà tout seul (vérifié :
  11 pt donne 18, 23 et 27 pixels de hauteur de ligne à 96, 120 et 144).
- **Tout ce qui est en pixels est multiplié par le facteur**, arrondi, et au
  moins 1 pour une valeur positive :
  - marges intérieures et extérieures (`padx`, `pady`, `padding`) ;
  - largeurs et hauteurs de cadres, de séparateurs et de canevas ;
  - hauteur des lignes des tableaux (`rowheight`) ;
  - largeurs de retour à la ligne (`wraplength`) ;
  - tailles et positions de tout ce qui est dessiné : en-tête (logo LR,
    voyants), légendes, panneaux de voie, frise des voies (hauteur des
    lignes, axe des heures, couloirs, rayons des coins, décalages des
    textes), niveaux de zoom de la frise (pixels par minute) ;
  - tailles des fenêtres et boîtes de dialogue, et leurs tailles minimales ;
  - fenêtres d'alarme (`alarm_popup_geometry` : largeurs et hauteurs
    maximales et minimales, marges).
  - Les épaisseurs de trait de 1 pixel restent à 1 au facteur 1 et
    grandissent avec lui.
- **Mise en page des trains sur la frise** (`layout_track`) : ses petites
  marges en pixels (écart entre un train et son numéro, etc.) suivent aussi le
  facteur, par un paramètre d'échelle qui vaut 1 par défaut.
  - Choix de l'exécutant : à 1, le résultat reste identique à aujourd'hui,
    donc le fichier de référence partagé avec l'appli Android (même règle de
    mise en page) ne change pas.
- **Fenêtre principale** : taille d'aujourd'hui × facteur, puis réduite si
  besoin à la zone utile de l'écran ; taille minimale × facteur, elle aussi
  bornée à l'écran.
- **Boîtes de dialogue** : même règle (jamais plus grandes que l'écran).

### 2. Voies faciles à suivre (onglet Occupation des voies)

- **Une bande par voie**, une sur deux en gris très clair, sur toute la
  largeur : colonne des panneaux de voie et frise ensemble, pour que l'œil
  suive la bande de la lettre jusqu'au bout.
- **Un trait nettement plus foncé** entre deux voies (au lieu du gris presque
  blanc d'aujourd'hui).
- **La lettre de la voie répétée** en gris discret au début de chaque heure
  pleine, dans la bande, dessinée sous les trains (un train la cache s'il
  passe dessus).
- Les traits des heures pleines un peu plus visibles ; ceux des quarts
  d'heure restent discrets.
- Tout le reste de la frise est inchangé (barres, couleurs, légende, ligne
  « maintenant », clics).

### 3. Onglets délimités

- Chaque onglet devient un bouton à part entière, avec un cadre fin et un
  petit espace entre deux onglets :
  - onglet non choisi : fond blanc, cadre gris, texte gris foncé ;
  - au survol : fond gris très clair ;
  - onglet choisi : fond bleu nuit, texte blanc en semi-gras.
- Le trait de soulignement disparaît. La barre d'onglets reste à la même
  place, au-dessus du contenu.

### 4. Documentation et version

- Version 1.5.0 inchangée (ces corrections entrent dans la même version).
- Notice PC :
  - toutes les captures refaites (nouvelle frise, nouveaux onglets) ;
  - légende 8 : « L'onglet choisi est souligné » devient « L'onglet choisi
    est en bleu nuit » ;
  - chapitre Occupation des voies : une phrase sur les bandes et la lettre
    répétée ;
  - encadré « Nouveau dans la version 1.5.0 » : une ligne « Affichage net sur
    les écrans agrandis, voies et onglets plus visibles ».
- Mode d'emploi intégré du PC, partie « 4. Occupation des voies » : la même
  phrase sur les bandes et la lettre répétée.
- Notice Android : inchangée.
- Texte de la PR 15 complété.

## Vérification

- Tests automatiques des parties calculées : facteur (96, 120, 144, bornes,
  valeur invalide), mise à l'échelle d'une taille (arrondi, minimum 1, zéro
  reste zéro), taille de fenêtre bornée à l'écran, fenêtres d'alarme à
  l'échelle, couleur des bandes une voie sur deux, positions des lettres
  répétées (une par heure pleine dans la plage affichée), déclaration sans
  effet hors Windows.
- Contrôle visuel ici, sur écran simulé à 96, 120 et 144 points par pouce :
  captures de chaque onglet et des boîtes de dialogue, aucune coupure ni
  chevauchement ; à 96, l'aspect est celui d'aujourd'hui en dehors des
  changements voulus.
- Les 127 tests PC existants passent ; l'appli Android n'est pas touchée.
- Les captures de la notice restent faites sur un écran simulé à 96 points
  par pouce (facteur 1) : mêmes dimensions qu'aujourd'hui.
- Essai final par l'utilisateur de l'EXE sur son PC (seul juge du rendu réel
  de Windows).

## Laissé à l'exécutant

- La façon d'appliquer le facteur dans le code (par exemple une petite
  fonction de mise à l'échelle appelée partout où une taille en pixels est
  écrite), tant que chaque taille en pixels y passe.
- Les teintes exactes (gris des bandes, du trait entre voies, de la lettre
  répétée, du cadre des onglets), dans la charte actuelle.
- La taille de la lettre répétée et sa position exacte dans la bande.
