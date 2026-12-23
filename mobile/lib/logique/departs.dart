// Départs en direct et alarmes : retard retenu, état de chaque départ,
// alarmes « départ dans 5 minutes », « convergence » et « voie V ». Logique pure,
// testée avec une heure fournie (aucun accès à l'horloge du téléphone ici).
import 'programme.dart';
import 'voie_v.dart';

/// Saisies manuelles du jour (clés identiques au logiciel Windows).
class Saisies {
  Saisies({
    Map<String, int>? retards,
    Map<String, String>? voies,
    Set<String>? annules,
  }) : retards = retards ?? {},
       voies = voies ?? {},
       annules = annules ?? {};
  final Map<String, int> retards;
  final Map<String, String> voies;
  final Set<String> annules;

  bool get vide => retards.isEmpty && voies.isEmpty && annules.isEmpty;

  Map<String, Object> versJson() => {
    'retards': retards,
    'voies': voies,
    'annules': annules.toList(),
  };

  static Saisies depuisJson(Map<String, dynamic> j) => Saisies(
    retards: {
      for (final e in (j['retards'] as Map? ?? {}).entries)
        '${e.key}': (e.value as num).toInt(),
    },
    voies: {
      for (final e in (j['voies'] as Map? ?? {}).entries)
        '${e.key}': '${e.value}',
    },
    annules: {for (final v in (j['annules'] as List? ?? [])) '$v'},
  );
}

/// Saisies d'un départ écrit sur les lignes [cles] : retard, voie saisie (ou
/// « ») et annulation. Annulé seulement si toutes ses lignes le sont : une rame
/// annulée dans l'onglet Voies n'empêche pas le train de partir.
({int retard, String voie, bool annule}) saisiesDuDepart(
  List<String> cles,
  Saisies saisies,
) => (
  retard: cles
      .map((c) => saisies.retards[c] ?? 0)
      .fold(0, (a, b) => a > b ? a : b),
  voie: cles
      .map((c) => saisies.voies[c] ?? '')
      .firstWhere((v) => v.isNotEmpty, orElse: () => ''),
  annule: cles.isNotEmpty && cles.every(saisies.annules.contains),
);

enum EtatDepart { urgent, approche, retard, normal, annule }

class LigneDepart {
  LigneDepart({
    required this.cle,
    required this.train,
    required this.prevu,
    required this.estime,
    required this.retard,
    required this.origineRetard,
    required this.voie,
    required this.voieProgramme,
    required this.terminus,
    required this.etat,
    required this.minutesRestantes,
  });
  final String cle;
  final String train;
  final DateTime prevu;
  final DateTime estime;
  final int retard;
  final String origineRetard; // « cause (Carto Tchoo) », « Carto Tchoo », « Saisie manuelle » ou ''
  final String voie; // voie retenue : saisie, sinon celle du programme
  final String voieProgramme; // voie du programme Excel ('—' si vide)
  final String terminus;
  final EtatDepart etat;
  final int minutesRestantes;
}

/// Retard retenu : le plus grand entre Carto Tchoo et la saisie manuelle.
/// La cause publiée par Carto Tchoo vient d'abord, la source entre
/// parenthèses (« Réutilisation d'un train (Carto Tchoo) »), comme sur le PC.
(int, String) retardRetenu(
  String train,
  Map<String, int> retardsSource,
  int manuel, {
  Map<String, String> causes = const {},
}) {
  final numero = normalizeTrain(train);
  final auto = numero == null ? 0 : (retardsSource[numero] ?? 0);
  if (manuel > auto) return (manuel, 'Saisie manuelle');
  if (auto <= 0) return (0, '');
  final cause = (causes[numero] ?? '').trim();
  return (auto, cause.isEmpty ? 'Carto Tchoo' : '$cause (Carto Tchoo)');
}

bool memeJour(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

/// Départs à venir du programme, triés par heure estimée.
/// [zone] : « Toutes les zones », « Zone 1 » ou « Zone 2 ».
List<LigneDepart> calculerDeparts({
  required Programme programme,
  required String zone,
  required Map<String, int> retardsSource,
  Map<String, String> causesSource = const {},
  required Saisies saisies,
  required DateTime maintenant,
}) {
  if (programme.date != null && !memeJour(programme.date!, maintenant)) {
    return const [];
  }
  final voulues = destinationsParZone[zone];
  final jour = DateTime(maintenant.year, maintenant.month, maintenant.day);
  final lignes = <LigneDepart>[];
  final affiches = <String>{}; // un train de deux rames : une seule ligne
  for (final d in programme.listeDeparts) {
    final train = parseTrainNumber(d.train)?.$1;
    final terminus = texteCellule(d.terminus);
    if (train == null || terminus.isEmpty || d.heure == null) continue;
    if (voulues != null &&
        !voulues.any((v) => plain(terminus).contains(plain(v)))) {
      continue;
    }
    final minutes = parseClock(d.heure);
    if (minutes == null) continue;
    final cle = d.cle;
    final cles = programme.lignesDuDepart(cle);
    if (!affiches.add(cles.first)) continue; // autre rame, déjà affichée
    final saisie = saisiesDuDepart(cles, saisies);
    final prevu = jour.add(Duration(seconds: (minutes * 60).round()));
    final (retard, origine) = retardRetenu(
      train,
      retardsSource,
      saisie.retard,
      causes: causesSource,
    );
    final estime = prevu.add(Duration(minutes: retard));
    final annule = saisie.annule;
    final voieProgramme = texteCellule(d.voie).isEmpty
        ? '—'
        : texteCellule(d.voie);
    final voie = saisie.voie.isEmpty ? voieProgramme : saisie.voie;
    final restant = estime.difference(maintenant).inSeconds / 60;
    EtatDepart etat;
    if (annule) {
      etat = EtatDepart.annule;
    } else {
      if (restant < 0) continue;
      etat = restant <= 5
          ? EtatDepart.urgent
          : restant <= 15
          ? EtatDepart.approche
          : retard > 0
          ? EtatDepart.retard
          : EtatDepart.normal;
    }
    lignes.add(
      LigneDepart(
        cle: cle,
        train: train,
        prevu: prevu,
        estime: estime,
        retard: annule ? 0 : retard,
        origineRetard: annule ? '' : origine,
        voie: voie,
        voieProgramme: voieProgramme,
        terminus: terminus,
        etat: etat,
        minutesRestantes: restant.floor(),
      ),
    );
  }
  lignes.sort((a, b) => a.estime.compareTo(b.estime));
  return lignes;
}

enum TypeAlerte { depart, convergence, voieV }

/// Alarme à déclencher entre [debut] et [fin].
class Alerte {
  Alerte({
    required this.cle,
    required this.type,
    required this.debut,
    required this.fin,
    required this.titre,
    required this.texte,
  });
  final String cle; // identifie l'alarme (change si l'heure estimée change)
  final TypeAlerte type;
  final DateTime debut;
  final DateTime fin;
  final String titre;
  final String texte;

  /// Numéro de notification stable (hachage FNV-1a de la clé).
  int get id {
    var h = 0x811c9dc5;
    for (final c in cle.codeUnits) {
      h ^= c;
      h = (h * 0x01000193) & 0xFFFFFFFF;
    }
    return h & 0x7FFFFFFF;
  }
}

String _hm(DateTime d) =>
    '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

/// Alarmes de la journée : départs (5 min avant l'heure estimée, retard
/// compris), convergences et arrivées sur la voie V (5 min avant l'arrivée
/// prévue, voir alertesVoieV).
List<Alerte> calculerAlertes({
  required List<LigneDepart> departs,
  required List<Convergence> convergences,
  List<AlerteVoieV> voieV = const [],
  required DateTime jourProgramme,
}) {
  final alertes = <Alerte>[];
  for (final d in departs) {
    if (d.etat == EtatDepart.annule) continue;
    final note = d.retard > 0
        ? ' · retard +${d.retard} min · ${d.origineRetard}'
        : '';
    alertes.add(
      Alerte(
        cle: '${d.cle}:${d.estime.toIso8601String()}',
        type: TypeAlerte.depart,
        debut: d.estime.subtract(const Duration(minutes: avanceAlerteMinutes)),
        fin: d.estime,
        titre: 'DÉPART DANS 5 MINUTES',
        texte:
            'Train ${d.train} · Voie ${d.voie} · Terminus ${d.terminus} · prévu à ${_hm(d.estime)}$note',
      ),
    );
  }
  final jour = DateTime(
    jourProgramme.year,
    jourProgramme.month,
    jourProgramme.day,
  );
  for (final c in convergences) {
    final a = c.arrivee, d = c.depart;
    alertes.add(
      Alerte(
        cle: cleAlarmeConvergence(c),
        type: TypeAlerte.convergence,
        debut: jour.add(Duration(seconds: (c.alerteA * 60).round())),
        fin: jour.add(Duration(seconds: (a.minutes * 60).round())),
        titre: 'CONVERGENCE POTENTIELLE — À VÉRIFIER',
        texte:
            'Arrivée ${a.train} à ${a.heure} voie ${a.voie} (${a.zone}, depuis ${a.lieu}) · '
            'départ ${d.train} voie ${d.voie} (${d.zone}, vers ${d.lieu}) · ${c.raison}. '
            'Alerte basée sur le planning : vérifier les itinéraires selon la consigne en vigueur.',
      ),
    );
  }
  for (final v in voieV) {
    alertes.add(
      Alerte(
        cle: 'voieV:${v.train}:${v.arrivee}',
        type: TypeAlerte.voieV,
        debut: jour.add(Duration(seconds: (v.alerteA * 60).round())),
        fin: jour.add(Duration(seconds: (v.arrivee * 60).round())),
        titre: 'ITINÉRAIRE MANUEL · VOIE V',
        texte: texteVoieV(v),
      ),
    );
  }
  return alertes;
}

/// Identité d'une alarme de convergence, indépendante de la place de la paire
/// dans la liste : une paire dont une voie change est une nouvelle paire
/// (même règle que convergence_alarm_key du logiciel Windows).
String cleAlarmeConvergence(Convergence c) {
  final a = c.arrivee, d = c.depart;
  return 'conv:${a.train}:${a.minutes}:${a.voie}:${d.train}:${d.minutes}:${d.voie}';
}

/// Ce qu'il faut faire des alarmes à un instant donné.
class PlanAlarmes {
  PlanAlarmes(this.aProgrammer, this.aAfficher);
  final List<Alerte> aProgrammer; // à venir : programmées dans Android
  final List<Alerte>
  aAfficher; // déjà dans leur fenêtre : à afficher tout de suite
}

PlanAlarmes planifier(
  List<Alerte> alertes,
  Set<String> dejaDeclenchees,
  DateTime maintenant,
) {
  final programmer = <Alerte>[], afficher = <Alerte>[];
  for (final a in alertes) {
    if (dejaDeclenchees.contains(a.cle)) continue;
    if (a.debut.isAfter(maintenant)) {
      programmer.add(a);
    } else if (!maintenant.isAfter(a.fin)) {
      afficher.add(a);
    }
  }
  programmer.sort((a, b) => a.debut.compareTo(b.debut));
  return PlanAlarmes(programmer, afficher);
}
