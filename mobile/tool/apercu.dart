// Aperçu web des écrans (contrôle visuel pendant le développement, jamais
// inclus dans l'APK) : horloge figée au 2 décembre 2026 à 8 h 30, programme
// et relevé Carto Tchoo de démonstration servis à côté de la page.
// flutter build web -t tool/apercu.dart, puis copier programme_demo.xlsx et
// carto_tchoo.json (test/donnees/carto_tchoo_demo_2026-12-02.json) dans build/web.
// ?fichier=programme_reutilisation.xlsx : autre programme copié dans build/web
// (ex. la feuille du 20 décembre 2026 avec Evo Voie et Réutilisation).
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:logi_reims/etat.dart';
import 'package:logi_reims/logique/mises_a_jour.dart';
import 'package:logi_reims/logique/gare_en_direct.dart';
import 'package:logi_reims/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final params = Uri.base.queryParameters;
  final depart = DateTime.parse(params['heure'] ?? '2026-12-02T08:30:00');
  final lancement = DateTime.now();
  DateTime horloge() => depart.add(DateTime.now().difference(lancement));
  final fichier = params['fichier'] ?? 'programme_demo.xlsx';
  final xlsx = await http.readBytes(Uri.base.resolve(fichier));
  final releve = jsonDecode(
    await http.read(Uri.base.resolve('carto_tchoo.json')),
  ) as Map<String, dynamic>;
  // Préférences en mémoire : l'aperçu ne touche pas au stockage du navigateur.
  // ignore: invalid_use_of_visible_for_testing_member
  SharedPreferences.setMockInitialValues({
    'programme_b64': base64Encode(xlsx),
    'programme_nom': fichier,
    'saisies_jour': '${depart.year}-${depart.month}-${depart.day}',
    'saisies': jsonEncode({
      'retards': {'Programme:${params['ligne'] ?? '0'}:839719': 10},
      // ?voie=Programme:28:839612=A&annule=Programme:29:839721 : saisies
      // d'essai pour l'onglet Voies.
      'voies': {
        if (params['voie'] != null)
          params['voie']!.split('=').first: params['voie']!.split('=').last,
      },
      'annules': [if (params['annule'] != null) params['annule']!],
    }),
  });
  final etat = EtatAppli(
    horloge: horloge,
    source: (uic) async => lireTableau(releve),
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
