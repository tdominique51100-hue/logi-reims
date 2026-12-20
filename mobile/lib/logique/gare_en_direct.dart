// Carto Tchoo (carto.tchoo.net) : tableau des départs et arrivées de la gare
// pour les prochaines heures, retards (minutes et cause), voies ; comparaison
// avec le programme. Mêmes règles que la version Windows « Complet ».
//
// Jusqu'à la version 1.1.0, l'appli lisait TrainTracker24 : ce site a fermé
// son interface et interdit désormais l'accès automatisé sans accord écrit.
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'programme.dart';

const nomSource = 'Carto Tchoo';
const tchooApi = 'https://api.tchoo.net/api/carto.php';
const tchooCarteReims = 'https://carto.tchoo.net/station/Reims';
const uicReims = '87171009';

/// Circulation publiée par Carto Tchoo.
class TrainPublie {
  TrainPublie({
    required this.train,
    required this.minutes,
    required this.voie,
    required this.lieu,
    this.supprime = false,
    this.arrive = false,
  });
  final String train;
  final int minutes; // heure prévue, minutes depuis minuit
  final String voie;
  final String lieu; // terminus (départ) ou origine (arrivée)
  final bool supprime; // Carto Tchoo ne signale pas les suppressions
  final bool arrive; // arrivée déjà signalée en gare
  String get heure => clockText(minutes.toDouble());
}

/// Tableau de la gare : retards (minutes), causes et circulations par sens.
class TableauGare {
  TableauGare({
    required this.retards,
    required this.departs,
    required this.arrivees,
    this.causes = const {},
  });
  final Map<String, int> retards;
  final Map<String, String> causes; // cause du retard, quand elle est donnée
  final Map<String, TrainPublie> departs;
  final Map<String, TrainPublie> arrivees;
  int get nombre => departs.length + arrivees.length;
}

/// Transforme la réponse « deparr » de Carto Tchoo (même lecture que
/// `parse_tchoo_board` du logiciel Windows).
TableauGare lireTableau(Object? donnees) {
  final retards = <String, int>{}, causes = <String, String>{};
  final departs = <String, TrainPublie>{}, arrivees = <String, TrainPublie>{};
  if (donnees is! Map) {
    return TableauGare(retards: retards, departs: departs, arrivees: arrivees);
  }
  var enRetard = donnees['delayed'];
  if (enRetard is Map) enRetard = enRetard.values.toList();
  for (final e in enRetard is List ? enRetard : const []) {
    if (e is! Map) continue;
    final numero = normalizeTrain(e['numero']);
    final minutes = (double.tryParse('${e['min'] ?? 0}') ?? 0).truncate();
    if (numero != null && minutes > 0) {
      retards[numero] = minutes;
      final cause = '${e['cause'] ?? ''}'.trim();
      if (cause.isNotEmpty) causes[numero] = cause;
    }
  }
  for (final (sens, cible) in [
    ('departures', departs),
    ('arrivals', arrivees),
  ]) {
    final liste = donnees[sens];
    if (liste is! List) continue;
    for (final e in liste) {
      if (e is! Map) continue;
      final numero = normalizeTrain(e['num']);
      if (numero == null) continue;
      final double? minutes;
      final Object? lieu;
      if (sens == 'departures') {
        // « fin » = heure de départ de Reims ; terminus = dernière étape.
        minutes = parseClock(_texteOuNull(e['fin']) ?? e['debut']);
        final etapes = e['etapes'];
        lieu = etapes is List && etapes.isNotEmpty && etapes.last is Map
            ? (etapes.last as Map)['localite']
            : '';
      } else {
        // « debut » = heure d'arrivée à Reims ; « localite » = origine.
        minutes = parseClock(_texteOuNull(e['debut']) ?? e['fin']);
        lieu = e['localite'];
      }
      if (minutes == null) continue;
      cible[numero] = TrainPublie(
        train: numero,
        minutes: minutes.round(),
        voie: '${e['platform'] ?? ''}'.trim().toUpperCase(),
        lieu: '${lieu ?? ''}'.trim(),
        arrive: sens == 'arrivals' && e['has_arrived'] == true,
      );
    }
  }
  return TableauGare(
    retards: retards,
    causes: causes,
    departs: departs,
    arrivees: arrivees,
  );
}

/// Valeur non vide, sinon null (équivalent du « a or b » de Python).
Object? _texteOuNull(Object? v) =>
    v == null || (v is String && v.isEmpty) ? null : v;

/// Télécharge le tableau de la gare. Lève une exception avec un message
/// compréhensible en cas d'échec.
Future<TableauGare> telechargerTableau({
  String uic = uicReims,
  http.Client? client,
}) async {
  final c = client ?? http.Client();
  try {
    final url = Uri.parse(tchooApi)
        .replace(queryParameters: {'action': 'deparr', 'uic': uic});
    final Object? donnees;
    try {
      final r = await c
          .get(
            url,
            headers: {
              'Accept': 'application/json',
              'User-Agent': 'LogiReims-Android/1.1',
            },
          )
          .timeout(const Duration(seconds: 15));
      if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
      donnees = jsonDecode(utf8.decode(r.bodyBytes));
    } on FormatException {
      throw Exception('Réponse Carto Tchoo illisible');
    } catch (e) {
      throw Exception('Carto Tchoo inaccessible (${_cause(e)})');
    }
    if (donnees is! Map) throw Exception('Réponse Carto Tchoo illisible');
    return lireTableau(donnees);
  } finally {
    if (client == null) c.close();
  }
}

String _cause(Object e) {
  final t = e.toString();
  if (t.contains('TimeoutException')) return 'délai dépassé';
  if (t.contains('SocketException') || t.contains('Failed host lookup')) {
    return 'pas de connexion Internet';
  }
  return t.replaceFirst('Exception: ', '');
}

/// Page de la gare sur Carto Tchoo (carte des trains autour de la gare).
String urlGare(String uic) => uic == uicReims
    ? tchooCarteReims
    : 'https://carto.tchoo.net/station/${uic.length > 7 ? uic.substring(0, 7) : uic}';
// ---------------------------------------------------------------------------
// Comparaison programme ↔ Carto Tchoo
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

/// Trains du programme comparés à Carto Tchoo : tous les départs lus et toutes
/// les arrivées du programme, quelles que soient la voie (V comprise) et la
/// gare d'origine (même hors des zones de convergence) ; une seule arrivée par
/// train et par heure (tête et queue d'un même train). Comme
/// comparison_programme du logiciel Windows.
List<TrainProgramme> programmePourComparaison(Programme p) {
  final vues = <String>{};
  return [
    for (final d in p.listeDeparts)
      if (parseClock(d.heure) != null && normalizeTrain(d.train) != null)
        TrainProgramme(
          'Départ',
          texteCellule(d.train),
          parseClock(d.heure)!,
          texteCellule(d.voie),
          texteCellule(d.terminus),
        ),
    for (final l in p.lignesVoies)
      if (l.arrivee != null && vues.add('${l.train}@${l.arrivee}'))
        TrainProgramme(
          'Arrivée',
          l.train,
          l.arrivee!,
          l.voieProgramme,
          l.origine,
        ),
  ];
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

/// Vrai si le train est déjà passé : heure (celle de Carto Tchoo, sinon celle
/// du programme) + retard dépassée, ou arrivée signalée en gare.
bool trainPasse(
  TrainProgramme? prog,
  TrainPublie? publie,
  int retard,
  double maintenant,
) {
  if (publie?.arrive ?? false) return true;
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
              constat: 'Absent de $nomSource',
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
            constat: [...debut, 'Publié sur $nomSource'].join(' · '),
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
