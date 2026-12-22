// Convergences qui suivent les voies modifiées et les annulations (1.5.0) :
// mêmes cas que tests/test_convergences_saisies.py du logiciel Windows.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:logi_reims/logique/convergences.dart';
import 'package:logi_reims/logique/departs.dart';
import 'package:logi_reims/logique/programme.dart';

const _lignes = [
  // Arrivée paire, zone 1.
  LigneVoie(
    train: '2720',
    voie: 'B',
    arrivee: 600,
    origine: 'SEDAN',
    cle: 'P:5:2720',
  ),
  // Départ zone 2.
  LigneVoie(
    train: '839607',
    voie: 'C',
    depart: 602,
    terminus: 'EPERNAY',
    cle: 'P:6:839607',
  ),
  // Départ sur V : pas de convergence.
  LigneVoie(
    train: '839609',
    voie: 'V',
    depart: 603,
    terminus: 'EPERNAY',
    cle: 'P:7:839609',
  ),
];

List<Convergence> _paires(Map<String, String> voies, [Set<String>? annules]) {
  final pts = pointsConvergence(
    _lignes,
    Saisies(voies: {...voies}, annules: annules),
  );
  return trouverConvergences(pts.arrivees, pts.departs, 5);
}

void main() {
  test('sans saisies : mêmes points que le programme', () {
    final p = lireProgramme(
      File('test/donnees/programme_demo.xlsx').readAsBytesSync(),
    );
    final pts = pointsConvergence(p.lignesVoies, Saisies());
    List<Object> vu(Circulation c) => [
      c.train,
      c.voie,
      c.minutes,
      c.zone,
      c.parite,
      c.lieu.trim(),
    ];
    expect(p.arrivees, isNotEmpty);
    expect(p.departs, isNotEmpty);
    expect(pts.arrivees.map(vu).toList(), p.arrivees.map(vu).toList());
    expect(pts.departs.map(vu).toList(), p.departs.map(vu).toList());
    expect(pts.arrivees.any((c) => c.voieModifiee), isFalse);
  });

  test('la convergence suit la voie saisie', () {
    expect(
      [for (final c in _paires({})) (c.arrivee.voie, c.depart.train)],
      [('B', '839607')],
    );
    expect(_paires({'P:5:2720': 'E'}), isEmpty); // (E, C) hors matrice
    expect(_paires({'P:5:2720': 'V'}), isEmpty); // sur V : plus de convergence
    final deV = _paires({'P:7:839609': 'D'}); // de V vers D : entre
    expect([for (final c in deV) c.depart.train]..sort(), ['839607', '839609']);
    final d = deV.firstWhere((c) => c.depart.train == '839609').depart;
    expect((d.voie, d.voieModifiee, d.cle), ('D', true, 'P:7:839609'));
    expect(_paires({}, {'P:5:2720'}), isEmpty); // train annulé
  });

  test('clé d\'alarme : voie comprise', () {
    final a = _paires({'P:7:839609': 'D'});
    final cles = {for (final c in a) cleAlarmeConvergence(c)};
    expect(cles, {for (final c in a.reversed) cleAlarmeConvergence(c)});
    expect(cles, contains('conv:2720:600.0:B:839609:603.0:D'));
    final autre = _paires({'P:6:839607': 'D'});
    expect(cles, isNot(contains(cleAlarmeConvergence(autre.first))));
    final alertes = calculerAlertes(
      departs: const [],
      convergences: a,
      jourProgramme: DateTime(2026, 12, 2),
    );
    expect({for (final x in alertes) x.cle}, cles);
  });
}
