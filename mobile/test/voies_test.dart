// Occupation des voies : l'appli doit trouver exactement la même chose que le
// logiciel Windows (occupation_attendue.json, produit par track_occupations).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:logi_reims/logique/departs.dart';
import 'package:logi_reims/logique/programme.dart';
import 'package:logi_reims/logique/voies.dart';

void main() {
  test('occupation des voies identique au logiciel Windows', () {
    final programme = lireProgramme(
      File('test/donnees/programme_demo.xlsx').readAsBytesSync(),
    );
    final attendu = jsonDecode(
      File('test/donnees/occupation_attendue.json').readAsStringSync(),
    ) as List<dynamic>;
    final occ = occupationsVoies(programme.lignesVoies);
    expect(occ.length, attendu.length);
    for (var i = 0; i < occ.length; i++) {
      final a = attendu[i] as Map<String, dynamic>;
      final o = occ[i];
      expect(
        [
          o.train,
          o.voie,
          o.debut,
          o.fin,
          o.type.name,
          o.conflit,
          o.conflitsAvec,
        ],
        [
          a['train'],
          a['track'],
          (a['start'] as num).toDouble(),
          (a['end'] as num).toDouble(),
          a['kind'],
          a['conflict'],
          a['conflicts_with'],
        ],
        reason: 'occupation n° $i',
      );
    }
  });

  final programmeDemo = lireProgramme(
    File('test/donnees/programme_demo.xlsx').readAsBytesSync(),
  );

  test('même clé que l\'onglet Départs (feuille:ligne:train)', () {
    final avecDepart = {
      for (final l in programmeDemo.lignesVoies)
        if (l.depart != null) l.cle,
    };
    final departs = {
      for (final d in programmeDemo.listeDeparts)
        if (parseTrainNumber(d.train) != null && parseClock(d.heure) != null)
          d.cle,
    };
    expect(avecDepart, isNotEmpty);
    expect(avecDepart, departs);
  });

  test('voies modifiées et trains annulés identiques au logiciel Windows', () {
    final attendu = jsonDecode(
      File('test/donnees/occupation_saisies_attendue.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    final s = attendu['saisies'] as Map<String, dynamic>;
    final saisies = Saisies(
      voies: {
        for (final e in (s['voies'] as Map<String, dynamic>).entries)
          e.key: e.value as String,
      },
      annules: {for (final c in s['annules'] as List) c as String},
    );
    final occ = occupationsVoies(
      appliquerSaisies(programmeDemo.lignesVoies, saisies),
    );
    final liste = attendu['occupations'] as List;
    expect(occ.length, liste.length);
    for (var i = 0; i < occ.length; i++) {
      final a = liste[i] as Map<String, dynamic>;
      final o = occ[i];
      expect(
        [
          o.ligne.cle,
          o.train,
          o.voie,
          o.type.name,
          o.conflit,
          o.conflitsAvec,
          o.annule,
          etiquette(o),
          o.detail,
        ],
        [
          a['key'],
          a['train'],
          a['track'],
          a['kind'],
          a['conflict'],
          a['conflicts_with'],
          a['cancelled'],
          a['label'],
          a['text'],
        ],
        reason: 'occupation n° $i',
      );
    }
  });

  test('saisies : retour à la voie du programme et lignes d\'origine', () {
    const ligne = LigneVoie(
      train: '1',
      voie: 'B',
      arrivee: 600,
      depart: 610,
      cle: 'P:5:1',
    );
    final deplace = appliquerSaisies(const [
      ligne,
    ], Saisies(voies: {'P:5:1': 'd'})).single;
    expect(
      (deplace.voie, deplace.voieProgramme, deplace.voieModifiee),
      ('D', 'B', true),
    );
    // Repartir d'une ligne déjà modifiée : sans saisie, voie du programme.
    final remis = appliquerSaisies([deplace], Saisies()).single;
    expect((remis.voie, remis.voieModifiee, remis.annule), ('B', false, false));
    final meme = appliquerSaisies(const [
      ligne,
    ], Saisies(voies: {'P:5:1': 'B'})).single;
    expect((meme.voieModifiee, meme.voieDemandee), (false, null));
    expect(ligne.voie, 'B'); // la ligne d'origine n'est pas modifiée
  });

  test(
    'voie V saisie dessinée sur V, « 12 » reste sur la voie du programme',
    () {
      const ligne = LigneVoie(
        train: '839722',
        voie: 'A',
        arrivee: 630,
        depart: 636,
        cle: 'P:9:839722',
      );
      final surV = appliquerSaisies(const [
        ligne,
      ], Saisies(voies: {'P:9:839722': 'v'})).single;
      expect(
        (surV.voie, surV.voieModifiee, surV.voieDemandee),
        ('V', true, null),
      );
      final occ = occupationsVoies([surV]);
      expect(lignesDuTableau(occ).last, 'V');
      final douze = appliquerSaisies(const [
        ligne,
      ], Saisies(voies: {'P:9:839722': '12'})).single;
      expect((douze.voie, douze.voieDemandee), ('A', '12'));
      expect(
        occupationsVoies([douze]).single.detail,
        contains('hors voies A–G et V'),
      );
      expect(voiesChoisissables, ['A', 'B', 'C', 'D', 'E', 'F', 'G', 'V']);
    },
  );

  test('séjour, repères, minuit et chevauchements', () {
    final occ = occupationsVoies(const [
      LigneVoie(train: 'A1', voie: 'D', arrivee: 622, depart: 630),
      LigneVoie(train: 'A2', voie: 'D', arrivee: 624),
      LigneVoie(train: 'A3', voie: 'D', arrivee: 630, depart: 640),
      LigneVoie(train: 'N1', voie: 'C', arrivee: 1430, depart: 10),
      LigneVoie(train: 'P1', voie: 'B', depart: 700),
    ]);
    final par = {for (final o in occ) o.train: o};
    expect(par['A1']!.conflit, isTrue);
    expect(par['A1']!.conflitsAvec, ['A2']);
    expect(par['A2']!.type, TypeOccupation.arrivee);
    expect(par['A3']!.conflit, isFalse); // arrive juste au départ de A1
    expect(par['N1']!.fin, 1450);
    expect(par['N1']!.duree, 20);
    expect(par['P1']!.type, TypeOccupation.depart);
    expect(
      par['A1']!.detail,
      'Train A1 · voie D · 10:22 → 10:30 (8 min à quai) · '
      '⚠ voie occupée en même temps par A2',
    );
    // Mise en page : 10 points par caractère, 4 points par minute.
    final (places, nb) = disposer(
      occ.where((o) => o.voie == 'D').toList(),
      debut: 600,
      zoom: 4,
      largeurTexte: (t) => t.length * 10.0,
    );
    expect(
      [for (final p in places) (p.occupation.train, p.couloir)],
      [
        ('A1', 0), // barre 88 → 120 : « A1 » tient dedans
        ('A2', 1), // arrive pendant le séjour : couloir suivant
        ('A3', 0), // 120 → 160, juste après A1 : même couloir
      ],
    );
    expect(places.first.texteDedans, isTrue);
    expect(nb, 2);
  });

  test('les numéros des repères proches ne se superposent pas', () {
    // Arrivée 10:36 (numéro à droite) et départ 10:49 (numéro à gauche) :
    // à 4 points par minute, les deux numéros se toucheraient.
    final occ = occupationsVoies(const [
      LigneVoie(train: '839917', voie: 'E', arrivee: 636),
      LigneVoie(train: '839920', voie: 'E', depart: 649),
    ]);
    final (places, nb) = disposer(
      occ,
      debut: 600,
      zoom: 4,
      largeurTexte: (t) => t.length * 7.0,
    );
    expect(nb, 2);
    expect(places.map((p) => p.couloir).toSet(), {0, 1});
    // À 12 points par minute il y a la place : un seul couloir.
    expect(
      disposer(
        occ,
        debut: 600,
        zoom: 12,
        largeurTexte: (t) => t.length * 7.0,
      ).$2,
      1,
    );
  });
}
