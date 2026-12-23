// Tests des écrans : affichage des trois onglets sur un écran de téléphone
// et acquittement d'une alarme par le bouton ACQUITTER.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logi_reims/ecrans/commun.dart';
import 'package:logi_reims/ecrans/convergences.dart';
import 'package:logi_reims/ecrans/departs.dart';
import 'package:logi_reims/ecrans/devoiement.dart';
import 'package:logi_reims/ecrans/reglages.dart';
import 'package:logi_reims/ecrans/voies.dart';
import 'package:logi_reims/etat.dart';
import 'package:logi_reims/logique/departs.dart';
import 'package:logi_reims/logique/devoiement.dart';
import 'package:logi_reims/logique/gare_en_direct.dart';
import 'package:logi_reims/logique/mises_a_jour.dart';
import 'package:logi_reims/logique/voies.dart';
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
    File('test/donnees/carto_tchoo_demo_2026-12-02.json').readAsStringSync(),
  ) as Map<String, dynamic>;

  Future<(EtatAppli, AlarmesFausses)> preparer(
    WidgetTester tester, {
    String fichier = 'programme_demo.xlsx',
    DateTime? heure,
  }) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({
      'programme_b64': base64Encode(
        fichier == 'programme_demo.xlsx'
            ? xlsx
            : File('test/donnees/$fichier').readAsBytesSync(),
      ),
      'programme_nom': fichier,
    });
    final alarmes = AlarmesFausses();
    final etat = EtatAppli(
      alarmes: alarmes,
      horloge: () => heure ?? DateTime(2026, 12, 2, 8, 30),
      source: (uic) async => lireTableau(releve),
      verifierMiseAJour: () async => null,
    );
    await tester.runAsync(etat.demarrer);
    addTearDown(etat.dispose);
    await tester.pumpWidget(AppliLogiReims(etat: etat));
    await tester.pump();
    return (etat, alarmes);
  }

  testWidgets('en-tête bleu nuit : repère LR, heure jaune, pastilles rouges', (
    tester,
  ) async {
    await preparer(tester);
    expect(find.text('LR'), findsOneWidget);
    expect(find.text('LOGI REIMS'), findsOneWidget);
    final heure = tester.widget<Text>(find.text('08:30:00'));
    expect(heure.style?.color, cJauneSignal);
    final pastilles = tester.widgetList<Badge>(find.byType(Badge));
    expect(pastilles, isNotEmpty);
    for (final p in pastilles) {
      expect(p.backgroundColor, cRougeAlerte);
    }
    // Les boutons gardent leurs libellés d'accessibilité.
    for (final libelle in [
      'Charger le programme Excel',
      'Actualiser Carto Tchoo',
      'Réglages et aide',
      'Quitter (garder actif ou fin de service)',
    ]) {
      expect(find.byTooltip(libelle), findsOneWidget);
    }
  });

  testWidgets('bandeau de mise à jour aux couleurs de la charte', (
    tester,
  ) async {
    final (etat, _) = await preparer(tester);
    etat.miseAJour = const MiseAJour(
      version: '1.5.0',
      notes: '',
      page: 'https://exemple.invalid',
      telechargement: 'https://exemple.invalid/apk',
    );
    etat.notifyListeners();
    await tester.pump();
    expect(find.text('Version 1.5.0 disponible'), findsOneWidget);
    final bouton = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Télécharger'),
    );
    expect(bouton.style?.backgroundColor?.resolve(<WidgetState>{}), cBleuNuit);
  });

  testWidgets('Départs : puces, quatre compteurs et cartes de la charte', (
    tester,
  ) async {
    await preparer(tester);
    Finder dans(Finder f) =>
        find.descendant(of: find.byType(EcranDeparts), matching: f);
    final toutes = tester.widget<ChoiceChip>(
      dans(find.widgetWithText(ChoiceChip, 'Toutes')),
    );
    expect(toutes.selected, isTrue);
    for (final libelle in ['DÉPARTS', 'EN RETARD', 'RETARD MAX', 'ÉCARTS']) {
      expect(dans(find.text(libelle)), findsOneWidget);
    }
    // Paris Est (2716) : +5 min, heure estimée orange, heure prévue barrée.
    final heure = tester.widget<Text>(dans(find.text('08:50')).first);
    expect(heure.style?.color, cHeureOrange);
    expect(heure.style?.fontFamily, policeSignal);
    final prevue = tester.widget<Text>(dans(find.text('08:45')).first);
    expect(prevue.style?.decoration, TextDecoration.lineThrough);
    // Panneau de voie bleu nuit, lettre blanche.
    final voie = tester.widget<Container>(
      find
          .ancestor(
            of: dans(find.text('B')).first,
            matching: find.byType(Container),
          )
          .first,
    );
    expect((voie.decoration as BoxDecoration?)?.color, cBleuNuit);
  });

  testWidgets('fiche de correction d\'un départ : charte de la fiche Voies', (
    tester,
  ) async {
    final (etat, _) = await preparer(tester);
    final cle = etat.departs.firstWhere((d) => d.train == '2716').cle;
    Future<void> ouvrir() async {
      await tester.tap(find.textContaining('2716').first);
      await tester.pumpAndSettle();
    }

    await ouvrir();
    final fiche = find.byType(BottomSheet);
    Finder dans(Finder f) => find.descendant(of: fiche, matching: f);
    expect(dans(find.byType(PanneauVoie)), findsOneWidget);
    expect(dans(find.text('RETARD MANUEL (MINUTES)')), findsOneWidget);
    expect(dans(find.text('VOIE MODIFIÉE')), findsOneWidget);
    expect(dans(find.textContaining('Programme')), findsOneWidget);
    expect(dans(find.byType(BoutonVoie)), findsNWidgets(8)); // A à G et V
    expect(dans(find.text('Annuler le train')), findsOneWidget);
    expect(dans(find.text('Voir la gare sur Carto Tchoo')), findsOneWidget);
    await tester.enterText(dans(find.byType(TextField)), '10');
    await tester.tap(dans(find.widgetWithText(BoutonVoie, 'C')));
    await tester.pump();
    await tester.tap(dans(find.text('Enregistrer')));
    await tester.pumpAndSettle();
    expect(etat.saisies.retards[cle], 10);
    expect(etat.saisies.voies[cle], 'C');
    // Annulé : la fiche propose de le rétablir.
    await ouvrir();
    await tester.tap(dans(find.text('Annuler le train')));
    await tester.pumpAndSettle();
    await ouvrir();
    expect(dans(find.text('Rétablir le train')), findsOneWidget);
  });

  testWidgets('fiche de correction : petit écran et grande police', (
    tester,
  ) async {
    final (etat, _) = await preparer(tester);
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pump();
    // Premier départ de la liste, amené à l'écran (petit écran).
    final carte = find.textContaining(etat.departs.first.train).first;
    await tester.ensureVisible(carte);
    await tester.pumpAndSettle();
    await tester.tap(carte);
    await tester.pumpAndSettle();
    expect(find.text('RETARD MANUEL (MINUTES)'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('les trois onglets s\'affichent', (tester) async {
    await preparer(tester);
    expect(find.text('Paris Est'), findsWidgets);
    expect(find.text('+5 min · Carto Tchoo'), findsOneWidget);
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

  testWidgets('Convergences, Comparaison, Réglages : charte graphique', (
    tester,
  ) async {
    final (etat, _) = await preparer(tester);
    await tester.tap(find.text('Convergences'));
    await tester.pump();
    // Convergences : panneaux de voie bleu nuit, écart en orange.
    expect(
      find.descendant(
        of: find.byType(EcranConvergences),
        matching: find.byType(PanneauVoie),
      ),
      findsWidgets,
    );
    final ecart = tester.widget<Text>(
      find
          .descendant(
            of: find.byType(EcranConvergences),
            matching: find.textContaining(RegExp(r'^écart \d+ min$')),
          )
          .first,
    );
    expect(ecart.style?.color, cTexteOrange);
    // Comparaison : constat d'alerte en rouge de la charte.
    await tester.tap(find.text('Comparaison'));
    await tester.pump();
    final constat = tester.widget<Text>(
      find.text('Retard +5 min · Voie différente (B → A)'),
    );
    expect(constat.style?.color, cTexteRouge);
    // Pastille verte lisible (contraste ≥ 4,5:1 sur son fond teinté).
    final concordants = tester.widget<Text>(
      find.textContaining(RegExp(r'^\d+ concordants$')),
    );
    expect(concordants.style?.color, cTexteVert);
    // Réglages : titres de rubrique en bleu nuit.
    await tester.pumpWidget(MaterialApp(home: EcranReglages(etat: etat)));
    final titre = tester.widget<Text>(find.text('ALARMES'));
    expect(titre.style?.color, cBleuNuit);
  });

  testWidgets('mode d\'emploi : partie Dévoiement, convergences et voies', (
    tester,
  ) async {
    final (etat, _) = await preparer(tester);
    await tester.pumpWidget(MaterialApp(home: EcranReglages(etat: etat)));
    await tester.scrollUntilVisible(find.text('5. Dévoiement'), 400);
    expect(
      find.textContaining('liste les voies qui seront occupées'),
      findsOneWidget,
    );
    expect(
      find.textContaining('Les voies modifiées (onglets Départs, Voies et '),
      findsOneWidget,
    );
    await tester.scrollUntilVisible(find.text('10. Mises à jour'), 400);
  });

  testWidgets('petit écran et grande police : aucun débordement', (
    tester,
  ) async {
    await preparer(tester);
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pump();
    expect(tester.takeException(), isNull);
    for (final onglet in [
      'Convergences',
      'Voies',
      'Dévoiement',
      'Comparaison',
      'Départs',
    ]) {
      await tester.tap(find.text(onglet).last);
      await tester.pump();
      expect(tester.takeException(), isNull, reason: onglet);
    }
  });

  testWidgets('onglet Voies : graphique et détail d\'un train', (tester) async {
    await preparer(tester);
    await tester.tap(find.text('Voies'));
    await tester.pump();
    expect(find.text('52 trains'), findsOneWidget);
    expect(find.text('6 chevauchements'), findsOneWidget);
    expect(find.byType(CustomPaint), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('onglet Voies : changement de voie partagé avec Départs', (
    tester,
  ) async {
    final (etat, _) = await preparer(tester);
    Occupation occ(String train) =>
        etat.occupations.firstWhere((o) => o.train == train);
    // 839612 arrive sur D pendant le séjour du 839721 : on le déplace sur A.
    expect(occ('839721').conflit, isTrue);
    etat.changerVoieTrain(occ('839612').ligne, 'A');
    expect(occ('839612').voie, 'A');
    expect(occ('839721').conflit, isFalse);
    // Le séjour du 839721 déplacé sur E se retrouve dans l'onglet Départs.
    etat.changerVoieTrain(occ('839721').ligne, 'E');
    expect(etat.departs.firstWhere((d) => d.train == '839721').voie, 'E');
    expect(etat.saisies.voies[occ('839721').ligne.cle], 'E');
    // Retour à la voie du programme : la saisie est effacée.
    etat.changerVoieTrain(occ('839721').ligne, 'D');
    expect(etat.saisies.voies.containsKey(occ('839721').ligne.cle), isFalse);
    // Annulation depuis l'onglet Voies : le train libère sa voie.
    etat.basculerAnnulation(occ('839721').ligne.cle);
    expect(occ('839721').annule, isTrue);
    await tester.tap(find.text('Voies'));
    await tester.pump();
    // Restent 839211, 839614, 839716 et 839725 (6 au programme).
    expect(find.text('4 chevauchements'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('onglet Voies : barre de matériel réunissant deux lignes', (
    tester,
  ) async {
    final (etat, _) = await preparer(
      tester,
      fichier: 'programme_reutilisation.xlsx',
    );
    Occupation occ(String train) =>
        etat.occupations.firstWhere((o) => o.train == train);
    final barre = occ('839608 → 839256');
    final (depart, arrivee) = (barre.ligne.cles[0], barre.ligne.cles[1]);
    // Le changement de voie vaut pour les deux lignes Excel de la barre.
    etat.changerVoieTrain(barre.ligne, 'D');
    expect(etat.saisies.voies, {depart: 'D', arrivee: 'D'});
    expect(occ('839608 → 839256').voie, 'D');
    etat.changerVoieTrain(occ('839608 → 839256').ligne, 'F');
    expect(etat.saisies.voies, isEmpty);
    // Départ seul annulé (onglet Départs) : la barre reste, le détail le dit.
    etat.basculerAnnulation(depart);
    expect(occ('839608 → 839256').annule, isFalse);
    expect(occ('839608 → 839256').detail, contains('départ 839256 annulé'));
    // Annuler depuis l'onglet Voies annule toute la barre, puis la rétablit.
    etat.basculerAnnulationTrain(occ('839608 → 839256').ligne);
    expect(etat.saisies.annules, {depart, arrivee});
    expect(occ('839608 → 839256').annule, isTrue);
    etat.basculerAnnulationTrain(occ('839608 → 839256').ligne);
    expect(etat.saisies.annules, isEmpty);
  });

  // Train formé de deux rames, écrit sur deux lignes (version 1.5.1) : mêmes
  // règles que le logiciel Windows (tests/test_deux_rames.py).
  testWidgets('train formé de deux rames : un seul train partout', (
    tester,
  ) async {
    final (etat, _) = await preparer(
      tester,
      fichier: 'programme_deux_rames.xlsx',
      heure: DateTime(2026, 12, 20, 19, 50),
    );
    const cle1 = 'Programme:8:839771', cle2 = 'Programme:9:839771';
    const voieF = {'Programme:5:839762', 'Programme:7:839671', cle1, cle2};
    Occupation occ(String train) =>
        etat.occupations.firstWhere((o) => o.train == train);
    LigneDepart depart() =>
        etat.departs.singleWhere((d) => d.train == '839771');
    expect(etat.occupations.any((o) => o.conflit), isFalse);
    expect(depart().cle, cle1);
    expect(
      programmePourComparaison(etat.programme!)
          .where((p) => p.train == '839771')
          .length,
      1,
    );

    // Onglet Voies : les deux rames bougent ensemble.
    etat.changerVoieTrain(occ('839671 → 839771').ligne, 'G');
    expect(etat.saisies.voies, {for (final c in voieF) c: 'G'});
    expect(occ('839762 → 839771').voie, 'G');
    expect(depart().voie, 'G');
    etat.changerVoieTrain(occ('839762 → 839771').ligne, 'F');
    expect(etat.saisies.voies, isEmpty);

    // Onglet Départs : retard, voie et annulation sur les deux lignes.
    etat.modifierDepart(cle1, retard: 10, voie: 'B');
    expect(etat.saisies.retards, {cle1: 10, cle2: 10});
    expect(etat.saisies.voies, {cle1: 'B', cle2: 'B'});
    etat.modifierDepart(cle1, retard: 0, voie: '');
    expect(etat.saisies.vide, isTrue);
    etat.basculerAnnulation(cle1);
    expect(etat.saisies.annules, {cle1, cle2});
    expect(depart().etat, EtatDepart.annule);
    etat.basculerAnnulation(cle1);
    expect(etat.saisies.annules, isEmpty);

    // Une seule rame annulée dans l'onglet Voies : l'autre reste, le train part.
    etat.basculerAnnulationTrain(occ('839671 → 839771').ligne);
    expect(occ('839671 → 839771').annule, isTrue);
    expect(occ('839762 → 839771').annule, isFalse);
    expect(depart().etat, isNot(EtatDepart.annule));

    // Une saisie d'avant la 1.5.1, sur la seule 2ᵉ ligne, est quand même lue.
    etat.saisies.annules.clear();
    etat.saisies.retards[cle2] = 12;
    etat.modifierDepart('Programme:5:839762'); // recalcule
    expect(depart().retard, 12);
    expect(tester.takeException(), isNull);
  });

  testWidgets('onglet Voies : feuille avec réutilisation et voie V', (
    tester,
  ) async {
    await preparer(tester, fichier: 'programme_reutilisation.xlsx');
    await tester.tap(find.text('Voies'));
    await tester.pump();
    expect(find.text('18 trains'), findsOneWidget);
    expect(find.textContaining('chevauchement'), findsNothing);
    expect(find.text('V'), findsOneWidget); // ligne ajoutée après G
    // Légende repliée : elle s'ouvre d'un appui.
    expect(find.text('Durée estimée (10 min)'), findsNothing);
    await tester.tap(find.text('Légende'));
    await tester.pump();
    expect(find.text('Durée estimée (10 min)'), findsOneWidget);
    expect(find.text('Déjà passé'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('fiche d\'un train : voie, horaires, boutons de voie', (
    tester,
  ) async {
    final (etat, _) = await preparer(
      tester,
      fichier: 'programme_reutilisation.xlsx',
    );
    final o = etat.occupations.firstWhere((o) => o.train == '839608 → 839256');
    String? message;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FicheTrain(etat: etat, occupation: o, fait: (m) => message = m),
        ),
      ),
    );
    // Bouton (plein ou à contour) portant la lettre d'une voie.
    Finder boutonVoie(String v) => find.ancestor(
      of: find.text(v),
      matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
    );
    expect(find.text('839608 → 839256'), findsOneWidget);
    expect(find.text('voie F · prévue au programme : F'), findsOneWidget);
    for (final titre in [
      'ARRIVÉE',
      'DÉPART',
      'À QUAI',
      'DÉPLACER SUR LA VOIE',
    ]) {
      expect(find.text(titre), findsOneWidget);
    }
    for (final v in 'ABCDEFGV'.split('')) {
      expect(boutonVoie(v), findsOneWidget);
    }
    expect(find.text('Annuler le train'), findsOneWidget);
    await tester.tap(boutonVoie('D'));
    expect(message, 'Train 839608 → 839256 déplacé sur la voie D');
    expect(
      etat.occupations.firstWhere((o) => o.train == '839608 → 839256').voie,
      'D',
    );
  });

  testWidgets('fiche d\'un train : voie V, petit écran et grande police', (
    tester,
  ) async {
    final (etat, _) = await preparer(
      tester,
      fichier: 'programme_reutilisation.xlsx',
    );
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final o = etat.occupations.firstWhere((o) => o.train == '839608 → 839256');
    String? message;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FicheTrain(etat: etat, occupation: o, fait: (m) => message = m),
        ),
      ),
    );
    expect(find.byType(BoutonVoie), findsNWidgets(8));
    expect(tester.takeException(), isNull);
    final v = find.widgetWithText(BoutonVoie, 'V');
    await tester.ensureVisible(v);
    await tester.tap(v);
    expect(message, 'Train 839608 → 839256 déplacé sur la voie V');
    expect(
      etat.occupations.firstWhere((o) => o.train == '839608 → 839256').voie,
      'V',
    );
  });

  // Dévoiement (version 1.5.0). Textes calculés par le logiciel Windows sur
  // le même programme : 839714 en retard de 21 min bloque 839655 sur la voie G.
  UniteDeplacable unite(EtatAppli etat, String train) =>
      unitesDeplacables(etat.barres).firstWhere((u) => u.train == train);

  testWidgets('onglet Dévoiement : problème, Proposer, Appliquer', (
    tester,
  ) async {
    final (etat, _) = await preparer(tester);
    final u = unite(etat, '839714');
    expect(
      etat.appliquerDevoiement(u, u.voie, retard: 21),
      'Retard saisi : +21 min',
    );
    expect(etat.saisies.retards['Programme:16:839714'], 21);
    await tester.tap(find.text('Dévoiement'));
    await tester.pump();
    expect(
      find.text(
        '09:22 · Voie G occupée · 839655 arrive, 839714 (+21 min) est à '
        'quai jusqu\'à 09:27',
      ),
      findsOneWidget,
    );
    expect(find.text('4 voies occupées'), findsOneWidget);
    final appliquer = find.widgetWithText(FilledButton, 'Appliquer');
    expect(tester.widget<FilledButton>(appliquer).onPressed, isNull);
    await tester.tap(find.text('Proposer'));
    await tester.pump();
    expect(
      find.text(
        '4 changements · 839714 : voie G → A · 839716 : voie G → A · '
        '839721 : voie D → A · 839725 : voie D → A · aucune convergence créée',
      ),
      findsOneWidget,
    );
    await tester.ensureVisible(appliquer);
    await tester.pump();
    await tester.tap(appliquer);
    await tester.pump();
    for (final cle in u.barres.expand((b) => b.ligne.cles)) {
      expect(etat.saisies.voies[cle], 'A');
    }
    expect(etat.problemes, isEmpty);
    expect(etat.proposition, isNull);
    await tester.drag(find.byType(ListView), const Offset(0, 2000));
    await tester.pumpAndSettle();
    expect(find.text('Aucune voie occupée à venir'), findsOneWidget);
    expect(
      find.text(
        'Dévoiement appliqué : 839714 voie A · 839716 voie A · 839721 voie A '
        '· 839725 voie A',
      ),
      findsWidgets,
    );
    // La voie déplacée est marquée « ⇄ » dans l'onglet Départs aussi.
    expect(etat.departs.firstWhere((d) => d.train == '839714').voie, 'A');
  });

  testWidgets('fiche : effet d\'un choix de voie et d\'un retard', (
    tester,
  ) async {
    final (etat, _) = await preparer(tester);
    final u = unite(etat, '839714');
    etat.appliquerDevoiement(u, u.voie, retard: 21);
    String? message;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FicheDevoiement(
            etat: etat,
            uniteId: u.id,
            fait: (m) => message = m,
          ),
        ),
      ),
    );
    expect(find.text('Voie G (actuelle) : 1 voie occupée'), findsOneWidget);
    expect(find.text('retard retenu : +21 min'), findsOneWidget);
    expect(find.byType(BoutonVoie), findsNWidgets(8));
    await tester.tap(find.widgetWithText(BoutonVoie, 'C'));
    await tester.pump();
    final effet = find.text(
      'Voie C : règle 1 problème · crée 1 voie occupée · ne crée aucune '
      'convergence',
    );
    expect(effet, findsOneWidget);
    expect(tester.widget<Text>(effet).style?.color, cTexteRouge);
    await tester.tap(find.widgetWithText(BoutonVoie, 'B'));
    await tester.pump();
    expect(
      find.text(
        'Voie B : règle 1 problème · ne crée aucune voie occupée · ne crée '
        'aucune convergence',
      ),
      findsOneWidget,
    );
    // Retard d'essai : rien n'est enregistré avant « Appliquer ».
    await tester.tap(find.widgetWithText(BoutonVoie, 'G'));
    await tester.enterText(find.byType(TextField), '0');
    await tester.pump();
    expect(
      find.text('Voie G (actuelle) : aucune voie occupée'),
      findsOneWidget,
    );
    expect(find.text('retard retenu : aucun'), findsOneWidget);
    expect(etat.saisies.retards['Programme:16:839714'], 21);
    final appliquer = find.widgetWithText(FilledButton, 'Appliquer');
    await tester.ensureVisible(appliquer);
    await tester.tap(appliquer);
    expect(message, 'Retard saisi effacé');
    expect(etat.saisies.retards.containsKey('Programme:16:839714'), isFalse);
  });

  testWidgets('fiche : un train à quai garde sa voie', (tester) async {
    final (etat, _) = await preparer(
      tester,
      heure: DateTime(2026, 12, 2, 9, 0),
    );
    final u = unite(etat, '839714');
    expect(u.figee, isTrue);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FicheDevoiement(etat: etat, uniteId: u.id, fait: (_) {}),
        ),
      ),
    );
    expect(find.text('Train à quai : voie non modifiable'), findsOneWidget);
    for (final b in tester.widgetList<BoutonVoie>(find.byType(BoutonVoie))) {
      expect(b.onPressed, isNull, reason: b.voie);
    }
    expect(
      tester
          .widget<OutlinedButton>(
            find.widgetWithText(OutlinedButton, 'Programme (voie G)'),
          )
          .onPressed,
      isNull,
    );
  });

  testWidgets('proposition périmée quand un retard change', (tester) async {
    final (etat, _) = await preparer(tester);
    await tester.tap(find.text('Dévoiement'));
    await tester.pump();
    await tester.tap(find.text('Proposer'));
    await tester.pump();
    final appliquer = find.widgetWithText(FilledButton, 'Appliquer');
    expect(tester.widget<FilledButton>(appliquer).onPressed, isNotNull);
    expect(etat.propositionPerimee, isFalse);
    // Retard saisi dans l'onglet Départs après « Proposer ».
    etat.modifierDepart('Programme:16:839714', retard: 21);
    await tester.pump();
    expect(etat.propositionPerimee, isTrue);
    expect(
      find.text('Les données ont changé : touchez à nouveau Proposer'),
      findsOneWidget,
    );
    expect(tester.widget<FilledButton>(appliquer).onPressed, isNull);
    final avant = Map.of(etat.saisies.voies);
    etat.appliquerProposition();
    expect(etat.saisies.voies, avant);
  });

  testWidgets('onglet Dévoiement : petit écran et grande police', (
    tester,
  ) async {
    final (etat, _) = await preparer(tester);
    final u = unite(etat, '839714');
    etat.appliquerDevoiement(u, u.voie, retard: 21);
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.tap(find.text('Dévoiement'));
    await tester.pump();
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Proposer'));
    await tester.pump();
    expect(tester.takeException(), isNull);
    // Toucher un problème ouvre la fiche du train qui arrive le plus tard.
    final probleme = find.textContaining('09:22 · Voie G occupée');
    await tester.ensureVisible(probleme);
    await tester.pump();
    await tester.tap(probleme);
    await tester.pumpAndSettle();
    expect(find.byType(FicheDevoiement), findsOneWidget);
    expect(find.text('Train 839655'), findsOneWidget);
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

  testWidgets('alarme voie V : plein écran bleu', (tester) async {
    final (etat, _) = await preparer(tester);
    etat.alarmesEnCours = [
      AlarmeActive(
        7,
        'ITINÉRAIRE MANUEL · VOIE V',
        'Train 839653 arrive voie V à 08:52 · provenance CHAMP. TGV',
      ),
    ];
    etat.notifyListeners();
    await tester.pump();
    final fond = tester.widget<Material>(
      find
          .ancestor(
            of: find.text('ITINÉRAIRE MANUEL · VOIE V'),
            matching: find.byType(Material),
          )
          .first,
    );
    expect(fond.color, const Color(0xFF2952A3));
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
