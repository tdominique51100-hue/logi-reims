// Dévoiement (version 1.5.0) : l'appli doit calculer exactement comme le
// logiciel Windows (mêmes cas que tests/test_devoiement.py, et le fichier
// devoiement_attendu.json écrit par le PC).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:logi_reims/logique/departs.dart';
import 'package:logi_reims/logique/devoiement.dart';
import 'package:logi_reims/logique/programme.dart';
import 'package:logi_reims/logique/reutilisation.dart';
import 'package:logi_reims/logique/voies.dart';

/// Barre au format de appliquerSaisies + occupationsVoies.
Occupation _barre(
  String train,
  String voie,
  double debut,
  double fin, {
  bool arr = true,
  bool dep = true,
  TypeOccupation type = TypeOccupation.sejour,
  String? trainArr,
  String? trainDep,
  String origine = '',
  String terminus = '',
  String? groupeArrivee,
  String? groupeDepart,
  bool annule = false,
  String placement = '',
}) {
  final Partie? pa = arr
      ? (cle: 'P:$train:a', role: 'arrivee', train: trainArr ?? train)
      : null;
  final Partie? pd = dep
      ? (cle: 'P:$train:d', role: 'depart', train: trainDep ?? train)
      : null;
  final parties = [?pd, ?pa];
  return Occupation(
    ligne: LigneVoie(
      train: train,
      voie: voie,
      arrivee: arr ? debut : null,
      depart: dep ? fin : null,
      origine: origine,
      terminus: terminus,
      cle: parties.first.cle,
      parties: parties,
      partieArrivee: pa,
      partieDepart: pd,
      groupeArrivee: groupeArrivee,
      groupeDepart: groupeDepart,
      annule: annule,
      placement: placement,
    ),
    debut: debut,
    fin: fin,
    type: type,
  );
}

/// Retard lu sur le numéro de train de la partie.
int Function(Partie) _retards(Map<String, int> parTrain) =>
    (p) => parTrain[p.train] ?? 0;

List<Occupation> _pleines(
  String voies, [
  double debut = 590,
  double fin = 700,
]) => [for (final v in voies.split('')) _barre('9$v', v, debut, fin)];

List<(String, String)> _changements(Proposition p) => [
  for (final c in p.changements) (c.unite.train, c.vers),
];

Programme _programme(String nom) =>
    lireProgramme(File('test/donnees/$nom').readAsBytesSync());

void main() {
  group('heures réelles', () {
    test('le retard décale l\'arrivée et le départ', () {
      final b = barresReelles([
        _barre('101', 'C', 600, 620),
      ], _retards({'101': 15})).single;
      expect((b.debut, b.fin), (615, 635));
      expect((b.retardArrivee, b.retardDepart), (15, 15));
    });

    test('arrivée en retard : durée minimale à quai', () {
      final b = barresReelles([
        _barre('X → Y', 'C', 600, 610, trainArr: 'X', trainDep: 'Y'),
      ], _retards({'X': 20})).single;
      expect((b.debut, b.fin), (620, 630));
    });

    test('mise en place fixe', () {
      final b = barresReelles([
        _barre('102', 'E', 590, 600, arr: false, placement: 'garage_in'),
      ], _retards({'102': 5})).single;
      expect((b.debut, b.fin), (590, 605));
    });

    test('départ au garage : suit l\'arrivée', () {
      final b = barresReelles([
        _barre('103', 'C', 600, 610, dep: false, placement: 'garage_out'),
      ], _retards({'103': 7})).single;
      expect((b.debut, b.fin), (607, 617));
    });

    test('repère décalé', () {
      final b = barresReelles([
        _barre('104', 'A', 600, 600, dep: false, type: TypeOccupation.arrivee),
      ], _retards({'104': 3})).single;
      expect((b.debut, b.fin), (603, 603));
    });

    test('une avance compte pour zéro', () {
      final b = barresReelles([
        _barre('105', 'A', 600, 620),
      ], _retards({'105': -5})).single;
      expect((b.debut, b.retardArrivee), (600, 0));
    });

    test('figé et passé', () {
      final r = barresReelles(
        [_barre('106', 'A', 600, 630), _barre('107', 'B', 580, 600)],
        _retards({}),
        maintenant: 610,
      );
      expect((r[0].figee, r[0].passee, r[1].passee), (true, false, true));
      expect(
        barresReelles([
          _barre('106', 'A', 600, 630),
        ], _retards({})).any((b) => b.figee),
        isFalse,
      );
    });

    test('départ après minuit : pas passé', () {
      final b = barresReelles(
        [_barre('108', 'D', 1430, 1450)],
        _retards({}),
        maintenant: 1435,
      ).single;
      expect((b.figee, b.passee), (true, false));
    });

    test('les occupations reçues ne changent pas', () {
      final o = _barre('101', 'C', 600, 620);
      barresReelles([o], _retards({'101': 15}));
      expect((o.debut, o.fin), (600, 620));
    });
  });

  group('voies occupées', () {
    test('cas 1 : le train en retard bloque le suivant', () {
      final p = problemesVoies(
        barresReelles([
          _barre('101', 'C', 600, 620),
          _barre('102', 'C', 630, 650),
        ], _retards({'101': 15})),
      ).single;
      expect(
        p.texte,
        '10:30 · Voie C occupée · 102 arrive, 101 (+15 min) est à quai '
        'jusqu\'à 10:35',
      );
      expect((p.id, p.heure), ('C|P:102:d|P:101:d', 630));
    });

    test('cas 2 : il arrive sur une voie prise', () {
      final p = problemesVoies(
        barresReelles([
          _barre('101', 'C', 600, 610),
          _barre('102', 'C', 615, 640),
        ], _retards({'101': 20})),
      ).single;
      expect(
        p.texte,
        '10:20 · Voie C occupée · 101 (+20 min) arrive, 102 est à quai '
        'jusqu\'à 10:40',
      );
    });

    test('une mise en place occupe la voie', () {
      final p = problemesVoies(
        barresReelles([
          _barre('101', 'C', 600, 620),
          _barre('102', 'C', 625, 640, arr: false),
        ], _retards({'101': 15})),
      ).single;
      expect(
        p.texte,
        '10:25 · Voie C occupée · 102 occupe la voie, 101 (+15 min) est à '
        'quai jusqu\'à 10:35',
      );
    });

    test('le train à quai montre le retard de son départ', () {
      final p = problemesVoies(
        barresReelles([
          _barre('X → Y', 'C', 600, 620, trainArr: 'X', trainDep: 'Y'),
          _barre('102', 'C', 625, 650),
        ], _retards({'Y': 15})),
      ).single;
      expect(
        p.texte,
        '10:25 · Voie C occupée · 102 arrive, X → Y (+15 min) est à quai '
        'jusqu\'à 10:35',
      );
    });

    test('voie V aussi, et exclusions', () {
      List<ProblemeVoie> pb(List<Occupation> o, {double? maintenant}) =>
          problemesVoies(
            barresReelles(o, _retards({'101': 20}), maintenant: maintenant),
          );
      expect(
        pb([_barre('101', 'V', 600, 610), _barre('102', 'V', 615, 640)]),
        hasLength(1),
      );
      expect(
        pb([
          _barre('101', 'V', 600, 610),
          _barre('102', 'V', 615, 640, annule: true),
        ]),
        isEmpty,
      );
      expect(
        pb([
          _barre('2721', 'B', 689, 698, groupeArrivee: '2721@689'),
          _barre('2721', 'B', 689, 795, groupeArrivee: '2721@689'),
        ]),
        isEmpty,
      );
      expect(
        problemesVoies(
          barresReelles(
            [_barre('101', 'C', 600, 610), _barre('102', 'C', 605, 615)],
            _retards({}),
            maintenant: 700,
          ),
        ),
        isEmpty,
      );
    });

    test('parties des barres du programme réel', () {
      final barres = {
        for (final l in lierMateriel(
          _programme('programme_reutilisation.xlsx').lignesVoies,
        ))
          l.train: l,
      };
      final b = barres['839259 → 839607']!;
      expect(
        (b.partieArrivee!.train, b.partieDepart!.train),
        ('839259', '839607'),
      );
      expect(barres['839999']!.partieDepart, isNull);
      expect(barres['839999']!.partieArrivee!.train, '839999');
      expect(barres['839855']!.partieArrivee, isNull);
      expect(barres['839855']!.partieDepart!.train, '839855');
    });

    test('convergence en heures réelles', () {
      final arr = _barre(
        '2720',
        'B',
        600,
        600,
        dep: false,
        type: TypeOccupation.arrivee,
        origine: 'SEDAN',
      );
      final dep = _barre(
        '839607',
        'C',
        612,
        612,
        arr: false,
        type: TypeOccupation.depart,
        terminus: 'EPERNAY',
      );
      expect(
        convergencesReelles(barresReelles([arr, dep], _retards({})), 5),
        isEmpty,
      );
      final c = convergencesReelles(
        barresReelles([arr, dep], _retards({'2720': 10})),
        5,
      ).single;
      expect(identifiantPaire(c), '2720|610.0|839607|612.0');
    });
  });

  group('proposition', () {
    test('un changement suffit, le train en retard bouge', () {
      final p = proposerDevoiement(
        barresReelles([
          _barre('101', 'C', 600, 620),
          _barre('102', 'C', 630, 650),
        ], _retards({'101': 15})),
        5,
      );
      expect(
        [for (final c in p.changements) (c.unite.train, c.de, c.vers)],
        [('101', 'C', 'A')],
      );
      expect(
        p.texte,
        '1 changement · 101 : voie C → A · aucune convergence créée',
      );
      expect(p.statuts, ['ok']);
      expect(p.restants, 0);
    });

    test('un train à quai n\'est jamais déplacé', () {
      final p = proposerDevoiement(
        barresReelles(
          [_barre('101', 'C', 600, 620), _barre('102', 'C', 630, 650)],
          _retards({'101': 15}),
          maintenant: 625,
        ),
        5,
      );
      expect(_changements(p), [('102', 'A')]);
    });

    test('sans V de préférence, puis V si elle seule est libre', () {
      final base = [_barre('101', 'C', 600, 620), _barre('102', 'C', 630, 650)];
      var p = proposerDevoiement(
        barresReelles([...base, ..._pleines('ABDFG')], _retards({'101': 15})),
        5,
      );
      expect([for (final c in p.changements) c.vers], ['E']);
      p = proposerDevoiement(
        barresReelles([...base, ..._pleines('ABDEFG')], _retards({'101': 15})),
        5,
      );
      expect([for (final c in p.changements) c.vers], ['V']);
    });

    test('refuse une convergence', () {
      final p = proposerDevoiement(
        barresReelles([
          _barre('2720', 'A', 600, 620, origine: 'SEDAN'),
          _barre('102', 'A', 630, 650),
          _barre('839607', 'C', 590, 616, arr: false, terminus: 'EPERNAY'),
        ], _retards({'2720': 15})),
        5,
      );
      // B et D donneraient (B, C) et (D, C) : convergence créée ; C est prise.
      expect(_changements(p), [('2720', 'E')]);
    });

    test('deux changements quand un ne suffit pas', () {
      final p = proposerDevoiement(
        barresReelles(
          [
            _barre('101', 'C', 600, 620),
            _barre('102', 'C', 630, 650),
            _barre('103', 'A', 625, 640),
            _barre('9G1', 'G', 590, 620),
            _barre('9G2', 'G', 645, 700),
            ..._pleines('BDEFV'),
          ],
          _retards({'101': 15}),
          maintenant: 595,
        ),
        5,
      );
      expect(_changements(p), [('101', 'A'), ('103', 'G')]);
      expect(
        p.texte,
        '2 changements · 101 : voie C → A · 103 : voie A → G · aucune '
        'convergence créée',
      );
    });

    test('solution partielle, puis aucune voie libre', () {
      final t = [
        _barre('101', 'C', 600, 620),
        _barre('102', 'C', 630, 650),
        _barre('201', 'D', 600, 620),
        _barre('202', 'D', 630, 650),
      ];
      var p = proposerDevoiement(
        barresReelles([
          ...t,
          ..._pleines('BEFGV'),
        ], _retards({'101': 15, '201': 15})),
        5,
      );
      expect(p.statuts, ['partiel']);
      expect(p.restants, 1);
      expect(p.texte, 'Solution partielle : il reste 1 problème');
      expect(_changements(p), [('101', 'A')]);
      expect(p.lignes, ['101 : voie C → A']);
      expect(p.problemesRestants, hasLength(1));
      p = proposerDevoiement(
        barresReelles([
          ...t.take(2),
          ..._pleines('ABDEFGV'),
        ], _retards({'101': 15})),
        5,
      );
      expect(p.texte, 'Aucune voie libre trouvée pour ce problème');
      expect(p.changements, isEmpty);
      expect(p.statuts, ['aucune']);
    });

    test('deux trains à quai ne bloquent pas un problème voisin', () {
      // 501 et 502 sont à quai tous les deux sur E (rien à faire) ; le 101, en
      // retard, bloque le 102 sur C au même moment : il doit quand même bouger.
      final p = proposerDevoiement(
        barresReelles(
          [
            _barre('501', 'E', 580, 640),
            _barre('502', 'E', 590, 650),
            _barre('101', 'C', 600, 620),
            _barre('102', 'C', 630, 650),
          ],
          _retards({'101': 15}),
          maintenant: 600,
        ),
        5,
      );
      expect(_changements(p), [('101', 'A')]);
      expect(p.restants, 1);
      expect(p.texte, 'Solution partielle : il reste 1 problème');
    });

    test('groupes séparés', () {
      final p = proposerDevoiement(
        barresReelles([
          _barre('101', 'C', 600, 620),
          _barre('102', 'C', 630, 650),
          _barre('301', 'C', 900, 920),
          _barre('302', 'C', 930, 950),
        ], _retards({'101': 15, '301': 15})),
        5,
      );
      expect(p.statuts, hasLength(2));
      expect([for (final c in p.changements) c.unite.train], ['101', '301']);
    });

    test('aucun problème', () {
      final p = proposerDevoiement(
        barresReelles([_barre('101', 'C', 600, 620)], _retards({})),
        5,
      );
      expect(p.texte, 'Aucun dévoiement nécessaire');
      expect(p.changements, isEmpty);
      expect(p.statuts, isEmpty);
    });

    test('programme d\'un autre jour : rien n\'est figé', () {
      final barres = barresReelles([
        _barre('101', 'C', 600, 620),
        _barre('102', 'C', 630, 650),
      ], _retards({'101': 15}));
      expect(unitesDeplacables(barres).every((u) => u.deplacable), isTrue);
      expect(proposerDevoiement(barres, 5).changements, isNotEmpty);
    });

    test('tête et queue bougent ensemble', () {
      final lignes = lierMateriel(
        _programme('programme_reutilisation.xlsx').lignesVoies,
      );
      final barres = barresReelles(
        occupationsVoies(appliquerSaisies(lignes, Saisies())),
        _retards({}),
      );
      final u = unitesDeplacables(barres)
          .singleWhere((u) => u.train.startsWith('2721'));
      expect(u.barres, hasLength(2));
      final saisies = Saisies();
      appliquerDevoiement(saisies, [ChangementVoie(u, 'B', 'E')]);
      expect(saisies.voies.keys.toSet(), {
        for (final b in u.barres) ...b.occupation.ligne.cles,
      });
      expect(saisies.voies.values.toSet(), {'E'});
    });

    test('la signature change avec le retard', () {
      final base = [_barre('101', 'C', 600, 620)];
      expect(
        signatureBarres(barresReelles(base, _retards({}))),
        isNot(signatureBarres(barresReelles(base, _retards({'101': 5})))),
      );
    });

    test('effet d\'un changement', () {
      final barres = barresReelles([
        _barre('101', 'C', 600, 620),
        _barre('102', 'C', 630, 650),
        _barre('9B', 'B', 590, 700),
      ], _retards({'101': 15}));
      final id = unitesDeplacables(barres)
          .firstWhere((u) => u.train == '101')
          .id;
      expect(
        effetChangement(barres, id, 'A', 5).texte,
        'Voie A : règle 1 problème · ne crée aucune voie occupée · ne crée '
        'aucune convergence',
      );
      final e = effetChangement(barres, id, 'B', 5);
      expect((e.regles, e.nouveauxProblemes), (1, 1));
      expect(
        e.texte,
        'Voie B : règle 1 problème · crée 1 voie occupée · ne crée aucune '
        'convergence',
      );
    });

    test('proposition rapide sur un programme réel', () {
      final lignes = lierMateriel(
        _programme('programme_demo.xlsx').lignesVoies,
      );
      final occ = occupationsVoies(appliquerSaisies(lignes, Saisies()));
      final sejours = occ.where((o) => o.type == TypeOccupation.sejour).toList()
        ..sort((a, b) => a.debut.compareTo(b.debut));
      final retards = <String, int>{};
      for (final (i, o) in sejours.take(3).indexed) {
        retards[o.ligne.partieArrivee?.train ?? o.train] = [20, 30, 45][i];
      }
      final barres = barresReelles(occ, _retards(retards));
      final chrono = Stopwatch()..start();
      proposerDevoiement(barres, 5);
      expect(chrono.elapsedMilliseconds, lessThan(1000));
    });
  });

  test('mêmes résultats que le logiciel Windows', () {
    final attendu = jsonDecode(
      File('test/donnees/devoiement_attendu.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    final retards = {
      for (final e in (attendu['retards'] as Map<String, dynamic>).entries)
        e.key: e.value as int,
    };
    final saisies = Saisies(
      voies: {
        for (final e
            in ((attendu['saisies'] as Map)['voies'] as Map<String, dynamic>)
                .entries)
          e.key: e.value as String,
      },
    );
    final lignes = lierMateriel(
      _programme('programme_reutilisation.xlsx').lignesVoies,
    );
    final barres = barresReelles(
      occupationsVoies(appliquerSaisies(lignes, saisies)),
      _retards(retards),
      maintenant: (attendu['maintenant'] as num).toDouble(),
    );
    final ecart = (attendu['ecart'] as num).toDouble();
    expect(
      [
        for (final b in barres)
          [b.train, b.voie, b.debut, b.fin, b.figee, b.passee],
      ],
      [
        for (final b in attendu['barres'] as List)
          [
            b['train'],
            b['track'],
            (b['real_start'] as num).toDouble(),
            (b['real_end'] as num).toDouble(),
            b['frozen'],
            b['passed'],
          ],
      ],
    );
    expect([
      for (final p in problemesVoies(barres)) p.texte,
    ], attendu['problemes']);
    expect(
      [
        for (final u in unitesDeplacables(barres))
          [u.id, u.train, u.voie, u.deplacable],
      ],
      [
        for (final u in attendu['unites'] as List)
          [u['id'], u['train'], u['track'], u['movable']],
      ],
    );
    final p = proposerDevoiement(barres, ecart);
    final ap = attendu['proposition'] as Map<String, dynamic>;
    expect(
      [
        for (final c in p.changements) [c.unite.train, c.de, c.vers],
      ],
      [
        for (final c in ap['changements'] as List)
          [c['train'], c['de'], c['vers']],
      ],
    );
    expect((p.restants, p.texte), (ap['restants'], ap['texte']));
    final ae = attendu['effet'] as Map<String, dynamic>;
    final e = effetChangement(
      barres,
      ae['unite'] as String,
      ae['voie'] as String,
      ecart,
    );
    expect(
      [e.regles, e.nouveauxProblemes, e.nouvellesConvergences, e.texte],
      [
        ae['regles'],
        ae['nouveaux_problemes'],
        ae['nouvelles_convergences'],
        ae['texte'],
      ],
    );
  });
}
