// Tests de la logique de l'appli. Les résultats attendus (attendu_windows.json)
// ont été produits par le logiciel Windows sur le même programme de
// démonstration : l'appli doit trouver exactement la même chose.
// À lancer avec TZ=Europe/Paris.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logi_reims/logique/departs.dart';
import 'package:logi_reims/logique/programme.dart';
import 'package:logi_reims/logique/gare_en_direct.dart';

void main() {
  final octets = File('test/donnees/programme_demo.xlsx').readAsBytesSync();
  final attendu = jsonDecode(
    File('test/donnees/attendu_windows.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  // Relevé Carto Tchoo de démonstration (même journée que le programme) et
  // vraie réponse de api.tchoo.net pour Reims (testée aussi sur Windows).
  final releve = jsonDecode(
    File('test/donnees/carto_tchoo_demo_2026-12-02.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  final releveReel = jsonDecode(
    File('test/donnees/carto_tchoo_reims.json').readAsStringSync(),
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
  const niveaux = {
    Niveau.ok: 'ok',
    Niveau.info: 'info',
    Niveau.avertissement: 'warn',
    Niveau.alerte: 'alert',
  };
  void memesLignes(ResultatComparaison r, Map<String, dynamic> attendus) {
    expect([
      for (final l in r.lignes) [l.sens, l.train, l.constat, niveaux[l.niveau]],
    ], attendus['lignes']);
    expect(r.horsFenetre, attendus['hors']);
    expect(r.passes, attendus['passes']);
  }

  test('comparaison Carto Tchoo identique au logiciel Windows', () {
    final tableau = lireTableau(releve);
    expect(tableau.retards, attendu['retards']);
    memesLignes(comparer(prog, tableau, 8 * 60 + 30), {
      'lignes': attendu['comparaison'],
      'hors': attendu['hors'],
      'passes': attendu['passes'],
    });
  });

  test('vraie réponse Carto Tchoo lue comme sur Windows', () {
    final reel = attendu['carto_tchoo_reel'] as Map<String, dynamic>;
    final tableau = lireTableau(releveReel);
    expect(tableau.retards, reel['retards']);
    expect(tableau.causes, reel['causes']);
    expect(tableau.causes['839210'], "Réutilisation d'un train");
    expect({
      for (final e in tableau.departs.entries)
        e.key: [e.value.heure, e.value.voie, e.value.lieu],
    }, reel['departs']);
    expect({
      for (final e in tableau.arrivees.entries)
        e.key: [e.value.heure, e.value.voie, e.value.lieu, e.value.arrive],
    }, reel['arrivees']);
    // Train de passage : arrivée 12:30, départ 12:36 → on retient le départ.
    expect(tableau.departs['839726']!.heure, '12:36');
    memesLignes(
      comparer(prog, tableau, 12 * 60 + 25),
      reel['a_12h25'] as Map<String, dynamic>,
    );
    memesLignes(
      comparer(const [], tableau, 12 * 60 + 25, programmeCharge: false),
      reel['sans_programme_12h25'] as Map<String, dynamic>,
    );
  });

  test('Carto Tchoo : réponse vide ou invalide', () {
    expect(lireTableau(null).nombre, 0);
    final t = lireTableau({
      'delayed': <Object>[],
      'departures': [
        {'num': 'x'},
      ],
    });
    expect((t.nombre, t.retards.isEmpty), (0, true));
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
      expect(d2716.origineRetard, 'Carto Tchoo');
      final avecCause = calculerDeparts(
        programme: programme,
        zone: 'Toutes les zones',
        retardsSource: {'2716': 5},
        causesSource: {'2716': 'Travaux en cours'},
        saisies: Saisies(),
        maintenant: maintenant,
      );
      final d2716Cause = avecCause.firstWhere((d) => d.train == '2716');
      // La cause d'abord, la source entre parenthèses (comme sur le PC).
      expect(d2716Cause.origineRetard, 'Travaux en cours (Carto Tchoo)');
      final alerte2716 = calculerAlertes(
        departs: [d2716Cause],
        convergences: const [],
        jourProgramme: programme.date!,
      ).single;
      expect(
        alerte2716.texte,
        endsWith(' · retard +5 min · Travaux en cours (Carto Tchoo)'),
      );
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

  test('Carto Tchoo : adresse interrogée et message en cas d\'échec', () async {
    final adresses = <Uri>[];
    final faux = clientFaux((url) {
      adresses.add(url);
      return jsonEncode(releveReel);
    });
    final tableau = await telechargerTableau(client: faux);
    expect(tableau.retards['839210'], 15);
    expect(
      adresses.single.toString(),
      'https://api.tchoo.net/api/carto.php?action=deparr&uic=87171009',
    );

    final erreur = clientFaux((_) => throw Exception('HTTP 403'));
    expect(
      () => telechargerTableau(client: erreur),
      throwsA(
        predicate((e) => '$e'.contains('Carto Tchoo inaccessible (HTTP 403)')),
      ),
    );
    final illisible = clientFaux((_) => '<html>page de blocage</html>');
    expect(
      () => telechargerTableau(client: illisible),
      throwsA(predicate((e) => '$e'.contains('Réponse Carto Tchoo illisible'))),
    );
  });

  test('arrivée signalée par Carto Tchoo : train retiré de la comparaison', () {
    final tableau = lireTableau({
      'arrivals': [
        {
          'num': '839921',
          'debut': '12:36:00',
          'localite': 'Épernay',
          'platform': 'B',
          'has_arrived': true,
        },
        {
          'num': '839923',
          'debut': '12:50:00',
          'localite': 'Épernay',
          'platform': 'B',
          'has_arrived': false,
        },
      ],
    });
    final r = comparer(
      [
        TrainProgramme('Arrivée', '839921', 756, 'B', 'Épernay'),
        TrainProgramme('Arrivée', '839923', 770, 'B', 'Épernay'),
      ],
      tableau,
      12 * 60 + 30,
    );
    expect(r.passes, 1);
    expect(r.lignes.single.train, '839923');
    expect(r.lignes.single.constat, 'Concordant');
  });

  test('lien vers la gare sur Carto Tchoo', () {
    expect(urlGare(uicReims), 'https://carto.tchoo.net/station/Reims');
    expect(urlGare('87171926'), 'https://carto.tchoo.net/station/8717192');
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

  // Comme test_une_seule_ligne_affichee_meme_si_la_premiere_est_incomplete (PC).
  test('train de deux rames : affiché même si la 1re ligne est incomplète', () {
    DepartProgramme ligne(int n, String? terminus) =>
        DepartProgramme('P', n, 100, 0.5, 'F', terminus);
    List<(String, String)> lignes(
      List<DepartProgramme> liste, [
      String zone = 'Toutes les zones',
    ]) => [
      for (final d in calculerDeparts(
        programme: Programme(
          date: null,
          arrivees: const [],
          departs: const [],
          lignesIgnorees: 0,
          listeDeparts: liste,
        ),
        zone: zone,
        retardsSource: const {},
        saisies: Saisies(),
        maintenant: DateTime(2026, 12, 23, 11),
      ))
        (d.cle, d.terminus),
    ];
    final (a, b) = (ligne(5, 'EPERNAY'), ligne(6, 'SEDAN'));
    expect(lignes([a, b]), [('P:5:100', 'EPERNAY')]);
    expect(lignes([ligne(5, null), b]), [('P:6:100', 'SEDAN')]);
    expect(lignes([a, b], 'Zone 1'), [('P:6:100', 'SEDAN')]);
  });
}

/// Faux client HTTP : renvoie le texte donné pour chaque adresse.
/// Faux serveur : réponse encodée en UTF-8 (accents des noms de gares).
MockClient clientFaux(String Function(Uri) reponse) => MockClient(
  (requete) async =>
      http.Response.bytes(utf8.encode(reponse(requete.url)), 200),
);
