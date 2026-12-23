// Occupation théorique des voies : un train occupe sa voie de son arrivée à
// son départ (même calcul que l'onglet « Occupation des voies » sur Windows).
import 'departs.dart';
import 'programme.dart';
import 'reutilisation.dart';
import 'voie_v.dart';

/// Voies où l'on peut mettre un train à la main ou par un dévoiement
/// (version 1.5.0) : A à G et la voie V, dans l'ordre des boutons.
const voiesChoisissables = ['A', 'B', 'C', 'D', 'E', 'F', 'G', voieManuelle];

enum TypeOccupation {
  sejour, // arrivée et départ : la voie est occupée entre les deux
  arrivee, // arrivée seule (terminus) : durée inconnue, repère à l'heure
  depart, // départ seul (origine Reims) : durée inconnue, repère à l'heure
}

class Occupation {
  Occupation({
    required this.ligne,
    required this.debut,
    required this.fin,
    required this.type,
  });
  final LigneVoie ligne;
  final double debut; // minutes depuis minuit
  final double fin; // peut dépasser 1440 (départ après minuit)
  final TypeOccupation type;
  bool conflit = false;
  final List<String> conflitsAvec = [];

  /// Trains à quai auxquels celui-ci se raccorde comme prévu (note « OQP »).
  final List<String> raccordeA = [];

  String get train => ligne.train;
  String get voie => ligne.voie;
  bool get annule => ligne.annule;
  double get duree => fin - debut;

  /// Phrase de détail (même texte que sur Windows).
  String get detail => partiesDetail.join(' · ');

  /// Morceaux de la phrase de détail (la fiche d'un train les affiche un par
  /// ligne ; « matériel 1 · X76500 » reste d'un seul tenant).
  List<String> get partiesDetail {
    final d = <String>['Train $train', 'voie $voie'];
    switch (type) {
      case TypeOccupation.sejour:
        d.add(
          '${clockText(debut)} → ${clockText(fin % 1440)} '
          '(${duree.round()} min à quai)',
        );
      case TypeOccupation.arrivee:
        d.add('arrivée à ${clockText(debut)} (pas de départ au programme)');
      case TypeOccupation.depart:
        d.add('départ à ${clockText(debut)} (pas d\'arrivée au programme)');
    }
    final trajet = [
      ligne.origine,
      ligne.terminus,
    ].where((t) => t.isNotEmpty).join(' → ');
    if (trajet.isNotEmpty) d.add(trajet);
    d.addAll(_detailsMateriel());
    if (ligne.voieModifiee) {
      d.add('voie modifiée (programme : ${ligne.voieProgramme})');
    }
    if (ligne.voieDemandee != null) {
      d.add(
        'voie saisie « ${ligne.voieDemandee} » hors voies A–G et V : '
        'dessiné sur la voie du programme',
      );
    }
    if (ligne.annule) d.add('TRAIN ANNULÉ (voie libre)');
    if (conflit) {
      d.add('⚠ voie occupée en même temps par ${conflitsAvec.join(', ')}');
    }
    return d;
  }

  /// Mentions venant des colonnes Evo Voie, Réutilisation, Matériel et Divers
  /// (vide pour un programme sans ces colonnes) ; mêmes textes que le PC.
  List<String> _detailsMateriel() {
    final l = ligne, ou = l.texteMiseEnPlace, d = <String>[];
    if (l.placement == 'garage_in') {
      if (l.estime) {
        d.add(
          'mise en place $ou (estimation : $dureeGarageParDefaut min avant '
          'le départ)',
        );
      } else if (l.trainReutilisation.isNotEmpty) {
        d.add(
          'mise en place $ou (${l.trainReutilisation} à quai à '
          '${clockText(debut)})',
        );
      } else {
        d.add('mise en place $ou (à quai à ${clockText(debut)})');
      }
    } else if (l.placement == 'garage_out') {
      if (l.estime) {
        d.add(
          'part au garage (estimation : $dureeGarageParDefaut min après '
          "l'arrivée)",
        );
      } else if (l.trainReutilisation.isNotEmpty) {
        d.add('part au garage en ${l.trainReutilisation} à ${clockText(fin)}');
      } else {
        d.add('part au garage à ${clockText(fin)}');
      }
    }
    if (raccordeA.isNotEmpty) {
      d.add('raccordement prévu (OQP) avec ${raccordeA.join(', ')}');
    } else if (l.voieOccupee && !l.voieModifiee) {
      d.add('raccordement prévu (OQP)');
    }
    if (l.voieReutilisation.isNotEmpty &&
        l.voieReutilisation != l.voieProgramme) {
      d.add('réutilisation sur la voie ${l.voieReutilisation}');
    }
    if (l.materiel.isNotEmpty) d.add('matériel ${l.materiel}');
    if (l.divers.isNotEmpty) d.add(l.divers);
    for (final p in l.annulesPartiels) {
      d.add(
        p.role == 'depart'
            ? 'départ ${p.train} annulé'
            : 'arrivée ${p.train} annulée',
      );
    }
    return d;
  }
}

/// Applique aux lignes du programme les saisies manuelles du jour (les mêmes
/// que l'onglet Départs) : voie modifiée et train annulé. Même règle que
/// `apply_track_entries` du logiciel Windows : une voie saisie hors A–G et V
/// est signalée mais le train reste sur sa voie du programme. Une barre qui
/// réunit deux lignes Excel (voir lierMateriel) prend la première voie saisie
/// en suivant ses parties (le départ d'abord) ; elle n'est annulée que si
/// toutes ses lignes le sont, sinon les lignes annulées sont précisées.
List<LigneVoie> appliquerSaisies(List<LigneVoie> lignes, Saisies saisies) => [
  for (final l in lignes)
    () {
      final prevue = l.voieProgramme;
      final parties = l.partiesOuLigne;
      final annule = parties.every((p) => saisies.annules.contains(p.cle));
      final partiels = annule
          ? const <Partie>[]
          : [
              for (final p in parties)
                if (saisies.annules.contains(p.cle)) p,
            ];
      final voulue = parties
          .map((p) => (saisies.voies[p.cle] ?? '').trim())
          .firstWhere((v) => v.isNotEmpty, orElse: () => '');
      if (voulue.isEmpty) {
        return l.copier(
          voie: prevue,
          annule: annule,
          annulesPartiels: partiels,
        );
      }
      final voie = parseVoieQuelconque(voulue);
      if (voie == null || !voiesChoisissables.contains(voie)) {
        return l.copier(
          voie: prevue,
          annule: annule,
          voieDemandee: voulue,
          annulesPartiels: partiels,
        );
      }
      return l.copier(voie: voie, annule: annule, annulesPartiels: partiels);
    }(),
];

/// Deux barres qui ont la même arrivée (tête et queue d'un même train) ou le
/// même départ (matériels accrochés ensemble) ne sont pas en conflit.
bool _memeTrain(Occupation a, Occupation b) {
  final ga = a.ligne.groupeArrivee, gd = a.ligne.groupeDepart;
  return (ga != null && ga == b.ligne.groupeArrivee) ||
      (gd != null && gd == b.ligne.groupeDepart);
}

/// Vrai si [x], noté « OQP », se raccorde à [y] comme prévu : même voie au
/// programme, et [y] y est à quai quand [x] arrive, aux heures du programme.
/// Aux heures réelles ([reelX], [reelY] : débuts réels), l'ordre doit en plus
/// être gardé. Un train resté à quai à cause d'un retard, un autre mis là à la
/// main ou un 3e train qui arrive ensuite ne sont donc pas concernés. Comme
/// _joins du logiciel Windows.
bool seRaccorde(Occupation x, Occupation y, {double? reelX, double? reelY}) {
  if (!x.ligne.voieOccupee || x.ligne.voieProgramme != y.ligne.voieProgramme) {
    return false;
  }
  final g = x.ligne.groupeArrivee;
  if (g != null && g.isNotEmpty && g == y.ligne.groupeArrivee) {
    return false; // tête et queue d'un même train
  }
  if (y.type == TypeOccupation.depart) {
    // À quai avant son départ, depuis une heure inconnue.
    return x.debut <= y.debut && y.debut < x.fin;
  }
  return y.debut <= x.debut &&
      x.debut < y.fin &&
      (reelY ?? y.debut) <= (reelX ?? x.debut);
}

/// Lignes du tableau d'occupation : A à G, puis les autres voies trouvées
/// (ex. « V »), par ordre alphabétique.
List<String> lignesDuTableau(List<Occupation> occupations) => [
  ...(voies.toList()..sort()),
  ...(occupations.map((o) => o.voie).toSet().difference(voies).toList()
    ..sort()),
];

/// Calcule les occupations, triées par voie puis par heure de début, et
/// marque les chevauchements sur une même voie (un repère compte s'il tombe
/// strictement pendant le séjour d'un autre train), sauf un raccordement
/// prévu (voir [seRaccorde]).
List<Occupation> occupationsVoies(List<LigneVoie> lignes) {
  final resultat = <Occupation>[];
  for (final l in lignes) {
    final a = l.arrivee, d = l.depart;
    if (a == null && d == null) continue;
    final debut = a ?? d!;
    var fin = d ?? a!;
    if (fin < debut) fin += 1440; // départ après minuit
    resultat.add(
      Occupation(
        ligne: l,
        debut: debut,
        fin: fin,
        type: a != null && d != null
            ? TypeOccupation.sejour
            : d == null
            ? TypeOccupation.arrivee
            : TypeOccupation.depart,
      ),
    );
  }
  resultat.sort((x, y) {
    var c = x.voie.compareTo(y.voie);
    if (c == 0) c = x.debut.compareTo(y.debut);
    if (c == 0) c = x.fin.compareTo(y.fin);
    if (c == 0) c = x.train.compareTo(y.train);
    return c;
  });
  for (var i = 0; i < resultat.length; i++) {
    final a = resultat[i];
    for (var j = i + 1; j < resultat.length; j++) {
      final b = resultat[j];
      if (b.voie != a.voie) break;
      if (a.annule || b.annule) continue; // un train annulé libère la voie
      final aSurB = seRaccorde(a, b), bSurA = seRaccorde(b, a);
      if (aSurB) a.raccordeA.add(b.train);
      if (bSurA) b.raccordeA.add(a.train);
      if (aSurB || bSurA) continue; // raccordement prévu
      if (_memeTrain(a, b)) continue; // parties d'un même train
      if (a.debut < b.fin && b.debut < a.fin) {
        a.conflit = b.conflit = true;
        a.conflitsAvec.add(b.train);
        b.conflitsAvec.add(a.train);
      }
    }
  }
  return resultat;
}

/// Place d'une occupation dans le dessin : étendue horizontale en points
/// (barre ou repère, numéro du train compris, plus 4 points de marge) et
/// couloir dans sa voie.
class Placement {
  Placement(this.occupation, this.gauche, this.droite, this.texteDedans);
  final Occupation occupation;
  final double gauche;
  final double droite;
  final bool texteDedans; // numéro écrit dans la barre (sinon à côté)
  int couloir = 0;
}

/// Texte affiché à côté d'un repère ou dans une barre (« ⇄ » : voie
/// modifiée à la main).
String etiquette(Occupation o) {
  final marque = o.ligne.voieModifiee ? '⇄ ' : '';
  if (o.ligne.placement == 'garage_in') {
    return '$marque${o.ligne.texteMiseEnPlace} ▸ ${o.train}';
  }
  if (o.ligne.placement == 'garage_out') {
    return '$marque${o.train} ▸ ${o.ligne.texteMiseEnPlace}';
  }
  final train = '$marque${o.train}';
  return switch (o.type) {
    TypeOccupation.arrivee => '$train ▸',
    TypeOccupation.depart => '▸ $train',
    TypeOccupation.sejour => train,
  };
}

/// Met en page les occupations d'une voie : deux éléments dont les étendues
/// (numéros compris) se toucheraient vont dans des couloirs différents, pour
/// que rien ne se superpose, quel que soit le zoom. Renvoie les placements et
/// le nombre de couloirs.
(List<Placement>, int) disposer(
  List<Occupation> voie, {
  required double debut,
  required double zoom,
  required double Function(String texte) largeurTexte,
}) {
  double x(double m) => (m - debut) * zoom;
  final places = <Placement>[];
  for (final o in voie) {
    final xa = x(o.debut);
    final w = largeurTexte(etiquette(o));
    switch (o.type) {
      case TypeOccupation.sejour:
        final xb = x(o.fin) < xa + 3 ? xa + 3 : x(o.fin);
        final dedans = w + 6 <= xb - xa;
        places.add(Placement(o, xa, dedans ? xb : xb + 7 + w, dedans));
      case TypeOccupation.arrivee:
        places.add(Placement(o, xa - 2, xa + 9 + w, false));
      case TypeOccupation.depart:
        places.add(Placement(o, xa - 9 - w, xa + 2, false));
    }
  }
  places.sort((a, b) => a.gauche.compareTo(b.gauche));
  final finsCouloirs = <double>[];
  for (final p in places) {
    var n = finsCouloirs.indexWhere((f) => f <= p.gauche);
    if (n < 0) {
      finsCouloirs.add(p.droite);
      n = finsCouloirs.length - 1;
    } else {
      finsCouloirs[n] = p.droite;
    }
    p.couloir = n;
  }
  return (places, finsCouloirs.isEmpty ? 1 : finsCouloirs.length);
}
