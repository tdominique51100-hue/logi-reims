// Onglet « Dévoiement » (version 1.5.0) : voies qui seront occupées par deux
// trains, retards compris ; proposition des changements de voie qui les
// règlent en déplaçant le moins de trains possible ; fiche d'un train pour
// essayer une voie ou un retard. Rien n'est changé avant « Appliquer ».
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../etat.dart';
import '../logique/programme.dart';
import '../logique/devoiement.dart';
import '../logique/voies.dart';
import 'commun.dart';

class EcranDevoiement extends StatelessWidget {
  const EcranDevoiement({super.key, required this.etat});
  final EtatAppli etat;

  /// Fiche d'un train en bas d'écran (voir [FicheDevoiement]).
  void _fiche(BuildContext context, String uniteId) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (feuille) => Padding(
        // Le clavier du champ « Retard » ne cache pas la fiche.
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(feuille).bottom,
        ),
        child: SafeArea(
          child: FicheDevoiement(
            etat: etat,
            uniteId: uniteId,
            fait: (message) {
              Navigator.pop(feuille);
              if (message == null) return;
              ScaffoldMessenger.of(context)
                ..hideCurrentSnackBar()
                ..showSnackBar(SnackBar(content: Text(message)));
            },
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (etat.programme == null) {
      return const MessageVide(
        icone: Icons.alt_route,
        titre: 'Aucun programme chargé',
        texte: 'Chargez un programme Excel pour rechercher les voies occupées.',
      );
    }
    final barres = etat.barres;
    final unites = unitesDeplacables(barres);
    final dansUnProbleme = {
      for (final p in etat.problemes) ...[p.plusTard.cle, p.plusTot.cle],
    };
    final affichees = [
      for (final u in unites)
        if (!u.barres.every((b) => b.passee) &&
            !u.barres.every((b) => b.annule))
          u,
    ];
    final heure = etat.heureBarres;
    final etatLigne = [
      etat.programmeDuJour && heure != null
          ? 'Heures réelles actualisées à ${hm(heure)}:'
                '${heure.second.toString().padLeft(2, '0')}'
          : 'Programme d\'un autre jour : aucun train n\'est à quai',
      ?etat.noteDevoiement,
    ].join(' · ');
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
      children: [
        _CarteProblemes(
          etat: etat,
          ouvrir: (cle) {
            final u = unites.where((u) => u.barres.any((b) => b.cle == cle));
            if (u.isNotEmpty) _fiche(context, u.first.id);
          },
        ),
        _CarteProposition(etat: etat),
        const Padding(
          padding: EdgeInsets.fromLTRB(4, 18, 4, 0),
          child: _Titre('Trains à venir'),
        ),
        const Padding(
          padding: EdgeInsets.fromLTRB(4, 4, 4, 0),
          child: Text(
            'Touchez un train ou un problème : essayer une autre voie ou un '
            'retard.',
            style: TextStyle(fontSize: 13, color: cEncreDouce),
          ),
        ),
        if (affichees.isEmpty)
          const Padding(
            padding: EdgeInsets.fromLTRB(4, 12, 4, 0),
            child: Text(
              'Aucun train à venir',
              style: TextStyle(color: cEncreDouce),
            ),
          ),
        for (final u in affichees)
          _LigneTrain(
            u,
            probleme: u.barres.any((b) => dansUnProbleme.contains(b.cle)),
            onTap: () => _fiche(context, u.id),
          ),
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: LigneEtat(etatLigne),
        ),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 16),
          child: Text(
            'Heures réelles : retards Carto Tchoo et saisis · rien n\'est '
            'changé sans « Appliquer »',
            style: TextStyle(fontSize: 12.5, color: cEncreDouce),
          ),
        ),
      ],
    );
  }
}

/// Titre de carte en capitales (« PROBLÈMES À VENIR »).
class _Titre extends StatelessWidget {
  const _Titre(this.texte, [this.precision]);
  final String texte;
  final String? precision;

  @override
  Widget build(BuildContext context) {
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: texte.toUpperCase(),
            style: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.8,
              color: cBleuNuit,
            ),
          ),
          if (precision != null)
            TextSpan(
              text: '  $precision',
              style: const TextStyle(fontSize: 12.5, color: cEncreDouce),
            ),
        ],
      ),
    );
  }
}

/// 1. Voies occupées par deux trains, retards compris, et bouton Proposer.
class _CarteProblemes extends StatelessWidget {
  const _CarteProblemes({required this.etat, required this.ouvrir});
  final EtatAppli etat;
  final void Function(String cle) ouvrir;

  @override
  Widget build(BuildContext context) {
    final problemes = etat.problemes;
    return CarteCharte(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Expanded(
                  child: _Titre('Problèmes à venir', '(retards compris)'),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: etat.proposer,
                  child: const Text('Proposer'),
                ),
              ],
            ),
            if (problemes.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Pastille(
                    problemes.length < 2
                        ? '${problemes.length} voie occupée'
                        : '${problemes.length} voies occupées',
                    couleur: cRougeAlerte,
                  ),
                ),
              ),
            const SizedBox(height: 8),
            if (problemes.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 6),
                child: Text(
                  'Aucune voie occupée à venir',
                  style: TextStyle(fontSize: 14.5, color: cEncreDouce),
                ),
              ),
            for (final p in problemes)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Material(
                  color: cFondRouge,
                  borderRadius: BorderRadius.circular(8),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => ouvrir(p.plusTard.cle),
                    child: Padding(
                      padding: const EdgeInsets.all(10),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          PanneauVoie(p.voie, taille: 30, fond: cRougeAlerte),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              p.texte,
                              style: const TextStyle(
                                fontSize: 14,
                                height: 1.35,
                                fontWeight: FontWeight.w600,
                                color: cTexteRouge,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// 2. Proposition (« Proposer »), appliquée seulement par « Appliquer ».
class _CarteProposition extends StatelessWidget {
  const _CarteProposition({required this.etat});
  final EtatAppli etat;

  @override
  Widget build(BuildContext context) {
    final p = etat.proposition;
    final perimee = etat.propositionPerimee;
    final (texte, couleur) = perimee
        ? ('Les données ont changé : touchez à nouveau Proposer', cTexteOrange)
        : p != null
        ? (
            p.texte,
            p.restants > 0
                ? cTexteRouge
                : p.changements.isNotEmpty
                ? cTexteVert
                : cEncre,
          )
        : etat.messageDevoiement != null
        ? (etat.messageDevoiement!, cTexteVert)
        : (
            'Touchez « Proposer » pour chercher les changements de voie.',
            cEncreDouce,
          );
    // Solution partielle : chaque changement, puis ce qui reste.
    final details = p == null || perimee || p.restants == 0
        ? const <String>[]
        : [
            for (final l in p.lignes) '• $l',
            for (final r in p.problemesRestants) '• Reste : ${r.texte}',
          ];
    final applicable = p != null && !perimee && p.changements.isNotEmpty;
    return CarteCharte(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const _Titre(
              'Proposition',
              '(le moins de changements de voie, sans créer de convergence)',
            ),
            const SizedBox(height: 8),
            Text(
              texte,
              style: TextStyle(
                fontSize: 15,
                height: 1.35,
                fontWeight: FontWeight.w600,
                color: couleur,
              ),
            ),
            for (final d in details)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  d,
                  style: const TextStyle(fontSize: 13.5, height: 1.35),
                ),
              ),
            const SizedBox(height: 12),
            SizedBox(
              height: 46,
              child: FilledButton.icon(
                onPressed: applicable
                    ? () {
                        final message = etat.appliquerProposition();
                        if (message == null) return;
                        ScaffoldMessenger.of(context)
                          ..hideCurrentSnackBar()
                          ..showSnackBar(SnackBar(content: Text(message)));
                      }
                    : null,
                icon: const Icon(Icons.alt_route, size: 19),
                label: const Text('Appliquer'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 3. Un train à venir : heure réelle, voie, numéro, trajet, retard.
class _LigneTrain extends StatelessWidget {
  const _LigneTrain(this.u, {required this.probleme, required this.onTap});
  final UniteDeplacable u;
  final bool probleme;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final trajet = u.trajet;
    return CarteCharte(
      fond: probleme ? cFondRouge : Colors.white,
      bord: probleme ? cBordRouge : cBord,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        child: Row(
          children: [
            SizedBox(
              width: 58,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      clockText(u.debut),
                      style: texteSignal(
                        21,
                        couleur: u.figee ? cEncreDouce : cEncre,
                      ),
                    ),
                  ),
                  if (u.figee)
                    const Text(
                      'à quai',
                      style: TextStyle(fontSize: 12, color: cEncreDouce),
                    ),
                ],
              ),
            ),
            PanneauVoie(u.voie, taille: 36),
            if (u.voieModifiee)
              const Padding(
                padding: EdgeInsets.only(left: 4),
                child: Text(
                  '⇄',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: cTexteBleu,
                  ),
                ),
              ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    u.train,
                    style: texteSignal(
                      18,
                      couleur: probleme ? cTexteRouge : cBleuNuit,
                    ),
                  ),
                  if (trajet.isNotEmpty)
                    Text(
                      trajet,
                      style: const TextStyle(fontSize: 13, color: cEncreDouce),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            u.retard > 0
                ? Pastille('+${u.retard} min', couleur: cOrangeRetard)
                : const Text(
                    'à l\'heure',
                    style: TextStyle(fontSize: 12.5, color: cEncreDouce),
                  ),
          ],
        ),
      ),
    );
  }
}

/// Fiche d'un train : essayer une voie ou un retard, voir l'effet, appliquer.
/// [fait] reçoit le message à afficher (null si rien n'a changé).
class FicheDevoiement extends StatefulWidget {
  const FicheDevoiement({
    super.key,
    required this.etat,
    required this.uniteId,
    required this.fait,
  });
  final EtatAppli etat;
  final String uniteId;
  final void Function(String? message) fait;

  @override
  State<FicheDevoiement> createState() => _FicheDevoiementState();
}

class _FicheDevoiementState extends State<FicheDevoiement> {
  final _retard = TextEditingController();
  String? _choisie; // voie essayée (null : voie actuelle)

  EtatAppli get etat => widget.etat;

  UniteDeplacable? _unite(List<BarreReelle> barres) =>
      unitesDeplacables(barres)
          .where((u) => u.id == widget.uniteId)
          .firstOrNull;

  @override
  void initState() {
    super.initState();
    final u = _unite(etat.barres);
    final partie = u?.partieRetard;
    _retard.text =
        '${partie == null ? 0 : etat.saisies.retards[partie.cle] ?? 0}';
  }

  @override
  void dispose() {
    _retard.dispose();
    super.dispose();
  }

  /// Retard d'essai saisi, ou null s'il n'est pas un entier positif.
  int? get _minutes {
    final t = _retard.text.trim();
    final m = t.isEmpty ? 0 : int.tryParse(t);
    return m == null || m < 0 ? null : m;
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: etat,
      builder: (context, _) => _contenu(context),
    );
  }

  Widget _contenu(BuildContext context) {
    final u = _unite(etat.barres);
    if (u == null) {
      return const Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 24),
        child: Text('Ce train n\'est plus dans le programme.'),
      );
    }
    final partie = u.partieRetard;
    final minutes = _minutes;
    final essai = minutes == null
        ? etat.barres
        : etat.barresEssai(partie?.cle, minutes);
    final maintenant = _unite(essai) ?? u;
    final voie = _choisie ?? u.voie;
    final (effet, mauvais) = minutes == null
        ? ('Le retard doit être un nombre entier positif.', true)
        : _effet(essai, u, voie);
    final route = u.trajet;
    void choisir(String v) => setState(() => _choisie = v);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 22),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              PanneauVoie(u.voie, taille: 48),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Train ${u.train}',
                      style: texteSignal(
                        25,
                        couleur: cBleuNuit,
                      ).copyWith(height: 1.1),
                    ),
                    Text(
                      'voie ${u.voie} · prévue au programme : ${u.voieProgramme}',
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
          const SizedBox(height: 10),
          Text(
            '${clockText(maintenant.debut)} – ${clockText(maintenant.fin)} '
            '(heures réelles)${route.isEmpty ? '' : ' · $route'}',
            style: const TextStyle(fontSize: 14, color: cEncre),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Text(
                'Retard (minutes)',
                style: TextStyle(fontSize: 14.5, color: cEtiquette),
              ),
              SizedBox(
                width: 76,
                child: TextField(
                  controller: _retard,
                  enabled: partie != null,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  textAlign: TextAlign.center,
                  decoration: const InputDecoration(
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ),
              if (minutes != null)
                Text(
                  maintenant.retard > 0
                      ? 'retard retenu : +${maintenant.retard} min'
                      : 'retard retenu : aucun',
                  style: const TextStyle(fontSize: 13, color: cEncreDouce),
                ),
            ],
          ),
          const SizedBox(height: 16),
          const Text(
            'VOIE',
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
              for (final v in voiesChoisissables)
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(
                      left: v == voiesChoisissables.first ? 0 : 5,
                    ),
                    child: BoutonVoie(
                      v,
                      actuelle: v == voie,
                      onPressed: u.figee ? null : () => choisir(v),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: u.figee ? null : () => choisir(u.voieProgramme),
            icon: const Icon(Icons.undo),
            label: Text('Programme (voie ${u.voieProgramme})'),
          ),
          if (u.figee)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text(
                'Train à quai : voie non modifiable',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: cTexteOrange,
                ),
              ),
            ),
          const SizedBox(height: 14),
          Text(
            effet,
            style: TextStyle(
              fontSize: 14.5,
              height: 1.35,
              fontWeight: FontWeight.w600,
              color: mauvais ? cTexteRouge : cTexteVert,
            ),
          ),
          const SizedBox(height: 14),
          SizedBox(
            height: 48,
            child: FilledButton(
              onPressed: minutes == null
                  ? null
                  : () => widget.fait(
                      etat.appliquerDevoiement(u, voie, retard: minutes),
                    ),
              child: const Text('Appliquer'),
            ),
          ),
          const SizedBox(height: 12),
          const Text(
            'Rien n\'est changé avant « Appliquer ». La voie vaut pour '
            'l\'arrivée et le départ du train, et se retrouve dans les onglets '
            'Départs et Voies. Effacé au changement de jour.',
            style: TextStyle(fontSize: 13, height: 1.4, color: cEncreDouce),
          ),
        ],
      ),
    );
  }

  /// Ligne d'effet : voies occupées sur la voie actuelle, ou ce que le
  /// changement règle et crée ; vrai si quelque chose ne va pas.
  (String, bool) _effet(List<BarreReelle> essai, UniteDeplacable u, String v) {
    if (v == u.voie) {
      final cles = {for (final b in u.barres) b.cle};
      final n = problemesVoies(essai)
          .where(
            (p) =>
                cles.contains(p.plusTard.cle) || cles.contains(p.plusTot.cle),
          )
          .length;
      return (
        'Voie $v (actuelle) : ${n == 0
            ? 'aucune voie occupée'
            : n == 1
            ? '1 voie occupée'
            : '$n voies occupées'}',
        n > 0,
      );
    }
    final e = effetChangement(essai, u.id, v, etat.ecartMax);
    return (e.texte, e.nouveauxProblemes > 0 || e.nouvellesConvergences > 0);
  }
}
