// Aperçu web des écrans (contrôle visuel pendant le développement, jamais
// inclus dans l'APK) : horloge figée au 2 décembre 2026 à 8 h 30, programme
// et relevé TrainTracker24 de démonstration servis à côté de la page.
// flutter build web -t tool/apercu.dart, puis copier programme_demo.xlsx et
// traintracker24.json dans build/web.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:logi_reims/etat.dart';
import 'package:logi_reims/logique/mises_a_jour.dart';
import 'package:logi_reims/logique/traintracker.dart';
import 'package:logi_reims/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final params = Uri.base.queryParameters;
  final depart = DateTime.parse(params['heure'] ?? '2026-12-02T08:30:00');
  final lancement = DateTime.now();
  DateTime horloge() => depart.add(DateTime.now().difference(lancement));
  final xlsx = await http.readBytes(Uri.base.resolve('programme_demo.xlsx'));
  final releve = jsonDecode(
    await http.read(Uri.base.resolve('traintracker24.json')),
  ) as Map<String, dynamic>;
  // Préférences en mémoire : l'aperçu ne touche pas au stockage du navigateur.
  // ignore: invalid_use_of_visible_for_testing_member
  SharedPreferences.setMockInitialValues({
    'programme_b64': base64Encode(xlsx),
    'programme_nom': 'programme_demo.xlsx',
    'saisies_jour': '2026-12-2',
    'saisies': jsonEncode({
      'retards': {'Programme:${params['ligne'] ?? '0'}:839719': 10},
      'voies': <String, String>{},
      'annules': <String>[],
    }),
  });
  final etat = EtatAppli(
    horloge: horloge,
    source: (uic, now) async => lireTableau([releve], now),
    // ?maj=1.2.0 simule une version plus récente publiée sur GitHub.
    verifierMiseAJour: () async => params['maj'] == null
        ? null
        : MiseAJour(
            version: params['maj']!,
            notes: 'Aperçu',
            page: urlPagePublications,
            telechargement: urlPagePublications,
          ),
  );
  await etat.demarrer();
  runApp(AppliLogiReims(etat: etat));
}
