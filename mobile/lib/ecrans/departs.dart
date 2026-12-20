// Écran « Départs » : prochains départs du programme, retards, voie,
// saisies manuelles (appui sur un départ).
import 'package:flutter/material.dart';

import '../etat.dart';
import '../logique/departs.dart';
import '../logique/gare_en_direct.dart';
import 'commun.dart';

class EcranDeparts extends StatelessWidget {
  const EcranDeparts({super.key, required this.etat, required this.charger});
  final EtatAppli etat;
  final VoidCallback charger;

  @override
  Widget build(BuildContext context) {
    if (etat.programme == null) {
      return MessageVide(
        icone: Icons.upload_file,
        titre: 'Aucun programme chargé',
        texte:
            'Récupérez le programme Excel du jour sur le téléphone (pièce jointe, '
            'Téléchargements, Drive…), puis chargez-le ici.',
        action: FilledButton.icon(
          onPressed: charger,
          icon: const Icon(Icons.upload_file),
          label: const Text('Charger le programme'),
        ),
      );
    }
    final p = etat.programme!;
    final departs = etat.departs;
    final retards = departs.where((d) => d.retard > 0).toList();
    final maxRetard = retards.isEmpty
        ? 0
        : retards.map((d) => d.retard).reduce((a, b) => a > b ? a : b);
    final ecarts =
        etat.comparaison?.lignes
            .where(
              (l) =>
                  l.niveau == Niveau.avertissement || l.niveau == Niveau.alerte,
            )
            .length ??
        0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final z in zones)
                _PuceZone(
                  z == zones.first ? 'Toutes' : z,
                  choisie: etat.zone == z,
                  onTap: () => etat.changerZone(z),
                ),
            ],
          ),
        ),
        Container(
          margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          decoration: BoxDecoration(
            color: Colors.white,
            border: Border.all(color: cBord),
            borderRadius: BorderRadius.circular(10),
          ),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Compteur(
                  '${departs.where((d) => d.etat != EtatDepart.annule).length}',
                  'départs',
                  cEncre,
                  premier: true,
                ),
                _Compteur('${retards.length}', 'en retard', cRougeAlerte),
                _Compteur(
                  maxRetard > 0 ? '+$maxRetard' : '—',
                  'retard max',
                  cOrangeRetard,
                ),
                _Compteur('$ecarts', 'écarts', cEncre),
              ],
            ),
          ),
        ),
        LigneEtat(
          !etat.programmeDuJour
              ? 'Programme du ${_date(p.date!)} : seule la journée du ${_date(etat.horloge())} est surveillée.'
              : '${etat.nomFichier} · ${departs.length} départ(s) à venir · actualisation toutes les 10 s'
                    '${etat.noteSaisies != null ? ' · ${etat.noteSaisies}' : ''}',
        ),
        Expanded(
          child: departs.isEmpty
              ? MessageVide(
                  icone: Icons.train_outlined,
                  titre: etat.programmeDuJour
                      ? 'Plus de départ à venir'
                      : 'Programme d\'un autre jour',
                  texte: etat.programmeDuJour
                      ? 'Tous les départs de cette zone sont passés.'
                      : 'Chargez le programme du ${_date(etat.horloge())}.',
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 2, 16, 90),
                  itemCount: departs.length,
                  itemBuilder: (context, i) => _CarteDepart(
                    depart: departs[i],
                    onTap: () => _modifier(context, departs[i]),
                  ),
                ),
        ),
      ],
    );
  }

  Future<void> _modifier(BuildContext context, LigneDepart d) async {
    final retard = TextEditingController(
      text: '${etat.saisies.retards[d.cle] ?? ''}',
    );
    var voie = etat.saisies.voies[d.cle] ?? '';
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            0,
            20,
            20 + MediaQuery.of(context).viewInsets.bottom,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Train ${d.train} · ${d.terminus}',
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                ),
              ),
              Text(
                'Prévu à ${hm(d.prevu)} · voie ${d.voie}',
                style: const TextStyle(color: cGris),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: retard,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Retard manuel (minutes)',
                  helperText: 'Le plus grand retard connu est retenu. Vide ou 0 : aucun.',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 14),
              const Text(
                'Voie modifiée',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  ChoiceChip(
                    label: const Text('Programme'),
                    selected: voie.isEmpty,
                    onSelected: (_) => setState(() => voie = ''),
                  ),
                  for (final v in 'ABCDEFG'.split(''))
                    ChoiceChip(
                      label: Text(v),
                      selected: voie == v,
                      onSelected: (_) => setState(() => voie = v),
                    ),
                ],
              ),
              const SizedBox(height: 18),
              FilledButton(
                onPressed: () {
                  etat.modifierDepart(
                    d.cle,
                    retard: int.tryParse(retard.text.trim()) ?? 0,
                    voie: voie,
                  );
                  Navigator.pop(context);
                },
                child: const Text('Enregistrer'),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () {
                  etat.basculerAnnulation(d.cle);
                  Navigator.pop(context);
                },
                icon: Icon(
                  d.etat == EtatDepart.annule ? Icons.undo : Icons.block,
                ),
                label: Text(
                  d.etat == EtatDepart.annule
                      ? 'Rétablir le train'
                      : 'Annuler le train',
                ),
              ),
              TextButton.icon(
                onPressed: () => ouvrirPage(context, urlGare(etat.uic)),
                icon: const Icon(Icons.open_in_new),
                label: const Text('Voir la gare sur Carto Tchoo'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

String _date(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

/// Puce de zone : bleu nuit quand elle est choisie, blanche sinon.
class _PuceZone extends StatelessWidget {
  const _PuceZone(this.texte, {required this.choisie, required this.onTap});
  final String texte;
  final bool choisie;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ChoiceChip(
      label: Text(texte),
      selected: choisie,
      onSelected: (_) => onTap(),
      showCheckmark: false,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      backgroundColor: Colors.white,
      selectedColor: cBleuNuit,
      side: BorderSide(color: choisie ? cBleuNuit : cBordChamp),
      shape: const StadiumBorder(),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      labelStyle: TextStyle(
        fontSize: 14,
        color: choisie ? Colors.white : cEncre,
        fontWeight: choisie ? FontWeight.w600 : FontWeight.w500,
      ),
    );
  }
}

/// Une case de la bande des compteurs : chiffre en haut, libellé dessous.
class _Compteur extends StatelessWidget {
  const _Compteur(
    this.valeur,
    this.libelle,
    this.couleur, {
    this.premier = false,
  });
  final String valeur;
  final String libelle;
  final Color couleur;
  final bool premier;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        decoration: premier
            ? null
            : const BoxDecoration(
                border: Border(left: BorderSide(color: cFiletDoux)),
              ),
        padding: const EdgeInsets.fromLTRB(10, 8, 5, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(valeur, style: texteSignal(22, couleur: couleur)),
            // Libellé réduit au besoin pour tenir sur un petit écran.
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                libelle.toUpperCase(),
                maxLines: 1,
                style: const TextStyle(
                  fontSize: 10.5,
                  color: cEncreDouce,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.4,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Couleurs d'une carte de départ selon son état (maquette validée).
typedef _Teintes = ({
  Color fond,
  Color bord,
  Color heure,
  Color texte,
  Color puce,
  Color textePuce,
  Color voie,
});

_Teintes _teintes(LigneDepart d) => switch (d.etat) {
  EtatDepart.urgent => (
    fond: cFondRouge,
    bord: cBordRouge,
    heure: cTexteRouge,
    texte: cEncre,
    puce: cRougeAlerte,
    textePuce: Colors.white,
    voie: cBleuNuit,
  ),
  EtatDepart.approche => (
    fond: cLigneOrange,
    bord: cBordOrange,
    heure: cHeureOrange,
    texte: cEncre,
    puce: cFondOrange,
    textePuce: cTexteOrange,
    voie: cBleuNuit,
  ),
  EtatDepart.annule => (
    fond: cFondAnnule,
    bord: cBord,
    heure: cTexteAnnule,
    texte: cTexteAnnule,
    puce: cGrisAnnule,
    textePuce: cEtiquette,
    voie: cVoieAnnulee,
  ),
  EtatDepart.retard || EtatDepart.normal => (
    fond: Colors.white,
    bord: cBord,
    heure: d.retard > 0 ? cHeureOrange : cEncre,
    texte: cEncre,
    puce: cFondPuce,
    textePuce: cTextePuce,
    voie: cBleuNuit,
  ),
};

/// Carte d'un départ : heure (et heure prévue barrée si retard), terminus,
/// numéro, pastilles d'état et de retard, panneau de voie à droite.
class _CarteDepart extends StatelessWidget {
  const _CarteDepart({required this.depart, required this.onTap});
  final LigneDepart depart;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final d = depart;
    final annule = d.etat == EtatDepart.annule;
    final c = _teintes(d);
    final barre = annule ? TextDecoration.lineThrough : null;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Material(
        color: c.fond,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(color: c.bord),
        ),
        child: InkWell(
          customBorder: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            child: Row(
              children: [
                SizedBox(
                  width: 62,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        hm(d.estime),
                        style: texteSignal(
                          25,
                          couleur: c.heure,
                        ).copyWith(height: 1.12, decoration: barre),
                      ),
                      if (d.retard > 0)
                        Text(
                          hm(d.prevu),
                          style: texteSignal(
                            13.5,
                            couleur: cEncreDouce,
                            graisse: FontWeight.w500,
                          ).copyWith(decoration: TextDecoration.lineThrough),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        d.terminus,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: c.texte,
                          decoration: barre,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text.rich(
                        TextSpan(
                          text: 'Train ',
                          children: [
                            TextSpan(
                              text: d.train,
                              style: const TextStyle(
                                fontFamily: policeSignal,
                                fontFeatures: chiffres,
                              ),
                            ),
                          ],
                        ),
                        style: const TextStyle(
                          fontSize: 13,
                          color: cEncreDouce,
                        ),
                      ),
                      const SizedBox(height: 5),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          _PuceEtat(
                            annule
                                ? 'Annulé'
                                : 'Départ dans ${d.minutesRestantes} min',
                            fond: c.puce,
                            encre: c.textePuce,
                          ),
                          if (d.retard > 0)
                            _PuceEtat(
                              '+${d.retard} min · ${d.origineRetard}',
                              fond: cFondOrange,
                              encre: cTexteOrange,
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                PanneauVoie(d.voie, fond: c.voie),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Pastille arrondie d'état ou de retard (22 px de haut).
class _PuceEtat extends StatelessWidget {
  const _PuceEtat(this.libelle, {required this.fond, required this.encre});
  final String libelle;
  final Color fond;
  final Color encre;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
      decoration: BoxDecoration(
        color: fond,
        borderRadius: BorderRadius.circular(11),
      ),
      child: Text(
        libelle,
        style: TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
          color: encre,
        ),
      ),
    );
  }
}
