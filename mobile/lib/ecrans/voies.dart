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
const _hauteurAxe = 26.0;
const _largeurEtiquettes = 46.0;
const cSejour = Color(0xFFDBEAFE);
const cArriveeSeule = Color(0xFF0F766E);
const cDepartSeul = Color(0xFF7C3AED);
const cAnnule = Color(0xFFF8FAFC);

class EcranVoies extends StatefulWidget {
  const EcranVoies({super.key, required this.etat});
  final EtatAppli etat;

  @override
  State<EcranVoies> createState() => _EcranVoiesState();
}

class _EcranVoiesState extends State<EcranVoies> {
  final _defilement = ScrollController();
  double _zoom = 6;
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

  /// Fiche d'un train : détail, changement de voie et annulation. Le
  /// changement vaut pour tout le train (arrivée et départ) et se retrouve
  /// dans l'onglet Départs (mêmes saisies).
  void _fiche(Occupation o) {
    final l = o.ligne;
    void fait(String message) {
      Navigator.pop(context);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(message)));
    }

    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Train ${o.train} · voie ${o.voie}',
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                o.partiesDetail.skip(2).join('\n'),
                style: TextStyle(
                  fontSize: 16,
                  height: 1.5,
                  color: o.conflit
                      ? cRouge
                      : o.annule
                      ? cGris
                      : cTexte,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Déplacer sur la voie (programme : ${l.voieProgramme})',
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  color: cGris,
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final v in _voies)
                    ChoiceChip(
                      label: Text(
                        v,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      selected: v == o.voie,
                      avatar: v == l.voieProgramme && v != o.voie
                          ? const Icon(Icons.undo, size: 16)
                          : null,
                      onSelected: (_) {
                        if (v == o.voie) return; // voie actuelle
                        etat.changerVoieTrain(l, v);
                        fait(
                          v == l.voieProgramme
                              ? 'Train ${o.train} remis sur sa voie du programme ($v)'
                              : 'Train ${o.train} déplacé sur la voie $v',
                        );
                      },
                    ),
                ],
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                children: [
                  if (l.voieModifiee || l.voieDemandee != null)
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
                  FilledButton.tonalIcon(
                    onPressed: () {
                      etat.basculerAnnulationTrain(l); // toutes ses lignes
                      fait(
                        o.annule
                            ? 'Train ${o.train} rétabli'
                            : 'Train ${o.train} annulé : sa voie est libérée',
                      );
                    },
                    icon: Icon(o.annule ? Icons.restore : Icons.block),
                    label: Text(
                      o.annule ? 'Rétablir le train' : 'Annuler le train',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              const Text(
                'Le changement vaut pour l\'arrivée et le départ du train, et se '
                'retrouve dans l\'onglet Départs. Effacé au changement de jour.',
                style: TextStyle(fontSize: 12.5, color: cGris),
              ),
            ],
          ),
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 8, 0),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  chevauchements == 0
                      ? '${occ.length} trains · aucun chevauchement'
                      : '${occ.length} trains · $chevauchements ⚠ voie occupée',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: chevauchements > 0 ? cRouge : cTexte,
                  ),
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: 'Dézoomer',
                onPressed: () => _changerZoom(-1),
                icon: const Icon(Icons.zoom_out),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: 'Zoomer',
                onPressed: () => _changerZoom(1),
                icon: const Icon(Icons.zoom_in),
              ),
              TextButton.icon(
                onPressed: _allerMaintenant,
                icon: const Icon(Icons.my_location, size: 18),
                label: const Text('Maintenant'),
              ),
            ],
          ),
        ),
        Expanded(
          child: Card(
            margin: const EdgeInsets.fromLTRB(10, 4, 10, 4),
            color: Colors.white,
            clipBehavior: Clip.antiAlias,
            child: LayoutBuilder(
              builder: (context, contraintes) {
                final lignes = lignesDuTableau(occ); // A à G, puis V…
                final base =
                    ((contraintes.maxHeight - _hauteurAxe) / lignes.length)
                        .clamp(44.0, 90.0);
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
                              const SizedBox(height: _hauteurAxe),
                              for (final v in voies)
                                Container(
                                  height: v.hauteur,
                                  alignment: Alignment.center,
                                  decoration: const BoxDecoration(
                                    color: Color(0xFFF1F5F9),
                                    border: Border(
                                      top: BorderSide(color: Color(0xFFDCE3EC)),
                                      right: BorderSide(
                                        color: Color(0xFFDCE3EC),
                                      ),
                                    ),
                                  ),
                                  child: Text(
                                    v.voie,
                                    style: const TextStyle(
                                      fontSize: 18,
                                      fontWeight: FontWeight.w900,
                                      color: cTexte,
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
                                  maintenant: _minuteMaintenant(debut, fin),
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
        const Padding(
          padding: EdgeInsets.fromLTRB(14, 2, 14, 8),
          child: Wrap(
            spacing: 14,
            runSpacing: 4,
            children: [
              _Legende(cSejour, cBleu, 'Séjour à quai'),
              _Legende(Color(0xFFFEE2E2), cRouge, 'Voie déjà occupée'),
              _Legende(cArriveeSeule, cArriveeSeule, 'Arrivée seule'),
              _Legende(cDepartSeul, cDepartSeul, 'Départ seul'),
              _Legende(cAnnule, cGris, 'Train annulé (barré)'),
              _Legende(
                cSejour,
                cBleu,
                'Durée estimée ($dureeGarageParDefaut min)',
                pointille: true,
              ),
              Text(
                '⇄ voie modifiée · touchez un train pour changer sa voie',
                style: TextStyle(fontSize: 12, color: cGris),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Legende extends StatelessWidget {
  const _Legende(this.fond, this.bord, this.texte, {this.pointille = false});
  final Color fond;
  final Color bord;
  final String texte;
  final bool pointille; // contour en pointillés (durée estimée)

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (pointille)
          CustomPaint(
            size: const Size(16, 10),
            painter: _CadrePointille(fond, bord),
          )
        else
          Container(
            width: 16,
            height: 10,
            decoration: BoxDecoration(
              color: fond,
              border: Border.all(color: bord, width: 1.5),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        const SizedBox(width: 5),
        Text(texte, style: const TextStyle(fontSize: 12, color: cGris)),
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

const _styleEtiquette = TextStyle(fontSize: 11, fontWeight: FontWeight.w800);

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
  Rect rectangle(Placement p) {
    final ya = haut + 6 + p.couloir * _hauteurCouloir + 1;
    return Rect.fromLTRB(p.gauche, ya, p.droite, ya + _hauteurCouloir - 2);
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

  /// Style du numéro : gris et barré pour un train annulé.
  TextStyle _style(Occupation o, Color couleur) => o.annule
      ? _styleEtiquette.copyWith(
          color: cGris,
          decoration: TextDecoration.lineThrough,
        )
      : _styleEtiquette.copyWith(color: couleur);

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
    final trait = Paint()..color = const Color(0xFFDCE3EC);
    for (final v in voies) {
      canvas.drawLine(Offset(0, v.haut), Offset(largeur, v.haut), trait);
    }
    canvas.drawLine(Offset(0, bas), Offset(largeur, bas), trait);
    final pas = zoom >= 4 ? 15 : 30;
    for (var m = debut; m <= fin; m += pas) {
      final majeur = m % 60 == 0;
      canvas.drawLine(
        Offset(_x(m), majeur ? _hauteurAxe - 8 : _hauteurAxe - 3),
        Offset(_x(m), bas),
        Paint()
          ..color = majeur ? const Color(0xFFCBD5E1) : const Color(0xFFEEF2F7),
      );
      if (majeur || zoom >= 6) {
        _texte(
          canvas,
          clockText(m),
          Offset(_x(m) + 3, 10),
          TextStyle(
            fontSize: 11,
            color: majeur ? cTexte : cGris,
            fontWeight: majeur ? FontWeight.w700 : FontWeight.w400,
          ),
        );
      }
    }

    for (final v in voies) {
      for (final p in v.places) {
        final o = p.occupation;
        final r = v.rectangle(p);
        final ym = r.center.dy;
        if (o.type == TypeOccupation.sejour) {
          final xa = _x(o.debut);
          final xb = _x(o.fin) < xa + 3 ? xa + 3 : _x(o.fin);
          final barre = RRect.fromRectAndRadius(
            Rect.fromLTRB(xa, r.top, xb, r.bottom),
            const Radius.circular(4),
          );
          canvas.drawRRect(
            barre,
            Paint()
              ..color = o.annule
                  ? cAnnule
                  : o.conflit
                  ? const Color(0xFFFEE2E2)
                  : cSejour,
          );
          final contour = Paint()
            ..color = o.annule
                ? cGris
                : o.conflit
                ? cRouge
                : cBleu
            ..style = PaintingStyle.stroke
            ..strokeWidth = o.annule ? 1 : 1.5;
          if (o.ligne.estime) {
            // Durée estimée (manœuvre de garage sans heure) : pointillés.
            dessinerPointilles(canvas, Path()..addRRect(barre), contour);
          } else {
            canvas.drawRRect(barre, contour);
          }
          final style = _style(o, o.conflit ? cRouge : const Color(0xFF1D4ED8));
          if (p.texteDedans) {
            _texte(
              canvas,
              etiquette(o),
              Offset((xa + xb) / 2, ym),
              style,
              alignement: 0.5,
            );
          } else {
            _texte(canvas, etiquette(o), Offset(xb + 3, ym), style);
          }
        } else {
          final couleur = o.annule
              ? cGris
              : o.conflit
              ? cRouge
              : o.type == TypeOccupation.arrivee
              ? cArriveeSeule
              : cDepartSeul;
          final x = _x(o.debut);
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromLTRB(x - 2, r.top, x + 2, r.bottom),
              const Radius.circular(2),
            ),
            Paint()..color = couleur,
          );
          final style = _style(o, couleur);
          if (o.type == TypeOccupation.arrivee) {
            _texte(canvas, etiquette(o), Offset(x + 5, ym), style);
          } else {
            _texte(
              canvas,
              etiquette(o),
              Offset(x - 5, ym),
              style,
              alignement: 1,
            );
          }
        }
      }
    }

    final m = maintenant;
    if (m != null) {
      final x = _x(m);
      final rouge = Paint()
        ..color = cRouge
        ..strokeWidth = 2;
      for (var y = _hauteurAxe - 6; y < bas; y += 9) {
        canvas.drawLine(Offset(x, y), Offset(x, y + 5), rouge);
      }
      _texte(
        canvas,
        'maintenant',
        Offset(x + 4, _hauteurAxe - 4),
        const TextStyle(
          fontSize: 10,
          color: cRouge,
          fontWeight: FontWeight.w800,
        ),
      );
    }
  }

  @override
  bool shouldRepaint(DessinVoies ancien) => true;
}
