// Écran « Convergences » : paires arrivée / départ à surveiller.
import 'package:flutter/material.dart';

import '../etat.dart';
import '../logique/programme.dart';
import 'commun.dart';

class EcranConvergences extends StatelessWidget {
  const EcranConvergences({super.key, required this.etat});
  final EtatAppli etat;

  int _retard(String train) {
    if (!etat.retardsAuto) return 0;
    return etat.tableau?.retards[normalizeTrain(train)] ?? 0;
  }

  @override
  Widget build(BuildContext context) {
    final p = etat.programme;
    if (p == null) {
      return const MessageVide(
        icone: Icons.compare_arrows,
        titre: 'Aucun programme chargé',
        texte: 'Les convergences sont calculées à partir du programme Excel.',
      );
    }
    final liste = etat.convergences;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 8, 0),
          child: Row(
            children: [
              const Expanded(
                child: Text(
                  'Écart maximal arrivée / départ',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              IconButton.filledTonal(
                onPressed: etat.ecartMax > 0
                    ? () => etat.changerEcart(etat.ecartMax - 1)
                    : null,
                icon: const Icon(Icons.remove),
              ),
              SizedBox(
                width: 64,
                child: Text(
                  '${etat.ecartMax.round()} min',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              IconButton.filledTonal(
                onPressed: etat.ecartMax < 60
                    ? () => etat.changerEcart(etat.ecartMax + 1)
                    : null,
                icon: const Icon(Icons.add),
              ),
            ],
          ),
        ),
        LigneEtat(
          '${p.arrivees.length} arrivée(s), ${p.departs.length} départ(s) exploitables · '
          '${liste.length} paire(s) à examiner'
          '${p.lignesIgnorees > 0 ? ' · ${p.lignesIgnorees} ligne(s) ignorée(s)' : ''}. '
          'Alerte 5 min avant l\'arrivée prévue.',
        ),
        Expanded(
          child: liste.isEmpty
              ? const MessageVide(
                  icone: Icons.check_circle_outline,
                  titre: 'Aucune convergence',
                  texte: 'Aucune paire ne correspond aux critères de convergence pour ce programme.',
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(10, 0, 10, 90),
                  itemCount: liste.length,
                  itemBuilder: (context, i) {
                    final c = liste[i];
                    final ra = _retard(c.arrivee.train),
                        rd = _retard(c.depart.train);
                    final estime =
                        ((c.arrivee.minutes + ra) - (c.depart.minutes + rd))
                            .abs();
                    return Card(
                      color: ra > 0 || rd > 0
                          ? const Color(0xFFFEF2F2)
                          : Colors.white,
                      margin: const EdgeInsets.symmetric(vertical: 4),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Text(
                                  c.arrivee.heure,
                                  style: const TextStyle(
                                    fontSize: 20,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    c.zones,
                                    style: const TextStyle(color: cGris),
                                  ),
                                ),
                                Pastille(
                                  'écart ${c.ecart.round()} min',
                                  couleur: cOrange,
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            _Ligne('Arrivée', c.arrivee, 'depuis', ra),
                            const SizedBox(height: 4),
                            _Ligne('Départ', c.depart, 'vers', rd),
                            const SizedBox(height: 6),
                            Text(
                              ra > 0 || rd > 0
                                  ? '${c.raison} · écart estimé avec les retards : ${estime.round()} min'
                                  : c.raison,
                              style: const TextStyle(
                                color: cGris,
                                fontSize: 12.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class _Ligne extends StatelessWidget {
  const _Ligne(this.sens, this.c, this.mot, this.retard);
  final String sens;
  final Circulation c;
  final String mot;
  final int retard;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Pastille(c.voie, couleur: cMarine, plein: true),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            '$sens ${c.train} (${c.parite}) $mot ${c.lieu}',
            overflow: TextOverflow.ellipsis,
          ),
        ),
        if (retard > 0) Pastille('+$retard min', couleur: cRouge),
      ],
    );
  }
}
