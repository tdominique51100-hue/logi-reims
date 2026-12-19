// Vérification des mises à jour : compare la version de l'appli à la
// dernière version publiée sur la page « Releases » du dépôt GitHub.
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../version.dart';

const urlDernierePublication =
    'https://api.github.com/repos/tdominique51100-hue/logi-reims/releases/latest';
const urlPagePublications =
    'https://github.com/tdominique51100-hue/logi-reims/releases/latest';
const nomFichierApk = 'Logi_Reims_Android.apk';

class MiseAJour {
  const MiseAJour({
    required this.version,
    required this.notes,
    required this.page,
    required this.telechargement,
  });
  final String version;
  final String notes;
  final String page;
  final String telechargement; // lien direct de l'APK (ou la page)
}

/// « v1.2.3 » ou « 1.2.3 » → [1, 2, 3] ; null si ce n'est pas une version.
List<int>? lireVersion(Object? texte) {
  final m = RegExp(r'^v?(\d+)\.(\d+)(?:\.(\d+))?$')
      .firstMatch('${texte ?? ''}'.trim());
  if (m == null) return null;
  return [int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3] ?? '0')];
}

int _comparer(List<int> a, List<int> b) {
  for (var i = 0; i < 3; i++) {
    if (a[i] != b[i]) return a[i].compareTo(b[i]);
  }
  return 0;
}

/// Mise à jour proposée par la publication GitHub, ou null si elle n'est
/// pas plus récente que [actuelle] (même règle que le logiciel Windows).
MiseAJour? comparerPublication(Object? publication, String actuelle) {
  if (publication is! Map<String, dynamic>) return null;
  if (publication['draft'] == true || publication['prerelease'] == true) {
    return null;
  }
  final derniere = lireVersion(publication['tag_name']);
  final mienne = lireVersion(actuelle);
  if (derniere == null || mienne == null || _comparer(derniere, mienne) <= 0) {
    return null;
  }
  final page = (publication['html_url'] as String?) ?? urlPagePublications;
  var lien = page;
  for (final a in (publication['assets'] as List?) ?? const []) {
    if (a is Map &&
        a['name'] == nomFichierApk &&
        a['browser_download_url'] is String) {
      lien = a['browser_download_url'] as String;
    }
  }
  return MiseAJour(
    version: derniere.join('.'),
    notes: ((publication['body'] as String?) ?? '').trim(),
    page: page,
    telechargement: lien,
  );
}

/// Interroge GitHub. Renvoie la mise à jour, ou null s'il n'y a rien de neuf
/// (ou aucune version publiée). Lève une exception si le réseau ne répond pas.
Future<MiseAJour?> chercherMiseAJour({
  http.Client? client,
  String actuelle = versionAppli,
}) async {
  final c = client ?? http.Client();
  try {
    final r = await c
        .get(
          Uri.parse(urlDernierePublication),
          headers: const {
            'Accept': 'application/vnd.github+json',
            'User-Agent': 'LogiReims',
          },
        )
        .timeout(const Duration(seconds: 15));
    if (r.statusCode == 404) return null; // rien de publié pour l'instant
    if (r.statusCode != 200) {
      throw Exception('GitHub répond HTTP ${r.statusCode}');
    }
    return comparerPublication(jsonDecode(utf8.decode(r.bodyBytes)), actuelle);
  } finally {
    if (client == null) c.close();
  }
}
