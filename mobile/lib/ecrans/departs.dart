// Écran « Départs » : prochains départs du programme, retards, voie,
// saisies manuelles (appui sur un départ).
import 'package:flutter/material.dart';

import '../etat.dart';
import '../logique/departs.dart';
import '../logique/traintracker.dart';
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
          child: SegmentedButton<String>(
            segments: [
              for (final z in zones)
                ButtonSegment(
                  value: z,
                  label: Text(z == zones.first ? 'Toutes' : z),
                ),
            ],
            selected: {etat.zone},
            onSelectionChanged: (s) => etat.changerZone(s.first),
            showSelectedIcon: false,
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
          child: Row(
            children: [
              _Compteur(
                '${departs.where((d) => d.etat != EtatDepart.annule).length}',
                'départs',
                cVert,
              ),
              _Compteur('${retards.length}', 'en retard', cRouge),
              _Compteur(
                maxRetard > 0 ? '+$maxRetard' : '—',
                'retard max',
                cOrange,
              ),
            ],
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
                  padding: const EdgeInsets.fromLTRB(10, 0, 10, 90),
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
                onPressed: () => ouvrirPage(context, urlTrain(d.train)),
                icon: const Icon(Icons.open_in_new),
                label: const Text('Voir le train sur TrainTracker24'),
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

class _Compteur extends StatelessWidget {
  const _Compteur(this.valeur, this.libelle, this.couleur);
  final String valeur;
  final String libelle;
  final Color couleur;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Card(
        margin: const EdgeInsets.symmetric(horizontal: 3),
        child: Container(
          decoration: BoxDecoration(
            border: Border(left: BorderSide(color: couleur, width: 4)),
          ),
          padding: const EdgeInsets.fromLTRB(10, 8, 6, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                valeur,
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                ),
              ),
              Text(
                libelle.toUpperCase(),
                style: const TextStyle(
                  fontSize: 10.5,
                  color: cGris,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CarteDepart extends StatelessWidget {
  const _CarteDepart({required this.depart, required this.onTap});
  final LigneDepart depart;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final d = depart;
    final annule = d.etat == EtatDepart.annule;
    final (fond, accent) = switch (d.etat) {
      EtatDepart.urgent => (const Color(0xFFFEE2E2), cRouge),
      EtatDepart.approche => (const Color(0xFFFFEDD5), cOrange),
      EtatDepart.retard => (const Color(0xFFFFFBEB), cOrange),
      EtatDepart.annule => (const Color(0xFFF1F5F9), cGris),
      EtatDepart.normal => (Colors.white, cTexte),
    };
    final barre = annule ? TextDecoration.lineThrough : null;
    return Card(
      color: fond,
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 12, 10),
          child: Row(
            children: [
              SizedBox(
                width: 64,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      hm(d.estime),
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        color: accent,
                        decoration: barre,
                      ),
                    ),
                    if (d.retard > 0)
                      Text(
                        hm(d.prevu),
                        style: const TextStyle(
                          color: cGris,
                          decoration: TextDecoration.lineThrough,
                          fontSize: 13,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      d.terminus,
                      style: TextStyle(
                        fontSize: 16.5,
                        fontWeight: FontWeight.w700,
                        decoration: barre,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Train ${d.train}',
                      style: const TextStyle(color: cGris),
                    ),
                    const SizedBox(height: 5),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        Pastille(
                          annule
                              ? 'ANNULÉ'
                              : 'Départ dans ${d.minutesRestantes} min',
                          couleur: accent,
                        ),
                        if (d.retard > 0)
                          Pastille(
                            '+${d.retard} min · ${d.origineRetard}',
                            couleur: cRouge,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              Pastille(
                d.voie,
                couleur: annule ? cGris : cMarine,
                plein: true,
                grand: true,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
