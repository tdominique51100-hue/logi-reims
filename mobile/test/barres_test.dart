// Allure des barres de l'onglet Voies : mêmes règles et mêmes couleurs que le
// logiciel Windows (track_bar_kind et TRACK_BAR_COLORS de logi_convergences.py).
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logi_reims/ecrans/commun.dart';
import 'package:logi_reims/ecrans/voies.dart';
import 'package:logi_reims/logique/programme.dart';
import 'package:logi_reims/logique/reutilisation.dart';
import 'package:logi_reims/logique/voies.dart';

void main() {
  final occ = occupationsVoies(
    lireProgramme(File('test/donnees/programme_demo.xlsx').readAsBytesSync())
        .lignesVoies,
  );
  Occupation premiere(bool Function(Occupation) test) => occ.firstWhere(test);

  test('genre de barre : passé, chevauchement, séjour, repères', () {
    final conflit = premiere(
      (o) => o.type == TypeOccupation.sejour && o.conflit && !o.annule,
    );
    expect(genreBarre(conflit, null), GenreBarre.conflit);
    // Un séjour terminé passe en « déjà passé », même en chevauchement.
    expect(genreBarre(conflit, conflit.fin + 1), GenreBarre.passe);
    expect(genreBarre(conflit, conflit.fin - 1), GenreBarre.conflit);
    final sejour = premiere(
      (o) =>
          o.type == TypeOccupation.sejour &&
          !o.conflit &&
          !o.annule &&
          !o.ligne.estime,
    );
    expect(genreBarre(sejour, null), GenreBarre.sejour);
    final arrivee = premiere(
      (o) => o.type == TypeOccupation.arrivee && !o.conflit && !o.annule,
    );
    // Un repère ne passe jamais en « déjà passé ».
    expect(genreBarre(arrivee, arrivee.fin + 60), GenreBarre.arrivee);
    final depart = premiere(
      (o) => o.type == TypeOccupation.depart && !o.conflit && !o.annule,
    );
    expect(genreBarre(depart, null), GenreBarre.depart);
  });

  test('genre de barre : durée estimée (manœuvre de garage sans heure)', () {
    // Même chaîne que l'appli : barres de matériel, puis occupation.
    final reutilisation = occupationsVoies(
      lierMateriel(
        lireProgramme(
          File('test/donnees/programme_reutilisation.xlsx').readAsBytesSync(),
        ).lignesVoies,
      ),
    );
    final estimee = reutilisation.firstWhere(
      (o) => o.ligne.estime && !o.conflit && !o.annule,
    );
    expect(genreBarre(estimee, null), GenreBarre.estime);
  });

  test('couleurs des barres identiques au PC', () {
    expect(couleursBarres[GenreBarre.sejour]!.fond, cBleuQuai);
    expect(couleursBarres[GenreBarre.sejour]!.dedans, Colors.white);
    expect(couleursBarres[GenreBarre.sejour]!.dehors, const Color(0xFF1F3B66));
    expect(couleursBarres[GenreBarre.passe]!.fond, const Color(0xFFC9D4EA));
    expect(couleursBarres[GenreBarre.estime]!.fond, Colors.white);
    expect(couleursBarres[GenreBarre.estime]!.contour, cBleuQuai);
    expect(couleursBarres[GenreBarre.conflit]!.fond, cRougeAlerte);
    expect(couleursBarres[GenreBarre.conflit]!.dehors, const Color(0xFFA50E26));
    expect(couleursBarres[GenreBarre.annule]!.fond, cGrisAnnule);
    expect(couleursBarres[GenreBarre.annule]!.dedans, const Color(0xFF4B5563));
    expect(couleursBarres[GenreBarre.arrivee]!.fond, cSarcelle);
    expect(couleursBarres[GenreBarre.depart]!.fond, cViolet);
  });
}
