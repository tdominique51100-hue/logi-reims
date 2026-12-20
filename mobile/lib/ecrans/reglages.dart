// Réglages et mode d'emploi.
import 'package:flutter/material.dart';

import '../etat.dart';
import '../logique/mises_a_jour.dart';
import '../logique/gare_en_direct.dart';
import '../version.dart';
import 'commun.dart';

class EcranReglages extends StatelessWidget {
  const EcranReglages({super.key, required this.etat});
  final EtatAppli etat;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          'Réglages et aide',
          style: texteSignal(
            20,
            couleur: Colors.white,
          ).copyWith(letterSpacing: 0.6),
        ),
      ),
      body: ListenableBuilder(
        listenable: etat,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.only(bottom: 30),
          children: [
            const _Titre('Alarmes'),
            SwitchListTile(
              title: const Text('Alarmes départs, convergences et voie V'),
              subtitle: const Text(
                '5 min avant chaque départ (retard compris), avant chaque arrivée en convergence et avant '
                'chaque arrivée prévue sur la voie V (itinéraire à ouvrir à la main). '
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
            const _Titre('Carto Tchoo'),
            SwitchListTile(
              title: const Text('Retards automatiques Carto Tchoo'),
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
              title: const Text('Ouvrir la gare sur Carto Tchoo'),
              onTap: () => ouvrirPage(context, urlGare(etat.uic)),
            ),
            const _Titre('Mises à jour'),
            SwitchListTile(
              title: const Text('Vérifier les mises à jour au démarrage'),
              subtitle: const Text(
                'Regarde sur GitHub si une version plus récente de Logi Reims est publiée.',
              ),
              value: etat.verifMajDemarrage,
              onChanged: etat.changerVerifMaj,
            ),
            ListTile(
              leading: const Icon(Icons.system_update_outlined),
              title: const Text('Rechercher une mise à jour'),
              subtitle: const Text('Version installée : $versionAppli'),
              onTap: () async {
                final message = await etat.verifierMiseAJour();
                if (context.mounted) {
                  ScaffoldMessenger.of(context)
                      .showSnackBar(SnackBar(content: Text(message)));
                }
              },
            ),
            if (etat.miseAJour != null)
              ListTile(
                leading: const Icon(Icons.download, color: cBleuQuai),
                title: Text(
                  'Télécharger la version ${etat.miseAJour!.version}',
                  style: const TextStyle(
                    color: cBleuQuai,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: Text(
                  etat.miseAJour!.notes.isEmpty
                      ? 'Ouvrez le fichier téléchargé : il s\'installe par-dessus l\'ancienne version.'
                      : etat.miseAJour!.notes,
                ),
                onTap: () =>
                    ouvrirPage(context, etat.miseAJour!.telechargement),
              ),
            ListTile(
              leading: const Icon(Icons.open_in_new),
              title: const Text('Voir toutes les versions publiées'),
              onTap: () => ouvrirPage(context, urlPagePublications),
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
        color: cBleuNuit,
        fontWeight: FontWeight.w600,
        fontSize: 12.5,
        letterSpacing: 0.9,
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
      'Les prochains départs, avec le retard retenu (le plus grand entre Carto Tchoo et votre saisie), avec sa cause quand Carto Tchoo la donne. '
          'Rouge : départ dans 5 min ou moins ; orange : dans 15 min ou moins. Appuyez sur un départ pour saisir '
          'un retard, changer la voie, annuler ou rétablir le train. Les saisies sont effacées au changement de jour.',
    ),
    (
      '3. Convergences',
      'Les paires arrivée / départ à examiner selon la matrice A–G, les sens pair/impair et les zones. '
          'Réglez l\'écart maximal avec − et +. L\'alerte sonne 5 min avant l\'arrivée prévue.',
    ),
    (
      '4. Voies',
      'Une ligne par voie (A à G, plus les autres voies du programme, ex. V), l\'heure de gauche à droite. Un train '
          'qui a une arrivée et un départ occupe sa voie de l\'une à l\'autre (barre bleue) : c\'est l\'occupation '
          'théorique du programme. Un train qui n\'a qu\'une arrivée ou qu\'un départ est marqué par un trait à son '
          'heure. Si le programme a les colonnes « Evo Voie » et « Réutilisation », le matériel est suivi : une arrivée SP '
          'et le départ EP du même matériel forment une seule barre (ex. « 839608 → 839256 ») ; une mise en place depuis '
          'un garage (« de GRIL », « de 27B »…) occupe la voie depuis l\'heure de la manœuvre (« de GRIL ▸ 839855 ») ; une '
          'arrivée qui part au garage occupe la voie jusqu\'à l\'heure écrite, sinon 10 minutes (estimation, contour en '
          'pointillés) ; la tête (T PASS) et la queue (Q SP) d\'un même train ne déclenchent pas d\'alerte entre elles ; '
          'le matériel et la colonne Divers sont rappelés dans la fiche. En rouge : deux trains sur la même '
          'voie en même temps. Touchez un train pour son détail ; loupes pour zoomer, « Maintenant » pour l\'heure actuelle. '
          'Depuis la fiche d\'un train, choisissez une autre voie (A à G) ou annulez le train : le changement vaut pour '
          'son arrivée et son départ (les deux lignes Excel d\'une barre « X → Y »), le train est redessiné sur sa nouvelle voie (repère ⇄) et les chevauchements sont '
          'recalculés. Un train annulé reste visible, barré en gris, et libère la voie. Ce sont les mêmes saisies que '
          'dans l\'onglet Départs (dans les deux sens), effacées au changement de jour.',
    ),
    (
      '5. Comparaison',
      'Chaque train du programme face au même train sur Carto Tchoo : heure, voie, terminus ou origine, '
          'retard et sa cause. Les trains passés (ou dont l\'arrivée est signalée) sont retirés.',
    ),
    (
      '6. Alarmes et acquittement',
      'Une alarme sonne (son d\'alarme répété) et s\'affiche en plein écran : rouge pour un départ, orange '
          'pour une convergence, bleu pour une arrivée sur la voie V (itinéraire à ouvrir à la main, 5 minutes '
          'avant l\'arrivée prévue, voie saisie à la main comprise). Appuyez sur ACQUITTER, '
          'dans l\'appli ou directement sur la notification, téléphone verrouillé. Faites un essai depuis cet écran.',
    ),
    (
      '7. Pour des alarmes fiables',
      'Laissez les notifications autorisées. Dans les paramètres Android de l\'appli, mettez la batterie sur '
          '« Non restreinte » (ou désactivez l\'optimisation de la batterie) : sinon certains téléphones retardent '
          'les alarmes. Le son d\'alarme passe même en mode silencieux, sauf si « Ne pas déranger » bloque les alarmes. '
          'Hors appli, les retards ne sont plus relevés : les alarmes gardent les derniers retards connus.',
    ),
    (
      '8. Limites',
      'Carto Tchoo est une source publique indicative ; elle ne signale pas les trains supprimés. L\'analyse des '
          'convergences repose sur le planning Excel : elle ne lit ni les itinéraires ni le PAI et ne remplace pas '
          'les consignes de sécurité.',
    ),
    (
      '9. Mises à jour',
      'Au démarrage, l\'appli regarde si une version plus récente est publiée : un bandeau bleu propose alors de la '
          'télécharger. Ouvrez le fichier téléchargé (Android peut demander d\'autoriser votre navigateur à installer '
          'des applis) : il s\'installe par-dessus l\'ancienne version, programme et réglages conservés. '
          '« Rechercher une mise à jour » ci-dessus pour vérifier à tout moment.',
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
                fontWeight: FontWeight.w600,
                fontSize: 15.5,
                color: cBleuNuit,
              ),
            ),
            const SizedBox(height: 4),
            Text(texte, style: const TextStyle(height: 1.45, color: cEncre)),
          ],
        ],
      ),
    );
  }
}
