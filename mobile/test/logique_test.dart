// Tests de la logique de l'appli. Les résultats attendus (attendu_windows.json)
// ont été produits par le logiciel Windows sur le même programme de
// démonstration : l'appli doit trouver exactement la même chose.
// À lancer avec TZ=Europe/Paris (heures du relevé TrainTracker24 de Reims).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logi_reims/logique/departs.dart';
import 'package:logi_reims/logique/programme.dart';
import 'package:logi_reims/logique/traintracker.dart';

void main() {
  final octets = File('test/donnees/programme_demo.xlsx').readAsBytesSync();
  final attendu = jsonDecode(
    File('test/donnees/attendu_windows.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  final releve = jsonDecode(
    File('test/donnees/traintracker24_reims_2026-12-02.json')
        .readAsStringSync(),
  ) as Map<String, dynamic>;
  final programme = lireProgramme(octets);
  final maintenant = DateTime(2026, 12, 2, 8, 30);

  test('lecture du programme identique au logiciel Windows', () {
    expect(programme.date, DateTime(2026, 12, 2));
    expect(programme.arrivees.length, attendu['arrivees']);
    expect(programme.departs.length, attendu['departs']);
    expect(programme.lignesIgnorees, attendu['ignorees']);
    expect(programme.listeDeparts.length, attendu['lignes_departs']);
  });

  test('convergences identiques au logiciel Windows', () {
    final conv = trouverConvergences(programme.arrivees, programme.departs, 5);
    expect([
      for (final c in conv)
        [c.arrivee.train, c.depart.train, c.arrivee.voie, c.depart.voie],
    ], attendu['convergences']);
  });

  test('comparaison TrainTracker24 identique au logiciel Windows', () {
    final tableau = lireTableau([releve], maintenant);
    expect(tableau.retards, {'2716': 5});
    final prog = <TrainProgramme>[
      for (final d in programme.listeDeparts)
        if (parseClock(d.heure) != null && normalizeTrain(d.train) != null)
          TrainProgramme(
            'Départ',
            texteCellule(d.train),
            parseClock(d.heure)!,
            texteCellule(d.voie),
            texteCellule(d.terminus),
          ),
      for (final a in programme.arrivees)
        TrainProgramme('Arrivée', a.train, a.minutes, a.voie, a.lieu),
    ];
    final r = comparer(prog, tableau, 8 * 60 + 30);
    const niveaux = {
      Niveau.ok: 'ok',
      Niveau.info: 'info',
      Niveau.avertissement: 'warn',
      Niveau.alerte: 'alert',
    };
    expect([
      for (final l in r.lignes) [l.sens, l.train, l.constat, niveaux[l.niveau]],
    ], attendu['comparaison']);
    expect(r.horsFenetre, attendu['hors']);
    expect(r.passes, attendu['passes']);
  });

  test(
    'départs : retard retenu, saisie manuelle, annulation, trains passés',
    () {
      final departs = calculerDeparts(
        programme: programme,
        zone: 'Toutes les zones',
        retardsSource: {'2716': 5},
        saisies: Saisies(),
        maintenant: maintenant,
      );
      final d2716 = departs.firstWhere((d) => d.train == '2716');
      expect(d2716.retard, 5);
      expect(d2716.origineRetard, 'TrainTracker24');
      expect(d2716.estime, DateTime(2026, 12, 2, 8, 50));
      expect(departs.every((d) => !d.estime.isBefore(maintenant)), isTrue);

      final saisies = Saisies(
        retards: {d2716.cle: 12},
        annules: {departs.first.cle},
      );
      final avecSaisies = calculerDeparts(
        programme: programme,
        zone: 'Toutes les zones',
        retardsSource: {'2716': 5},
        saisies: saisies,
        maintenant: maintenant,
      );
      final m2716 = avecSaisies.firstWhere((d) => d.train == '2716');
      expect((m2716.retard, m2716.origineRetard), (12, 'Saisie manuelle'));
      expect(
        avecSaisies.firstWhere((d) => d.cle == departs.first.cle).etat,
        EtatDepart.annule,
      );
    },
  );

  test('départs : filtre de zone et autre jour', () {
    final zone2 = calculerDeparts(
      programme: programme,
      zone: 'Zone 2',
      retardsSource: const {},
      saisies: Saisies(),
      maintenant: maintenant,
    );
    expect(zone2, isNotEmpty);
    expect(
      zone2.every((d) => d.terminus != 'Sedan' && d.terminus != 'Laon'),
      isTrue,
    );
    final lendemain = calculerDeparts(
      programme: programme,
      zone: 'Toutes les zones',
      retardsSource: const {},
      saisies: Saisies(),
      maintenant: DateTime(2026, 12, 3, 8, 30),
    );
    expect(lendemain, isEmpty);
  });

  test('alarmes : programmées, à afficher, déjà déclenchées', () {
    final departs = calculerDeparts(
      programme: programme,
      zone: 'Toutes les zones',
      retardsSource: const {},
      saisies: Saisies(),
      maintenant: maintenant,
    );
    final conv = trouverConvergences(programme.arrivees, programme.departs, 5);
    final alertes = calculerAlertes(
      departs: departs,
      convergences: conv,
      jourProgramme: programme.date!,
    );
    // Un départ à 08:33 est déjà dans sa fenêtre de 5 minutes à 08:30.
    final proche = DateTime(2026, 12, 2, 8, 33);
    final alerte = Alerte(
      cle: 'x',
      type: TypeAlerte.depart,
      debut: proche.subtract(const Duration(minutes: 5)),
      fin: proche,
      titre: 't',
      texte: 't',
    );
    final plan = planifier([...alertes, alerte], const {}, maintenant);
    expect(plan.aAfficher.map((a) => a.cle), contains('x'));
    expect(plan.aProgrammer.every((a) => a.debut.isAfter(maintenant)), isTrue);
    expect(
      plan.aProgrammer.where((a) => a.type == TypeAlerte.convergence).length,
      conv.where((c) => c.alerteA > 8 * 60 + 30).length,
    );
    expect(planifier([alerte], {'x'}, maintenant).aAfficher, isEmpty);
    expect(
      alerte.id,
      Alerte(
        cle: 'x',
        type: TypeAlerte.depart,
        debut: proche,
        fin: proche,
        titre: '',
        texte: '',
      ).id,
    );
  });

  test(
    'TrainTracker24 : téléchargement du lendemain le soir et fenêtre horaire',
    () async {
      final dates = <String>[];
      final faux = clientFaux((url) {
        dates.add(url.queryParameters['date']!);
        expect(url.path, '/api/stations/StopArea%3AOCE87171009/board');
        return '{"departures": [], "arrivals": []}';
      });
      await telechargerTableau(
        maintenant: DateTime(2026, 12, 8, 21, 0),
        client: faux,
      );
      expect(dates, ['20261208', '20261209']);
      dates.clear();
      await telechargerTableau(
        maintenant: DateTime(2026, 12, 8, 9, 0),
        client: faux,
      );
      expect(dates, ['20261208']);

      final erreur = clientFaux((_) => throw Exception('HTTP 403'));
      expect(
        () => telechargerTableau(
          maintenant: DateTime(2026, 12, 8, 9, 0),
          client: erreur,
        ),
        throwsA(
          predicate(
            (e) => '$e'.contains('TrainTracker24 inaccessible (HTTP 403)'),
          ),
        ),
      );
    },
  );

  test('suppression signalée dans la comparaison', () {
    final t = DateTime(2026, 12, 8, 8, 20).millisecondsSinceEpoch ~/ 1000;
    final tableau = lireTableau([
      {
        'departures': [
          {
            'trainNumber': '839268',
            'scheduled': t,
            'status': 'cancelled',
            'delaySec': 0,
            'destination': 'Laon',
          },
        ],
      },
    ], DateTime(2026, 12, 8, 8, 0));
    expect(tableau.retards, isEmpty);
    final r = comparer(
      [TrainProgramme('Départ', '839268', 500, 'F', 'Laon')],
      tableau,
      480,
    );
    expect(r.lignes.single.constat, startsWith('Supprimé'));
    expect(r.lignes.single.niveau, Niveau.alerte);
  });

  test('liens TrainTracker24', () {
    expect(
      urlTrain('839277'),
      'https://www.traintracker24.com/?train=839277&op=sncf',
    );
    expect(urlGare(uicReims), endsWith('/fr/data/stations/reims'));
  });

  test('saisies : enregistrement et relecture', () {
    final s = Saisies(retards: {'a': 3}, voies: {'b': 'C'}, annules: {'c'});
    final relu = Saisies.depuisJson(
      jsonDecode(jsonEncode(s.versJson())) as Map<String, dynamic>,
    );
    expect(relu.retards, {'a': 3});
    expect(relu.voies, {'b': 'C'});
    expect(relu.annules, {'c'});
  });
}

/// Faux client HTTP : renvoie le texte donné pour chaque adresse.
MockClient clientFaux(String Function(Uri) reponse) =>
    MockClient((requete) async => http.Response(reponse(requete.url), 200));
