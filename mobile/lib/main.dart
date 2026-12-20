// Logi Reims pour Android : départs en direct, convergences, comparaison
// avec Carto Tchoo et alarmes à acquitter.
import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'ecrans/commun.dart';
import 'ecrans/comparaison.dart';
import 'ecrans/convergences.dart';
import 'ecrans/departs.dart';
import 'ecrans/reglages.dart';
import 'ecrans/voies.dart';
import 'etat.dart';
import 'logique/gare_en_direct.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // La police Barlow est sous licence libre OFL : on l'affiche dans
  // « Licences » (Réglages), comme le demande la licence.
  LicenseRegistry.addLicense(() async* {
    final texte = await rootBundle.loadString('assets/polices/OFL.txt');
    yield LicenseEntryWithLineBreaks(['Barlow'], texte);
  });
  final etat = EtatAppli();
  runApp(AppliLogiReims(etat: etat));
  etat.demarrer();
}

class AppliLogiReims extends StatelessWidget {
  const AppliLogiReims({super.key, required this.etat});
  final EtatAppli etat;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Logi Reims',
      debugShowCheckedModeBanner: false,
      theme: themeLogiReims(),
      home: Accueil(etat: etat),
    );
  }
}

class Accueil extends StatefulWidget {
  const Accueil({super.key, required this.etat});
  final EtatAppli etat;

  @override
  State<Accueil> createState() => _AccueilState();
}

class _AccueilState extends State<Accueil> with WidgetsBindingObserver {
  int _onglet = 0;
  late final Timer _horloge;

  EtatAppli get etat => widget.etat;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _horloge = Timer.periodic(
      const Duration(seconds: 1),
      (_) => setState(() {}),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _horloge.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) etat.auRetour();
  }

  Future<void> _charger() async {
    final fichier = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: const ['xlsx'],
    );
    if (fichier == null) return;
    final erreur = etat.chargerProgramme(
      await fichier.readAsBytes(),
      fichier.name,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(erreur ?? 'Programme chargé : ${fichier.name}'),
        backgroundColor: erreur != null ? cRouge : null,
      ),
    );
  }

  /// Choix proposé en quittant l'appli : garder les alarmes ou finir le service.
  Future<void> _quitter() async {
    final choix = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Quitter Logi Reims'),
        content: Text(
          etat.enService
              ? 'Garder actif : les alarmes continuent de sonner, appli fermée.\n\n'
                    'Fin de service : toutes les alarmes sont coupées jusqu\'à '
                    'votre retour (« Reprendre le service »).'
              : 'Le service est terminé : aucune alarme ne sonnera.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Annuler'),
          ),
          if (etat.enService)
            TextButton(
              onPressed: () => Navigator.pop(context, 'actif'),
              child: const Text('Garder actif'),
            ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: cRouge),
            onPressed: () => Navigator.pop(context, 'fin'),
            child: Text(etat.enService ? 'Fin de service' : 'Quitter'),
          ),
        ],
      ),
    );
    if (choix == null) return;
    if (choix == 'fin' && etat.enService) await etat.finDeService();
    await SystemNavigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (aQuitte, _) {
        if (!aQuitte) _quitter();
      },
      child: _contenu(context),
    );
  }

  Widget _contenu(BuildContext context) {
    return ListenableBuilder(
      listenable: etat,
      builder: (context, _) {
        final maintenant = etat.horloge();
        final ecarts =
            etat.comparaison?.lignes
                .where(
                  (l) =>
                      l.niveau == Niveau.avertissement ||
                      l.niveau == Niveau.alerte,
                )
                .length ??
            0;
        return Stack(
          children: [
            Scaffold(
              appBar: AppBar(
                backgroundColor: cMarine,
                foregroundColor: Colors.white,
                titleSpacing: 16,
                title: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'LOGI REIMS',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1,
                      ),
                    ),
                    Text(
                      '${hm(maintenant)}:${maintenant.second.toString().padLeft(2, '0')}',
                      style: const TextStyle(
                        fontSize: 13,
                        color: Colors.white70,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
                actions: [
                  IconButton(
                    tooltip: 'Charger le programme Excel',
                    onPressed: _charger,
                    icon: const Icon(Icons.upload_file),
                  ),
                  IconButton(
                    tooltip: 'Actualiser Carto Tchoo',
                    onPressed: etat.actualiserSource,
                    icon: const Icon(Icons.refresh),
                  ),
                  IconButton(
                    tooltip: 'Réglages et aide',
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) => EcranReglages(etat: etat),
                      ),
                    ),
                    icon: const Icon(Icons.settings),
                  ),
                  IconButton(
                    tooltip: 'Quitter (garder actif ou fin de service)',
                    onPressed: _quitter,
                    icon: const Icon(Icons.power_settings_new),
                  ),
                ],
                bottom: PreferredSize(
                  preferredSize: const Size.fromHeight(38),
                  child: Container(
                    color: cMarine2,
                    height: 38,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Row(
                      children: [
                        Flexible(
                          flex: 3,
                          child: _Voyant(
                            nomSource,
                            !etat.retardsAuto
                                ? 'désactivé'
                                : etat.sourceEnErreur
                                ? 'inaccessible'
                                : etat.derniereActualisation == null
                                ? 'en attente'
                                : '${hm(etat.derniereActualisation!)} · ${etat.tableau?.retards.length ?? 0} retard(s)',
                            !etat.retardsAuto ||
                                    etat.derniereActualisation == null &&
                                        !etat.sourceEnErreur
                                ? Colors.grey
                                : etat.sourceEnErreur
                                ? Colors.redAccent
                                : (etat.tableau?.retards.isNotEmpty ?? false)
                                ? Colors.amber
                                : Colors.greenAccent,
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          flex: 2,
                          child: _Voyant(
                            'Programme',
                            etat.nomFichier ?? 'aucun',
                            etat.programme == null
                                ? Colors.grey
                                : etat.programmeDuJour
                                ? Colors.greenAccent
                                : Colors.amber,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              body: Column(
                children: [
                  if (etat.miseAJour != null && !etat.miseAJourMasquee)
                    BandeauMiseAJour(etat: etat),
                  if (!etat.enService) BandeauHorsService(etat: etat),
                  Expanded(
                    child: IndexedStack(
                      index: _onglet,
                      children: [
                        EcranDeparts(etat: etat, charger: _charger),
                        EcranConvergences(etat: etat),
                        EcranVoies(etat: etat),
                        EcranComparaison(etat: etat),
                      ],
                    ),
                  ),
                ],
              ),
              bottomNavigationBar: NavigationBar(
                selectedIndex: _onglet,
                onDestinationSelected: (i) => setState(() => _onglet = i),
                destinations: [
                  NavigationDestination(
                    icon: Badge(
                      isLabelVisible: etat.departs.isNotEmpty,
                      label: Text('${etat.departs.length}'),
                      child: const Icon(Icons.train),
                    ),
                    label: 'Départs',
                  ),
                  NavigationDestination(
                    icon: Badge(
                      isLabelVisible: etat.convergences.isNotEmpty,
                      label: Text('${etat.convergences.length}'),
                      child: const Icon(Icons.compare_arrows),
                    ),
                    label: 'Convergences',
                  ),
                  NavigationDestination(
                    icon: Badge(
                      isLabelVisible: etat.occupations.any((o) => o.conflit),
                      backgroundColor: cRouge,
                      label: Text(
                        '${etat.occupations.where((o) => o.conflit).length}',
                      ),
                      child: const Icon(Icons.view_timeline_outlined),
                    ),
                    label: 'Voies',
                  ),
                  NavigationDestination(
                    icon: Badge(
                      isLabelVisible: ecarts > 0,
                      label: Text('$ecarts'),
                      child: const Icon(Icons.fact_check_outlined),
                    ),
                    label: 'Comparaison',
                  ),
                ],
              ),
            ),
            if (etat.alarmesEnCours.isNotEmpty) BandeauAlarme(etat: etat),
          ],
        );
      },
    );
  }
}

class _Voyant extends StatelessWidget {
  const _Voyant(this.nom, this.texte, this.couleur);
  final String nom;
  final String texte;
  final Color couleur;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.circle, size: 10, color: couleur),
        const SizedBox(width: 6),
        Text(
          nom,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w700,
            fontSize: 12.5,
          ),
        ),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            texte,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white70, fontSize: 12),
          ),
        ),
      ],
    );
  }
}

/// Bandeau affiché quand une version plus récente est publiée sur GitHub.
class BandeauMiseAJour extends StatelessWidget {
  const BandeauMiseAJour({super.key, required this.etat});
  final EtatAppli etat;

  @override
  Widget build(BuildContext context) {
    final maj = etat.miseAJour!;
    return Material(
      color: const Color(0xFF1D4ED8),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
        child: Row(
          children: [
            const Icon(Icons.system_update, color: Colors.white),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Version ${maj.version} disponible',
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            TextButton(
              style: TextButton.styleFrom(foregroundColor: Colors.white70),
              onPressed: etat.masquerMiseAJour,
              child: const Text('Plus tard'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Colors.white,
                foregroundColor: const Color(0xFF1D4ED8),
                padding: const EdgeInsets.symmetric(horizontal: 14),
              ),
              onPressed: () => ouvrirPage(context, maj.telechargement),
              child: const Text('Télécharger'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Bandeau affiché après « Fin de service » : alarmes coupées.
class BandeauHorsService extends StatelessWidget {
  const BandeauHorsService({super.key, required this.etat});
  final EtatAppli etat;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFF475569),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 8, 10, 8),
        child: Row(
          children: [
            const Icon(Icons.notifications_off, color: Colors.white),
            const SizedBox(width: 10),
            const Expanded(
              child: Text(
                'Hors service : aucune alarme ne sonnera',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Colors.white,
                foregroundColor: const Color(0xFF1E293B),
                padding: const EdgeInsets.symmetric(horizontal: 14),
              ),
              onPressed: etat.reprendreService,
              child: const Text(
                'Reprendre\nle service',
                textAlign: TextAlign.center,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Plein écran pendant une alarme (rouge ; orange pour les convergences,
/// bleu pour la voie V), avec le bouton ACQUITTER.
class BandeauAlarme extends StatelessWidget {
  const BandeauAlarme({super.key, required this.etat});
  final EtatAppli etat;

  @override
  Widget build(BuildContext context) {
    final alarmes = etat.alarmesEnCours;
    bool toutes(String debut) =>
        alarmes.every((a) => a.titre.startsWith(debut));
    final fond = toutes('CONVERGENCE')
        ? const Color(0xFFB45309)
        : toutes('ITINÉRAIRE MANUEL')
        ? const Color(0xFF2952A3)
        : const Color(0xFFA61B22);
    return Positioned.fill(
      child: Material(
        color: fond,
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 12),
                const Icon(
                  Icons.warning_amber_rounded,
                  color: Colors.white,
                  size: 54,
                ),
                const SizedBox(height: 8),
                Text(
                  alarmes.length == 1
                      ? alarmes.first.titre
                      : '${alarmes.length} ALARMES À ACQUITTER',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 24,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 16),
                Expanded(
                  child: ListView.separated(
                    itemCount: alarmes.length,
                    separatorBuilder: (_, _) =>
                        const Divider(color: Colors.white38, height: 28),
                    itemBuilder: (_, i) => Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (alarmes.length > 1)
                          Text(
                            alarmes[i].titre,
                            style: const TextStyle(
                              color: Colors.white70,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        Text(
                          alarmes[i].texte,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 19,
                            fontWeight: FontWeight.w600,
                            height: 1.35,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  height: 76,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: fond,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    onPressed: etat.acquitterTout,
                    child: const Text(
                      'ACQUITTER',
                      style: TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 2,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
