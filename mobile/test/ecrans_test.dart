// Tests des écrans : affichage des trois onglets sur un écran de téléphone
// et acquittement d'une alarme par le bouton ACQUITTER.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logi_reims/etat.dart';
import 'package:logi_reims/logique/traintracker.dart';
import 'package:logi_reims/main.dart';
import 'package:logi_reims/services/alarmes.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Faux service d'alarmes : retient ce qui a été acquitté.
class AlarmesFausses extends ServiceAlarmes {
  final acquittees = <int>[];
  int annulations = 0;
  @override
  bool get disponible => false;
  @override
  Future<void> initialiser({void Function()? auToucher}) async {}
  @override
  Future<void> acquitter(Iterable<int> ids) async => acquittees.addAll(ids);
  @override
  Future<void> toutAnnuler() async => annulations++;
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
      verifierMiseAJour: () async => null,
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

  testWidgets('onglet Voies : graphique et détail d\'un train', (tester) async {
    await preparer(tester);
    await tester.tap(find.text('Voies'));
    await tester.pump();
    expect(find.text('52 trains · 6 ⚠ voie occupée'), findsOneWidget);
    expect(find.byType(CustomPaint), findsWidgets);
    expect(tester.takeException(), isNull);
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

  testWidgets('retour : Fin de service coupe les alarmes, puis reprise', (
    tester,
  ) async {
    final (etat, alarmes) = await preparer(tester);
    final appels = <MethodCall>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (appel) async {
        appels.add(appel);
        return null;
      },
    );
    // Bouton retour d'Android : la fenêtre de choix s'ouvre.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Garder actif'), findsOneWidget);
    await tester.tap(find.text('Annuler'));
    await tester.pumpAndSettle();
    expect(etat.enService, isTrue);

    await tester.tap(find.byIcon(Icons.power_settings_new));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fin de service'));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();
    expect(etat.enService, isFalse);
    expect(alarmes.annulations, 1);
    expect(appels.any((a) => a.method == 'SystemNavigator.pop'), isTrue);
    expect(
      find.text('Hors service : aucune alarme ne sonnera'),
      findsOneWidget,
    );

    await tester.tap(find.text('Reprendre\nle service'));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
    expect(etat.enService, isTrue);
    expect(find.text('Hors service : aucune alarme ne sonnera'), findsNothing);
  });

  testWidgets('Garder actif ferme l\'appli sans couper les alarmes', (
    tester,
  ) async {
    final (etat, alarmes) = await preparer(tester);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (_) async => null,
    );
    await tester.tap(find.byIcon(Icons.power_settings_new));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Garder actif'));
    await tester.pumpAndSettle();
    expect(etat.enService, isTrue);
    expect(alarmes.annulations, 0);
  });
}
