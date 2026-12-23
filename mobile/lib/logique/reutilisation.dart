// Barres d'occupation des voies qui suivent le matériel grâce aux colonnes
// « Evo Voie » et « Réutilisation » du programme : mêmes règles que
// link_material du logiciel Windows (spec du 20 décembre 2026).
import 'programme.dart';

/// Durée estimée d'une manœuvre de garage (mise en place sans heure, départ
/// au garage sans heure) : « dégare dans les 5-10 min max ».
const dureeGarageParDefaut = 10;

String? _groupe(String train, double? minutes) =>
    minutes == null ? null : '$train@$minutes';

/// Valeurs distinctes non vides, jointes par « / ».
String _joindre(List<String> valeurs) {
  final vues = <String>[];
  for (final v in valeurs) {
    if (v.isNotEmpty && !vues.contains(v)) vues.add(v);
  }
  return vues.join(' / ');
}

List<String> _mots(String texte) =>
    texte.split(RegExp(r'\s+')).where((m) => m.isNotEmpty).toList();

/// Arrivée dont le matériel reste à quai (SP, Q SP) ou repart (T PASS).
bool _resteAQuai(String evo) {
  final mots = _mots(plain(evo));
  return mots.contains('sp') || mots.contains('pass');
}

/// Départ dont le matériel vient d'un garage par manœuvre (« de GRIL »,
/// « de 27B », « X », « Z »…) : tout sauf vide, EP ou SP.
bool _depuisGarage(String evo) {
  final mots = _mots(plain(evo));
  return mots.isNotEmpty && mots.first != 'ep' && mots.first != 'sp';
}

/// « de GRIL », « de 23B » (« de 23B à Raccoder »), « de Z », « vers 27B »,
/// « vers garage ».
String _texteMiseEnPlace(String evo, String placement) {
  final mots = _mots(evo);
  final premier = mots.isEmpty ? '' : plain(mots.first);
  if (placement == 'garage_in') {
    return premier == 'de' ? mots.take(2).join(' ') : 'de ${mots.first}';
  }
  return premier == 'vers' ? mots.take(2).join(' ') : 'vers garage';
}

Partie _partie(LigneVoie l, String role) =>
    (cle: l.cle, role: role, train: l.train);

/// Barre construite à partir de la ligne [l] (ses autres champs sont gardés).
LigneVoie _barre(
  LigneVoie l, {
  required double? arrivee,
  required double? depart,
  required List<Partie> parties,
  required String? groupeArrivee,
  required String? groupeDepart,
  String? train,
  String placement = '',
  String texteMiseEnPlace = '',
  bool estime = false,
  String? origine,
  String? terminus,
  String? materiel,
  String? divers,
  Partie? partieArrivee,
  bool? voieOccupee,
}) => LigneVoie(
  // Lignes Excel de l'arrivée et du départ de la barre : celles de la ligne
  // [l] quand elle a ces heures (sauf barre liée, qui donne son arrivée).
  partieArrivee:
      partieArrivee ?? (l.arrivee != null ? _partie(l, 'arrivee') : null),
  partieDepart: l.depart != null ? _partie(l, 'depart') : null,
  train: train ?? l.train,
  voie: l.voie,
  arrivee: arrivee,
  depart: depart,
  origine: origine ?? l.origine,
  terminus: terminus ?? l.terminus,
  cle: parties.first.cle,
  voieProgramme: l.voieProgramme,
  evo: l.evo,
  materiel: materiel ?? l.materiel,
  divers: divers ?? l.divers,
  sensReutilisation: l.sensReutilisation,
  trainReutilisation: l.trainReutilisation,
  heureReutilisation: l.heureReutilisation,
  voieReutilisation: l.voieReutilisation,
  colonnesReutilisation: l.colonnesReutilisation,
  voieOccupee: voieOccupee ?? l.voieOccupee,
  parties: parties,
  placement: placement,
  texteMiseEnPlace: texteMiseEnPlace,
  estime: estime,
  groupeArrivee: groupeArrivee,
  groupeDepart: groupeDepart,
);

/// Transforme les lignes du programme en barres d'occupation :
///
/// 1. une ligne avec arrivée et départ : barre de l'une à l'autre ;
/// 2. une arrivée SP « pr Y » et le départ EP « du X » du même matériel (même
///    voie, heures concordantes à 1 min près) : une seule barre « X → Y » ;
/// 3. une arrivée non liée : jusqu'à l'heure de sa réutilisation si elle reste
///    à quai (SP, Q SP, T PASS), sinon départ au garage (« garage_out ») à
///    l'heure écrite ou estimé à [dureeGarageParDefaut] minutes ;
/// 4. un départ non lié : depuis l'heure de sa réutilisation (mise en place
///    « garage_in » s'il vient d'un garage), ou estimé [dureeGarageParDefaut]
///    minutes avant le départ s'il vient d'un garage sans heure ;
/// 5. sinon un simple repère (arrivée ou départ seul), comme avant.
///
/// Idempotente : une barre déjà calculée (qui a des [LigneVoie.parties]) est
/// rendue telle quelle.
List<LigneVoie> lierMateriel(List<LigneVoie> lignes) {
  final arriveesSeules = [
    for (var i = 0; i < lignes.length; i++)
      if (lignes[i].parties.isEmpty &&
          lignes[i].arrivee != null &&
          lignes[i].depart == null)
        i,
  ];
  final liees = <int, int>{}; // indice de l'arrivée → indice du départ
  for (var d = 0; d < lignes.length; d++) {
    final dep = lignes[d];
    if (dep.parties.isNotEmpty || dep.arrivee != null || dep.depart == null) {
      continue;
    }
    final source = dep.trainReutilisation, quand = dep.heureReutilisation;
    if (source.isEmpty || quand == null) continue;
    for (final a in arriveesSeules) {
      final arr = lignes[a];
      if (!liees.containsKey(a) &&
          arr.train == source &&
          arr.voie == dep.voie &&
          (arr.arrivee! - quand).abs() <= 1 &&
          (arr.trainReutilisation.isEmpty ||
              arr.trainReutilisation == dep.train)) {
        liees[a] = d;
        break;
      }
    }
  }
  final departsLies = liees.values.toSet();

  final resultat = <LigneVoie>[];
  for (var i = 0; i < lignes.length; i++) {
    final l = lignes[i];
    if (l.parties.isNotEmpty) {
      resultat.add(l);
      continue;
    }
    if (departsLies.contains(i)) continue;
    final arrivee = l.arrivee, depart = l.depart;
    if (arrivee == null && depart == null) continue; // ligne sans heure
    final reutilise = l.trainReutilisation, heure = l.heureReutilisation;
    final enArrivee = _groupe(l.train, arrivee);
    final enDepart = _groupe(l.train, depart);
    final lie = liees[i];
    if (lie != null) {
      final dep = lignes[lie];
      resultat.add(
        _barre(
          dep,
          train: '${l.train} → ${dep.train}',
          arrivee: arrivee,
          depart: dep.depart,
          parties: [_partie(dep, 'depart'), _partie(l, 'arrivee')],
          partieArrivee: _partie(l, 'arrivee'),
          origine: l.origine,
          terminus: dep.terminus,
          materiel: _joindre([l.materiel, dep.materiel]),
          divers: _joindre([l.divers, dep.divers]),
          voieOccupee: l.voieOccupee || dep.voieOccupee,
          groupeArrivee: enArrivee,
          groupeDepart: _groupe(dep.train, dep.depart),
        ),
      );
    } else if (arrivee != null && depart != null) {
      resultat.add(
        _barre(
          l,
          arrivee: arrivee,
          depart: depart,
          parties: [_partie(l, 'depart')],
          groupeArrivee: enArrivee,
          groupeDepart: enDepart,
        ),
      );
    } else if (arrivee != null) {
      if (_resteAQuai(l.evo) && heure != null) {
        resultat.add(
          _barre(
            l,
            train: reutilise.isNotEmpty ? '${l.train} → $reutilise' : l.train,
            arrivee: arrivee,
            depart: heure,
            parties: [_partie(l, 'arrivee')],
            groupeArrivee: enArrivee,
            groupeDepart: _groupe(
              reutilise.isNotEmpty ? reutilise : l.train,
              heure,
            ),
          ),
        );
      } else if (l.colonnesReutilisation && !_resteAQuai(l.evo)) {
        resultat.add(
          _barre(
            l,
            arrivee: arrivee,
            depart: heure ?? arrivee + dureeGarageParDefaut,
            estime: heure == null,
            placement: 'garage_out',
            texteMiseEnPlace: _texteMiseEnPlace(l.evo, 'garage_out'),
            parties: [_partie(l, 'arrivee')],
            groupeArrivee: enArrivee,
            groupeDepart: null,
          ),
        );
      } else {
        resultat.add(
          _barre(
            l,
            arrivee: arrivee,
            depart: null,
            parties: [_partie(l, 'arrivee')],
            groupeArrivee: enArrivee,
            groupeDepart: null,
          ),
        );
      }
    } else {
      final garage = l.colonnesReutilisation && _depuisGarage(l.evo);
      final placement = garage ? 'garage_in' : '';
      final texte = garage ? _texteMiseEnPlace(l.evo, 'garage_in') : '';
      if (heure != null) {
        resultat.add(
          _barre(
            l,
            train: garage || reutilise.isEmpty
                ? l.train
                : '$reutilise → ${l.train}',
            arrivee: heure,
            depart: depart,
            placement: placement,
            texteMiseEnPlace: texte,
            parties: [_partie(l, 'depart')],
            groupeArrivee: _groupe(
              reutilise.isNotEmpty ? reutilise : l.train,
              heure,
            ),
            groupeDepart: enDepart,
          ),
        );
      } else if (garage) {
        resultat.add(
          _barre(
            l,
            arrivee: depart! - dureeGarageParDefaut, // depart non nul ici
            depart: depart,
            estime: true,
            placement: placement,
            texteMiseEnPlace: texte,
            parties: [_partie(l, 'depart')],
            groupeArrivee: null,
            groupeDepart: enDepart,
          ),
        );
      } else {
        resultat.add(
          _barre(
            l,
            arrivee: null,
            depart: depart,
            parties: [_partie(l, 'depart')],
            groupeArrivee: null,
            groupeDepart: enDepart,
          ),
        );
      }
    }
  }
  return resultat;
}
