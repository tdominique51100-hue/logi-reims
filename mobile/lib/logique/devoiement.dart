// Dévoiement (version 1.5.0) : heures réelles des barres de l'onglet Voies
// (retards compris), voies occupées par deux trains, convergences en heures
// réelles, et recherche des changements de voie qui les règlent en déplaçant
// le moins de trains possible. Mêmes règles et même départage que le logiciel
// Windows (effective_bars, track_problems, propose_devoiement…), vérifiés par
// le fichier devoiement_attendu.json écrit par le PC.
import 'dart:math' as math;

import 'departs.dart';
import 'programme.dart';
import 'reutilisation.dart';
import 'voie_v.dart';
import 'voies.dart';

/// Tri stable (l'ordre d'arrivée départage les égalités, comme sorted() du PC).
List<T> _trie<T>(Iterable<T> elements, int Function(T, T) compare) {
  final l = elements.indexed.toList();
  l.sort((a, b) {
    final c = compare(a.$2, b.$2);
    return c != 0 ? c : a.$1.compareTo(b.$1);
  });
  return [for (final e in l) e.$2];
}

/// « 1 changement », « 2 changements » (singulier pour 0 et 1).
String _pluriel(int n, String singulier, [String? pluriel]) =>
    '$n ${n < 2 ? singulier : (pluriel ?? '${singulier}s')}';

// --- Heures réelles ----------------------------------------------------------

/// Barre de l'onglet Voies aux heures réelles (retards compris).
class BarreReelle {
  BarreReelle({
    required this.occupation,
    required this.debut,
    required this.fin,
    required this.retardArrivee,
    required this.retardDepart,
    required this.figee,
    required this.passee,
    required this.partieArrivee,
    required this.partieDepart,
  });
  final Occupation occupation;
  final double debut; // minutes depuis minuit, retard compris
  final double fin; // peut dépasser 1440
  final int retardArrivee;
  final int retardDepart;

  /// Début réel passé : le train est à quai, sa voie ne change plus.
  final bool figee;

  /// Fin réelle passée : le train ne compte plus.
  final bool passee;
  final Partie? partieArrivee;
  final Partie? partieDepart;

  LigneVoie get ligne => occupation.ligne;
  String get cle => ligne.cle;
  String get train => ligne.train;
  String get voie => ligne.voie;
  bool get annule => ligne.annule;
}

/// (partieArrivee, partieDepart) d'une barre ; déduites de ses heures si elle
/// n'est pas passée par lierMateriel.
(Partie?, Partie?) _partiesDe(LigneVoie l) {
  if (l.parties.isNotEmpty) return (l.partieArrivee, l.partieDepart);
  Partie p(String role) => (cle: l.cle, role: role, train: l.train);
  return (
    l.arrivee != null ? p('arrivee') : null,
    l.depart != null ? p('depart') : null,
  );
}

/// Barres de l'occupation aux heures réelles.
///
/// [retardDe] donne le retard en minutes d'une ligne Excel (une avance compte
/// pour 0). L'arrivée est décalée du retard du train qui arrive, le départ du
/// retard du train qui part ; une mise en place (début sans arrivée) ne bouge
/// pas ; un départ au garage ou une réutilisation (fin sans départ) suit le
/// retard de l'arrivée. La barre garde au moins sa durée prévue,
/// [dureeGarageParDefaut] minutes au plus. Un repère est décalé en entier.
/// [maintenant] (minutes, null si le programme n'est pas du jour) : figée si
/// le début réel est passé, passée si la fin réelle l'est.
List<BarreReelle> barresReelles(
  List<Occupation> occupations,
  int Function(Partie) retardDe, {
  double? maintenant,
}) => [
  for (final o in occupations)
    () {
      final (pa, pd) = _partiesDe(o.ligne);
      final da = pa == null ? 0 : math.max(0, retardDe(pa));
      final dd = pd == null ? 0 : math.max(0, retardDe(pd));
      double debut, fin;
      if (o.type != TypeOccupation.sejour) {
        debut = fin = o.debut + (pa != null ? da : dd);
      } else {
        debut = o.debut + da;
        fin = o.fin + (pd != null ? dd : da);
        fin = math.max(
          fin,
          debut + math.min(o.fin - o.debut, dureeGarageParDefaut.toDouble()),
        );
      }
      return BarreReelle(
        occupation: o,
        debut: debut,
        fin: fin,
        retardArrivee: da,
        retardDepart: dd,
        figee: maintenant != null && debut <= maintenant,
        passee: maintenant != null && fin <= maintenant,
        partieArrivee: pa,
        partieDepart: pd,
      );
    }(),
];

/// Deux barres d'une même arrivée (tête et queue) ou d'un même départ
/// (matériels accrochés) ne sont pas en conflit.
bool _memeTrain(LigneVoie a, LigneVoie b) {
  final ga = a.groupeArrivee, gd = a.groupeDepart;
  return (ga != null && ga.isNotEmpty && ga == b.groupeArrivee) ||
      (gd != null && gd.isNotEmpty && gd == b.groupeDepart);
}

/// L'un des deux trains se raccorde à l'autre comme prévu (note « OQP »).
bool _raccordementPrevu(BarreReelle a, BarreReelle b) =>
    seRaccorde(a.occupation, b.occupation, reelX: a.debut, reelY: b.debut) ||
    seRaccorde(b.occupation, a.occupation, reelX: b.debut, reelY: a.debut);

/// Deux barres réelles en conflit si elles sont sur la même voie (annulées,
/// parties d'un même train, raccordements prévus et paires toutes deux passées
/// ne comptent pas).
bool _chevauchent(BarreReelle a, BarreReelle b) {
  if (a.annule || b.annule || (a.passee && b.passee)) return false;
  if (_memeTrain(a.ligne, b.ligne) || _raccordementPrevu(a, b)) return false;
  return a.debut < b.fin && b.debut < a.fin;
}

// --- Voies occupées ------------------------------------------------------------

/// Voie occupée par deux trains en même temps, en heures réelles.
class ProblemeVoie {
  ProblemeVoie(this.voie, this.plusTard, this.plusTot);
  final String voie;
  final BarreReelle plusTard; // le train qui arrive le plus tard
  final BarreReelle plusTot; // le train déjà à quai
  double get heure => plusTard.debut;
  String get id => '$voie|${plusTard.cle}|${plusTot.cle}';

  /// « 10:20 · Voie C occupée · 839653 (+20 min) arrive, 12345 est à quai
  /// jusqu'à 10:40 ». Le train qui arrive montre le retard de son arrivée ; le
  /// train à quai, le plus grand de ses deux retards.
  String get texte {
    String qui(BarreReelle b, int retard) =>
        retard > 0 ? '${b.train} (+$retard min)' : b.train;
    final verbe = plusTard.partieArrivee != null ? 'arrive' : 'occupe la voie';
    final resteA = math.max(plusTot.retardArrivee, plusTot.retardDepart);
    return '${clockText(plusTard.debut)} · Voie $voie occupée · '
        '${qui(plusTard, plusTard.retardArrivee)} $verbe, '
        '${qui(plusTot, resteA)} est à quai jusqu\'à ${clockText(plusTot.fin)}';
  }
}

ProblemeVoie _probleme(BarreReelle a, BarreReelle b) {
  final aApres =
      a.debut > b.debut ||
      (a.debut == b.debut && a.train.compareTo(b.train) > 0);
  return aApres ? ProblemeVoie(a.voie, a, b) : ProblemeVoie(a.voie, b, a);
}

/// Voies occupées par deux trains (voie V comprise), triées par heure.
List<ProblemeVoie> problemesVoies(List<BarreReelle> barres) {
  final ordre = _trie(barres, (x, y) {
    var c = x.voie.compareTo(y.voie);
    if (c == 0) c = x.debut.compareTo(y.debut);
    if (c == 0) c = x.fin.compareTo(y.fin);
    if (c == 0) c = x.train.compareTo(y.train);
    return c;
  });
  final resultat = <ProblemeVoie>[];
  for (var i = 0; i < ordre.length; i++) {
    for (var j = i + 1; j < ordre.length; j++) {
      if (ordre[j].voie != ordre[i].voie) break;
      if (_chevauchent(ordre[i], ordre[j])) {
        resultat.add(_probleme(ordre[i], ordre[j]));
      }
    }
  }
  return _trie(resultat, (x, y) {
    var c = x.heure.compareTo(y.heure);
    if (c == 0) c = x.voie.compareTo(y.voie);
    if (c == 0) c = x.plusTard.train.compareTo(y.plusTard.train);
    return c;
  });
}

// --- Convergences en heures réelles ----------------------------------------------

/// Convergences en heures réelles, sur la voie retenue de chaque barre (voies
/// A à G seulement, barres annulées exclues).
List<Convergence> convergencesReelles(
  List<BarreReelle> barres,
  double ecartMax,
) {
  final arrivees = <Circulation>[], departs = <Circulation>[];
  final vus = <String>{};
  for (final b in barres) {
    if (b.annule || !voies.contains(b.voie)) continue;
    for (final (partie, lieu, minutes, estArrivee) in [
      (b.partieArrivee, b.ligne.origine, b.debut, true),
      (b.partieDepart, b.ligne.terminus, b.fin, false),
    ]) {
      if (partie == null) continue;
      final numero = parseTrainNumber(partie.train);
      final endroit = lieu.trim();
      final zone = classifyZone(endroit);
      final marque = '$estArrivee|${numero?.$1}|${b.voie}|$minutes';
      if (numero == null || zone == null || !vus.add(marque)) continue;
      (estArrivee ? arrivees : departs).add(
        Circulation(
          train: numero.$1,
          parite: numero.$2 % 2 == 0 ? 'P' : 'I',
          voie: b.voie,
          lieu: endroit,
          zone: zone,
          minutes: minutes,
          cle: partie.cle,
          voieProgramme: b.ligne.voieProgramme,
        ),
      );
    }
  }
  return trouverConvergences(arrivees, departs, ecartMax);
}

/// Identité d'une paire pour savoir si un changement « crée » une
/// convergence : ses deux trains et leurs heures.
String identifiantPaire(Convergence c) =>
    '${c.arrivee.train}|${c.arrivee.minutes}|${c.depart.train}|${c.depart.minutes}';

// --- Trains déplaçables ------------------------------------------------------------

/// Train déplaçable d'un bloc (tête et queue, matériels accrochés).
class UniteDeplacable {
  UniteDeplacable({
    required this.id,
    required this.barres,
    required this.train,
    required this.voie,
    required this.voieProgramme,
    required this.debut,
    required this.fin,
    required this.retard,
    required this.figee,
    required this.deplacable,
  });
  final String id; // clé de sa première barre
  final List<BarreReelle> barres;
  final String train;
  final String voie;
  final String voieProgramme;
  final double debut;
  final double fin;
  final int retard;
  final bool figee; // à quai
  final bool deplacable; // ni à quai, ni passé, ni annulé

  /// Ligne Excel dont le retard se saisit dans la fiche : l'arrivée du train,
  /// sinon son départ (null pour une mise en place sans départ connu).
  Partie? get partieRetard =>
      barres.map((b) => b.partieArrivee).nonNulls.firstOrNull ??
      barres.map((b) => b.partieDepart).nonNulls.firstOrNull;

  /// « SEDAN → EPERNAY », « de SEDAN », « vers EPERNAY », ou le lieu d'une
  /// mise en place.
  String get trajet {
    final origine = barres
        .where((b) => b.partieArrivee != null && b.ligne.origine.isNotEmpty)
        .map((b) => b.ligne.origine)
        .firstOrNull;
    final terminus = barres
        .where((b) => b.partieDepart != null && b.ligne.terminus.isNotEmpty)
        .map((b) => b.ligne.terminus)
        .firstOrNull;
    if (origine != null && terminus != null) return '$origine → $terminus';
    if (origine != null) return 'de $origine';
    if (terminus != null) return 'vers $terminus';
    return barres
            .where((b) => b.ligne.placement.isNotEmpty)
            .map((b) => b.ligne.texteMiseEnPlace)
            .where((t) => t.isNotEmpty)
            .firstOrNull ??
        '';
  }

  /// Une barre du train a une voie saisie (onglets Départs, Voies, Dévoiement).
  bool get voieModifiee => barres.any((b) => b.ligne.voieModifiee);
}

/// Groupes d'indices reliés de proche en proche, dans l'ordre de leur plus
/// petit indice.
List<List<int>> _groupes(int n, List<(int, int)> liens) {
  final parent = List<int>.generate(n, (i) => i);
  int racine(int i) {
    while (parent[i] != i) {
      parent[i] = parent[parent[i]];
      i = parent[i];
    }
    return i;
  }

  for (final (i, j) in liens) {
    final ri = racine(i), rj = racine(j);
    if (ri != rj) parent[math.max(ri, rj)] = math.min(ri, rj);
  }
  final groupes = <int, List<int>>{};
  for (var i = 0; i < n; i++) {
    groupes.putIfAbsent(racine(i), () => []).add(i);
  }
  return groupes.values.toList();
}

/// Barres d'un même train (même voie et même passage), qui bougent ensemble.
List<List<int>> _indicesUnites(List<BarreReelle> barres) {
  final premier = <String, int>{};
  final liens = <(int, int)>[];
  for (final (i, b) in barres.indexed) {
    for (final g in [b.ligne.groupeArrivee, b.ligne.groupeDepart]) {
      if (g == null || g.isEmpty) continue;
      final k = '${b.voie}|$g';
      final p = premier[k];
      if (p != null) {
        liens.add((p, i));
      } else {
        premier[k] = i;
      }
    }
  }
  return _groupes(barres.length, liens);
}

UniteDeplacable _unite(List<BarreReelle> barres, List<int> indices) {
  final membres = [for (final i in indices) barres[i]];
  final tete = membres.first;
  final figee = membres.any((b) => b.figee);
  return UniteDeplacable(
    id: tete.cle,
    barres: membres,
    train: tete.train,
    voie: tete.voie,
    voieProgramme: tete.ligne.voieProgramme,
    debut: membres.map((b) => b.debut).reduce(math.min),
    fin: membres.map((b) => b.fin).reduce(math.max),
    retard: membres
        .map((b) => math.max(b.retardArrivee, b.retardDepart))
        .reduce(math.max),
    figee: figee,
    deplacable:
        !figee &&
        !membres.every((b) => b.passee) &&
        !membres.every((b) => b.annule),
  );
}

/// Trains déplaçables, triés par heure réelle.
List<UniteDeplacable> unitesDeplacables(List<BarreReelle> barres) =>
    _trie([for (final g in _indicesUnites(barres)) _unite(barres, g)], (a, b) {
      final c = a.debut.compareTo(b.debut);
      return c != 0 ? c : a.train.compareTo(b.train);
    });

// --- Recherche ------------------------------------------------------------------------

/// Paire d'indices codée en un entier (ordre identique à celui des couples).
const _m = 1 << 20;
int _paire(int i, int j) => i * _m + j;

class _Extremite {
  _Extremite(
    this.barre,
    this.unite,
    this.train,
    this.zone,
    this.minutes,
    this.matrice,
  );
  final int barre;
  final int unite;
  final String train;
  final String zone;
  final double minutes;
  final Set<(String, String)> matrice;
}

typedef _Souci = (double heure, int sorte, String voie, int paire);

int _compareSouci(_Souci a, _Souci b) {
  var c = a.$1.compareTo(b.$1);
  if (c == 0) c = a.$2.compareTo(b.$2);
  if (c == 0) c = a.$3.compareTo(b.$3);
  if (c == 0) c = a.$4.compareTo(b.$4);
  return c;
}

/// Clé de départage (comparée élément par élément, comme un tuple du PC).
class _Cle implements Comparable<_Cle> {
  _Cle(this.nombres, this.ordre);
  final List<int> nombres;
  final List<(double, String, String)> ordre;

  @override
  int compareTo(_Cle o) {
    for (var i = 0; i < nombres.length; i++) {
      final c = nombres[i].compareTo(o.nombres[i]);
      if (c != 0) return c;
    }
    for (var i = 0; i < math.min(ordre.length, o.ordre.length); i++) {
      var c = ordre[i].$1.compareTo(o.ordre[i].$1);
      if (c == 0) c = ordre[i].$2.compareTo(o.ordre[i].$2);
      if (c == 0) c = ordre[i].$3.compareTo(o.ordre[i].$3);
      if (c != 0) return c;
    }
    return ordre.length.compareTo(o.ordre.length);
  }
}

/// Calculs de la recherche. Un « état » associe à chaque train déplacé
/// (indice d'unité) sa nouvelle voie.
class _Recherche {
  _Recherche(this.barres, double ecartMax) {
    final groupes = _indicesUnites(barres);
    unites = [for (final g in groupes) _unite(barres, g)];
    barresUnite = groupes;
    uniteDe = List<int>.filled(barres.length, 0);
    for (final (u, indices) in groupes.indexed) {
      for (final i in indices) {
        uniteDe[i] = u;
      }
    }
    base = [for (final u in unites) u.voie];
    // Paires de barres qui se chevauchent dans le temps, quelle que soit la voie.
    partenaires = List.generate(barres.length, (_) => <int>[]);
    final ordre = _trie(
      List<int>.generate(barres.length, (i) => i),
      (a, b) => barres[a].debut.compareTo(barres[b].debut),
    );
    for (var x = 0; x < ordre.length; x++) {
      final i = ordre[x];
      for (final j in ordre.skip(x + 1)) {
        if (barres[j].debut >= barres[i].fin) break;
        if (_chevauchent(barres[i], barres[j])) {
          partenaires[i].add(j);
          partenaires[j].add(i);
        }
      }
    }
    // Raccordements prévus (paires d'unités d'une même voie) : à garder ensemble.
    for (var i = 0; i < barres.length; i++) {
      for (var j = 0; j < i; j++) {
        final a = barres[i], b = barres[j], u = uniteDe[i], v = uniteDe[j];
        if (u != v &&
            a.voie == b.voie &&
            !a.annule &&
            !b.annule &&
            _raccordementPrevu(a, b)) {
          raccordements.add(_paire(math.min(u, v), math.max(u, v)));
        }
      }
    }
    // Arrivées et départs (une fois par unité, train et heure).
    final vus = <String>{};
    for (final (i, b) in barres.indexed) {
      if (b.annule) continue;
      for (final (partie, lieu, minutes, liste, nom) in [
        (b.partieArrivee, b.ligne.origine, b.debut, arrivees, 'a'),
        (b.partieDepart, b.ligne.terminus, b.fin, departs, 'd'),
      ]) {
        if (partie == null) continue;
        final numero = parseTrainNumber(partie.train);
        final zone = classifyZone(lieu.trim());
        final marque = '$nom|${uniteDe[i]}|${numero?.$1}|$minutes';
        if (numero == null || zone == null || !vus.add(marque)) continue;
        liste.add(
          _Extremite(
            i,
            uniteDe[i],
            numero.$1,
            zone,
            minutes,
            numero.$2 % 2 == 0 ? matriceP : matriceI,
          ),
        );
      }
    }
    // Paires arrivée/départ assez proches pour converger (selon les voies).
    convPartenaires = List.generate(arrivees.length, (_) => <int>[]);
    convParDepart = List.generate(departs.length, (_) => <int>[]);
    for (final (a, arr) in arrivees.indexed) {
      for (final (d, dep) in departs.indexed) {
        if (arr.train != dep.train &&
            arr.zone != dep.zone &&
            (arr.minutes - dep.minutes).abs() <= ecartMax) {
          convPartenaires[a].add(d);
          convParDepart[d].add(a);
        }
      }
    }
    arriveesUnite = List.generate(unites.length, (_) => <int>[]);
    departsUnite = List.generate(unites.length, (_) => <int>[]);
    for (final (a, arr) in arrivees.indexed) {
      arriveesUnite[arr.unite].add(a);
    }
    for (final (d, dep) in departs.indexed) {
      departsUnite[dep.unite].add(d);
    }
    // Voies occupées et convergences des voies actuelles (point de départ).
    for (var i = 0; i < barres.length; i++) {
      for (final j in partenaires[i]) {
        if (base[uniteDe[i]] == base[uniteDe[j]]) {
          b0.add(_paire(math.min(i, j), math.max(i, j)));
        }
      }
    }
    for (var a = 0; a < arrivees.length; a++) {
      for (final d in convPartenaires[a]) {
        if (_converge(const {}, a, d)) c0.add(_paire(a, d));
      }
    }
  }

  final List<BarreReelle> barres;
  late final List<UniteDeplacable> unites;
  late final List<List<int>> barresUnite;
  late final List<int> uniteDe;
  late final List<String> base;
  late final List<List<int>> partenaires;
  final arrivees = <_Extremite>[];
  final departs = <_Extremite>[];
  late final List<List<int>> convPartenaires;
  late final List<List<int>> convParDepart;
  late final List<List<int>> arriveesUnite;
  late final List<List<int>> departsUnite;
  final b0 = <int>{};
  final c0 = <int>{};
  final raccordements = <int>{};

  String voie(Map<int, String> etat, int u) => etat[u] ?? base[u];

  /// Voies occupées dans un état.
  Set<int> conflits(Map<int, String> etat) {
    if (etat.isEmpty) return b0;
    final r = {
      for (final p in b0)
        if (!etat.containsKey(uniteDe[p ~/ _m]) &&
            !etat.containsKey(uniteDe[p % _m]))
          p,
    };
    for (final u in etat.keys) {
      for (final i in barresUnite[u]) {
        final vi = voie(etat, uniteDe[i]);
        for (final j in partenaires[i]) {
          if (voie(etat, uniteDe[j]) == vi) {
            r.add(_paire(math.min(i, j), math.max(i, j)));
          }
        }
      }
    }
    return r;
  }

  bool _converge(Map<int, String> etat, int a, int d) => arrivees[a].matrice
      .contains((voie(etat, arrivees[a].unite), voie(etat, departs[d].unite)));

  /// Convergences (heures réelles) dans un état.
  Set<int> convergences(Map<int, String> etat) {
    if (etat.isEmpty) return c0;
    final r = {
      for (final p in c0)
        if (!etat.containsKey(arrivees[p ~/ _m].unite) &&
            !etat.containsKey(departs[p % _m].unite))
          p,
    };
    for (final u in etat.keys) {
      for (final a in arriveesUnite[u]) {
        for (final d in convPartenaires[a]) {
          if (_converge(etat, a, d)) r.add(_paire(a, d));
        }
      }
      for (final d in departsUnite[u]) {
        for (final a in convParDepart[d]) {
          if (_converge(etat, a, d)) r.add(_paire(a, d));
        }
      }
    }
    return r;
  }

  double heureConflit(int p) =>
      math.max(barres[p ~/ _m].debut, barres[p % _m].debut);

  /// Ce qui empêche un état d'être une solution pour un groupe : un problème
  /// du groupe encore là, une voie occupée nouvelle, une convergence créée, un
  /// raccordement prévu séparé.
  List<_Souci> soucis(Map<int, String> etat, Set<int> groupe) {
    final r = <_Souci>[
      for (final p in conflits(etat))
        if (groupe.contains(p) || !b0.contains(p))
          (heureConflit(p), 0, voie(etat, uniteDe[p ~/ _m]), p),
      for (final p in convergences(etat))
        if (!c0.contains(p)) (arrivees[p ~/ _m].minutes, 1, '', p),
      for (final p in raccordements)
        if (voie(etat, p ~/ _m) != voie(etat, p % _m))
          (math.max(unites[p ~/ _m].debut, unites[p % _m].debut), 2, '', p),
    ];
    r.sort(_compareSouci);
    return r;
  }

  List<int> unitesDuSouci(_Souci s) {
    final p = s.$4;
    final us = s.$2 == 0
        ? {uniteDe[p ~/ _m], uniteDe[p % _m]}
        : s.$2 == 2
        ? {p ~/ _m, p % _m}
        : {arrivees[p ~/ _m].unite, departs[p % _m].unite};
    return _trie(us.toList()..sort(), (a, b) {
      final c = unites[a].debut.compareTo(unites[b].debut);
      return c != 0 ? c : unites[a].train.compareTo(unites[b].train);
    });
  }

  List<int> changees(Map<int, String> etat, Map<int, String> depart) => [
    for (final u in {...etat.keys, ...depart.keys})
      if (voie(etat, u) != voie(depart, u)) u,
  ];

  /// Départage : le moins de changements, de trains sur V, de trains à
  /// l'heure déplacés, de convergences, puis un ordre fixe.
  _Cle cleDepartage(Map<int, String> etat, Map<int, String> depart) {
    final ch = changees(etat, depart);
    return _Cle(
      [
        ch.length,
        ch.where((u) => voie(etat, u) == voieManuelle).length,
        ch.where((u) => unites[u].retard == 0).length,
        convergences(etat).length,
      ],
      [for (final u in ch) (unites[u].debut, unites[u].train, voie(etat, u))]
        ..sort((a, b) {
          var c = a.$1.compareTo(b.$1);
          if (c == 0) c = a.$2.compareTo(b.$2);
          if (c == 0) c = a.$3.compareTo(b.$3);
          return c;
        }),
    );
  }

  static String _memo(Map<int, String> etat) =>
      ([for (final e in etat.entries) '${e.key}=${e.value}']..sort()).join(',');

  /// (état retenu, statut) pour un groupe, depuis l'état [depart].
  (Map<int, String>, String) resoudre(
    Map<int, String> depart,
    Set<int> groupe,
    int maxChangements,
  ) {
    final initial = conflits(depart).intersection(groupe).length;
    if (soucis(depart, groupe).isEmpty) return (depart, 'ok');
    (_Cle, int, Map<int, String>)? meilleurPartiel;
    for (var profondeur = 1; profondeur <= maxChangements; profondeur++) {
      final solutions = <Map<int, String>>[];
      final vus = <String, int>{};
      void explorer(Map<int, String> etat, int reste) {
        final cle = _memo(etat);
        if ((vus[cle] ?? -1) >= reste) return;
        vus[cle] = reste;
        final s = soucis(etat, groupe);
        if (s.isEmpty) {
          solutions.add(Map.of(etat));
          return;
        }
        final restants = conflits(etat).intersection(groupe).length;
        if (restants < initial &&
            s.every((x) => x.$2 == 0 && groupe.contains(x.$4))) {
          final c = cleDepartage(etat, depart);
          final m = meilleurPartiel;
          if (m == null ||
              restants < m.$2 ||
              (restants == m.$2 && c.compareTo(m.$1) < 0)) {
            meilleurPartiel = (c, restants, Map.of(etat));
          }
        }
        if (reste == 0) return;
        for (final u in unitesDuSouci(s.first)) {
          if (!unites[u].deplacable) continue;
          for (final v in voiesChoisissables) {
            if (v == voie(etat, u)) continue;
            final nouvel = Map.of(etat);
            if (v == base[u]) {
              nouvel.remove(u);
            } else {
              nouvel[u] = v;
            }
            explorer(nouvel, reste - 1);
          }
        }
      }

      explorer(Map.of(depart), profondeur);
      if (solutions.isNotEmpty) {
        var meilleure = solutions.first;
        var cle = cleDepartage(meilleure, depart);
        for (final s in solutions.skip(1)) {
          final c = cleDepartage(s, depart);
          if (c.compareTo(cle) < 0) (meilleure, cle) = (s, c);
        }
        return (meilleure, 'ok');
      }
    }
    final m = meilleurPartiel;
    if (m != null) return (m.$3, 'partiel');
    return (depart, 'aucune');
  }
}

// --- Proposition -----------------------------------------------------------------------

class ChangementVoie {
  ChangementVoie(this.unite, this.de, this.vers);
  final UniteDeplacable unite;
  final String de;
  final String vers;
  String get texte => '${unite.train} : voie $de → $vers';
}

class Proposition {
  Proposition({
    required this.changements,
    required this.restants,
    required this.statuts,
    required this.texte,
    required this.signature,
    this.lignes = const [],
    this.problemesRestants = const [],
  });
  final List<ChangementVoie> changements;
  final int restants; // problèmes non réglés
  final List<String> statuts; // par groupe : ok, partiel ou aucune
  final String texte;
  final String signature; // empreinte des barres (proposition périmée ?)
  final List<String> lignes; // « 839653 : voie C → E » par changement
  final List<ProblemeVoie> problemesRestants;
}

bool _serecoupent(UniteDeplacable a, UniteDeplacable b) =>
    a.debut < b.fin && b.debut < a.fin;

List<ChangementVoie> _triChangements(List<ChangementVoie> l) =>
    _trie(l, (a, b) {
      final c = a.unite.debut.compareTo(b.unite.debut);
      return c != 0 ? c : a.unite.train.compareTo(b.unite.train);
    });

/// Proposition de dévoiement : règle les voies occupées en déplaçant le moins
/// de trains possible, sans créer de voie occupée ni de convergence
/// ([maxChangements] au plus par groupe de problèmes). Les groupes sont
/// résolus dans l'ordre des heures, chacun à partir des changements retenus
/// pour les précédents.
Proposition proposerDevoiement(
  List<BarreReelle> barres,
  double ecartMax, {
  int maxChangements = 3,
}) {
  final r = _Recherche(barres, ecartMax);
  final signature = signatureBarres(barres);
  final problemes = _trie(r.b0, (p, q) {
    var c = r.heureConflit(p).compareTo(r.heureConflit(q));
    if (c == 0) c = barres[p ~/ _m].voie.compareTo(barres[q ~/ _m].voie);
    if (c == 0) c = p.compareTo(q);
    return c;
  });
  if (problemes.isEmpty) {
    return Proposition(
      changements: const [],
      restants: 0,
      statuts: const [],
      texte: 'Aucun dévoiement nécessaire',
      signature: signature,
    );
  }
  final unites = r.unites;
  final essayes = [
    for (final p in problemes)
      () {
        final propres = {r.uniteDe[p ~/ _m], r.uniteDe[p % _m]};
        // Deux trains à quai (ou passés) : rien à essayer. Problème laissé
        // seul, pour ne pas bloquer la recherche des problèmes voisins.
        if (!propres.any((u) => unites[u].deplacable)) return <int>{};
        return {
          for (final u in propres)
            if (unites[u].deplacable) u,
          for (final (v, unite) in unites.indexed)
            if (unite.deplacable &&
                propres.any((u) => _serecoupent(unite, unites[u])))
              v,
        };
      }(),
  ];
  final liens = [
    for (var x = 0; x < problemes.length; x++)
      for (var y = x + 1; y < problemes.length; y++)
        if (essayes[x].intersection(essayes[y]).isNotEmpty) (x, y),
  ];
  var etat = <int, String>{};
  final statuts = <String>[];
  final restantsListe = <ProblemeVoie>[];
  for (final indices in _groupes(problemes.length, liens)) {
    final groupe = {for (final x in indices) problemes[x]};
    final (nouvel, statut) = r.resoudre(Map.of(etat), groupe, maxChangements);
    etat = nouvel;
    statuts.add(statut);
    for (final p in r.conflits(etat).intersection(groupe).toList()..sort()) {
      restantsListe.add(_probleme(barres[p ~/ _m], barres[p % _m]));
    }
  }
  final changements = _triChangements([
    for (final e in etat.entries)
      ChangementVoie(unites[e.key], r.base[e.key], e.value),
  ]);
  final restants = restantsListe.length;
  final lignes = [for (final c in changements) c.texte];
  final String texte;
  if (restants == 0) {
    texte = [
      _pluriel(changements.length, 'changement'),
      ...lignes,
      'aucune convergence créée',
    ].join(' · ');
  } else if (changements.isNotEmpty) {
    texte = 'Solution partielle : il reste ${_pluriel(restants, 'problème')}';
  } else if (restants == 1) {
    texte = 'Aucune voie libre trouvée pour ce problème';
  } else {
    texte = 'Aucune voie libre trouvée pour ces problèmes';
  }
  return Proposition(
    changements: changements,
    restants: restants,
    statuts: statuts,
    texte: texte,
    signature: signature,
    lignes: lignes,
    problemesRestants: restantsListe,
  );
}

/// Effet du déplacement d'un train ([uniteId]) sur la voie [voie] :
/// problèmes réglés, voies occupées et convergences créées, et la phrase
/// « Voie E : règle 1 problème · ne crée aucune voie occupée · ne crée
/// aucune convergence ».
({int regles, int nouveauxProblemes, int nouvellesConvergences, String texte})
effetChangement(
  List<BarreReelle> barres,
  String uniteId,
  String voie,
  double ecartMax,
) {
  final r = _Recherche(barres, ecartMax);
  final u = r.unites.indexWhere((x) => x.id == uniteId);
  final etat = u < 0 || voie == r.base[u] ? <int, String>{} : {u: voie};
  final apres = r.conflits(etat), conv = r.convergences(etat);
  final regles = r.b0.difference(apres).length;
  final nouveaux = apres.difference(r.b0).length;
  final creees = conv.difference(r.c0).length;
  final morceaux = [
    regles > 0
        ? 'règle ${_pluriel(regles, 'problème')}'
        : 'ne règle aucun problème',
    nouveaux > 0
        ? 'crée ${_pluriel(nouveaux, 'voie occupée', 'voies occupées')}'
        : 'ne crée aucune voie occupée',
    creees > 0
        ? 'crée ${_pluriel(creees, 'convergence')}'
        : 'ne crée aucune convergence',
  ];
  return (
    regles: regles,
    nouveauxProblemes: nouveaux,
    nouvellesConvergences: creees,
    texte: 'Voie $voie : ${morceaux.join(' · ')}',
  );
}

/// Empreinte des données d'une proposition : elle change si une voie, un
/// retard ou une annulation change (la proposition est alors périmée).
String signatureBarres(List<BarreReelle> barres) => [
  for (final b in barres) '${b.cle}|${b.voie}|${b.debut}|${b.fin}|${b.annule}',
].join('\n');

/// Écrit la nouvelle voie de chaque train déplacé sur toutes ses lignes Excel
/// (comme l'onglet Voies ; la voie du programme efface la saisie).
void appliquerDevoiement(Saisies saisies, List<ChangementVoie> changements) {
  for (final c in changements) {
    for (final b in c.unite.barres) {
      for (final cle in b.ligne.cles) {
        if (c.vers == b.ligne.voieProgramme) {
          saisies.voies.remove(cle);
        } else {
          saisies.voies[cle] = c.vers;
        }
      }
    }
  }
}
