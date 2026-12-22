// Convergences qui suivent les saisies du jour (version 1.5.0) : la voie
// retenue est la voie saisie, un train annulé n'en a plus. Même règle que
// convergence_endpoints du logiciel Windows.
import 'departs.dart';
import 'programme.dart';

/// Arrivées et départs de l'analyse des convergences, saisies comprises.
///
/// [lignes] : lignes du programme (`Programme.lignesVoies`, avant
/// lierMateriel). Seules les voies A à G comptent (V n'a pas de
/// convergence) ; les doublons (même train, même voie, même heure) ne
/// comptent qu'une fois.
({List<Circulation> arrivees, List<Circulation> departs}) pointsConvergence(
  List<LigneVoie> lignes,
  Saisies saisies,
) {
  final arrivees = <Circulation>[], departs = <Circulation>[];
  final vusA = <String>{}, vusD = <String>{};
  for (final l in lignes) {
    if (saisies.annules.contains(l.cle)) continue;
    final train = parseTrainNumber(l.train);
    if (train == null) continue;
    final prevue = l.voieProgramme;
    final voulue = (saisies.voies[l.cle] ?? '').trim();
    final voie =
        (voulue.isEmpty ? null : parseVoieQuelconque(voulue)) ?? prevue;
    if (!voies.contains(voie)) continue;
    for (final (minutes, lieu, estArrivee) in [
      (l.arrivee, l.origine, true),
      (l.depart, l.terminus, false),
    ]) {
      if (minutes == null) continue;
      final zone = classifyZone(lieu.trim());
      if (zone == null) continue;
      if (!(estArrivee ? vusA : vusD).add('${train.$1}|$voie|$minutes')) {
        continue;
      }
      (estArrivee ? arrivees : departs).add(
        Circulation(
          train: train.$1,
          parite: train.$2 % 2 == 0 ? 'P' : 'I',
          voie: voie,
          lieu: lieu.trim(),
          zone: zone,
          minutes: minutes,
          cle: l.cle,
          voieProgramme: prevue,
        ),
      );
    }
  }
  return (arrivees: arrivees, departs: departs);
}
