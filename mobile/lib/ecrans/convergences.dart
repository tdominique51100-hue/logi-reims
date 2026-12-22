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
                  style: TextStyle(fontWeight: FontWeight.w600, color: cEncre),
                ),
              ),
              IconButton.outlined(
                tooltip: 'Réduire l\'écart',
                color: cBleuNuit,
                style: IconButton.styleFrom(
                  side: const BorderSide(color: cBordChamp),
                  backgroundColor: Colors.white,
                ),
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
                  style: texteSignal(18, couleur: cBleuNuit),
                ),
              ),
              IconButton.outlined(
                tooltip: 'Augmenter l\'écart',
                color: cBleuNuit,
                style: IconButton.styleFrom(
                  side: const BorderSide(color: cBordChamp),
                  backgroundColor: Colors.white,
                ),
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
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 90),
                  itemCount: liste.length,
                  itemBuilder: (context, i) {
                    final c = liste[i];
                    final ra = _retard(c.arrivee.train),
                        rd = _retard(c.depart.train);
                    final estime =
                        ((c.arrivee.minutes + ra) - (c.depart.minutes + rd))
                            .abs();
                    final retard = ra > 0 || rd > 0;
                    // Comme au PC : paire à examiner en orange, rouge si un
                    // des deux trains est en retard.
                    return CarteCharte(
                      fond: retard ? cFondRouge : cLigneOrange,
                      bord: retard ? cBordRouge : cBordOrange,
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Text(
                                  c.arrivee.heure,
                                  style: texteSignal(
                                    23,
                                    couleur: retard ? cTexteRouge : cEncre,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    c.zones,
                                    style: const TextStyle(
                                      color: cEncreDouce,
                                      fontSize: 13,
                                    ),
                                  ),
                                ),
                                Flexible(
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    alignment: Alignment.centerRight,
                                    child: Pastille(
                                      'écart ${c.ecart.round()} min',
                                      couleur: cOrangeRetard,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            _Ligne('Arrivée', c.arrivee, 'depuis', ra),
                            const SizedBox(height: 6),
                            _Ligne('Départ', c.depart, 'vers', rd),
                            const SizedBox(height: 8),
                            Text(
                              retard
                                  ? '${c.raison} · écart estimé avec les retards : ${estime.round()} min'
                                  : c.raison,
                              style: const TextStyle(
                                color: cEncreDouce,
                                fontSize: 12.5,
                                height: 1.35,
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
        PanneauVoie(c.voie, taille: 28),
        // Voie modifiée à la main (onglets Départs, Voies ou Dévoiement).
        if (c.voieModifiee)
          const Padding(
            padding: EdgeInsets.only(left: 4),
            child: Text(
              '⇄',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: cTexteBleu,
              ),
            ),
          ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            '$sens ${c.train} (${c.parite}) $mot ${c.lieu}',
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 14.5, color: cEncre),
          ),
        ),
        if (retard > 0) Pastille('+$retard min', couleur: cRougeAlerte),
      ],
    );
  }
}
