// Occupation des voies avec réutilisation du matériel et mises en place
// (colonnes Evo Voie, Matériel, Réutilisation et Divers ; version 1.3.0) :
// mêmes résultats que le logiciel Windows (tests/test_reutilisation.py).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:logi_reims/logique/departs.dart';
import 'package:logi_reims/logique/programme.dart';
import 'package:logi_reims/logique/reutilisation.dart';
import 'package:logi_reims/logique/voies.dart';

Programme _lire(String nom) =>
    lireProgramme(File('test/donnees/$nom').readAsBytesSync());

void main() {
  group('lecture des colonnes supplémentaires', () {
    final lignes = _lire('programme_reutilisation.xlsx').lignesVoies;
    LigneVoie train(String numero) =>
        lignes.firstWhere((l) => l.train == numero);

    test('arrivée SP « pr 839256 » à 09:41 voie F', () {
      final a = train('839608');
      expect(
        [
          a.evo,
          a.sensReutilisation,
          a.trainReutilisation,
          a.heureReutilisation,
          a.voieReutilisation,
        ],
        ['SP', 'pr', '839256', 581.0, 'F'],
      );
      expect(a.materiel, '1 · X76500');
      expect(a.colonnesReutilisation, isTrue);
    });

    test('mise en place « de GRIL » depuis GR9855 à 07:33', () {
      final d = train('839855');
      expect(
        [
          d.evo,
          d.sensReutilisation,
          d.trainReutilisation,
          d.heureReutilisation,
        ],
        ['de GRIL', 'du', 'GR9855', 453.0],
      );
      expect(d.divers, 'de 839764 J-1');
    });

    test('queue Q SP : « 2738 » à « 13h15 » écrit en texte', () {
      final q = lignes.firstWhere((l) => l.train == '2721' && l.evo == 'Q SP');
      expect(
        [q.sensReutilisation, q.trainReutilisation, q.heureReutilisation],
        ['', '2738', 795.0],
      );
      final tete = lignes.firstWhere(
        (l) => l.train == '2721' && l.evo == 'T PASS',
      );
      expect(tete.heureReutilisation, 698.0); // « 11h38 »
    });

    test('voie V gardée, matériel sur deux lignes, 28 lignes', () {
      expect(train('839653').voie, 'V');
      expect(train('839916').materiel, '2 · 27689 27923');
      expect(lignes.length, 28);
      expect(
        lignes.where((l) => l.train == '2721').map((l) => l.evo).toList()
          ..sort(),
        ['EP', 'Q SP', 'T PASS'],
      );
    });
  });

  test('la première colonne « Voie » est celle du train', () {
    final p = _lire('programme_deux_voies.xlsx');
    expect(
      [for (final l in p.lignesVoies) (l.voie, l.voieReutilisation)],
      [('B', 'C'), ('B', 'C')],
    );
    // L'onglet Départs lit lui aussi la première colonne « Voie ».
    final depart = p.listeDeparts.firstWhere(
      (d) => parseTrainNumber(d.train)?.$1 == '839002',
    );
    expect(depart.voie, 'B');
  });

  test('programme de démonstration inchangé', () {
    final lignes = _lire('programme_demo.xlsx').lignesVoies;
    expect(lignes.length, 52);
    expect(lignes.any((l) => l.colonnesReutilisation), isFalse);
  });

  test('lireReutilisation et parseVoieQuelconque', () {
    expect(lireReutilisation('du GR9855'), ('du', 'GR9855'));
    expect(lireReutilisation(' pr 839256 '), ('pr', '839256'));
    expect(lireReutilisation(2721.0), ('', '2721'));
    expect(lireReutilisation(null), ('', ''));
    expect(parseVoieQuelconque('V'), 'V');
    expect(parseVoieQuelconque('A '), 'A');
    expect(parseVoieQuelconque('voie 12'), isNull);
  });

  test('tête ou queue devant le numéro réutilisé : le train lui-même', () {
    expect(lireReutilisation('pr T839771'), ('pr', '839771'));
    expect(lireReutilisation('du Q839758'), ('du', '839758'));
    expect(lireReutilisation('pr T 839771'), ('pr', '839771'));
    expect(lireReutilisation('q2738'), ('', '2738'));
    // Mises en place : la lettre fait partie du nom.
    expect(lireReutilisation('du CB9715'), ('du', 'CB9715'));
  });

  test('« FOQP » : voie F, déjà occupée', () {
    for (final texte in ['FOQP', 'F OQP', 'F\nOQP', 'FOQ P', 'foqp']) {
      expect(parseTrack(texte), 'F', reason: texte);
      expect(parseVoieQuelconque(texte), 'F', reason: texte);
    }
    expect(parseVoieQuelconque('VOQP'), 'V');
    expect(parseTrack('VOQP'), isNull);
    expect(parseTrack('FOO'), isNull);
  });

  test('train formé de deux rames : aucune voie occupée', () {
    final p = _lire('programme_deux_rames.xlsx');
    expect(p.lignesIgnorees, 0);
    final occ = occupationsVoies(lierMateriel(p.lignesVoies));
    expect(
      [
        for (final o in occ)
          if (o.voie == 'F') (o.train, o.debut, o.fin),
      ],
      [
        ('839762 → 839771', 1200.0, 1320.0),
        ('839671 → 839771', 1282.0, 1320.0),
      ],
    );
    expect(occ.any((o) => o.conflit), isFalse);
    expect(p.arrivees.firstWhere((a) => a.train == '839671').voie, 'F');
  });

  group('barres de matériel identiques au PC', () {
    final attendu = jsonDecode(
      File('test/donnees/occupation_reutilisation_attendue.json')
          .readAsStringSync(),
    ) as Map<String, dynamic>;
    final lignes = lierMateriel(
      _lire('programme_reutilisation.xlsx').lignesVoies,
    );

    void comparer(List<Occupation> occ, List<dynamic> attendues) {
      expect(occ.map((o) => o.train).toList(), [
        for (final a in attendues) (a as Map)['train'],
      ]);
      for (var i = 0; i < occ.length; i++) {
        final a = attendues[i] as Map<String, dynamic>;
        final o = occ[i];
        expect(
          [
            o.train,
            o.voie,
            o.debut,
            o.fin,
            o.type.name,
            o.ligne.placement,
            o.ligne.estime,
            o.conflit,
            o.conflitsAvec,
            o.annule,
            etiquette(o),
            o.detail,
            o.ligne.cles,
          ],
          [
            a['train'],
            a['track'],
            (a['start'] as num).toDouble(),
            (a['end'] as num).toDouble(),
            a['kind'],
            a['placement'],
            a['estimated'],
            a['conflict'],
            a['conflicts_with'],
            a['cancelled'],
            a['label'],
            a['text'],
            a['keys'],
          ],
          reason: 'occupation ${o.train}',
        );
      }
    }

    test('sans saisies', () {
      final occ = occupationsVoies(appliquerSaisies(lignes, Saisies()));
      comparer(occ, attendu['sans_saisies'] as List<dynamic>);
      expect(lignesDuTableau(occ), attendu['lignes']);
    });

    test('avec les saisies du jour (voie, annulations partielles)', () {
      final s = attendu['saisies'] as Map<String, dynamic>;
      final saisies = Saisies(
        voies: {
          for (final e in (s['voies'] as Map).entries) '${e.key}': '${e.value}',
        },
        annules: {for (final c in s['annules'] as List) '$c'},
      );
      comparer(
        occupationsVoies(appliquerSaisies(lignes, saisies)),
        attendu['avec_saisies'] as List<dynamic>,
      );
    });

    test('lierMateriel ne change rien au programme de démonstration', () {
      final brutes = _lire('programme_demo.xlsx').lignesVoies;
      final avant = occupationsVoies(brutes);
      final apres = occupationsVoies(lierMateriel(brutes));
      expect(
        [for (final o in apres) (o.train, o.voie, o.debut, o.fin, o.conflit)],
        [for (final o in avant) (o.train, o.voie, o.debut, o.fin, o.conflit)],
      );
      expect(lignesDuTableau(apres), ['A', 'B', 'C', 'D', 'E', 'F', 'G']);
    });

    test('fiche : le matériel « 1 · X76500 » reste sur une ligne', () {
      final o = occupationsVoies(appliquerSaisies(lignes, Saisies()))
          .firstWhere((o) => o.train == '839855');
      expect(o.partiesDetail.skip(2).toList(), [
        '07:33 → 07:38 (5 min à quai)',
        'REIMS → CHAUMONT',
        'mise en place de GRIL (GR9855 à quai à 07:33)',
        'matériel 1 · B82505',
        'de 839764 J-1',
      ]);
      expect(o.detail, o.partiesDetail.join(' · '));
    });

    test('lierMateriel est idempotent', () {
      final deux = lierMateriel(lignes);
      expect(
        [
          for (final l in deux)
            (l.train, l.arrivee, l.depart, l.cles.join('|')),
        ],
        [
          for (final l in lignes)
            (l.train, l.arrivee, l.depart, l.cles.join('|')),
        ],
      );
    });
  });
}
