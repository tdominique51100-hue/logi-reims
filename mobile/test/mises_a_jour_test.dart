// Vérification des mises à jour (même règle que le logiciel Windows).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logi_reims/logique/mises_a_jour.dart';
import 'package:logi_reims/version.dart';

Map<String, dynamic> publication(String tag, {bool avecApk = true}) => {
  'tag_name': tag,
  'html_url': 'https://github.com/x/releases/tag/$tag',
  'body': 'Nouveautés',
  'assets': [
    if (avecApk)
      {
        'name': nomFichierApk,
        'browser_download_url':
            'https://github.com/x/releases/download/$tag/$nomFichierApk',
      },
  ],
};

void main() {
  test('numéros de version', () {
    expect(lireVersion('v1.2.3'), [1, 2, 3]);
    expect(lireVersion('1.10'), [1, 10, 0]);
    expect(lireVersion('version 2'), isNull);
  });

  test('version plus récente : lien direct vers l\'APK', () {
    final maj = comparerPublication(publication('v1.10.0'), '1.9.9')!;
    expect(maj.version, '1.10.0');
    expect(maj.notes, 'Nouveautés');
    expect(maj.telechargement, endsWith('/v1.10.0/$nomFichierApk'));
    final sansApk = comparerPublication(
      publication('v2.0.0', avecApk: false),
      '1.1.0',
    )!;
    expect(sansApk.telechargement, sansApk.page);
  });

  test('rien de neuf', () {
    expect(comparerPublication(publication('v1.1.0'), '1.1.0'), isNull);
    expect(comparerPublication(publication('v1.0.0'), '1.1.0'), isNull);
    expect(
      comparerPublication({
        ...publication('v9.0.0'),
        'prerelease': true,
      }, '1.1.0'),
      isNull,
    );
    expect(comparerPublication('pas une publication', '1.1.0'), isNull);
  });

  test('interrogation de GitHub', () async {
    Future<MiseAJour?> avec(int code, Object corps) => chercherMiseAJour(
      actuelle: '1.1.0',
      client: MockClient(
        (requete) async =>
            http.Response.bytes(utf8.encode(jsonEncode(corps)), code),
      ),
    );
    expect((await avec(200, publication('v1.2.0')))!.version, '1.2.0');
    expect(await avec(200, publication('v1.1.0')), isNull);
    expect(await avec(404, {'message': 'Not Found'}), isNull);
    expect(avec(403, {'message': 'rate limit'}), throwsException);
  });

  test('même version dans pubspec.yaml et version.dart', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final version = RegExp(
      r'^version:\s*([\d.]+)\+\d+',
      multiLine: true,
    ).firstMatch(pubspec)![1];
    expect(version, versionAppli);
  });
}
