// Trains du programme comparés à Carto Tchoo : toutes les arrivées, comme le
// logiciel Windows (comparison_programme de logi_convergences.py, 1.4.0).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:logi_reims/ecrans/commun.dart';
import 'package:logi_reims/logique/gare_en_direct.dart';
import 'package:logi_reims/logique/programme.dart';

void main() {
  test('arrivées sur la voie V ou hors zones : bien au programme', () {
    final p = lireProgramme(
      File('test/donnees/programme_reutilisation.xlsx').readAsBytesSync(),
    );
    final arrivees = programmePourComparaison(p)
        .where((t) => t.sens == 'Arrivée')
        .toList();
    String cle(TrainProgramme t) =>
        '${t.train} ${t.minutes} ${t.voie} ${t.lieu}';
    final cles = arrivees.map(cle).toList();
    expect(cles, contains('839653 532.0 V CHAMP. TGV'));
    expect(cles, contains('839608 515.0 F CHALONS'));
    // Tête et queue du 2721 (même heure) : une seule arrivée.
    expect(arrivees.where((t) => t.train == '2721').length, 1);
    expect(cles.toSet().length, cles.length);
  });

  test('les départs du programme sont tous comparés', () {
    final p = lireProgramme(
      File('test/donnees/programme_reutilisation.xlsx').readAsBytesSync(),
    );
    final departs = programmePourComparaison(p)
        .where((t) => t.sens == 'Départ')
        .map((t) => t.train);
    expect(departs, containsAll(['839855', '720594', '839256']));
  });

  test('compteurs : singulier pour 0 et 1, pluriel au-delà', () {
    expect(nombre(1, 'alerte'), '1 alerte');
    expect(nombre(0, 'écart'), '0 écart');
    expect(nombre(2, 'concordant'), '2 concordants');
    expect(nombre(3, 'alerte'), '3 alertes');
  });
}
