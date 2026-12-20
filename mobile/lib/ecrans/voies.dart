// Écran « Voies » : une ligne par voie (A à G, plus les autres voies du
// programme, ex. V) et, pour chaque train, une barre de son arrivée à son
// départ (occupation théorique du programme, matériel suivi d'un train à
// l'autre quand la feuille a les colonnes Evo Voie et Réutilisation).
import 'package:flutter/material.dart';

import '../etat.dart';
import '../logique/programme.dart';
import '../logique/reutilisation.dart';
import '../logique/voies.dart';
import 'commun.dart';

/// Voies proposées dans la fiche d'un train (changement de voie).
const _voies = ['A', 'B', 'C', 'D', 'E', 'F', 'G'];
const _zooms = [2.0, 3.0, 4.0, 6.0, 8.0]; // points par minute
const _hauteurAxe = 30.0;
const _largeurEtiquettes = 52.0;

/// Allure d'une barre : mêmes genres que le PC (track_bar_kind).
enum GenreBarre { sejour, passe, estime, conflit, annule, arrivee, depart }

/// Couleurs d'une barre : fond, contour en pointillés (durée estimée),
/// numéro écrit dedans, numéro écrit à côté.
typedef CouleursBarre = ({
  Color fond,
  Color? contour,
  Color dedans,
  Color dehors,
});

/// Mêmes couleurs que le PC (TRACK_BAR_COLORS de logi_convergences.py).
const couleursBarres = <GenreBarre, CouleursBarre>{
  GenreBarre.sejour: (
    fond: cBleuQuai,
    contour: null,
    dedans: Colors.white,
    dehors: cTexteBleu,
  ),
  GenreBarre.passe: (
    fond: cDejaPasse,
    contour: null,
    dedans: cTexteBleu,
    dehors: cTexteBleu,
  ),
  GenreBarre.estime: (
    fond: Colors.white,
    contour: cBleuQuai,
    dedans: cTexteBleu,
    dehors: cTexteBleu,
  ),
  GenreBarre.conflit: (
    fond: cRougeAlerte,
    contour: null,
    dedans: Colors.white,
    dehors: cTexteRouge,
  ),
  GenreBarre.annule: (
    fond: cGrisAnnule,
    contour: null,
    dedans: cEtiquette,
    dehors: cEtiquette,
  ),
  GenreBarre.arrivee: (
    fond: cSarcelle,
    contour: null,
    dedans: cSarcelle,
    dehors: cSarcelle,
  ),
  GenreBarre.depart: (
    fond: cViolet,
    contour: null,
    dedans: cViolet,
    dehors: cViolet,
  ),
};

/// Genre d'une barre, par ordre de priorité : annulé ; pour un repère
/// (arrivée ou départ seul), chevauchement sinon sarcelle ou violet ; séjour
/// déjà terminé ([maintenant] en minutes, si le programme est du jour) ;
/// chevauchement ; durée estimée ; séjour à quai.
GenreBarre genreBarre(Occupation o, double? maintenant) {
  if (o.annule) return GenreBarre.annule;
  if (o.type != TypeOccupation.sejour) {
    if (o.conflit) return GenreBarre.conflit;
    return o.type == TypeOccupation.arrivee
        ? GenreBarre.arrivee
        : GenreBarre.depart;
  }
  if (maintenant != null && o.fin < maintenant) return GenreBarre.passe;
  if (o.conflit) return GenreBarre.conflit;
  return o.ligne.estime ? GenreBarre.estime : GenreBarre.sejour;
}

class EcranVoies extends StatefulWidget {
  const EcranVoies({super.key, required this.etat});
  final EtatAppli etat;

  @override
  State<EcranVoies> createState() => _EcranVoiesState();
}

class _EcranVoiesState extends State<EcranVoies> {
  final _defilement = ScrollController();
  double _zoom = 6;
  bool _legende = false; // légende dépliée
  String? _dernierFichier;

  EtatAppli get etat => widget.etat;

  @override
  void dispose() {
    _defilement.dispose();
    super.dispose();
  }

  (double, double) _plage(List<Occupation> occ) {
    var debut = occ.first.debut, fin = occ.first.fin;
    for (final o in occ) {
      if (o.debut < debut) debut = o.debut;
      if (o.fin > fin) fin = o.fin;
    }
    final d = (debut / 60).floorToDouble() * 60;
    final f = (fin / 60).ceilToDouble() * 60;
    return (d, f > d ? f : d + 60);
  }

  double? _minuteMaintenant(double debut, double fin) {
    final p = etat.programme;
    final now = etat.horloge();
    if (p == null || !etat.programmeDuJour) return null;
    var m = now.hour * 60 + now.minute + now.second / 60;
    if (m < debut && m + 1440 <= fin) m += 1440;
    return m >= debut && m <= fin ? m : null;
  }

  void _allerMaintenant({bool anime = true}) {
    final occ = etat.occupations;
    if (occ.isEmpty || !_defilement.hasClients) return;
    final (debut, fin) = _plage(occ);
    final m = _minuteMaintenant(debut, fin) ?? debut;
    final pos = _defilement.position;
    final cible = ((m - debut) * _zoom - pos.viewportDimension / 3).clamp(
      0.0,
      pos.maxScrollExtent,
    );
    if (anime) {
      _defilement.animateTo(
        cible,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOut,
      );
    } else {
      _defilement.jumpTo(cible);
    }
  }

  void _changerZoom(int pas) {
    final i = _zooms.indexOf(_zoom);
    final n = (i + pas).clamp(0, _zooms.length - 1);
    if (n == i) return;
    setState(() => _zoom = _zooms[n]);
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _allerMaintenant(anime: false),
    );
  }

  void _toucher(Offset pos, List<VoieDessinee> voies) {
    Occupation? choisi;
    for (final v in voies) {
      if (pos.dy < v.haut || pos.dy > v.haut + v.hauteur) continue;
      for (final p in v.places) {
        final r = v.rectangle(p).inflate(6);
        if (r.contains(pos)) choisi = p.occupation;
      }
    }
    if (choisi == null) return;
    _fiche(choisi);
  }

  /// Fiche d'un train en bas d'écran (voir [FicheTrain]).
  void _fiche(Occupation o) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (feuille) => SafeArea(
        child: FicheTrain(
          etat: etat,
          occupation: o,
          fait: (message) {
            Navigator.pop(feuille);
            ScaffoldMessenger.of(context)
              ..hideCurrentSnackBar()
              ..showSnackBar(SnackBar(content: Text(message)));
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (etat.programme == null) {
      return const MessageVide(
        icone: Icons.view_timeline_outlined,
        titre: 'Aucun programme chargé',
        texte:
            'L\'occupation des voies est calculée à partir du programme Excel.',
      );
    }
    final occ = etat.occupations;
    if (occ.isEmpty) {
      return const MessageVide(
        icone: Icons.view_timeline_outlined,
        titre: 'Aucune occupation de voie',
        texte:
            'Le programme ne contient aucun train avec une voie et une heure.',
      );
    }
    if (_dernierFichier != etat.nomFichier) {
      _dernierFichier = etat.nomFichier;
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _allerMaintenant(anime: false),
      );
    }
    final (debut, fin) = _plage(occ);
    final chevauchements = occ.where((o) => o.conflit).length;
    final maintenant = _minuteMaintenant(debut, fin);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 6, 4),
            child: Row(
              children: [
                Expanded(
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: '${occ.length}',
                              style: const TextStyle(
                                fontFamily: policeSignal,
                                fontWeight: FontWeight.w600,
                                fontFeatures: chiffres,
                              ),
                            ),
                            const TextSpan(text: ' trains'),
                          ],
                        ),
                        style: const TextStyle(
                          fontSize: 14.5,
                          color: cTextePuce,
                        ),
                      ),
                      if (chevauchements > 0)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: cFondRouge,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            '$chevauchements chevauchement'
                            '${chevauchements > 1 ? 's' : ''}',
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: cTexteRouge,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Dézoomer',
                  color: cTexteBleu,
                  onPressed: () => _changerZoom(-1),
                  icon: const Icon(Icons.zoom_out),
                ),
                IconButton(
                  tooltip: 'Zoomer',
                  color: cTexteBleu,
                  onPressed: () => _changerZoom(1),
                  icon: const Icon(Icons.zoom_in),
                ),
                IconButton(
                  tooltip: 'Maintenant',
                  color: cTexteBleu,
                  onPressed: _allerMaintenant,
                  icon: const Icon(Icons.my_location),
                ),
              ],
            ),
          ),
        ),
        Expanded(
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 12),
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: Colors.white,
              border: Border.all(color: cBord),
              borderRadius: BorderRadius.circular(10),
            ),
            child: LayoutBuilder(
              builder: (context, contraintes) {
                final lignes = lignesDuTableau(occ); // A à G, puis V…
                final base =
                    ((contraintes.maxHeight - _hauteurAxe) / lignes.length)
                        .clamp(48.0, 90.0);
                final voies = <VoieDessinee>[];
                var haut = _hauteurAxe;
                for (final v in lignes) {
                  final (places, nb) = disposer(
                    occ.where((o) => o.voie == v).toList(),
                    debut: debut,
                    zoom: _zoom,
                    largeurTexte: largeurEtiquette,
                  );
                  // Une voie très chargée s'agrandit (20 points par couloir).
                  final h = nb * 20.0 + 12 > base ? nb * 20.0 + 12 : base;
                  voies.add(VoieDessinee(v, haut, h, places, nb));
                  haut += h;
                }
                return SingleChildScrollView(
                  child: SizedBox(
                    height: haut,
                    child: Row(
                      children: [
                        SizedBox(
                          width: _largeurEtiquettes,
                          child: Column(
                            children: [
                              Container(height: _hauteurAxe, color: cBleuNuit),
                              for (final v in voies)
                                Container(
                                  height: v.hauteur,
                                  alignment: Alignment.center,
                                  decoration: const BoxDecoration(
                                    border: Border(
                                      bottom: BorderSide(color: cFiletDoux),
                                      right: BorderSide(color: cBord),
                                    ),
                                  ),
                                  child: _PanneauLigne(
                                    v.voie,
                                    conflit: occ.any(
                                      (o) =>
                                          o.voie == v.voie &&
                                          o.conflit &&
                                          !o.annule,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        Expanded(
                          child: SingleChildScrollView(
                            controller: _defilement,
                            scrollDirection: Axis.horizontal,
                            child: GestureDetector(
                              onTapUp: (d) => _toucher(d.localPosition, voies),
                              child: CustomPaint(
                                size: Size((fin - debut) * _zoom + 60, haut),
                                painter: DessinVoies(
                                  voies: voies,
                                  debut: debut,
                                  fin: fin,
                                  zoom: _zoom,
                                  maintenant: maintenant,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          child: Material(
            color: Colors.white,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
              side: const BorderSide(color: cBord),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                InkWell(
                  onTap: () => setState(() => _legende = !_legende),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 44),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      child: Row(
                        children: [
                          const Text(
                            'Légende',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: cTexteBleu,
                            ),
                          ),
                          const SizedBox(width: 4),
                          Icon(
                            _legende ? Icons.expand_less : Icons.expand_more,
                            size: 18,
                            color: cTexteBleu,
                          ),
                          const SizedBox(width: 12),
                          const Expanded(
                            child: Text(
                              'touchez un train pour changer sa voie',
                              textAlign: TextAlign.right,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12.5,
                                color: cEncreDouce,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (_legende)
                  const Padding(
                    padding: EdgeInsets.fromLTRB(14, 0, 14, 12),
                    child: Wrap(
                      spacing: 14,
                      runSpacing: 6,
                      children: [
                        _Legende(GenreBarre.sejour, 'Séjour à quai'),
                        _Legende(GenreBarre.passe, 'Déjà passé'),
                        _Legende(
                          GenreBarre.estime,
                          'Durée estimée ($dureeGarageParDefaut min)',
                        ),
                        _Legende(GenreBarre.conflit, 'Chevauchement'),
                        _Legende(GenreBarre.annule, 'Annulé (barré)'),
                        _Legende(GenreBarre.arrivee, 'Arrivée seule'),
                        _Legende(GenreBarre.depart, 'Départ seul'),
                        Text(
                          '⇄ voie modifiée',
                          style: TextStyle(fontSize: 12.5, color: cEncreDouce),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Panneau d'une ligne de la frise : plein bleu nuit pour les voies A à G,
/// contour seul pour les autres (V…), point rouge « ! » en cas de
/// chevauchement sur la voie.
class _PanneauLigne extends StatelessWidget {
  const _PanneauLigne(this.voie, {required this.conflit});
  final String voie;
  final bool conflit;

  @override
  Widget build(BuildContext context) {
    final principale = _voies.contains(voie);
    return SizedBox(
      width: 46,
      height: 40,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Container(
            width: 34,
            height: 34,
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 2),
            decoration: BoxDecoration(
              color: principale ? cBleuNuit : Colors.white,
              border: Border.all(color: cBleuNuit, width: 2),
              borderRadius: BorderRadius.circular(5),
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                voie,
                maxLines: 1,
                textScaler: TextScaler.noScaling,
                style: texteSignal(
                  20,
                  couleur: principale ? Colors.white : cBleuNuit,
                ),
              ),
            ),
          ),
          if (conflit)
            Positioned(
              top: 0,
              right: 0,
              child: Container(
                width: 16,
                height: 16,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: cRougeAlerte,
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 2),
                ),
                child: const Text(
                  '!',
                  textScaler: TextScaler.noScaling,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    height: 1,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Fiche d'un train (bas d'écran) : panneau de voie, numéros, arrivée /
/// départ / durée à quai, trajet et mentions, changement de voie et
/// annulation. Le changement vaut pour tout le train (arrivée et départ) et
/// se retrouve dans l'onglet Départs (mêmes saisies). [fait] reçoit le
/// message à afficher une fois l'action faite.
class FicheTrain extends StatelessWidget {
  const FicheTrain({
    super.key,
    required this.etat,
    required this.occupation,
    required this.fait,
  });
  final EtatAppli etat;
  final Occupation occupation;
  final void Function(String message) fait;

  @override
  Widget build(BuildContext context) {
    final o = occupation, l = o.ligne;
    final trajet = [
      l.origine,
      l.terminus,
    ].where((t) => t.isNotEmpty).join(' → ');
    // Après « Train », « voie » et les horaires (affichés à part).
    final mentions = o.partiesDetail.skip(3).where((d) => d != trajet).toList();
    final barre = o.annule ? TextDecoration.lineThrough : null;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 22),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              PanneauVoie(
                o.voie,
                taille: 48,
                fond: o.annule ? cVoieAnnulee : cBleuNuit,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      o.train,
                      style: texteSignal(
                        27,
                        couleur: o.annule ? cTexteAnnule : cBleuNuit,
                      ).copyWith(height: 1.1, decoration: barre),
                    ),
                    Text(
                      'voie ${o.voie} · prévue au programme : '
                      '${l.voieProgramme}',
                      style: const TextStyle(
                        fontSize: 13.5,
                        color: cEncreDouce,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          _Horaires(o),
          if (trajet.isNotEmpty || mentions.isNotEmpty) ...[
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (trajet.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: Text(
                      trajet,
                      style: const TextStyle(
                        fontSize: 16.5,
                        fontWeight: FontWeight.w600,
                        color: cEncre,
                      ),
                    ),
                  ),
                for (final m in mentions) _Mention(m),
              ],
            ),
          ],
          const SizedBox(height: 18),
          const Text(
            'DÉPLACER SUR LA VOIE',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.8,
              color: cEncreDouce,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              for (final v in _voies)
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(left: v == _voies.first ? 0 : 6),
                    child: _BoutonVoie(
                      v,
                      actuelle: v == o.voie,
                      onPressed: () {
                        if (v == o.voie) return; // voie actuelle
                        etat.changerVoieTrain(l, v);
                        fait(
                          v == l.voieProgramme
                              ? 'Train ${o.train} remis sur sa voie du programme ($v)'
                              : 'Train ${o.train} déplacé sur la voie $v',
                        );
                      },
                    ),
                  ),
                ),
            ],
          ),
          if (l.voieModifiee || l.voieDemandee != null) ...[
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: () {
                etat.changerVoieTrain(l, l.voieProgramme);
                fait(
                  'Train ${o.train} remis sur sa voie du programme (${l.voieProgramme})',
                );
              },
              icon: const Icon(Icons.undo),
              label: Text('Voie du programme (${l.voieProgramme})'),
            ),
          ],
          const SizedBox(height: 16),
          SizedBox(
            height: 48,
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: o.annule ? cBleuNuit : cRougeAlerte,
                side: BorderSide(
                  color: o.annule ? cBleuNuit : cRougeAlerte,
                  width: 1.5,
                ),
                textStyle: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
              onPressed: () {
                etat.basculerAnnulationTrain(l); // toutes ses lignes
                fait(
                  o.annule
                      ? 'Train ${o.train} rétabli'
                      : 'Train ${o.train} annulé : sa voie est libérée',
                );
              },
              icon: Icon(o.annule ? Icons.restore : Icons.block, size: 19),
              label: Text(o.annule ? 'Rétablir le train' : 'Annuler le train'),
            ),
          ),
          const SizedBox(height: 14),
          const Text(
            'Le changement vaut pour l\'arrivée et le départ du train, et se '
            'retrouve dans l\'onglet Départs. Effacé au changement de jour.',
            style: TextStyle(fontSize: 13, height: 1.4, color: cEncreDouce),
          ),
        ],
      ),
    );
  }
}

/// Bande de trois cases de la fiche : arrivée, départ, durée à quai.
class _Horaires extends StatelessWidget {
  const _Horaires(this.o);
  final Occupation o;

  @override
  Widget build(BuildContext context) {
    final cases = switch (o.type) {
      TypeOccupation.sejour => [
        ('ARRIVÉE', clockText(o.debut)),
        ('DÉPART', clockText(o.fin)),
        ('À QUAI', '${o.duree.round()} min'),
      ],
      TypeOccupation.arrivee => [
        ('ARRIVÉE', clockText(o.debut)),
        ('DÉPART', '—'),
        ('À QUAI', '—'),
      ],
      TypeOccupation.depart => [
        ('ARRIVÉE', '—'),
        ('DÉPART', clockText(o.debut)),
        ('À QUAI', '—'),
      ],
    };
    return Container(
      decoration: BoxDecoration(
        border: Border.all(color: cBord),
        borderRadius: BorderRadius.circular(10),
      ),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, (titre, valeur)) in cases.indexed)
              Expanded(
                child: Container(
                  padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
                  decoration: i == 0
                      ? null
                      : const BoxDecoration(
                          border: Border(left: BorderSide(color: cFiletDoux)),
                        ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        titre,
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.7,
                          color: cEncreDouce,
                        ),
                      ),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(valeur, style: texteSignal(23)),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Mention de la fiche (matériel, mise en place, voie modifiée…) : bleu
/// clair, rouge pour un chevauchement, gris pour un train annulé.
class _Mention extends StatelessWidget {
  const _Mention(this.texte);
  final String texte;

  @override
  Widget build(BuildContext context) {
    final (fond, encre) = texte.startsWith('⚠')
        ? (cFondRouge, cTexteRouge)
        : texte.startsWith('TRAIN ANNULÉ')
        ? (cGrisAnnule, cEtiquette)
        : (cFondBleuClair, cTexteBleu);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: fond,
        borderRadius: BorderRadius.circular(13),
      ),
      child: Text(
        texte,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: encre,
        ),
      ),
    );
  }
}

/// Bouton d'une voie dans la fiche : bleu nuit pour la voie actuelle.
class _BoutonVoie extends StatelessWidget {
  const _BoutonVoie(
    this.voie, {
    required this.actuelle,
    required this.onPressed,
  });
  final String voie;
  final bool actuelle;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final forme = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(8),
    );
    final texte = Text(
      voie,
      style: texteSignal(18, couleur: actuelle ? Colors.white : cEncre),
    );
    return SizedBox(
      height: 44,
      child: actuelle
          ? FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: cBleuNuit,
                padding: EdgeInsets.zero,
                minimumSize: Size.zero,
                shape: forme,
              ),
              onPressed: onPressed,
              child: texte,
            )
          : OutlinedButton(
              style: OutlinedButton.styleFrom(
                padding: EdgeInsets.zero,
                minimumSize: Size.zero,
                side: const BorderSide(color: cBordChamp),
                shape: forme,
              ),
              onPressed: onPressed,
              child: texte,
            ),
    );
  }
}

class _Legende extends StatelessWidget {
  const _Legende(this.genre, this.texte);
  final GenreBarre genre;
  final String texte;

  @override
  Widget build(BuildContext context) {
    final c = couleursBarres[genre]!;
    final repere = genre == GenreBarre.arrivee || genre == GenreBarre.depart;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (c.contour != null)
          CustomPaint(
            size: const Size(22, 14),
            painter: _CadrePointille(c.fond, c.contour!),
          )
        else
          Container(
            width: repere ? 4 : 22,
            height: 14,
            decoration: BoxDecoration(
              color: c.fond,
              borderRadius: BorderRadius.circular(repere ? 2 : 3),
            ),
          ),
        const SizedBox(width: 6),
        Text(texte, style: const TextStyle(fontSize: 12.5, color: cEtiquette)),
      ],
    );
  }
}

/// Trace un chemin en pointillés (traits de [trait] points, espaces de
/// [espace] points) : contour d'une barre dont la durée est estimée.
void dessinerPointilles(
  Canvas canvas,
  Path chemin,
  Paint pinceau, {
  double trait = 4,
  double espace = 3,
}) {
  for (final mesure in chemin.computeMetrics()) {
    for (var d = 0.0; d < mesure.length; d += trait + espace) {
      final finTrait = d + trait < mesure.length ? d + trait : mesure.length;
      canvas.drawPath(mesure.extractPath(d, finTrait), pinceau);
    }
  }
}

/// Petit cadre de légende en pointillés.
class _CadrePointille extends CustomPainter {
  _CadrePointille(this.fond, this.bord);
  final Color fond;
  final Color bord;

  @override
  void paint(Canvas canvas, Size size) {
    final cadre = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(2),
    );
    canvas.drawRRect(cadre, Paint()..color = fond);
    dessinerPointilles(
      canvas,
      Path()..addRRect(cadre),
      Paint()
        ..color = bord
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
      trait: 3,
      espace: 2,
    );
  }

  @override
  bool shouldRepaint(_CadrePointille ancien) => false;
}

const _styleEtiquette = TextStyle(
  fontFamily: policeSignal,
  fontSize: 13,
  fontWeight: FontWeight.w600,
  fontFeatures: chiffres,
);
const _styleAxe = TextStyle(
  fontFamily: policeSignal,
  fontSize: 13,
  fontWeight: FontWeight.w600,
  color: Colors.white,
  fontFeatures: chiffres,
);
const _stylePastille = TextStyle(
  fontFamily: policeSignal,
  fontSize: 13,
  fontWeight: FontWeight.w700,
  color: cBleuNuit,
  fontFeatures: chiffres,
);

/// Largeur d'un numéro de train dessiné (sert à la mise en page).
double largeurEtiquette(String texte) {
  final tp = TextPainter(
    text: TextSpan(text: texte, style: _styleEtiquette),
    textDirection: TextDirection.ltr,
    maxLines: 1,
  )..layout();
  return tp.width;
}

/// Une voie mise en page : position verticale, couloirs et placements.
class VoieDessinee {
  VoieDessinee(this.voie, this.haut, this.hauteur, this.places, this.couloirs);
  final String voie;
  final double haut;
  final double hauteur;
  final List<Placement> places;
  final int couloirs;

  double get _hauteurCouloir => (hauteur - 12) / couloirs;

  /// Rectangle occupé par un placement (barre ou repère, numéro compris).
  /// Une barre seule dans une voie haute ne dépasse pas 40 points : elle
  /// reste centrée dans son couloir.
  Rect rectangle(Placement p) {
    final h = _hauteurCouloir;
    final barre = h - 2 > 40 ? 40.0 : h - 2;
    final ya = haut + 6 + p.couloir * h + (h - barre) / 2;
    return Rect.fromLTRB(p.gauche, ya, p.droite, ya + barre);
  }
}

/// Dessin de la grille horaire, des barres de séjour et des repères.
class DessinVoies extends CustomPainter {
  DessinVoies({
    required this.voies,
    required this.debut,
    required this.fin,
    required this.zoom,
    this.maintenant,
  });
  final List<VoieDessinee> voies;
  final double debut;
  final double fin;
  final double zoom;
  final double? maintenant;

  double _x(double minutes) => (minutes - debut) * zoom;

  void _texte(
    Canvas canvas,
    String texte,
    Offset position,
    TextStyle style, {
    double alignement = 0, // 0 : à gauche, 0.5 : centré, 1 : à droite
  }) {
    final tp = TextPainter(
      text: TextSpan(text: texte, style: style),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    tp.paint(canvas, position - Offset(tp.width * alignement, tp.height / 2));
  }

  @override
  void paint(Canvas canvas, Size size) {
    final largeur = size.width;
    final bas = voies.isEmpty
        ? size.height
        : voies.last.haut + voies.last.hauteur;
    // Axe des heures : bande bleu nuit, heures en blanc.
    canvas.drawRect(
      Rect.fromLTWH(0, 0, largeur, _hauteurAxe),
      Paint()..color = cBleuNuit,
    );
    final filet = Paint()..color = cFiletDoux;
    for (final v in voies) {
      final y = v.haut + v.hauteur - 0.5;
      canvas.drawLine(Offset(0, y), Offset(largeur, y), filet);
    }
    final m = maintenant;
    final xMaintenant = m == null ? null : _x(m);
    final pas = zoom >= 4 ? 15 : 30;
    for (var t = debut; t <= fin; t += pas) {
      final x = _x(t);
      canvas.drawLine(
        Offset(x, _hauteurAxe),
        Offset(x, bas),
        Paint()..color = t % 60 == 0 ? cBord : cFiletDoux,
      );
      // Pas d'heure sous la pastille jaune de l'heure actuelle.
      if (xMaintenant != null && (x - xMaintenant).abs() < 40) continue;
      final bord = x < 24; // la première heure reste lisible en entier
      _texte(
        canvas,
        clockText(t),
        Offset(bord ? x + 4 : x, _hauteurAxe / 2),
        _styleAxe,
        alignement: bord ? 0 : 0.5,
      );
    }

    for (final v in voies) {
      for (final p in v.places) {
        final o = p.occupation;
        final c = couleursBarres[genreBarre(o, m)]!;
        final r = v.rectangle(p);
        final ym = r.center.dy;
        final style = _styleEtiquette.copyWith(
          decoration: o.annule ? TextDecoration.lineThrough : null,
        );
        if (o.type == TypeOccupation.sejour) {
          final xa = _x(o.debut);
          final xb = _x(o.fin) < xa + 3 ? xa + 3 : _x(o.fin);
          final barre = RRect.fromRectAndRadius(
            Rect.fromLTRB(xa, r.top, xb, r.bottom),
            const Radius.circular(4),
          );
          canvas.drawRRect(barre, Paint()..color = c.fond);
          if (c.contour != null) {
            // Durée estimée (manœuvre de garage sans heure) : pointillés.
            dessinerPointilles(
              canvas,
              Path()..addRRect(barre.deflate(0.75)),
              Paint()
                ..color = c.contour!
                ..style = PaintingStyle.stroke
                ..strokeWidth = 1.5,
            );
          }
          if (p.texteDedans) {
            _texte(
              canvas,
              etiquette(o),
              Offset((xa + xb) / 2, ym),
              style.copyWith(color: c.dedans),
              alignement: 0.5,
            );
          } else {
            _texte(
              canvas,
              etiquette(o),
              Offset(xb + 5, ym),
              style.copyWith(color: c.dehors),
            );
          }
        } else {
          // Arrivée ou départ seul : repère vertical et numéro à côté.
          final x = _x(o.debut);
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromLTRB(x - 2, r.top, x + 2, r.bottom),
              const Radius.circular(2),
            ),
            Paint()..color = c.fond,
          );
          final s = style.copyWith(color: c.dehors);
          if (o.type == TypeOccupation.arrivee) {
            _texte(canvas, etiquette(o), Offset(x + 5, ym), s);
          } else {
            _texte(canvas, etiquette(o), Offset(x - 5, ym), s, alignement: 1);
          }
        }
      }
    }

    // Heure actuelle : trait bleu nuit et pastille jaune dans l'axe.
    if (m != null && xMaintenant != null) {
      canvas.drawRect(
        Rect.fromLTWH(xMaintenant - 1, _hauteurAxe, 2, bas - _hauteurAxe),
        Paint()..color = cBleuNuit,
      );
      final tp = TextPainter(
        text: TextSpan(text: clockText(m), style: _stylePastille),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout();
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset(xMaintenant, _hauteurAxe / 2),
            width: tp.width + 16,
            height: 22,
          ),
          const Radius.circular(11),
        ),
        Paint()..color = cJauneSignal,
      );
      tp.paint(
        canvas,
        Offset(xMaintenant - tp.width / 2, _hauteurAxe / 2 - tp.height / 2),
      );
    }
  }

  @override
  bool shouldRepaint(DessinVoies ancien) => true;
}
