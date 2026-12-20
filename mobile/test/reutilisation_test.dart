// Occupation des voies avec réutilisation du matériel et mises en place
// (colonnes Evo Voie, Matériel, Réutilisation et Divers ; version 1.3.0) :
// mêmes résultats que le logiciel Windows (tests/test_reutilisation.py).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:logi_reims/logique/programme.dart';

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
}
