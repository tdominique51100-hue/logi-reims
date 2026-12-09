// TrainTracker24 (www.traintracker24.com) : tableau des départs et arrivées
// de la gare, retards, voies, trains supprimés ; comparaison avec le
// programme. Mêmes règles que la version Windows « TrainTracker24 ».
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'programme.dart';

const tt24Base = 'https://www.traintracker24.com';
const uicReims = '87171009';
const fenetreAvant = 180; // minutes gardées avant l'heure actuelle
const fenetreApres = 300; // minutes gardées après (~5 h)

/// Circulation publiée par TrainTracker24.
class TrainPublie {
  TrainPublie({
    required this.train,
    required this.minutes,
    required this.voie,
    required this.lieu,
    required this.supprime,
  });
  final String train;
  final int minutes; // heure prévue, minutes depuis minuit
  final String voie;
  final String lieu; // terminus (départ) ou origine (arrivée)
  final bool supprime;
  String get heure => clockText(minutes.toDouble());
}

/// Tableau de la gare : retards (minutes) et circulations par sens.
class TableauGare {
  TableauGare({
    required this.retards,
    required this.departs,
    required this.arrivees,
  });
  final Map<String, int> retards;
  final Map<String, TrainPublie> departs;
  final Map<String, TrainPublie> arrivees;
  int get nombre => departs.length + arrivees.length;
}

/// Transforme les réponses JSON (jour courant, et lendemain le soir).
TableauGare lireTableau(List<Map<String, dynamic>> pages, DateTime maintenant) {
  final meilleur =
      <(String, String), (double, Map<String, dynamic>, DateTime)>{};
  for (final page in pages) {
    for (final sens in const ['departures', 'arrivals']) {
      final liste = page[sens];
      if (liste is! List) continue;
      for (final element in liste) {
        if (element is! Map<String, dynamic>) continue;
        final numero = normalizeTrain(element['trainNumber']);
        final prevu = element['scheduled'];
        if (numero == null || prevu is! num) continue;
        final quand = DateTime.fromMillisecondsSinceEpoch(prevu.toInt() * 1000);
        final ecart = quand.difference(maintenant).inSeconds / 60;
        if (ecart < -fenetreAvant || ecart > fenetreApres) continue;
        final cle = (sens, numero);
        final deja = meilleur[cle];
        if (deja != null && deja.$1.abs() <= ecart.abs()) continue;
        meilleur[cle] = (ecart, element, quand);
      }
    }
  }
  final retards = <String, int>{};
  final departs = <String, TrainPublie>{}, arrivees = <String, TrainPublie>{};
  meilleur.forEach((cle, valeur) {
    final (sens, numero) = cle;
    final (_, e, quand) = valeur;
    final supprime = '${e['status'] ?? ''}'.toLowerCase() == 'cancelled';
    final lieu = sens == 'departures' ? e['destination'] : e['origin'];
    final train = TrainPublie(
      train: numero,
      minutes: quand.hour * 60 + quand.minute,
      voie: '${e['platform'] ?? ''}'.trim().toUpperCase(),
      lieu: '${lieu ?? ''}'.trim(),
      supprime: supprime,
    );
    (sens == 'departures' ? departs : arrivees)[numero] = train;
    final retardSec = e['delaySec'];
    final retard = retardSec is num ? (retardSec / 60).round() : 0;
    if (retard > 0 && !supprime && retard > (retards[numero] ?? 0)) {
      retards[numero] = retard;
    }
  });
  return TableauGare(retards: retards, departs: departs, arrivees: arrivees);
}

String _date(DateTime d) =>
    '${d.year}${d.month.toString().padLeft(2, '0')}${d.day.toString().padLeft(2, '0')}';

/// Télécharge le tableau de la gare. Lève une exception avec un message
/// compréhensible en cas d'échec.
Future<TableauGare> telechargerTableau({
  String uic = uicReims,
  DateTime? maintenant,
  http.Client? client,
}) async {
  final now = maintenant ?? DateTime.now();
  final jours = [now];
  if (now.hour * 60 + now.minute + fenetreApres >= 1440) {
    jours.add(DateTime(now.year, now.month, now.day + 1));
  }
  final c = client ?? http.Client();
  final pages = <Map<String, dynamic>>[];
  try {
    for (final jour in jours) {
      final url = Uri.parse(
        '$tt24Base/api/stations/${Uri.encodeComponent('StopArea:OCE$uic')}/board',
      ).replace(queryParameters: {'date': _date(jour)});
      try {
        final r = await c
            .get(
              url,
              headers: {
                'Accept': 'application/json',
                'User-Agent': 'LogiReims-Android/1.0',
              },
            )
            .timeout(const Duration(seconds: 15));
        if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
        final donnees = jsonDecode(utf8.decode(r.bodyBytes));
        if (donnees is! Map<String, dynamic>) {
          throw Exception('réponse illisible');
        }
        pages.add(donnees);
      } catch (e) {
        if (pages.isNotEmpty) {
          break; // le lendemain manque : on garde aujourd'hui
        }
        throw Exception('TrainTracker24 inaccessible (${_cause(e)})');
      }
    }
  } finally {
    if (client == null) c.close();
  }
  return lireTableau(pages, now);
}

String _cause(Object e) {
  final t = e.toString();
  if (t.contains('TimeoutException')) return 'délai dépassé';
  if (t.contains('SocketException') || t.contains('Failed host lookup')) {
    return 'pas de connexion Internet';
  }
  return t.replaceFirst('Exception: ', '');
}

String urlTrain(String numero) => '$tt24Base/?train=$numero&op=sncf';
String urlGare(String uic) => uic == uicReims
    ? '$tt24Base/fr/data/stations/reims'
    : '$tt24Base/fr/carte-trains-temps-reel';

// ---------------------------------------------------------------------------
// Comparaison programme ↔ TrainTracker24
// ---------------------------------------------------------------------------

/// Train du programme à comparer.
class TrainProgramme {
  TrainProgramme(this.sens, this.train, this.minutes, this.voie, this.lieu);
  final String sens; // « Départ » ou « Arrivée »
  final String train;
  final double minutes;
  final String voie;
  final String lieu;
}

enum Niveau { ok, info, avertissement, alerte }

class LigneComparaison {
  LigneComparaison({
    required this.sens,
    required this.train,
    required this.programme,
    required this.publie,
    required this.retard,
    required this.constat,
    required this.niveau,
    required this.relatif,
  });
  final String sens;
  final String train;
  final TrainProgramme? programme;
  final TrainPublie? publie;
  final int retard;
  final String constat;
  final Niveau niveau;
  final double relatif; // minutes par rapport à maintenant (tri)
}

class ResultatComparaison {
  ResultatComparaison(this.lignes, this.horsFenetre, this.passes);
  final List<LigneComparaison> lignes;
  final int horsFenetre;
  final int passes;
}

/// Écart a − b en minutes, ramené dans [−720, 720] (passage de minuit).
double minutesDiff(double a, double b) {
  final d = (a - b) % 1440;
  return d > 720 ? d - 1440 : d;
}

/// Compare deux noms de gare de façon tolérante (accents, tirets, abréviations).
bool memeLieu(String a, String b) {
  String n(String s) =>
      plain(s)
          .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
          .trim()
          .replaceAll('saint ', 'st ');
  final pa = n(a), pb = n(b);
  if (pa.isEmpty || pb.isEmpty) return true;
  if (pa.contains(pb) || pb.contains(pa)) return true;
  final wa = pa.split(' ').first, wb = pb.split(' ').first;
  return (wa.length < wb.length ? wa.length : wb.length) >= 4 &&
      (wa.startsWith(wb) || wb.startsWith(wa));
}

/// Vrai si le train est déjà passé (heure + retard dépassée).
bool trainPasse(
  TrainProgramme? prog,
  TrainPublie? publie,
  int retard,
  double maintenant,
) {
  final reference = publie?.minutes.toDouble() ?? prog?.minutes;
  if (reference == null) return false;
  return minutesDiff(reference + retard, maintenant) < 0;
}

ResultatComparaison comparer(
  List<TrainProgramme> programme,
  TableauGare tableau,
  double maintenant, {
  bool programmeCharge = true,
}) {
  final lignes = <LigneComparaison>[];
  var hors = 0, passes = 0;
  for (final (sens, publies) in [
    ('Départ', tableau.departs),
    ('Arrivée', tableau.arrivees),
  ]) {
    final restant = Map<String, TrainPublie>.of(publies);
    final relatifs = [
      for (final t in restant.values)
        minutesDiff(t.minutes.toDouble(), maintenant),
    ];
    final bas = relatifs.isEmpty
        ? 0.0
        : relatifs.reduce((a, b) => a < b ? a : b);
    final haut = relatifs.isEmpty
        ? -1.0
        : relatifs.reduce((a, b) => a > b ? a : b);
    final vus = <String>{};
    final duSens = programme.where((p) => p.sens == sens).toList();
    final rang = {for (var i = 0; i < duSens.length; i++) duSens[i]: i};
    duSens.sort((a, b) {
      final c = minutesDiff(
        a.minutes,
        maintenant,
      ).compareTo(minutesDiff(b.minutes, maintenant));
      return c != 0 ? c : rang[a]!.compareTo(rang[b]!);
    });
    for (final p in duSens) {
      final numero = normalizeTrain(p.train);
      if (numero == null || !vus.add(numero)) continue;
      final rel = minutesDiff(p.minutes, maintenant);
      final publie = restant.remove(numero);
      final retard = tableau.retards[numero] ?? 0;
      if (trainPasse(p, publie, retard, maintenant)) {
        passes++;
        continue;
      }
      if (publie == null) {
        if (bas <= rel && rel <= haut) {
          lignes.add(
            LigneComparaison(
              sens: sens,
              train: numero,
              programme: p,
              publie: null,
              retard: retard,
              constat: 'Absent de TrainTracker24',
              niveau: Niveau.avertissement,
              relatif: rel,
            ),
          );
        } else {
          hors++;
        }
        continue;
      }
      final constats = <String>[];
      var niveau = Niveau.ok;
      final ecart = minutesDiff(publie.minutes.toDouble(), p.minutes);
      if (ecart.abs() >= 1) {
        constats.add(
          'Horaire différent (${ecart > 0 ? '+' : ''}${ecart.round()} min)',
        );
        niveau = Niveau.avertissement;
      }
      final voieProg =
          parseTrack(p.voie) ?? (p.voie.isEmpty ? '' : p.voie.toUpperCase()[0]);
      if (voieProg.isNotEmpty &&
          publie.voie.isNotEmpty &&
          voieProg != publie.voie[0]) {
        constats.add('Voie différente ($voieProg → ${publie.voie})');
        niveau = Niveau.alerte;
      }
      if (!memeLieu(p.lieu, publie.lieu)) {
        constats.add(
          sens == 'Départ' ? 'Terminus différent' : 'Origine différente',
        );
        if (niveau != Niveau.alerte) niveau = Niveau.avertissement;
      }
      if (retard > 0) {
        constats.insert(0, 'Retard +$retard min');
        if (retard >= 5) {
          niveau = Niveau.alerte;
        } else if (niveau == Niveau.ok) {
          niveau = Niveau.avertissement;
        }
      }
      if (publie.supprime) {
        constats.insert(0, 'Supprimé');
        niveau = Niveau.alerte;
      }
      lignes.add(
        LigneComparaison(
          sens: sens,
          train: numero,
          programme: p,
          publie: publie,
          retard: retard,
          constat: constats.isEmpty ? 'Concordant' : constats.join(' · '),
          niveau: niveau,
          relatif: rel,
        ),
      );
    }
    restant.forEach((numero, publie) {
      final rel = minutesDiff(publie.minutes.toDouble(), maintenant);
      final retard = tableau.retards[numero] ?? 0;
      if (trainPasse(null, publie, retard, maintenant)) {
        passes++;
        return;
      }
      final debut = [
        if (publie.supprime) 'Supprimé',
        if (retard > 0) 'Retard +$retard min',
      ];
      if (!programmeCharge) {
        lignes.add(
          LigneComparaison(
            sens: sens,
            train: numero,
            programme: null,
            publie: publie,
            retard: retard,
            constat: [...debut, 'Publié sur TrainTracker24'].join(' · '),
            niveau: Niveau.info,
            relatif: rel,
          ),
        );
        return;
      }
      lignes.add(
        LigneComparaison(
          sens: sens,
          train: numero,
          programme: null,
          publie: publie,
          retard: retard,
          constat: [...debut, 'Absent du programme Excel'].join(' · '),
          niveau: retard >= 5 || publie.supprime
              ? Niveau.alerte
              : Niveau.avertissement,
          relatif: rel,
        ),
      );
    });
  }
  // Tri stable (à égalité, l'ordre d'insertion est conservé, comme en Python).
  final ordre = {for (var i = 0; i < lignes.length; i++) lignes[i]: i};
  lignes.sort((a, b) {
    final c = a.relatif.compareTo(b.relatif);
    if (c != 0) return c;
    final s = a.sens.compareTo(b.sens);
    return s != 0 ? s : ordre[a]!.compareTo(ordre[b]!);
  });
  return ResultatComparaison(lignes, hors, passes);
}
