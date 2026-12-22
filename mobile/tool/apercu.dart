// Aperçu web des écrans (contrôle visuel pendant le développement, jamais
// inclus dans l'APK) : horloge figée au 2 décembre 2026 à 8 h 30, programme
// et relevé Carto Tchoo de démonstration servis à côté de la page.
// flutter build web -t tool/apercu.dart, puis copier programme_demo.xlsx et
// carto_tchoo.json (test/donnees/carto_tchoo_demo_2026-12-02.json) dans build/web.
// ?fichier=programme_reutilisation.xlsx : autre programme copié dans build/web
// (ex. la feuille du 20 décembre 2026 avec Evo Voie et Réutilisation).
// ?horsservice=1 : bandeau « Hors service » ; ?alarme=depart|convergence|voieV
// (plusieurs séparés par des virgules) : les vraies alarmes de ce type, calculées
// à l'heure de ?heure=, s'affichent en plein écran (captures de la notice).
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:logi_reims/etat.dart';
import 'package:logi_reims/logique/mises_a_jour.dart';
import 'package:logi_reims/logique/departs.dart';
import 'package:logi_reims/logique/gare_en_direct.dart';
import 'package:logi_reims/main.dart';
import 'package:logi_reims/services/alarmes.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final params = Uri.base.queryParameters;
  // Arbre d'accessibilité actif : les scripts de capture y trouvent la position
  // des boutons et des textes (repères de la notice). ?semantique=0 le coupe :
  // un clic sur la frise des voies redevient un toucher à une position précise.
  if (params['semantique'] != '0') WidgetsBinding.instance.ensureSemantics();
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
    'en_service': params['horsservice'] == null,
    'saisies_jour': '${depart.year}-${depart.month}-${depart.day}',
    'saisies': jsonEncode({
      'retards': {
        'Programme:${params['ligne'] ?? '0'}:839719': 10,
        // ?retard=Programme:16:839714=21 : retard saisi qui crée une voie
        // occupée (démonstration de l'onglet Dévoiement).
        if (params['retard'] != null)
          params['retard']!.split('=').first: int.parse(
            params['retard']!.split('=').last,
          ),
      },
      // ?voie=Programme:28:839612=A&annule=Programme:29:839721 : saisies
      // d'essai pour l'onglet Voies.
      'voies': {
        if (params['voie'] != null)
          params['voie']!.split('=').first: params['voie']!.split('=').last,
      },
      'annules': [if (params['annule'] != null) params['annule']!],
    }),
  });
  final typesAlarme = {
    for (final nom in (params['alarme'] ?? '').split(','))
      ...TypeAlerte.values.where((t) => t.name == nom),
  };
  final etat = EtatAppli(
    alarmes: _AlarmesApercu(typesAlarme),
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

/// Faux service d'alarmes de l'aperçu : rien n'est programmé ni ne sonne ; les
/// alarmes que l'appli déclenche (types demandés par ?alarme=, et l'essai des
/// Réglages) restent affichées jusqu'au bouton ACQUITTER, comme sur Android.
class _AlarmesApercu extends ServiceAlarmes {
  _AlarmesApercu(this.types);
  final Set<TypeAlerte> types;
  final _affichees = <AlarmeActive>[];
  @override
  bool get disponible => true;
  @override
  Future<void> initialiser({void Function()? auToucher}) async {}
  @override
  Future<void> programmer(List<Alerte> alertes) async {}
  @override
  Future<Set<int>> programmees() async => {};
  @override
  Future<void> afficher(Alerte a) async {
    if (types.contains(a.type) || a.cle.startsWith('test:')) {
      _affichees.add(AlarmeActive(a.id, a.titre, a.texte));
    }
  }

  @override
  Future<List<AlarmeActive>> actives() async => List.of(_affichees);
  @override
  Future<void> acquitter(Iterable<int> ids) async {
    final liste = ids.toSet();
    _affichees.removeWhere((a) => liste.contains(a.id));
  }
}
