// Tests des écrans : affichage des trois onglets sur un écran de téléphone
// et acquittement d'une alarme par le bouton ACQUITTER.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logi_reims/etat.dart';
import 'package:logi_reims/logique/traintracker.dart';
import 'package:logi_reims/main.dart';
import 'package:logi_reims/services/alarmes.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Faux service d'alarmes : retient ce qui a été acquitté.
class AlarmesFausses extends ServiceAlarmes {
  final acquittees = <int>[];
  @override
  bool get disponible => false;
  @override
  Future<void> initialiser({void Function()? auToucher}) async {}
  @override
  Future<void> acquitter(Iterable<int> ids) async => acquittees.addAll(ids);
}

void main() {
  final xlsx = File('test/donnees/programme_demo.xlsx').readAsBytesSync();
  final releve = jsonDecode(
    File('test/donnees/traintracker24_reims_2026-12-02.json')
        .readAsStringSync(),
  ) as Map<String, dynamic>;

  Future<(EtatAppli, AlarmesFausses)> preparer(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({
      'programme_b64': base64Encode(xlsx),
      'programme_nom': 'programme_demo.xlsx',
    });
    final alarmes = AlarmesFausses();
    final etat = EtatAppli(
      alarmes: alarmes,
      horloge: () => DateTime(2026, 12, 2, 8, 30),
      source: (uic, now) async => lireTableau([releve], now),
    );
    await tester.runAsync(etat.demarrer);
    addTearDown(etat.dispose);
    await tester.pumpWidget(AppliLogiReims(etat: etat));
    await tester.pump();
    return (etat, alarmes);
  }

  testWidgets('les trois onglets s\'affichent', (tester) async {
    await preparer(tester);
    expect(find.text('Paris Est'), findsWidgets);
    expect(find.text('+5 min · TrainTracker24'), findsOneWidget);
    await tester.tap(find.text('Convergences'));
    await tester.pump();
    expect(find.textContaining('Arrivée 839257'), findsOneWidget);
    await tester.tap(find.text('Comparaison'));
    await tester.pump();
    expect(
      find.text('Retard +5 min · Voie différente (B → A)'),
      findsOneWidget,
    );
  });

  testWidgets('alarme en plein écran et bouton ACQUITTER', (tester) async {
    final (etat, alarmes) = await preparer(tester);
    etat.alarmesEnCours = [
      AlarmeActive(
        42,
        'DÉPART DANS 5 MINUTES',
        'Train 839262 · Voie C · Terminus Laon · prévu à 08:47',
      ),
    ];
    etat.notifyListeners();
    await tester.pump();
    expect(find.text('DÉPART DANS 5 MINUTES'), findsOneWidget);
    await tester.tap(find.text('ACQUITTER'));
    await tester.pump();
    expect(alarmes.acquittees, [42]);
    expect(find.text('ACQUITTER'), findsNothing);
  });
}
