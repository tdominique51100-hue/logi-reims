// Voie V : l'itinéraire d'arrivée s'ouvre à la main. Pas de convergence sur
// cette voie, mais une alarme 5 minutes avant chaque arrivée prévue (version
// 1.4.0). Mêmes règles et même texte que le logiciel Windows (voie_v_alerts,
// voie_v_message). Logique pure, testée sans l'horloge du téléphone.
import 'departs.dart';
import 'programme.dart';

const voieManuelle = 'V';

/// Arrivée prévue sur la voie V : une par train et par heure.
class AlerteVoieV {
  AlerteVoieV({
    required this.train,
    required this.arrivee,
    required this.origine,
  }) : alerteA = arrivee - avanceAlerteMinutes,
       heure = clockText(arrivee);
  final String train;
  final double arrivee; // minutes depuis minuit (heure du programme)
  final double alerteA; // début de l'alarme : 5 minutes avant
  final String heure; // « 08:52 »
  final String origine;

  /// Trains de réutilisation et leurs heures (tête et queue réunies).
  final List<(String, double?)> reutilisations = [];

  /// Clés des lignes Excel réunies (feuille:ligne:train).
  final List<String> cles = [];
}

/// Alertes voie V des lignes du programme (Programme.lignesVoies, avant
/// lierMateriel). Une ligne compte si elle a une heure d'arrivée et si sa voie
/// retenue est V : la voie saisie à la main si elle se lit (comme
/// parseVoieQuelconque), sinon celle du programme ; une ligne annulée ne
/// compte pas. Les lignes d'un même train à la même heure (tête et queue)
/// ne donnent qu'une alerte. Triées par heure d'arrivée puis par train.
List<AlerteVoieV> alertesVoieV(List<LigneVoie> lignes, Saisies saisies) {
  final alertes = <String, AlerteVoieV>{};
  for (final l in lignes) {
    final arrivee = l.arrivee;
    if (arrivee == null || saisies.annules.contains(l.cle)) continue;
    final voulue = (saisies.voies[l.cle] ?? '').trim();
    final voie =
        (voulue.isEmpty ? null : parseVoieQuelconque(voulue)) ?? l.voie;
    if (voie != voieManuelle) continue;
    final a = alertes.putIfAbsent(
      '${l.train}|$arrivee',
      () => AlerteVoieV(
        train: l.train,
        arrivee: arrivee,
        origine: l.origine.trim(),
      ),
    );
    if (l.trainReutilisation.isNotEmpty) {
      a.reutilisations.add((l.trainReutilisation, l.heureReutilisation));
    }
    a.cles.add(l.cle);
  }
  return alertes.values.toList()..sort((a, b) {
    final parHeure = a.arrivee.compareTo(b.arrivee);
    return parHeure != 0 ? parHeure : a.train.compareTo(b.train);
  });
}

/// Texte de l'alarme voie V (le même que sur le PC).
String texteVoieV(AlerteVoieV a) {
  final lignes = [
    'Train ${a.train} arrive voie V à ${a.heure}'
        '${a.origine.isEmpty ? '' : ' · provenance ${a.origine}'}',
  ];
  if (a.reutilisations.isNotEmpty) {
    final textes = [
      for (final (train, heure) in a.reutilisations)
        heure == null ? train : '$train à ${clockText(heure)}',
    ];
    lignes.add('Réutilisation : ${textes.join(' · ')}');
  }
  lignes.add(
    "Ouvrir l'itinéraire manuellement vers la voie V. Alerte basée sur le "
    "programme : vérifier l'IHM selon la consigne en vigueur.",
  );
  return lignes.join('\n');
}
