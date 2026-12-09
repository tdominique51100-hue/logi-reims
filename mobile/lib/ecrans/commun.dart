// Couleurs et petits éléments d'interface partagés par les écrans.
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

const cMarine = Color(0xFF0F1E33);
const cMarine2 = Color(0xFF1A2F4C);
const cFond = Color(0xFFEEF2F7);
const cTexte = Color(0xFF1E293B);
const cGris = Color(0xFF64748B);
const cBleu = Color(0xFF2563EB);
const cVert = Color(0xFF15803D);
const cOrange = Color(0xFFB45309);
const cRouge = Color(0xFFB91C1C);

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
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: grand ? 12 : 8,
        vertical: grand ? 6 : 3,
      ),
      decoration: BoxDecoration(
        color: plein ? couleur : couleur.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(grand ? 10 : 20),
      ),
      child: Text(
        texte,
        style: TextStyle(
          color: plein ? Colors.white : couleur,
          fontWeight: FontWeight.w700,
          fontSize: grand ? 22 : 12.5,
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
          color: erreur ? cRouge : cGris,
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
            Icon(icone, size: 56, color: cGris.withValues(alpha: 0.6)),
            const SizedBox(height: 12),
            Text(
              titre,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            Text(
              texte,
              textAlign: TextAlign.center,
              style: const TextStyle(color: cGris, height: 1.35),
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
