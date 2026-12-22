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
import 'ecrans/devoiement.dart';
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
              body: Column(
                children: [
                  EnTete(
                    maintenant: maintenant,
                    boutons: [
                      IconButton(
                        tooltip: 'Charger le programme Excel',
                        onPressed: _charger,
                        icon: const Icon(Icons.upload_file_outlined),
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
                        icon: const Icon(Icons.tune),
                      ),
                      IconButton(
                        tooltip: 'Quitter (garder actif ou fin de service)',
                        onPressed: _quitter,
                        icon: const Icon(Icons.power_settings_new),
                      ),
                    ],
                    voyants: [
                      _Voyant(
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
                            ? cSourceAttente
                            : etat.sourceEnErreur
                            ? cSourceEnPanne
                            : (etat.tableau?.retards.isNotEmpty ?? false)
                            ? cSourcePartielle
                            : cVertSource,
                      ),
                      const SizedBox(height: 3),
                      _Voyant(
                        'Programme',
                        etat.nomFichier ?? 'aucun',
                        etat.programme == null
                            ? cSourceAttente
                            : etat.programmeDuJour
                            ? cVertSource
                            : cSourcePartielle,
                      ),
                    ],
                  ),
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
                        EcranDevoiement(etat: etat),
                        EcranComparaison(etat: etat),
                      ],
                    ),
                  ),
                ],
              ),
              bottomNavigationBar: DecoratedBox(
                decoration: const BoxDecoration(
                  border: Border(top: BorderSide(color: cBord)),
                ),
                child: NavigationBar(
                  selectedIndex: _onglet,
                  onDestinationSelected: (i) => setState(() => _onglet = i),
                  destinations: [
                    NavigationDestination(
                      icon: _Pastille(
                        etat.departs.length,
                        const Icon(Icons.train_outlined),
                      ),
                      label: 'Départs',
                    ),
                    NavigationDestination(
                      icon: _Pastille(
                        etat.convergences.length,
                        const Icon(Icons.swap_horiz),
                      ),
                      label: 'Convergences',
                    ),
                    NavigationDestination(
                      icon: _Pastille(
                        etat.occupations.where((o) => o.conflit).length,
                        const Icon(Icons.view_timeline_outlined),
                      ),
                      label: 'Voies',
                    ),
                    NavigationDestination(
                      icon: _Pastille(
                        etat.problemes.length,
                        const Icon(Icons.alt_route),
                      ),
                      label: 'Dévoiement',
                    ),
                    NavigationDestination(
                      icon: _Pastille(
                        ecarts,
                        const Icon(Icons.fact_check_outlined),
                      ),
                      label: 'Comparaison',
                    ),
                  ],
                ),
              ),
            ),
            if (etat.alarmesEnCours.isNotEmpty) BandeauAlarme(etat: etat),
          ],
        );
      },
    );
  }
}

/// En-tête bleu nuit : repère LR, « LOGI REIMS », boutons, puis l'heure en
/// jaune signal et les deux voyants (source des retards, programme).
class EnTete extends StatelessWidget {
  const EnTete({
    super.key,
    required this.maintenant,
    required this.boutons,
    required this.voyants,
  });
  final DateTime maintenant;
  final List<Widget> boutons;
  final List<Widget> voyants;

  @override
  Widget build(BuildContext context) {
    final heure =
        '${hm(maintenant)}:${maintenant.second.toString().padLeft(2, '0')}';
    // Icônes claires dans la barre d'état du téléphone, sur le bleu nuit.
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Material(
        color: cBleuNuit,
        // Signalétique : la taille du texte suit le réglage du téléphone, mais
        // plafonnée pour que l'en-tête ne déborde jamais.
        child: MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.3,
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 2, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  IconButtonTheme(
                    data: IconButtonThemeData(
                      // Boutons de 44 px (maquette) : le titre tient
                      // en entier même sur un petit écran de 360 px.
                      style: IconButton.styleFrom(
                        foregroundColor: Colors.white,
                        iconSize: 22,
                        minimumSize: const Size(44, 44),
                        maximumSize: const Size(44, 44),
                        padding: EdgeInsets.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                    ),
                    child: Row(
                      children: [
                        const RepereLR(),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'LOGI REIMS',
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.fade,
                            style: texteSignal(
                              19,
                              couleur: Colors.white,
                            ).copyWith(letterSpacing: 1.6),
                          ),
                        ),
                        ...boutons,
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: 2, right: 12),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        // L'heure rétrécit plutôt que de déborder.
                        Flexible(
                          flex: 3,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.bottomLeft,
                            child: Text(
                              heure,
                              style: texteSignal(
                                34,
                                couleur: cJauneSignal,
                              ).copyWith(height: 1.06, letterSpacing: 1),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          flex: 4,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: voyants,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Repère « LR » jaune signal sur bleu nuit, à la place d'un logo.
class RepereLR extends StatelessWidget {
  const RepereLR({super.key, this.taille = 32});
  final double taille;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: taille,
      height: taille,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: cJauneSignal,
        borderRadius: BorderRadius.circular(taille * 0.16),
      ),
      child: Text(
        'LR',
        textScaler: TextScaler.noScaling,
        style: texteSignal(
          taille * 0.47,
          couleur: cBleuNuit,
          graisse: FontWeight.w700,
        ),
      ),
    );
  }
}

/// Pastille rouge du nombre d'éléments d'un onglet (rien quand il vaut 0).
class _Pastille extends StatelessWidget {
  const _Pastille(this.nombre, this.icone);
  final int nombre;
  final Widget icone;

  @override
  Widget build(BuildContext context) {
    return Badge(
      isLabelVisible: nombre > 0,
      backgroundColor: cRougeAlerte,
      textColor: Colors.white,
      textStyle: texteSignal(12, graisse: FontWeight.w700),
      label: Text('$nombre'),
      child: icone,
    );
  }
}

/// Voyant de l'en-tête : point de couleur, nom en blanc, détail en bleu clair.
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
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(color: couleur, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            nom,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w500,
              fontSize: 12.5,
            ),
          ),
        ),
        const SizedBox(width: 5),
        Flexible(
          child: Text(
            texte,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: texteSignal(
              12.5,
              couleur: cTexteSurNuit,
              graisse: FontWeight.w500,
            ),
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
      color: cFondBleuClair,
      child: Container(
        decoration: const BoxDecoration(
          border: Border(
            left: BorderSide(color: cBleuQuai, width: 4),
            bottom: BorderSide(color: cBord),
          ),
        ),
        padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
        child: Row(
          children: [
            const Icon(Icons.system_update_outlined, color: cBleuQuai),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Version ${maj.version} disponible',
                style: const TextStyle(
                  color: cBleuNuit,
                  fontWeight: FontWeight.w600,
                  fontSize: 15,
                ),
              ),
            ),
            TextButton(
              onPressed: etat.masquerMiseAJour,
              child: const Text('Plus tard'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: cBleuNuit,
                foregroundColor: Colors.white,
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
      color: cGrisAnnule,
      child: Container(
        decoration: const BoxDecoration(
          border: Border(
            left: BorderSide(color: cEncreDouce, width: 4),
            bottom: BorderSide(color: cBordChamp),
          ),
        ),
        padding: const EdgeInsets.fromLTRB(12, 8, 10, 8),
        child: Row(
          children: [
            const Icon(Icons.notifications_off_outlined, color: cEncre),
            const SizedBox(width: 10),
            const Expanded(
              child: Text(
                'Hors service : aucune alarme ne sonnera',
                style: TextStyle(
                  color: cEncre,
                  fontWeight: FontWeight.w600,
                  fontSize: 15,
                ),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton(
              style: FilledButton.styleFrom(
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
        ? cOrangeRetard
        : toutes('ITINÉRAIRE MANUEL')
        ? cBleuQuai
        : cRougeAlerte;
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
                  style: texteSignal(
                    27,
                    couleur: Colors.white,
                    graisse: FontWeight.w700,
                  ).copyWith(letterSpacing: 0.6),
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
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.4,
                            ),
                          ),
                        Text(
                          alarmes[i].texte,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 19,
                            fontWeight: FontWeight.w500,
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
                      foregroundColor: cBleuNuit,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: etat.acquitterTout,
                    child: Text(
                      'ACQUITTER',
                      style: texteSignal(
                        28,
                        couleur: cBleuNuit,
                        graisse: FontWeight.w700,
                      ).copyWith(letterSpacing: 2.4),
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
