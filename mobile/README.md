# Logi Reims pour Android

Appli Flutter : départs en direct, convergences, comparaison avec TrainTracker24
et alarmes à acquitter. Mêmes règles que le logiciel Windows (`../logi_convergences.py`).

- `lib/logique/` : lecture Excel, convergences, TrainTracker24, départs et alarmes (testés).
- `lib/services/alarmes.dart` : notifications Android programmées.
- `lib/ecrans/` : écrans ; `lib/etat.dart` : état de l'appli.
- `test/` : tests ; `attendu_windows.json` contient les résultats du logiciel Windows
  sur le programme de démonstration (l'appli doit trouver les mêmes).
- `tool/apercu.dart` : aperçu web des écrans avec les données de démonstration.

Vérifications (Flutter 3.47.9) :

```bash
flutter analyze
dart format --output none --set-exit-if-changed lib test tool
TZ=Europe/Paris flutter test
```

L'APK est fabriqué par GitHub Actions (`.github/workflows/appli-android.yml`).
Mode d'emploi pour l'utilisateur : `LISEZ-MOI-ANDROID.txt`.
