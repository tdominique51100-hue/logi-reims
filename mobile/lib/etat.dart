// État de l'appli : programme chargé, données Carto Tchoo, saisies
// manuelles, réglages et alarmes. Les écrans l'observent (ChangeNotifier).
import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'logique/convergences.dart';
import 'logique/departs.dart';
import 'logique/devoiement.dart';
import 'logique/devoiement.dart' as devoiement show appliquerDevoiement;
import 'logique/mises_a_jour.dart';
import 'logique/programme.dart';
import 'logique/reutilisation.dart';
import 'logique/voie_v.dart';
import 'logique/gare_en_direct.dart';
import 'logique/voies.dart';
import 'services/alarmes.dart';
import 'version.dart';

const zones = ['Toutes les zones', 'Zone 1', 'Zone 2'];

class EtatAppli extends ChangeNotifier {
  EtatAppli({
    ServiceAlarmes? alarmes,
    DateTime Function()? horloge,
    Future<TableauGare> Function(String uic)? source,
    Future<MiseAJour?> Function()? verifierMiseAJour,
  }) : _verifierMiseAJour = verifierMiseAJour ?? chercherMiseAJour,
       alarmes = alarmes ?? ServiceAlarmes(),
       horloge = horloge ?? DateTime.now,
       _source = source ?? ((uic) => telechargerTableau(uic: uic));

  final ServiceAlarmes alarmes;
  final DateTime Function() horloge; // injectable pour les tests
  final Future<TableauGare> Function(String) _source; // idem
  final Future<MiseAJour?> Function() _verifierMiseAJour; // idem

  SharedPreferences? _prefs;

  // --- Programme
  Programme? programme;
  String? nomFichier;
  String? erreurProgramme;
  String? noteSaisies;

  // --- Carto Tchoo (retards et voies publiés)
  TableauGare? tableau;
  DateTime? derniereActualisation;
  String etatSource = '$nomSource : connexion en attente';
  bool sourceEnErreur = false;
  bool _enCours = false;

  // --- Réglages
  String zone = zones.first;
  double ecartMax = 5;
  bool alarmesActives = true;
  bool retardsAuto = true;
  String uic = uicReims;

  /// Faux après « Quitter (fin de service) » : plus aucune alarme ne sonne
  /// jusqu'à « Reprendre le service ». Mémorisé d'un lancement à l'autre.
  bool enService = true;

  // --- Mises à jour
  bool verifMajDemarrage = true;
  MiseAJour? miseAJour; // version plus récente trouvée sur GitHub
  bool miseAJourMasquee =
      false; // « Plus tard » : bandeau caché jusqu'au prochain lancement

  // --- Saisies et alarmes
  Saisies saisies = Saisies();
  final Set<String> _declenchees = {};
  final Map<int, (String, DateTime)> _programmees = {};
  List<AlarmeActive> alarmesEnCours = const [];

  Timer? _minuteurDeparts, _minuteurSource, _minuteurAlarmes;

  // --- Résultats calculés
  List<LigneDepart> departs = const [];
  List<Convergence> convergences = const [];
  List<Occupation> occupations = const []; // onglet « Voies »
  ResultatComparaison? comparaison;

  // --- Dévoiement : barres de l'onglet Voies aux heures réelles (retards
  // compris), voies occupées par deux trains, et dernière proposition.
  List<BarreReelle> barres = const [];
  List<ProblemeVoie> problemes = const [];
  Proposition? proposition;
  DateTime? heureBarres; // dernier calcul des heures réelles

  /// Dernière action de l'onglet (proposition calculée, dévoiement appliqué).
  String? noteDevoiement;

  /// Message de la carte Proposition après « Appliquer » (null sinon).
  String? messageDevoiement;
  Map<String, int> _retardsSource = const {};
  String _signature = '';
  Set<String> _figees = const {};

  /// Vrai si les voies, retards ou annulations ont changé depuis
  /// « Proposer », ou si un train proposé est arrivé à quai entre-temps.
  bool get propositionPerimee {
    final p = proposition;
    return p != null &&
        (p.signature != _signature ||
            p.changements.any((c) => _figees.contains(c.unite.id)));
  }

  bool get programmeDuJour =>
      programme?.date == null || memeJour(programme!.date!, horloge());

  Future<void> demarrer() async {
    _prefs = await SharedPreferences.getInstance();
    _lireReglages();
    await alarmes.initialiser(auToucher: () => verifierAlarmesEnCours());
    final b64 = _prefs!.getString('programme_b64');
    if (b64 != null) {
      _ouvrir(
        base64Decode(b64),
        _prefs!.getString('programme_nom') ?? 'programme.xlsx',
        enregistrer: false,
      );
    }
    _recalculer();
    unawaited(actualiserSource());
    if (verifMajDemarrage) unawaited(verifierMiseAJour());
    _minuteurDeparts = Timer.periodic(
      const Duration(seconds: 10),
      (_) => _recalculer(),
    );
    _minuteurSource = Timer.periodic(
      const Duration(seconds: 60),
      (_) => actualiserSource(),
    );
    _minuteurAlarmes = Timer.periodic(
      const Duration(seconds: 3),
      (_) => verifierAlarmesEnCours(),
    );
  }

  @override
  void dispose() {
    _minuteurDeparts?.cancel();
    _minuteurSource?.cancel();
    _minuteurAlarmes?.cancel();
    super.dispose();
  }

  // -------------------------------------------------------------------------
  // Programme Excel
  // -------------------------------------------------------------------------
  /// Charge un classeur choisi par l'utilisateur. Renvoie un message d'erreur ou null.
  String? chargerProgramme(Uint8List octets, String nom) {
    final erreur = _ouvrir(octets, nom, enregistrer: true);
    _recalculer();
    return erreur;
  }

  String? _ouvrir(Uint8List octets, String nom, {required bool enregistrer}) {
    try {
      final p = lireProgramme(octets);
      programme = p;
      nomFichier = nom;
      erreurProgramme = null;
      proposition = null; // l'onglet Dévoiement repart de zéro
      noteDevoiement = messageDevoiement = null;
      if (enregistrer) {
        _prefs?.setString('programme_b64', base64Encode(octets));
        _prefs?.setString('programme_nom', nom);
      }
      _chargerSaisies(p.date ?? horloge());
      return null;
    } catch (e) {
      erreurProgramme = 'Fichier illisible : $e';
      notifyListeners();
      return erreurProgramme;
    }
  }

  /// Les saisies manuelles appartiennent au jour du programme : celles d'un
  /// autre jour sont effacées (comme sur le logiciel Windows).
  void _chargerSaisies(DateTime jour) {
    final cle = '${jour.year}-${jour.month}-${jour.day}';
    final precedent = _prefs?.getString('saisies_jour');
    final texte = _prefs?.getString('saisies');
    noteSaisies = null;
    if (precedent == cle && texte != null) {
      saisies = Saisies.depuisJson(jsonDecode(texte) as Map<String, dynamic>);
    } else {
      if (texte != null &&
          !Saisies.depuisJson(jsonDecode(texte) as Map<String, dynamic>).vide) {
        noteSaisies = 'Saisies manuelles d\'un autre jour effacées';
      }
      saisies = Saisies();
      _prefs?.setString('saisies_jour', cle);
      _enregistrerSaisies();
    }
    final alarmesJour = _prefs?.getString('alarmes_jour');
    _declenchees.clear();
    _programmees.clear();
    if (alarmesJour == cle) {
      _declenchees.addAll(
        _prefs?.getStringList('alarmes_declenchees') ?? const [],
      );
      final prog = _prefs?.getString('alarmes_programmees');
      if (prog != null) {
        (jsonDecode(prog) as Map<String, dynamic>).forEach((id, v) {
          final l = v as List;
          _programmees[int.parse(id)] = (
            l[0] as String,
            DateTime.parse(l[1] as String),
          );
        });
      }
    } else {
      _prefs?.setString('alarmes_jour', cle);
      _enregistrerAlarmes();
    }
  }

  void _enregistrerSaisies() =>
      _prefs?.setString('saisies', jsonEncode(saisies.versJson()));

  void _enregistrerAlarmes() {
    _prefs?.setStringList('alarmes_declenchees', _declenchees.toList());
    _prefs?.setString(
      'alarmes_programmees',
      jsonEncode({
        for (final e in _programmees.entries)
          '${e.key}': [e.value.$1, e.value.$2.toIso8601String()],
      }),
    );
  }

  // -------------------------------------------------------------------------
  // Saisies manuelles
  // -------------------------------------------------------------------------
  /// Lignes Excel du départ [cle] : deux pour un train formé de deux rames.
  List<String> _lignesDuDepart(String cle) =>
      programme?.lignesDuDepart(cle) ?? [cle];

  void _saisirRetard(String cle, int retard) {
    for (final c in _lignesDuDepart(cle)) {
      if (retard > 0) {
        saisies.retards[c] = retard;
      } else {
        saisies.retards.remove(c);
      }
    }
  }

  /// Retard et voie saisis pour un départ (fiche de l'onglet Départs).
  ({int retard, String voie, bool annule}) saisiesDepart(String cle) =>
      saisiesDuDepart(_lignesDuDepart(cle), saisies);

  /// Retard ou voie d'un départ, sur toutes ses lignes Excel.
  void modifierDepart(String cle, {int? retard, String? voie}) {
    if (retard != null) _saisirRetard(cle, retard);
    if (voie != null) {
      for (final c in _lignesDuDepart(cle)) {
        if (voie.trim().isEmpty) {
          saisies.voies.remove(c);
        } else {
          saisies.voies[c] = voie.trim().toUpperCase();
        }
      }
    }
    _enregistrerSaisies();
    _recalculer();
  }

  /// Change la voie d'un train depuis l'onglet Voies : la saisie vaut pour
  /// toutes les lignes Excel du train (arrivée et départ du même matériel, et
  /// ses deux rames si elles partent ensemble, comme l'onglet Dévoiement).
  /// Revenir à la voie du programme efface la saisie. Renvoie les trains
  /// déplacés (« 839762 → 839771 », « 839671 → 839771 »).
  List<String> changerVoieTrain(LigneVoie ligne, String voie) {
    final unite = unitesDeplacables(barres)
        .where((u) => u.barres.any((b) => listEquals(b.ligne.cles, ligne.cles)))
        .firstOrNull;
    final lignes = unite == null
        ? [ligne]
        : [for (final b in unite.barres) b.ligne];
    for (final l in lignes) {
      for (final cle in l.cles) {
        if (voie == l.voieProgramme) {
          saisies.voies.remove(cle);
        } else {
          saisies.voies[cle] = voie.trim().toUpperCase();
        }
      }
    }
    _enregistrerSaisies();
    _recalculer();
    return [for (final l in lignes) l.train];
  }

  // -------------------------------------------------------------------------
  // Dévoiement
  // -------------------------------------------------------------------------
  /// Heure actuelle en minutes, ou null si le programme n'est pas du jour
  /// (aucun train n'est alors à quai).
  double? _minuteDevoiement(DateTime now) =>
      programmeDuJour ? now.hour * 60 + now.minute.toDouble() : null;

  /// Retard d'une ligne Excel : le plus grand entre Carto Tchoo et la saisie
  /// (règle de l'onglet Départs). [essai] : retard d'essai de la fiche.
  List<BarreReelle> _barres(List<Occupation> occ, (String, int)? essai) =>
      barresReelles(occ, (p) {
        final saisi = essai != null && _lignesDuDepart(essai.$1).contains(p.cle)
            ? essai.$2
            : saisies.retards[p.cle] ?? 0;
        return retardRetenu(p.train, _retardsSource, saisi).$1;
      }, maintenant: _minuteDevoiement(horloge()));

  /// Barres aux heures réelles avec un retard d'essai (fiche d'un train),
  /// sans rien enregistrer.
  List<BarreReelle> barresEssai(String? cle, int minutes) =>
      cle == null ? barres : _barres(occupations, (cle, minutes));

  /// Cherche les changements de voie qui règlent les voies occupées.
  void proposer() {
    proposition = proposerDevoiement(barres, ecartMax);
    messageDevoiement = null;
    noteDevoiement = 'proposition calculée à ${_hms(horloge())}';
    notifyListeners();
  }

  /// Applique la proposition, sauf si elle est périmée. Renvoie le message
  /// affiché (null si rien n'a été appliqué).
  String? appliquerProposition() {
    final p = proposition;
    if (p == null || propositionPerimee || p.changements.isEmpty) return null;
    return _appliquerDevoiement(p.changements, null);
  }

  /// Fiche d'un train : met [u] sur [voie] (sauf train à quai) et enregistre
  /// [retard] sur sa ligne d'arrivée (ou de départ) s'il a changé.
  String? appliquerDevoiement(UniteDeplacable u, String voie, {int? retard}) {
    final partie = u.partieRetard;
    final saisi = partie == null ? 0 : saisies.retards[partie.cle] ?? 0;
    return _appliquerDevoiement(
      [if (voie != u.voie && !u.figee) ChangementVoie(u, u.voie, voie)],
      partie != null && retard != null && retard != saisi
          ? (partie.cle, retard)
          : null,
    );
  }

  String? _appliquerDevoiement(
    List<ChangementVoie> changements,
    (String, int)? retard,
  ) {
    devoiement.appliquerDevoiement(saisies, changements);
    if (retard != null) _saisirRetard(retard.$1, retard.$2);
    final String message;
    if (changements.isNotEmpty) {
      message =
          'Dévoiement appliqué : '
          '${changements.map((c) => '${c.unite.train} voie ${c.vers}').join(' · ')}';
    } else if (retard != null) {
      message = retard.$2 > 0
          ? 'Retard saisi : +${retard.$2} min'
          : 'Retard saisi effacé';
    } else {
      return null;
    }
    proposition = null;
    messageDevoiement = noteDevoiement = message;
    _enregistrerSaisies();
    _recalculer();
    return message;
  }

  /// Annule ou rétablit un départ, sur toutes ses lignes Excel.
  void basculerAnnulation(String cle) {
    final cles = _lignesDuDepart(cle);
    if (cles.every(saisies.annules.contains)) {
      saisies.annules.removeAll(cles);
    } else {
      saisies.annules.addAll(cles);
    }
    _enregistrerSaisies();
    _recalculer();
  }

  /// Annule depuis l'onglet Voies toutes les lignes Excel d'une barre, ou les
  /// rétablit toutes si elle est déjà annulée.
  void basculerAnnulationTrain(LigneVoie ligne) {
    if (ligne.annule) {
      saisies.annules.removeAll(ligne.cles);
    } else {
      saisies.annules.addAll(ligne.cles);
    }
    _enregistrerSaisies();
    _recalculer();
  }

  // -------------------------------------------------------------------------
  // Réglages
  // -------------------------------------------------------------------------
  void _lireReglages() {
    final p = _prefs!;
    zone = zones.contains(p.getString('zone'))
        ? p.getString('zone')!
        : zones.first;
    ecartMax = p.getDouble('ecart') ?? 5;
    alarmesActives = p.getBool('alarmes') ?? true;
    retardsAuto = p.getBool('retards_auto') ?? true;
    uic = p.getString('uic') ?? uicReims;
    enService = p.getBool('en_service') ?? true;
    verifMajDemarrage = p.getBool('verif_maj') ?? true;
  }

  void changerVerifMaj(bool v) {
    verifMajDemarrage = v;
    _prefs?.setBool('verif_maj', v);
    notifyListeners();
  }

  /// Cherche une version plus récente sur GitHub. Renvoie un message pour
  /// l'utilisateur (vérification manuelle) ; au démarrage, rien n'est
  /// affiché si le réseau ne répond pas.
  Future<String> verifierMiseAJour() async {
    try {
      miseAJour = await _verifierMiseAJour();
      miseAJourMasquee = false;
      notifyListeners();
      return miseAJour != null
          ? 'Logi Reims ${miseAJour!.version} est disponible.'
          : 'Vous avez la dernière version de Logi Reims ($versionAppli).';
    } catch (e) {
      return 'Impossible de vérifier les mises à jour : ${'$e'.replaceFirst('Exception: ', '')}';
    }
  }

  void masquerMiseAJour() {
    miseAJourMasquee = true;
    notifyListeners();
  }

  /// Fin de service : annule toutes les alarmes (programmées et affichées).
  Future<void> finDeService() async {
    enService = false;
    await _prefs?.setBool('en_service', false);
    // Laisser finir une synchronisation déjà lancée, qui pourrait reprogrammer.
    while (_synchroEnCours) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    await alarmes.toutAnnuler();
    alarmesEnCours = const [];
    _recalculer();
  }

  /// Reprise du service : les alarmes du programme sont reprogrammées.
  Future<void> reprendreService() async {
    enService = true;
    await _prefs?.setBool('en_service', true);
    _recalculer();
  }

  void changerZone(String z) {
    zone = z;
    _prefs?.setString('zone', z);
    _recalculer();
  }

  void changerEcart(double e) {
    ecartMax = e.clamp(0, 60).toDouble();
    _prefs?.setDouble('ecart', ecartMax);
    _recalculer();
  }

  void changerAlarmes(bool v) {
    alarmesActives = v;
    _prefs?.setBool('alarmes', v);
    if (!v) unawaited(alarmes.toutAnnuler());
    _recalculer();
  }

  void changerRetardsAuto(bool v) {
    retardsAuto = v;
    _prefs?.setBool('retards_auto', v);
    if (v) unawaited(actualiserSource());
    _recalculer();
  }

  void changerUic(String v) {
    if (!RegExp(r'^\d{8}$').hasMatch(v)) return;
    uic = v;
    _prefs?.setString('uic', v);
    tableau = null;
    unawaited(actualiserSource());
  }

  // -------------------------------------------------------------------------
  // Carto Tchoo
  // -------------------------------------------------------------------------
  Future<void> actualiserSource() async {
    if (_enCours || !retardsAuto) return;
    _enCours = true;
    etatSource = '$nomSource : interrogation en cours…';
    notifyListeners();
    try {
      tableau = await _source(uic);
      derniereActualisation = horloge();
      sourceEnErreur = false;
      final h = derniereActualisation!;
      etatSource =
          '$nomSource actualisé à ${_hms(h)} · ${tableau!.nombre} circulation(s) · '
          '${tableau!.retards.length} retard(s)';
    } catch (e) {
      sourceEnErreur = true;
      final note = tableau != null ? ' · derniers retards conservés' : '';
      etatSource = '${'$e'.replaceFirst('Exception: ', '')}$note';
    } finally {
      _enCours = false;
    }
    _recalculer();
  }

  // -------------------------------------------------------------------------
  // Calculs et alarmes
  // -------------------------------------------------------------------------
  void _recalculer() {
    final now = horloge();
    final p = programme;
    final retards = retardsAuto
        ? (tableau?.retards ?? const <String, int>{})
        : const <String, int>{};
    _retardsSource = retards;
    if (p != null) {
      departs = calculerDeparts(
        programme: p,
        zone: zone,
        retardsSource: retards,
        causesSource: retardsAuto
            ? (tableau?.causes ?? const <String, String>{})
            : const <String, String>{},
        saisies: saisies,
        maintenant: now,
      );
      // Voies retenues (saisies des onglets Départs, Voies et Dévoiement) et
      // trains annulés comptent ; les heures restent celles du programme.
      final pts = pointsConvergence(p.lignesVoies, saisies);
      convergences = trouverConvergences(pts.arrivees, pts.departs, ecartMax);
      // Barres de matériel (réutilisation, mises en place, garage), puis
      // saisies du jour : même chaîne que le logiciel Windows.
      occupations = occupationsVoies(
        appliquerSaisies(lierMateriel(p.lignesVoies), saisies),
      );
    } else {
      departs = const [];
      convergences = const [];
      occupations = const [];
    }
    // Dévoiement : heures réelles des barres et voies occupées à venir.
    barres = _barres(occupations, null);
    problemes = problemesVoies(barres);
    heureBarres = now;
    _signature = signatureBarres(barres);
    _figees = {
      for (final u in unitesDeplacables(barres))
        if (u.figee) u.id,
    };
    if (tableau != null && retardsAuto) {
      comparaison = comparer(
        _programmePourComparaison(),
        tableau!,
        now.hour * 60 + now.minute.toDouble(),
        programmeCharge: p != null && programmeDuJour,
      );
    } else {
      comparaison = null;
    }
    notifyListeners();
    unawaited(_synchroniserAlarmes());
  }

  List<TrainProgramme> _programmePourComparaison() {
    final p = programme;
    if (p == null || !programmeDuJour) return const [];
    return programmePourComparaison(p);
  }

  bool _synchroEnCours = false;

  Future<void> _synchroniserAlarmes() async {
    if (!alarmes.disponible || _synchroEnCours) return;
    _synchroEnCours = true;
    try {
      final now = horloge();
      // Les alarmes programmées qui ne sont plus en attente ont déjà sonné.
      final enAttente = await alarmes.programmees();
      _programmees.forEach((id, v) {
        if (!enAttente.contains(id) && !v.$2.isAfter(now)) {
          _declenchees.add(v.$1);
        }
      });
      _programmees.clear();
      final p = programme;
      if (!enService || !alarmesActives || p == null || !programmeDuJour) {
        await alarmes.programmer(const []);
        _enregistrerAlarmes();
        return;
      }
      final liste = calculerAlertes(
        departs: departs,
        convergences: convergences,
        voieV: alertesVoieV(p.lignesVoies, saisies),
        jourProgramme: p.date ?? now,
      );
      final plan = planifier(liste, _declenchees, now);
      await alarmes.programmer(plan.aProgrammer);
      for (final a in plan.aProgrammer.take(200)) {
        _programmees[a.id] = (a.cle, a.debut);
      }
      for (final a in plan.aAfficher) {
        _declenchees.add(a.cle);
        await alarmes.afficher(a);
      }
      _enregistrerAlarmes();
      if (plan.aAfficher.isNotEmpty) await verifierAlarmesEnCours();
    } finally {
      _synchroEnCours = false;
    }
  }

  Future<void> verifierAlarmesEnCours() async {
    final actives = await alarmes.actives();
    final avant = alarmesEnCours.map((a) => a.id).toSet();
    final apres = actives.map((a) => a.id).toSet();
    if (!setEquals(avant, apres)) {
      alarmesEnCours = actives;
      notifyListeners();
    }
  }

  Future<void> acquitterTout() async {
    await alarmes.acquitter(alarmesEnCours.map((a) => a.id));
    alarmesEnCours = const [];
    notifyListeners();
  }

  Future<void> testerAlarme() async {
    final now = horloge();
    await alarmes.afficher(
      Alerte(
        cle: 'test:${now.toIso8601String()}',
        type: TypeAlerte.depart,
        debut: now,
        fin: now,
        titre: 'ESSAI D\'ALARME',
        texte: 'Alarme d\'essai : appuyez sur ACQUITTER pour l\'arrêter.',
      ),
    );
    await verifierAlarmesEnCours();
  }

  /// Au retour au premier plan : tout remettre à jour.
  void auRetour() {
    _recalculer();
    unawaited(actualiserSource());
    unawaited(verifierAlarmesEnCours());
  }
}

String _hms(DateTime d) =>
    '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}:${d.second.toString().padLeft(2, '0')}';
