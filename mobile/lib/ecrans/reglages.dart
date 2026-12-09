// Réglages et mode d'emploi.
import 'package:flutter/material.dart';

import '../etat.dart';
import '../logique/traintracker.dart';
import 'commun.dart';

class EcranReglages extends StatelessWidget {
  const EcranReglages({super.key, required this.etat});
  final EtatAppli etat;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Réglages et aide'),
        backgroundColor: cMarine,
        foregroundColor: Colors.white,
      ),
      body: ListenableBuilder(
        listenable: etat,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.only(bottom: 30),
          children: [
            const _Titre('Alarmes'),
            SwitchListTile(
              title: const Text('Alarmes départs et convergences'),
              subtitle: const Text(
                '5 min avant chaque départ (retard compris) et avant chaque arrivée en convergence. '
                'Elles sonnent même appli fermée, jusqu\'à l\'appui sur ACQUITTER.',
              ),
              value: etat.alarmesActives,
              onChanged: etat.changerAlarmes,
            ),
            ListTile(
              leading: const Icon(Icons.notifications_active_outlined),
              title: const Text('Essai d\'alarme'),
              subtitle: Text(
                etat.alarmes.disponible
                    ? 'Fait sonner une alarme tout de suite pour vérifier le son et le bouton ACQUITTER.'
                    : 'Disponible uniquement sur le téléphone Android.',
              ),
              enabled: etat.alarmes.disponible,
              onTap: etat.testerAlarme,
            ),
            if (etat.alarmes.disponible && !etat.alarmes.heureExacte)
              const LigneEtat(
                'Android n\'autorise pas les alarmes à la minute exacte pour cette appli : elles peuvent sonner '
                'avec quelques minutes de décalage. Autorisez « Alarmes et rappels » pour Logi Reims dans les '
                'paramètres du téléphone.',
                erreur: true,
              ),
            const _Titre('TrainTracker24'),
            SwitchListTile(
              title: const Text('Retards automatiques TrainTracker24'),
              subtitle: const Text(
                'Relevé toutes les 60 s quand l\'appli est ouverte ; retards appliqués aux départs.',
              ),
              value: etat.retardsAuto,
              onChanged: etat.changerRetardsAuto,
            ),
            ListTile(
              leading: const Icon(Icons.place_outlined),
              title: const Text('Gare surveillée (code UIC)'),
              subtitle: Text(
                '${etat.uic}${etat.uic == uicReims ? ' · Reims' : ''}',
              ),
              onTap: () => _modifierUic(context),
            ),
            ListTile(
              leading: const Icon(Icons.open_in_new),
              title: const Text('Ouvrir la gare sur TrainTracker24'),
              onTap: () => ouvrirPage(context, urlGare(etat.uic)),
            ),
            const _Titre('Mode d\'emploi'),
            const _Aide(),
          ],
        ),
      ),
    );
  }

  Future<void> _modifierUic(BuildContext context) async {
    final champ = TextEditingController(text: etat.uic);
    final valeur = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Code UIC de la gare'),
        content: TextField(
          controller: champ,
          keyboardType: TextInputType.number,
          maxLength: 8,
          decoration: const InputDecoration(
            helperText: 'Reims = 87171009 (8 chiffres)',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, champ.text.trim()),
            child: const Text('Enregistrer'),
          ),
        ],
      ),
    );
    if (valeur != null) etat.changerUic(valeur);
  }
}

class _Titre extends StatelessWidget {
  const _Titre(this.texte);
  final String texte;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
    child: Text(
      texte.toUpperCase(),
      style: const TextStyle(
        color: cBleu,
        fontWeight: FontWeight.w800,
        fontSize: 12.5,
        letterSpacing: 0.8,
      ),
    ),
  );
}

class _Aide extends StatelessWidget {
  const _Aide();

  static const _sections = [
    (
      '1. Charger le programme',
      'Enregistrez le classeur Excel du jour sur le téléphone (pièce jointe d\'un mail, Téléchargements, Drive…), '
          'puis appuyez sur l\'icône de chargement en haut. Le programme reste en mémoire : inutile de le recharger '
          'en rouvrant l\'appli. Seule la journée du programme est surveillée.',
    ),
    (
      '2. Départs',
      'Les prochains départs, avec le retard retenu (le plus grand entre TrainTracker24 et votre saisie). '
          'Rouge : départ dans 5 min ou moins ; orange : dans 15 min ou moins. Appuyez sur un départ pour saisir '
          'un retard, changer la voie, annuler ou rétablir le train. Les saisies sont effacées au changement de jour.',
    ),
    (
      '3. Convergences',
      'Les paires arrivée / départ à examiner selon la matrice A–G, les sens pair/impair et les zones. '
          'Réglez l\'écart maximal avec − et +. L\'alerte sonne 5 min avant l\'arrivée prévue.',
    ),
    (
      '4. Comparaison',
      'Chaque train du programme face au même train sur TrainTracker24 : heure, voie, terminus ou origine, '
          'retard, suppression. Les trains passés sont retirés. Appuyez sur un train pour ouvrir sa page.',
    ),
    (
      '5. Alarmes et acquittement',
      'Une alarme sonne (son d\'alarme répété) et s\'affiche en plein écran rouge. Appuyez sur ACQUITTER, '
          'dans l\'appli ou directement sur la notification, téléphone verrouillé. Faites un essai depuis cet écran.',
    ),
    (
      '6. Pour des alarmes fiables',
      'Laissez les notifications autorisées. Dans les paramètres Android de l\'appli, mettez la batterie sur '
          '« Non restreinte » (ou désactivez l\'optimisation de la batterie) : sinon certains téléphones retardent '
          'les alarmes. Le son d\'alarme passe même en mode silencieux, sauf si « Ne pas déranger » bloque les alarmes. '
          'Hors appli, les retards ne sont plus relevés : les alarmes gardent les derniers retards connus.',
    ),
    (
      '7. Limites',
      'TrainTracker24 est une source publique indicative et ne donne pas la cause des retards. L\'analyse des '
          'convergences repose sur le planning Excel : elle ne lit ni les itinéraires ni le PAI et ne remplace pas '
          'les consignes de sécurité.',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (titre, texte) in _sections) ...[
            const SizedBox(height: 10),
            Text(
              titre,
              style: const TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 15.5,
              ),
            ),
            const SizedBox(height: 4),
            Text(texte, style: const TextStyle(height: 1.4)),
          ],
        ],
      ),
    );
  }
}
