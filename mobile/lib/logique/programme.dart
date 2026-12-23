// Lecture du programme de circulation (classeur Excel) et analyse des
// convergences : mêmes règles que le logiciel Windows (logi_convergences.py).
import 'dart:typed_data';

import 'xlsx.dart';

/// Matrices de convergence de Reims (voie d'arrivée, voie de départ).
const matriceP = {
  ('B', 'C'),
  ('B', 'D'),
  ('C', 'D'),
  ('D', 'C'),
  ('E', 'F'),
  ('F', 'E'),
};
const matriceI = {('B', 'A'), ('C', 'D'), ('D', 'C'), ('E', 'F'), ('F', 'E')};
const voies = {'A', 'B', 'C', 'D', 'E', 'F', 'G'};
const avanceAlerteMinutes = 5;

/// Gares d'origine ou de terminus rattachées à chaque zone (convergences).
const aliasZones = {
  'Zone 1': [
    'dijon',
    'culmont',
    'sedan',
    'charleville',
    'laon',
    'st dizier',
    'saint dizier',
  ],
  'Zone 2': [
    'luneville',
    'champ tgv',
    'champagne tgv',
    'champagne ardenne tgv',
    'epernay',
    'paris est',
    'fismes',
  ],
};

/// Destinations des départs par zone (filtre de l'écran Départs).
const destinationsParZone = {
  'Zone 1': [
    'Châlons',
    'Châlons-en-Champagne',
    'Chaumont',
    'Dijon',
    'Dijon Ville',
    'Culmont',
    'Culmont-Chalindrey',
    'Sedan',
    'Charleville',
    'Charleville-Mézières',
    'Laon',
    'St-Dizier',
    'Saint-Dizier',
  ],
  'Zone 2': [
    'Lunéville',
    'Champagne TGV',
    'Champagne-Ardenne TGV',
    'Champ. TGV',
    'Épernay',
    'Paris Est',
    'Fismes',
  ],
};

const _accents = {
  'à': 'a',
  'â': 'a',
  'ä': 'a',
  'á': 'a',
  'ã': 'a',
  'ç': 'c',
  'é': 'e',
  'è': 'e',
  'ê': 'e',
  'ë': 'e',
  'î': 'i',
  'ï': 'i',
  'í': 'i',
  'ì': 'i',
  'ô': 'o',
  'ö': 'o',
  'ó': 'o',
  'ò': 'o',
  'õ': 'o',
  'ù': 'u',
  'û': 'u',
  'ü': 'u',
  'ú': 'u',
  'ÿ': 'y',
  'ñ': 'n',
  'œ': 'oe',
  'æ': 'ae',
};

/// Texte en minuscules, sans accents ni espaces aux extrémités.
String plain(Object? valeur) {
  final texte = texteCellule(valeur).toLowerCase();
  final sortie = StringBuffer();
  for (final c in texte.split('')) {
    sortie.write(_accents[c] ?? c);
  }
  return sortie.toString().trim();
}

/// Valeur de cellule en texte (un nombre entier s'écrit sans « .0 »).
String texteCellule(Object? valeur) {
  if (valeur == null) return '';
  if (valeur is double &&
      valeur == valeur.roundToDouble() &&
      valeur.abs() < 1e15) {
    return valeur.toInt().toString();
  }
  if (valeur is DateExcel) {
    return '${valeur.jour}/${valeur.mois}/${valeur.annee}';
  }
  return valeur.toString().trim();
}

/// Heure en minutes depuis minuit (fraction de jour Excel, date-heure ou « 8:45 »).
double? parseClock(Object? valeur) {
  if (valeur is DateExcel) return valeur.minutes;
  // Arrondi à la seconde, comme Excel et openpyxl (évite 475,9999… pour 7:56).
  if (valeur is double) return ((valeur % 1) * 86400).round() / 60;
  if (valeur is int) return 0;
  final m = RegExp(r'^(\d{1,2})[:hH](\d{2})(?::(\d{2}))?$')
      .firstMatch(texteCellule(valeur));
  if (m == null) return null;
  final h = int.parse(m.group(1)!),
      mi = int.parse(m.group(2)!),
      s = int.parse(m.group(3) ?? '0');
  if (h > 23 || mi > 59 || s > 59) return null;
  return h * 60 + mi + s / 60;
}

/// Numéro de train : (texte, valeur) ou null si la cellule n'est pas un numéro.
(String, int)? parseTrainNumber(Object? valeur) {
  final texte = texteCellule(valeur);
  final m = RegExp(r'^(\d+)(?:\.0)?$').firstMatch(texte);
  return m == null ? null : (texte, int.parse(m.group(1)!));
}

/// Numéro de train normalisé (sans zéros de tête), ou null.
String? normalizeTrain(Object? valeur) =>
    parseTrainNumber(valeur)?.$2.toString();

/// Voie A à G en tête de case, y compris notée occupée (« FOQP »).
String? parseTrack(Object? valeur) {
  final m = RegExp(r'^([A-G])(?:\s|$|OQ\s*P)')
      .firstMatch(texteCellule(valeur).toUpperCase());
  return m?.group(1);
}

/// Voie écrite comme une lettre seule en tête de case, y compris hors A–G
/// (ex. « V ») ou notée occupée (« FOQP » : une autre rame est déjà à quai
/// voie F) ; null sinon (« voie 12 »). Comme parse_any_track du PC.
String? parseVoieQuelconque(Object? valeur) {
  final m = RegExp(r'^([A-Z])(?:\s|$|OQ\s*P)')
      .firstMatch(texteCellule(valeur).toUpperCase());
  return m?.group(1);
}

/// Vrai si la voie est notée occupée (« FOQP », « F OQP ») : le train arrive sur
/// une voie où un autre est déjà à quai, en général pour s'y raccorder. Comme
/// track_noted_occupied du PC.
bool voieNoteeOccupee(Object? valeur) =>
    parseVoieQuelconque(valeur) != null &&
    RegExp(r'OQ\s*P').hasMatch(texteCellule(valeur).toUpperCase());

/// Texte d'une case sur une seule ligne (« 27689\n27923 » → « 27689 27923 »).
String texteUneLigne(Object? valeur) =>
    texteCellule(valeur)
        .split(RegExp(r'\s+'))
        .where((m) => m.isNotEmpty)
        .join(' ');

/// Case « Réutilisation » : « du GR9855 » → (« du », « GR9855 »),
/// « pr 839256 » → (« pr », « 839256 »), « 2721 » → (« », « 2721 »).
///
/// La tête ou la queue d'un train formé de deux rames (« pr T839771 »,
/// « du Q839758 ») désigne le train lui-même : « 839771 », « 839758 ».
(String, String) lireReutilisation(Object? valeur) {
  final texte = texteUneLigne(valeur);
  final m = RegExp(r'^(du|pr)\s+(.+)$', caseSensitive: false).firstMatch(texte);
  final sens = m?.group(1)!.toLowerCase() ?? '';
  final train = m?.group(2)!.trim() ?? texte;
  final rame = RegExp(
    r'^[TQ]\s*(\d+)$',
    caseSensitive: false,
  ).firstMatch(train);
  return (sens, rame?.group(1) ?? train);
}

String? classifyZone(Object? valeur) {
  final ville = plain(valeur).replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();
  if (ville.isEmpty) return null;
  for (final entree in aliasZones.entries) {
    for (final alias in entree.value) {
      if (ville == alias || ville.startsWith('$alias ')) return entree.key;
    }
  }
  return null;
}

String clockText(double? minutes) {
  if (minutes == null) return '—';
  final m = minutes.round() % 1440;
  return '${(m ~/ 60).toString().padLeft(2, '0')}:${(m % 60).toString().padLeft(2, '0')}';
}

/// Arrivée ou départ exploitable pour l'analyse des convergences.
class Circulation {
  Circulation({
    required this.train,
    required this.parite,
    required this.voie,
    required this.lieu,
    required this.zone,
    required this.minutes,
    this.cle = '',
    String? voieProgramme,
  }) : voieProgramme = voieProgramme ?? voie;
  final String train;
  final String parite; // « P » (pair) ou « I » (impair)
  final String voie; // voie retenue (saisie du jour comprise)
  final String lieu; // origine (arrivée) ou terminus (départ)
  final String zone;
  final double minutes;

  /// Clé de la ligne Excel (feuille:ligne:train), vide si inconnue.
  final String cle;
  final String voieProgramme; // voie écrite dans le programme Excel
  bool get voieModifiee => voie != voieProgramme;
  String get heure => clockText(minutes.floorToDouble());
}

/// Ligne de départ brute du programme (toutes destinations).
class DepartProgramme {
  DepartProgramme(
    this.feuille,
    this.ligne,
    this.train,
    this.heure,
    this.voie,
    this.terminus,
  );
  final String feuille;
  final int ligne; // numéro de ligne Excel (1 = première ligne)
  final Object? train;
  final Object? heure;
  final Object? voie;
  final Object? terminus;

  /// Clé des saisies manuelles (identique au logiciel Windows).
  String get cle => '$feuille:$ligne:${parseTrainNumber(train)?.$1 ?? ''}';
}

class Programme {
  Programme({
    required this.date,
    required this.arrivees,
    required this.departs,
    required this.lignesIgnorees,
    required this.listeDeparts,
    this.lignesVoies = const [],
  });
  final DateTime? date;
  final List<Circulation> arrivees;
  final List<Circulation> departs;
  final int lignesIgnorees;
  final List<DepartProgramme> listeDeparts;

  /// Lignes Excel d'un même départ : clé → clés du départ, dans l'ordre. Un
  /// train formé de deux rames est écrit sur deux lignes (« du 839762 » et
  /// « du 839671 ») : même numéro, même heure, même voie. Il compte pour un
  /// seul train. Comme departure_twins du logiciel Windows.
  late final Map<String, List<String>> _departsJumeaux = () {
    final groupes = <(String, double, String), List<String>>{};
    final jumeaux = <String, List<String>>{};
    for (final d in listeDeparts) {
      final train = parseTrainNumber(d.train)?.$1;
      final minutes = parseClock(d.heure);
      if (train == null || minutes == null) continue;
      final voie = parseVoieQuelconque(d.voie) ?? plain(d.voie);
      final groupe = groupes.putIfAbsent((train, minutes, voie), () => []);
      groupe.add(d.cle);
      jumeaux[d.cle] = groupe;
    }
    return jumeaux;
  }();

  /// Toutes les lignes du départ [cle] ([cle] seule pour une arrivée).
  List<String> lignesDuDepart(String cle) => _departsJumeaux[cle] ?? [cle];

  /// Une ligne par train et par voie (heures d'arrivée et de départ), sans
  /// filtre de zone : sert à l'onglet « Voies ».
  final List<LigneVoie> lignesVoies;
}

/// Ligne Excel réunie dans une barre d'occupation (voir lierMateriel) :
/// sa clé de saisie, son rôle (« depart » ou « arrivee ») et son numéro.
typedef Partie = ({String cle, String role, String train});

/// Train sur une voie, tel qu'écrit dans le programme (une des deux heures
/// peut manquer), ou barre d'occupation calculée par lierMateriel.
class LigneVoie {
  const LigneVoie({
    required this.train,
    required this.voie,
    this.arrivee,
    this.depart,
    this.origine = '',
    this.terminus = '',
    this.cle = '',
    String? voieProgramme,
    this.annule = false,
    this.voieDemandee,
    this.evo = '',
    this.materiel = '',
    this.divers = '',
    this.sensReutilisation = '',
    this.trainReutilisation = '',
    this.heureReutilisation,
    this.voieReutilisation = '',
    this.colonnesReutilisation = false,
    this.voieOccupee = false,
    this.parties = const [],
    this.placement = '',
    this.texteMiseEnPlace = '',
    this.estime = false,
    this.groupeArrivee,
    this.groupeDepart,
    this.annulesPartiels = const [],
    this.partieArrivee,
    this.partieDepart,
  }) : voieProgramme = voieProgramme ?? voie;
  final String train;
  final String voie; // voie retenue (celle du programme ou celle saisie)
  final double? arrivee; // minutes depuis minuit
  final double? depart;
  final String origine;
  final String terminus;

  /// Clé des saisies manuelles (feuille:ligne:train), la même que l'onglet
  /// Départs : une voie modifiée ou une annulation vaut des deux côtés.
  final String cle;
  final String voieProgramme; // voie écrite dans le programme Excel
  final bool annule; // train annulé à la main : il libère sa voie
  /// Voie saisie qui n'est pas une des voies A à G (le train reste alors
  /// dessiné sur sa voie du programme).
  final String? voieDemandee;

  // Colonnes facultatives du programme (feuille réelle, repérées par titre).
  final String evo; // Evo Voie : SP, EP, T PASS, Q SP, de GRIL, de 27B…
  final String materiel; // « 1 · X76500 »
  final String divers;
  final String sensReutilisation; // « du », « pr » ou vide
  final String trainReutilisation; // « 839256 », « GR9855 »
  final double? heureReutilisation; // minutes depuis minuit
  final String voieReutilisation;

  /// La feuille a les colonnes « Evo Voie » ou « Réutilisation ».
  final bool colonnesReutilisation;

  /// Voie notée occupée (« FOQP ») : raccordement prévu avec le train à quai.
  final bool voieOccupee;

  // Barre calculée par lierMateriel (mêmes champs que link_material du PC).
  /// Lignes Excel réunies, départ d'abord (vide : la ligne elle-même).
  final List<Partie> parties;

  /// Ligne Excel dont l'heure d'arrivée (de départ) est le début (la fin)
  /// de la barre, ou null : une mise en place ou un départ au garage ne sont
  /// pas des heures du programme. Remplies par lierMateriel ; servent au
  /// dévoiement (version 1.5.0), comme arrival_part / departure_part du PC.
  final Partie? partieArrivee;
  final Partie? partieDepart;
  final String placement; // '', 'garage_in' (mise en place), 'garage_out'
  final String texteMiseEnPlace; // « de GRIL », « vers 27B », « vers garage »
  final bool estime; // durée estimée (manœuvre de garage sans heure)
  /// Passage « train@heure » : deux barres du même passage (tête et queue,
  /// matériels accrochés) ne sont pas en conflit.
  final String? groupeArrivee;
  final String? groupeDepart;

  /// Lignes annulées d'une barre qui n'est pas annulée en entier.
  final List<Partie> annulesPartiels;

  /// Parties de la barre (la ligne elle-même si elle n'en réunit pas).
  List<Partie> get partiesOuLigne =>
      parties.isNotEmpty ? parties : [(cle: cle, role: 'depart', train: train)];

  /// Clés des saisies de toutes les lignes Excel de la barre.
  List<String> get cles => [
    for (final p in partiesOuLigne)
      if (p.cle.isNotEmpty) p.cle,
  ];

  bool get voieModifiee => voie != voieProgramme;

  LigneVoie copier({
    required String voie,
    required bool annule,
    String? voieDemandee,
    List<Partie> annulesPartiels = const [],
  }) => LigneVoie(
    partieArrivee: partieArrivee,
    partieDepart: partieDepart,
    train: train,
    voie: voie,
    arrivee: arrivee,
    depart: depart,
    origine: origine,
    terminus: terminus,
    cle: cle,
    voieProgramme: voieProgramme,
    annule: annule,
    voieDemandee: voieDemandee,
    evo: evo,
    materiel: materiel,
    divers: divers,
    sensReutilisation: sensReutilisation,
    trainReutilisation: trainReutilisation,
    heureReutilisation: heureReutilisation,
    voieReutilisation: voieReutilisation,
    colonnesReutilisation: colonnesReutilisation,
    voieOccupee: voieOccupee,
    parties: parties,
    placement: placement,
    texteMiseEnPlace: texteMiseEnPlace,
    estime: estime,
    groupeArrivee: groupeArrivee,
    groupeDepart: groupeDepart,
    annulesPartiels: annulesPartiels,
  );
}

class ErreurProgramme implements Exception {
  ErreurProgramme(this.message);
  final String message;
  @override
  String toString() => message;
}

int _indexColonne(String lettre) {
  var v = 0;
  for (final c in lettre.toUpperCase().codeUnits) {
    v = v * 26 + c - 64;
  }
  return v - 1;
}

/// Colonnes de secours quand les en-têtes ne sont pas reconnus (réglages par
/// défaut du logiciel Windows).
const colonnesParDefaut = {
  'marche': 'A',
  'arrivee': 'B',
  'depart': 'D',
  'voie': 'F',
  'origine': 'G',
  'terminus': 'H',
};
const premiereLigneParDefaut = 5;

/// Colonnes facultatives repérées par leur titre (feuille réelle : Evo Voie,
/// Matériel sur 2 cases, Réutilisation sur 3 cases — texte, heure, voie —,
/// Divers), comme OPTIONAL_COLUMNS du PC.
const colonnesFacultatives = {
  'evo voie',
  'materiel',
  'reutilisation',
  'divers',
};

Programme lireProgramme(Uint8List octets) {
  final feuilles = lireClasseur(octets);
  DateTime? date;
  for (final f in feuilles) {
    for (var l = 0; l < 3 && date == null; l++) {
      final ligne = l < f.lignes.length ? f.lignes[l] : const <Object?>[];
      for (final v in ligne.take(100)) {
        if (v is DateExcel) {
          date = v.date;
          break;
        }
      }
    }
    if (date != null) break;
  }

  final arrivees = <Circulation>[], departs = <Circulation>[];
  final liste = <DepartProgramme>[];
  final lignesVoies = <LigneVoie>[];
  final vusVoies = <String>{};
  var ignorees = 0;
  const entetes = {
    'marche',
    'arrivee',
    'depart',
    'voie',
    'origine',
    'terminus',
  };

  for (final f in feuilles) {
    // --- Convergences : en-têtes Marche, Arrivée, Départ, Voie, Origine, Terminus.
    int? ligneEntete;
    var colonnes = <String, int>{};
    for (var l = 0; l < f.lignes.length && l < 12; l++) {
      final trouve = <String, int>{};
      final ligne = f.lignes[l];
      for (var c = 0; c < ligne.length && c < 100; c++) {
        final libelle = plain(ligne[c]);
        // Première occurrence : la feuille réelle a une 2e colonne « Voie »
        // (celle de la réutilisation), qui ne doit pas remplacer la vraie.
        if (entetes.contains(libelle) ||
            colonnesFacultatives.contains(libelle)) {
          trouve.putIfAbsent(libelle, () => c);
        }
      }
      if (trouve.keys.toSet().containsAll(entetes)) {
        ligneEntete = l;
        colonnes = trouve;
        break;
      }
    }
    final avecEntetes = ligneEntete != null;
    if (!avecEntetes) {
      colonnes = {
        for (final e in colonnesParDefaut.entries)
          e.key: _indexColonne(e.value),
      };
      ligneEntete =
          premiereLigneParDefaut - 2; // données à partir de la ligne 5
    }
    final vusA = <String>{}, vusD = <String>{};
    final colonnesReutilisation =
        colonnes.containsKey('evo voie') ||
        colonnes.containsKey('reutilisation');
    for (var l = ligneEntete + 1; l < f.lignes.length; l++) {
      Object? v(String cle, [int decalage = 0]) {
        final c = colonnes[cle];
        return c == null ? null : f.valeur(l, c + decalage);
      }

      final train = parseTrainNumber(v('marche'));
      final voie = parseTrack(v('voie'));
      final voieLue = parseVoieQuelconque(v('voie'));
      final hArr = parseClock(v('arrivee')), hDep = parseClock(v('depart'));
      // Le tableau d'occupation dessine aussi les voies hors A–G (ex. « V ») ;
      // les convergences (plus bas) restent limitées aux voies A–G.
      if (train != null && voieLue != null && (hArr != null || hDep != null)) {
        final (sens, trainReutilise) = lireReutilisation(v('reutilisation'));
        final evo = texteUneLigne(v('evo voie'));
        final heureReutilisation = parseClock(v('reutilisation', 1));
        // La tête et la queue d'un même train (T PASS / Q SP) ont les mêmes
        // heures : la réutilisation les distingue.
        if (vusVoies.add(
          '${train.$1}|$voieLue|$hArr|$hDep|$evo|$trainReutilise|$heureReutilisation',
        )) {
          lignesVoies.add(
            LigneVoie(
              train: train.$1,
              voie: voieLue,
              arrivee: hArr,
              depart: hDep,
              origine: texteCellule(v('origine')).trim(),
              terminus: texteCellule(v('terminus')).trim(),
              cle: '${f.nom}:${l + 1}:${train.$1}',
              evo: evo,
              materiel: [
                texteUneLigne(v('materiel')),
                texteUneLigne(v('materiel', 1)),
              ].where((t) => t.isNotEmpty).join(' · '),
              divers: texteUneLigne(v('divers')),
              sensReutilisation: sens,
              trainReutilisation: trainReutilise,
              heureReutilisation: heureReutilisation,
              voieReutilisation:
                  parseVoieQuelconque(v('reutilisation', 2)) ?? '',
              colonnesReutilisation: colonnesReutilisation,
              voieOccupee: voieNoteeOccupee(v('voie')),
            ),
          );
        }
      }
      if (train == null || voie == null || !voies.contains(voie)) {
        if (v('arrivee') != null || v('depart') != null) ignorees++;
        continue;
      }
      final parite = train.$2 % 2 == 0 ? 'P' : 'I';
      for (final (brut, estArrivee) in [
        (v('arrivee'), true),
        (v('depart'), false),
      ]) {
        final minutes = parseClock(brut);
        if (minutes == null) {
          if (brut != null) ignorees++;
          continue;
        }
        final lieu = estArrivee ? v('origine') : v('terminus');
        final zone = classifyZone(lieu);
        if (zone == null) {
          ignorees++;
          continue;
        }
        final cle = '${train.$1}|$voie|$minutes';
        if (!(estArrivee ? vusA : vusD).add(cle)) continue;
        (estArrivee ? arrivees : departs).add(
          Circulation(
            train: train.$1,
            parite: parite,
            voie: voie,
            lieu: texteCellule(lieu),
            zone: zone,
            minutes: minutes,
          ),
        );
      }
    }

    // --- Liste des départs (toutes destinations), comme l'onglet Départs.
    int? enteteDeparts;
    var cols = <String, int>{};
    for (var l = 0; l < f.lignes.length && l < 12; l++) {
      final trouve = <String, int>{};
      final ligne = f.lignes[l];
      for (var c = 0; c < ligne.length && c < 100; c++) {
        final libelle = plain(ligne[c]);
        if (const {
          'marche',
          'depart',
          'voie',
          'terminus',
          'destination',
        }.contains(libelle)) {
          trouve.putIfAbsent(libelle, () => c); // première colonne « Voie »
        }
      }
      if (trouve.containsKey('marche') &&
          trouve.containsKey('depart') &&
          trouve.containsKey('voie') &&
          (trouve.containsKey('terminus') ||
              trouve.containsKey('destination'))) {
        enteteDeparts = l;
        cols = trouve;
        break;
      }
    }
    if (enteteDeparts != null) {
      final ct = cols['terminus'] ?? cols['destination']!;
      for (var l = enteteDeparts + 1; l < f.lignes.length; l++) {
        liste.add(
          DepartProgramme(
            f.nom,
            l + 1,
            f.valeur(l, cols['marche']!),
            f.valeur(l, cols['depart']!),
            f.valeur(l, cols['voie']!),
            f.valeur(l, ct),
          ),
        );
      }
    } else {
      final i = [
        for (final k in ['marche', 'depart', 'voie', 'terminus'])
          _indexColonne(colonnesParDefaut[k]!),
      ];
      for (var l = premiereLigneParDefaut - 1; l < f.lignes.length; l++) {
        liste.add(
          DepartProgramme(
            f.nom,
            l + 1,
            f.valeur(l, i[0]),
            f.valeur(l, i[1]),
            f.valeur(l, i[2]),
            f.valeur(l, i[3]),
          ),
        );
      }
    }
  }

  if (arrivees.isEmpty &&
      departs.isEmpty &&
      liste.every((d) => parseClock(d.heure) == null)) {
    throw ErreurProgramme(
      'Aucune circulation exploitable trouvée. Le fichier doit contenir les colonnes '
      'Marche, Arrivée, Départ, Voie, Origine et Terminus.',
    );
  }
  return Programme(
    date: date,
    arrivees: arrivees,
    departs: departs,
    lignesIgnorees: ignorees,
    listeDeparts: liste,
    lignesVoies: lignesVoies,
  );
}

/// Paire arrivée / départ à surveiller (convergence potentielle).
class Convergence {
  Convergence(this.arrivee, this.depart, this.ecart, this.raison);
  final Circulation arrivee;
  final Circulation depart;
  final double ecart;
  final String raison;
  String get zones => '${arrivee.zone} arrivée → ${depart.zone} départ';

  /// Heure de l'alerte : 5 minutes avant l'arrivée prévue.
  double get alerteA => arrivee.minutes - avanceAlerteMinutes;
}

List<Convergence> trouverConvergences(
  List<Circulation> arrivees,
  List<Circulation> departs,
  double ecartMax,
) {
  final resultat = <Convergence>[];
  for (final a in arrivees) {
    for (final d in departs) {
      if (a.train == d.train || a.zone == d.zone) continue;
      final ecart = (a.minutes - d.minutes).abs();
      if (ecart > ecartMax) continue;
      final pair = a.parite == 'P';
      final matrice = pair ? matriceP : matriceI;
      if (!matrice.contains((a.voie, d.voie))) continue;
      resultat.add(
        Convergence(
          a,
          d,
          ecart,
          pair ? 'table du haut (arrivée P)' : 'table du bas (arrivée I)',
        ),
      );
    }
  }
  resultat.sort((x, y) {
    final c = x.arrivee.minutes.compareTo(y.arrivee.minutes);
    if (c != 0) return c;
    final v = x.arrivee.voie.compareTo(y.arrivee.voie);
    return v != 0 ? v : x.depart.voie.compareTo(y.depart.voie);
  });
  return resultat;
}
