// Couleurs et petits éléments d'interface partagés par les écrans.
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

/// « 1 alerte », « 3 alertes » : singulier pour 0 et 1, comme en français.
String nombre(int n, String singulier, [String? pluriel]) =>
    '$n ${n < 2 ? singulier : (pluriel ?? '${singulier}s')}';

// Charte graphique 1.4.0 (maquettes validées) : mêmes couleurs que le PC
// (CHARTE dans logi_convergences.py, vérifié par tests/test_charte.py).
// Bleu nuit : bandeaux, panneaux de voie, bouton principal.
const cBleuNuit = Color(0xFF0B1F3A);
// Jaune signal : l'heure et « maintenant », sur bleu nuit.
const cJauneSignal = Color(0xFFFFC400);
const cBleuQuai = Color(0xFF2952A3); // train présent sur sa voie
const cRougeAlerte = Color(0xFFB0122C); // départ imminent, chevauchement
const cOrangeRetard = Color(0xFF9A4D00); // retard, départ proche
const cGrisAnnule = Color(0xFFE3E6EA); // train annulé (barré)
const cSarcelle = Color(0xFF0F766E); // arrivée seule
const cViolet = Color(0xFF6D28D9); // départ seul
const cVertSource = Color(0xFF2FBF71); // source à jour (point de l'en-tête)
const cFond = Color(0xFFF2F3F5); // fond de travail
const cEncre = Color(0xFF13171F); // texte principal
const cEncreDouce = Color(0xFF5F6672); // étiquettes et aides

// Teintes dérivées (fonds clairs, bordures, textes sur fond clair).
const cBord = Color(0xFFE2E5EA);
const cBordChamp = Color(0xFFCDD2DA);
const cFiletDoux = Color(0xFFEEF0F3);
const cEtiquette = Color(0xFF4B5563);
const cTexteBleu = Color(0xFF1F3B66);
const cFondBleuClair = Color(0xFFEEF2F8);
const cIndicateur = Color(0xFFE3E9F4);
const cTexteSurNuit = Color(0xFFA9B6CB);
const cSourcePartielle = Color(0xFFF5A524);
const cSourceAttente = Color(0xFF8A9BB5);
const cSourceEnPanne = Color(0xFFF0525F);
const cFondRouge = Color(0xFFFDECEE);
const cBordRouge = Color(0xFFF3C3CB);
const cTexteRouge = Color(0xFFA50E26);
const cFondOrange = Color(0xFFFFE2BF);
const cLigneOrange = Color(0xFFFFF5E8);
const cBordOrange = Color(0xFFF6D9B5);
const cTexteOrange = Color(0xFF7A3D00);
const cHeureOrange = Color(0xFF8A4500);
const cFondAnnule = Color(0xFFF7F8FA);
const cTexteAnnule = Color(0xFF6B7280);
const cVoieAnnulee = Color(0xFF8A919C);
const cDejaPasse = Color(0xFFC9D4EA);
const cFondVert = Color(0xFFE8F2EC); // pastille « concordants »
const cTexteVert = Color(0xFF166534);
const cFondPuce = Color(0xFFF1F3F6); // pastille d'état d'un départ ordinaire
const cTextePuce = Color(0xFF374151);

// Anciens noms, gardés pour les écrans : ils prennent les couleurs de la charte.
const cMarine = cBleuNuit;
const cMarine2 = Color(0xFF24395B);
const cTexte = cEncre;
const cGris = cEncreDouce;
const cBleu = cBleuQuai;
const cVert = Color(0xFF15803D); // « concordant » : vert lisible sur blanc
const cOrange = cOrangeRetard;
const cRouge = cRougeAlerte;

/// Police des heures, numéros et titres : chiffres de même largeur.
const policeSignal = 'BarlowSemiCondensed';
const chiffres = [FontFeature.tabularFigures()];
TextStyle texteSignal(
  double taille, {
  Color couleur = cEncre,
  FontWeight graisse = FontWeight.w600,
}) => TextStyle(
  fontFamily: policeSignal,
  fontSize: taille,
  fontWeight: graisse,
  color: couleur,
  fontFeatures: chiffres,
);

/// Pastille de couleur avec texte (voie, état, retard…).
class Pastille extends StatelessWidget {
  const Pastille(
    this.texte, {
    super.key,
    required this.couleur,
    this.plein = false,
    this.grand = false,
  });
  final String texte;
  final Color couleur;
  final bool plein;
  final bool grand;

  @override
  Widget build(BuildContext context) {
    // Orange et rouge de la charte : leurs fonds clairs attitrés (maquettes).
    final (fond, encre) = plein
        ? (couleur, Colors.white)
        : couleur == cOrangeRetard
        ? (cFondOrange, cTexteOrange)
        : couleur == cRougeAlerte
        ? (cFondRouge, cTexteRouge)
        : couleur == cVert
        ? (cFondVert, cTexteVert)
        : (couleur.withValues(alpha: 0.10), couleur);
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: grand ? 12 : 9,
        vertical: grand ? 6 : 3,
      ),
      decoration: BoxDecoration(
        color: fond,
        borderRadius: BorderRadius.circular(grand ? 6 : 11),
      ),
      child: Text(
        texte,
        style: TextStyle(
          color: encre,
          fontWeight: FontWeight.w600,
          fontSize: grand ? 22 : 12.5,
          fontFeatures: chiffres,
        ),
      ),
    );
  }
}

/// Carte de liste : fond blanc (ou teinté), bord fin, coins de 10 points.
class CarteCharte extends StatelessWidget {
  const CarteCharte({
    super.key,
    required this.child,
    this.fond = Colors.white,
    this.bord = cBord,
    this.onTap,
  });
  final Widget child;
  final Color fond;
  final Color bord;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final forme = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(10),
      side: BorderSide(color: bord),
    );
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Material(
        color: fond,
        shape: forme,
        clipBehavior: Clip.antiAlias,
        child: onTap == null ? child : InkWell(onTap: onTap, child: child),
      ),
    );
  }
}

/// Panneau de voie : lettre blanche sur carré bleu nuit (gris si annulé),
/// comme les panneaux des quais.
class PanneauVoie extends StatelessWidget {
  const PanneauVoie(
    this.voie, {
    super.key,
    this.fond = cBleuNuit,
    this.taille = 40,
  });
  final String voie;
  final Color fond;
  final double taille;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: taille,
      height: taille,
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 3),
      decoration: BoxDecoration(
        color: fond,
        borderRadius: BorderRadius.circular(5),
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          voie,
          maxLines: 1,
          textScaler: TextScaler.noScaling,
          style: texteSignal(taille * 0.575, couleur: Colors.white),
        ),
      ),
    );
  }
}

/// Ligne d'état grise sous un en-tête (dernière actualisation, erreurs…).
class LigneEtat extends StatelessWidget {
  const LigneEtat(this.texte, {super.key, this.erreur = false});
  final String texte;
  final bool erreur;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
      child: Text(
        texte,
        style: TextStyle(
          fontSize: 12.5,
          height: 1.35,
          color: erreur ? cTexteRouge : cEncreDouce,
          fontWeight: erreur ? FontWeight.w600 : null,
        ),
      ),
    );
  }
}

/// Message centré quand une liste est vide.
class MessageVide extends StatelessWidget {
  const MessageVide({
    super.key,
    required this.icone,
    required this.titre,
    required this.texte,
    this.action,
  });
  final IconData icone;
  final String titre;
  final String texte;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icone, size: 52, color: cEncreDouce.withValues(alpha: 0.55)),
            const SizedBox(height: 12),
            Text(
              titre,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w600,
                color: cBleuNuit,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              texte,
              textAlign: TextAlign.center,
              style: const TextStyle(color: cEncreDouce, height: 1.4),
            ),
            if (action != null) ...[const SizedBox(height: 18), action!],
          ],
        ),
      ),
    );
  }
}

/// Ouvre une page web dans le navigateur du téléphone.
Future<void> ouvrirPage(BuildContext context, String url) async {
  final ok = await launchUrl(
    Uri.parse(url),
    mode: LaunchMode.externalApplication,
  );
  if (!ok && context.mounted) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text('Impossible d\'ouvrir $url')));
  }
}

String hm(DateTime d) =>
    '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

/// Thème de l'appli : police Barlow, couleurs de la charte, cartes à bord fin.
ThemeData themeLogiReims() {
  final schema = ColorScheme.fromSeed(
    seedColor: cBleuNuit,
    primary: cBleuNuit,
    onPrimary: Colors.white,
    secondary: cBleuQuai,
    error: cRougeAlerte,
    surface: Colors.white,
    onSurface: cEncre,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: schema,
    fontFamily: 'Barlow',
    scaffoldBackgroundColor: cFond,
    cardTheme: const CardThemeData(
      elevation: 0,
      color: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(10)),
        side: BorderSide(color: cBord),
      ),
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: cBleuNuit,
      foregroundColor: Colors.white,
      elevation: 0,
      scrolledUnderElevation: 0,
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      indicatorColor: cIndicateur,
      elevation: 0,
      height: 72,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (etats) => TextStyle(
          fontSize: 12,
          fontWeight: etats.contains(WidgetState.selected)
              ? FontWeight.w600
              : FontWeight.w500,
          color: etats.contains(WidgetState.selected) ? cBleuNuit : cEtiquette,
        ),
      ),
      iconTheme: WidgetStateProperty.resolveWith(
        (etats) => IconThemeData(
          color: etats.contains(WidgetState.selected) ? cBleuNuit : cEtiquette,
        ),
      ),
    ),
    // Puce choisie : bleu nuit, texte et coche blancs (lisibles).
    chipTheme: ChipThemeData(
      backgroundColor: Colors.white,
      selectedColor: cBleuNuit,
      checkmarkColor: Colors.white,
      side: const BorderSide(color: cBordChamp),
      shape: const StadiumBorder(),
      labelStyle: TextStyle(
        fontWeight: FontWeight.w500,
        color: WidgetStateColor.resolveWith(
          (etats) =>
              etats.contains(WidgetState.selected) ? Colors.white : cEncre,
        ),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: cBleuNuit,
        foregroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        textStyle: const TextStyle(fontWeight: FontWeight.w600),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: cEncre,
        side: const BorderSide(color: cBordChamp),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        textStyle: const TextStyle(fontWeight: FontWeight.w600),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(foregroundColor: cTexteBleu),
    ),
    dividerTheme: const DividerThemeData(color: cFiletDoux, space: 1),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      showDragHandle: true,
      dragHandleColor: cBordChamp,
    ),
    snackBarTheme: const SnackBarThemeData(backgroundColor: cBleuNuit),
  );
}

/// Bouton d'une voie (A à G et V) des fiches : bleu nuit pour la voie
/// choisie ; grisé sans [onPressed] (train à quai dans l'onglet Dévoiement).
class BoutonVoie extends StatelessWidget {
  const BoutonVoie(
    this.voie, {
    super.key,
    required this.actuelle,
    required this.onPressed,
  });
  final String voie;
  final bool actuelle;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final forme = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(8),
    );
    final actif = onPressed != null;
    final texte = Text(
      voie,
      style: texteSignal(
        18,
        couleur: actuelle && actif
            ? Colors.white
            : actif
            ? cEncre
            : cTexteAnnule,
      ),
    );
    return SizedBox(
      height: 44,
      child: actuelle
          ? FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: cBleuNuit,
                padding: EdgeInsets.zero,
                minimumSize: Size.zero,
                shape: forme,
              ),
              onPressed: onPressed,
              child: texte,
            )
          : OutlinedButton(
              style: OutlinedButton.styleFrom(
                padding: EdgeInsets.zero,
                minimumSize: Size.zero,
                side: const BorderSide(color: cBordChamp),
                shape: forme,
              ),
              onPressed: onPressed,
              child: texte,
            ),
    );
  }
}
