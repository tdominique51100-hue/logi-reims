# Logi Reims pour Android

Appli Flutter : départs en direct, convergences, comparaison avec Carto Tchoo
et alarmes à acquitter. Mêmes règles que le logiciel Windows (`../logi_convergences.py`).

- `lib/logique/` : lecture Excel, convergences, Carto Tchoo, départs et alarmes (testés).
- `lib/services/alarmes.dart` : notifications Android programmées.
- `lib/ecrans/` : écrans ; `lib/etat.dart` : état de l'appli.
- `test/` : tests ; `attendu_windows.json` contient les résultats du logiciel Windows
  sur le programme de démonstration (l'appli doit trouver les mêmes) ;
  `carto_tchoo_reims.json` est une vraie réponse de api.tchoo.net pour Reims (la même
  que `../tests/donnees/tchoo_reims_deparr.json`) et `carto_tchoo_demo_2026-12-02.json`
  le relevé de démonstration du jour du programme, au format Carto Tchoo.
- `tool/apercu.dart` : aperçu web des écrans avec les données de démonstration.

Vérifications (Flutter 3.47.9) :

```bash
flutter analyze
dart format --output none --set-exit-if-changed lib test tool
TZ=Europe/Paris flutter test
```

L'APK est fabriqué par GitHub Actions (`.github/workflows/appli-android.yml`).
Mode d'emploi pour l'utilisateur : `../docs/Notice_Logi_Reims_Android.pdf`
(résumé : `LISEZ-MOI-ANDROID.txt`).
