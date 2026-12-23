// Raccordement prévu, noté « OQP » (version 1.5.2) : « FOQP » = le train arrive
// sur la voie F déjà occupée, pour s'y raccorder. L'appli doit calculer
// exactement comme le logiciel Windows (fichier attendu écrit par
// tests/fabriquer_donnees_reutilisation.py, règles dans tests/test_raccordement.py).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:logi_reims/logique/departs.dart';
import 'package:logi_reims/logique/devoiement.dart';
import 'package:logi_reims/logique/programme.dart';
import 'package:logi_reims/logique/reutilisation.dart';
import 'package:logi_reims/logique/voies.dart';

void main() {
  test('note OQP lue dans la case Voie', () {
    for (final t in ['FOQP', 'F OQP', 'F\nOQP', 'FOQ P', 'f oqp', 'F (OQP)']) {
      expect(voieNoteeOccupee(t), isTrue, reason: t);
      expect(parseVoieQuelconque(t), 'F');
    }
    for (final t in ['F', 'V', '', null, 'OQP', 'voie 12 OQP']) {
      expect(voieNoteeOccupee(t), isFalse, reason: '$t');
    }
  });

  final lignes = lierMateriel(
    lireProgramme(
      File('test/donnees/programme_raccordement.xlsx').readAsBytesSync(),
    ).lignesVoies,
  );
  final attendu = jsonDecode(
    File('test/donnees/raccordement_attendu.json').readAsStringSync(),
  ) as List<dynamic>;

  test('le fichier attendu contient toutes les situations', () {
    expect(attendu.length, 6);
  });

  for (final s in attendu.cast<Map<String, dynamic>>()) {
    test('comme sur PC : ${s['nom']}', () {
      final retards = (s['retards'] as Map).cast<String, int>();
      final occ = occupationsVoies(
        appliquerSaisies(
          lignes,
          Saisies(voies: (s['voies'] as Map).cast<String, String>()),
        ),
      );
      expect([
        for (final o in occ)
          {
            'train': o.train,
            'track': o.voie,
            'conflict': o.conflit,
            'conflicts_with': o.conflitsAvec,
            'text': o.detail,
          },
      ], s['occupations']);
      final barres = barresReelles(occ, (p) => retards[p.train] ?? 0);
      expect([for (final p in problemesVoies(barres)) p.texte], s['problemes']);
      expect(proposerDevoiement(barres, 5).texte, s['proposition']);
    });
  }

  // Comme test_proposer_ne_separe_pas_un_raccordement (PC).
  test('« Proposer » ne sépare pas un raccordement prévu', () {
    LigneVoie ligne(String train, double a, double d, {bool oqp = false}) =>
        LigneVoie(
          train: train,
          voie: 'F',
          arrivee: a,
          depart: d,
          cle: 'P:1:$train',
          voieOccupee: oqp,
        );
    final barres = barresReelles(
      occupationsVoies([
        ligne('100', 1200, 1320),
        ligne('102', 1260, 1350, oqp: true),
        ligne('104', 1330, 1340),
      ]),
      (_) => 0,
    );
    expect(
      [
        for (final c in proposerDevoiement(barres, 5).changements)
          c.unite.train,
      ],
      ['104'],
    );
  });
}
