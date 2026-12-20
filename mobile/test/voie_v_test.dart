// Alertes « itinéraire manuel » des arrivées sur la voie V (version 1.4.0) :
// mêmes règles et même texte que le logiciel Windows (voie_v_alerts).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:logi_reims/logique/departs.dart';
import 'package:logi_reims/logique/programme.dart';
import 'package:logi_reims/logique/voie_v.dart';

Programme _lire(String nom) =>
    lireProgramme(File('test/donnees/$nom').readAsBytesSync());

LigneVoie _ligne(
  String train,
  String voie,
  double? arrivee,
  String cle, {
  String origine = '',
  String reutilisation = '',
  double? heure,
}) => LigneVoie(
  train: train,
  voie: voie,
  arrivee: arrivee,
  origine: origine,
  terminus: 'REIMS',
  cle: cle,
  trainReutilisation: reutilisation,
  heureReutilisation: heure,
);

const _consigne =
    "Ouvrir l'itinéraire manuellement vers la voie V. Alerte basée sur le "
    "programme : vérifier l'IHM selon la consigne en vigueur.";

void main() {
  test('exemple 839653 : alerte à 08:47, texte complet', () {
    final lignes = [
      _ligne(
        '839653',
        'V',
        532,
        'P:11:839653',
        origine: 'CHAMP. TGV',
        reutilisation: '720594',
        heure: 577,
      ),
      _ligne('720594', 'V', null, 'P:15:720594'), // départ seul : ignoré
    ];
    final liste = alertesVoieV(lignes, Saisies());
    expect(liste.length, 1);
    final a = liste.single;
    expect(
      [a.train, a.arrivee, a.alerteA, a.heure],
      ['839653', 532.0, 527.0, '08:52'],
    );
    expect(
      texteVoieV(a),
      'Train 839653 arrive voie V à 08:52 · provenance CHAMP. TGV\n'
      'Réutilisation : 720594 à 09:37\n'
      '$_consigne',
    );
  });

  test('saisies du jour : vers V, hors de V, illisible, annulé', () {
    final lignes = [
      _ligne('839653', 'V', 532, 'k1'),
      _ligne('2720', 'C', 519, 'k2', origine: 'SEDAN'),
    ];
    List<String> trains(Saisies s) =>
        alertesVoieV(lignes, s).map((a) => a.train).toList();
    expect(trains(Saisies(voies: {'k2': ' v '})), ['2720', '839653']);
    expect(trains(Saisies(voies: {'k1': 'C'})), isEmpty);
    expect(trains(Saisies(voies: {'k1': 'voie 12'})), ['839653']);
    expect(trains(Saisies(annules: {'k1'})), isEmpty);
  });

  test('tête et queue du même train : une seule alerte', () {
    final lignes = [
      _ligne(
        '2721',
        'V',
        689.5,
        'k1',
        origine: 'PARIS EST',
        reutilisation: '2721',
        heure: 698,
      ),
      _ligne(
        '2721',
        'V',
        689.5,
        'k2',
        origine: 'PARIS EST',
        reutilisation: '2738',
        heure: 795,
      ),
    ];
    final a = alertesVoieV(lignes, Saisies()).single;
    expect(a.cles, ['k1', 'k2']);
    expect(a.heure, '11:30');
    expect(
      texteVoieV(a),
      contains('Réutilisation : 2721 à 11:38 · 2738 à 13:15'),
    );
    expect(alertesVoieV(lignes, Saisies(annules: {'k1'})).length, 1);
  });

  test('sans provenance ni heure de réutilisation', () {
    final a = alertesVoieV([_ligne('839001', 'V', 600, 'k')], Saisies()).single;
    expect(texteVoieV(a), 'Train 839001 arrive voie V à 10:00\n$_consigne');
    final b = alertesVoieV([
      _ligne('839002', 'V', 600, 'k', reutilisation: '720594'),
    ], Saisies()).single;
    expect(texteVoieV(b), contains('Réutilisation : 720594\n'));
  });

  test('notification voie V : fenêtre de 08:47 à 08:52, texte complet', () {
    final a = alertesVoieV([
      _ligne(
        '839653',
        'V',
        532,
        'k',
        origine: 'CHAMP. TGV',
        reutilisation: '720594',
        heure: 577,
      ),
    ], Saisies());
    final alertes = calculerAlertes(
      departs: const [],
      convergences: const [],
      voieV: a,
      jourProgramme: DateTime(2026, 12, 20),
    );
    final n = alertes.single;
    expect(n.type, TypeAlerte.voieV);
    expect(n.debut, DateTime(2026, 12, 20, 8, 47));
    expect(n.fin, DateTime(2026, 12, 20, 8, 52));
    expect(n.titre, 'ITINÉRAIRE MANUEL · VOIE V');
    expect(n.texte, texteVoieV(a.single));
    expect(n.cle, 'voieV:839653:532.0');
    PlanAlarmes plan(int h, int m) =>
        planifier(alertes, const {}, DateTime(2026, 12, 20, h, m));
    expect(plan(8, 40).aProgrammer.map((x) => x.cle), [n.cle]);
    expect(plan(8, 50).aAfficher.map((x) => x.cle), [n.cle]);
    expect(plan(8, 53).aProgrammer, isEmpty);
    expect(plan(8, 53).aAfficher, isEmpty);
  });

  test('mêmes alertes voie V que le PC', () {
    final attendu = jsonDecode(
      File('test/donnees/alertes_voie_v_attendues.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    final lignes = _lire('programme_reutilisation.xlsx').lignesVoies;
    final s = attendu['saisies'] as Map<String, dynamic>;
    final saisies = Saisies(
      voies: {
        for (final e in (s['voies'] as Map).entries) '${e.key}': '${e.value}',
      },
      annules: {for (final c in s['annules'] as List) '$c'},
    );
    for (final (cas, sai) in [
      ('sans_saisies', Saisies()),
      ('avec_saisies', saisies),
    ]) {
      final liste = alertesVoieV(lignes, sai);
      final att = attendu[cas] as List;
      expect(liste.map((a) => a.train).toList(), [
        for (final a in att) (a as Map)['train'],
      ], reason: cas);
      for (var i = 0; i < liste.length; i++) {
        final a = att[i] as Map<String, dynamic>;
        expect(
          [
            liste[i].arrivee,
            liste[i].alerteA,
            liste[i].heure,
            liste[i].origine,
            texteVoieV(liste[i]),
            liste[i].cles,
          ],
          [
            (a['arrival'] as num).toDouble(),
            (a['alert_at'] as num).toDouble(),
            a['clock'],
            a['origin'],
            a['message'],
            a['keys'],
          ],
          reason: cas,
        );
      }
    }
  });
}
