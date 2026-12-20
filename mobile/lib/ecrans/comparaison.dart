// Écran « Comparaison » : programme Excel ↔ Carto Tchoo, train par train.
import 'package:flutter/material.dart';

import '../etat.dart';
import '../logique/gare_en_direct.dart';
import 'commun.dart';

class EcranComparaison extends StatefulWidget {
  const EcranComparaison({super.key, required this.etat});
  final EtatAppli etat;

  @override
  State<EcranComparaison> createState() => _EcranComparaisonState();
}

class _EcranComparaisonState extends State<EcranComparaison> {
  bool _ecartsSeulement = false;

  @override
  Widget build(BuildContext context) {
    final etat = widget.etat;
    final r = etat.comparaison;
    final avecProgramme = etat.programme != null && etat.programmeDuJour;
    final lignes = r == null
        ? const <LigneComparaison>[]
        : r.lignes
              .where(
                (l) =>
                    !_ecartsSeulement ||
                    (l.niveau != Niveau.ok && l.niveau != Niveau.info),
              )
              .toList();
    int compte(Niveau n) => r?.lignes.where((l) => l.niveau == n).length ?? 0;
    // Le haut de l'écran défile avec la liste : rien ne déborde, même sur un
    // petit écran avec une grande police.
    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 8, 0),
                child: Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Écarts et retards uniquement',
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: cEncre,
                        ),
                      ),
                    ),
                    Switch(
                      value: _ecartsSeulement,
                      onChanged: (v) => setState(() => _ecartsSeulement = v),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    Pastille(
                      avecProgramme
                          ? nombre(compte(Niveau.ok), 'concordant')
                          : '— concordants',
                      couleur: cVert,
                    ),
                    Pastille(
                      avecProgramme
                          ? nombre(compte(Niveau.avertissement), 'écart')
                          : '— écarts',
                      couleur: cOrangeRetard,
                    ),
                    Pastille(
                      avecProgramme
                          ? nombre(compte(Niveau.alerte), 'alerte')
                          : '— alertes',
                      couleur: cRougeAlerte,
                    ),
                    Pastille(
                      '${etat.tableau?.retards.length ?? 0} en retard',
                      couleur: cBleuQuai,
                    ),
                  ],
                ),
              ),
              LigneEtat(etat.etatSource, erreur: etat.sourceEnErreur),
              if (r != null)
                LigneEtat(
                  [
                    avecProgramme ? 'programme chargé' : 'sans programme du jour : circulations listées pour information',
                    if (r.passes > 0) '${r.passes} train(s) passé(s) retiré(s)',
                    if (r.horsFenetre > 0)
                      '${r.horsFenetre} train(s) du programme au-delà des 5 prochaines heures',
                  ].join(' · '),
                ),
            ],
          ),
        ),
        if (!etat.retardsAuto || r == null || lignes.isEmpty)
          SliverFillRemaining(
            hasScrollBody: false,
            child: !etat.retardsAuto
                ? const MessageVide(
                    icone: Icons.cloud_off,
                    titre: 'Carto Tchoo désactivé',
                    texte: 'Réactivez « Retards automatiques Carto Tchoo » dans les réglages.',
                  )
                : r == null
                ? MessageVide(
                    icone: Icons.cloud_sync,
                    titre: 'En attente de Carto Tchoo',
                    texte: etat.etatSource,
                    action: OutlinedButton.icon(
                      onPressed: etat.actualiserSource,
                      icon: const Icon(Icons.refresh),
                      label: const Text('Réessayer'),
                    ),
                  )
                : const MessageVide(
                    icone: Icons.check_circle_outline,
                    titre: 'Aucun écart',
                    texte: 'Le programme et Carto Tchoo concordent.',
                  ),
          )
        else
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 90),
            sliver: SliverList.builder(
              itemCount: lignes.length,
              itemBuilder: (context, i) => _CarteComparaison(
                lignes[i],
                cause: etat.tableau?.causes[lignes[i].train],
              ),
            ),
          ),
      ],
    );
  }
}

class _CarteComparaison extends StatelessWidget {
  const _CarteComparaison(this.l, {this.cause});
  final LigneComparaison l;
  final String? cause; // cause du retard publiée par Carto Tchoo

  @override
  Widget build(BuildContext context) {
    // Comme au PC : concordant sur blanc, écart en orange, alerte en rouge.
    final (fond, bord, couleur, icone) = switch (l.niveau) {
      Niveau.ok => (Colors.white, cBord, cVert, Icons.check_circle),
      Niveau.info => (Colors.white, cBord, cEncreDouce, Icons.circle),
      Niveau.avertissement => (
        cLigneOrange,
        cBordOrange,
        cTexteOrange,
        Icons.warning_amber_rounded,
      ),
      Niveau.alerte => (cFondRouge, cBordRouge, cTexteRouge, Icons.error),
    };
    final p = l.programme, t = l.publie;
    return CarteCharte(
      fond: fond,
      bord: bord,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  l.sens == 'Départ' ? Icons.north_east : Icons.south_west,
                  size: 18,
                  color: cEncreDouce,
                ),
                const SizedBox(width: 6),
                Text.rich(
                  TextSpan(
                    text: '${l.sens} ',
                    children: [
                      TextSpan(
                        text: l.train,
                        style: const TextStyle(
                          fontFamily: policeSignal,
                          fontFeatures: chiffres,
                        ),
                      ),
                    ],
                  ),
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 16,
                    color: cEncre,
                  ),
                ),
                const Spacer(),
                if (l.retard > 0)
                  Pastille('+${l.retard} min', couleur: cRougeAlerte),
              ],
            ),
            const SizedBox(height: 6),
            _Cote(
              'Programme',
              p == null
                  ? null
                  : '${_hm(p.minutes)} · voie ${p.voie.isEmpty ? '—' : p.voie} · ${p.lieu}',
            ),
            _Cote(
              nomSource,
              t == null
                  ? null
                  : '${t.heure} · voie ${t.voie.isEmpty ? '—' : t.voie} · ${t.lieu}',
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Icon(icone, size: 16, color: couleur),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    l.constat,
                    style: TextStyle(
                      color: couleur,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            if (l.retard > 0 && (cause ?? '').isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 3),
                child: Text(
                  'Cause : $cause',
                  style: const TextStyle(color: cEncreDouce, fontSize: 12.5),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

String _hm(double minutes) {
  final m = minutes.floor() % 1440;
  return '${(m ~/ 60).toString().padLeft(2, '0')}:${(m % 60).toString().padLeft(2, '0')}';
}

class _Cote extends StatelessWidget {
  const _Cote(this.source, this.texte);
  final String source;
  final String? texte;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 112,
            child: Text(
              source,
              style: const TextStyle(
                color: cEncreDouce,
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          Expanded(
            child: Text(
              texte ?? 'absent',
              style: TextStyle(
                fontSize: 13.5,
                color: texte == null ? cEncreDouce : cEncre,
                fontFeatures: chiffres,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
