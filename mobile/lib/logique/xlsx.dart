// Lecture minimale d'un classeur Excel (.xlsx) : valeurs des cellules,
// feuille par feuille, sans dépendre d'une bibliothèque Excel complète.
//
// Un .xlsx est une archive zip de fichiers XML : xl/workbook.xml (liste des
// feuilles), xl/sharedStrings.xml (textes), xl/styles.xml (formats, pour
// reconnaître les dates) et xl/worksheets/sheetN.xml (cellules).
import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

/// Date Excel (cellule numérique au format date), avec l'heure éventuelle
/// en minutes depuis minuit (0 pour une date seule).
class DateExcel {
  const DateExcel(this.annee, this.mois, this.jour, [this.minutes = 0]);
  final int annee;
  final int mois;
  final int jour;
  final double minutes;

  DateTime get date => DateTime(annee, mois, jour);
}

/// Une feuille : nom et lignes (liste de valeurs, index 0 = colonne A).
/// Valeurs possibles : String, double, bool, DateExcel ou null.
class FeuilleExcel {
  FeuilleExcel(this.nom, this.lignes);
  final String nom;
  final List<List<Object?>> lignes;

  /// Valeur d'une cellule (ligne et colonne comptées à partir de 0).
  Object? valeur(int ligne, int colonne) {
    if (ligne < 0 || ligne >= lignes.length) return null;
    final cellules = lignes[ligne];
    return colonne < cellules.length ? cellules[colonne] : null;
  }
}

class ErreurExcel implements Exception {
  ErreurExcel(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Formats numériques Excel prédéfinis qui sont des dates (pas des heures seules).
const _formatsDateIntegres = {14, 15, 16, 17, 22};

List<FeuilleExcel> lireClasseur(Uint8List octets) {
  final Archive archive;
  try {
    archive = ZipDecoder().decodeBytes(octets);
  } catch (_) {
    throw ErreurExcel('Ce fichier n\'est pas un classeur Excel .xlsx lisible.');
  }
  XmlDocument? xml(String chemin) {
    final fichier = archive.find(chemin);
    if (fichier == null) return null;
    return XmlDocument.parse(
      utf8.decode(fichier.content, allowMalformed: true),
    );
  }

  final classeur = xml('xl/workbook.xml');
  if (classeur == null) {
    throw ErreurExcel('Classeur Excel incomplet (xl/workbook.xml absent).');
  }
  final textes = _textesPartages(xml('xl/sharedStrings.xml'));
  final stylesDate = _stylesDate(xml('xl/styles.xml'));
  final liens = _liensFeuilles(xml('xl/_rels/workbook.xml.rels'));

  final feuilles = <FeuilleExcel>[];
  var numero = 0;
  for (final feuille in classeur.findAllElements('sheet')) {
    numero++;
    final nom = feuille.getAttribute('name') ?? 'Feuille $numero';
    final rid =
        feuille.getAttribute('r:id') ??
        feuille.attributes
            .where((a) => a.name.local == 'id')
            .map((a) => a.value)
            .firstOrNull;
    var cible = rid != null ? liens[rid] : null;
    cible ??= 'worksheets/sheet$numero.xml';
    final chemin = cible.startsWith('/') ? cible.substring(1) : 'xl/$cible';
    final doc = xml(chemin);
    if (doc == null) continue;
    feuilles.add(FeuilleExcel(nom, _lignes(doc, textes, stylesDate)));
  }
  return feuilles;
}

List<String> _textesPartages(XmlDocument? doc) {
  if (doc == null) return const [];
  return [
    for (final si in doc.findAllElements('si'))
      si.findAllElements('t').map((t) => t.innerText).join(),
  ];
}

Map<String, String> _liensFeuilles(XmlDocument? doc) {
  if (doc == null) return const {};
  return {
    for (final rel in doc.findAllElements('Relationship'))
      if (rel.getAttribute('Id') != null && rel.getAttribute('Target') != null)
        rel.getAttribute('Id')!: rel.getAttribute('Target')!,
  };
}

/// Index des styles de cellule (attribut s) dont le format est une date.
Set<int> _stylesDate(XmlDocument? doc) {
  if (doc == null) return const {};
  final formatsPerso = <int, String>{
    for (final f in doc.findAllElements('numFmt'))
      int.tryParse(f.getAttribute('numFmtId') ?? '') ?? -1:
          (f.getAttribute('formatCode') ?? '').toLowerCase(),
  };
  bool estDate(int id) {
    if (_formatsDateIntegres.contains(id)) return true;
    final code = formatsPerso[id];
    if (code == null) return false;
    // Retire les textes entre guillemets et les couleurs [Rouge] avant d'examiner.
    final nettoye = code
        .replaceAll(RegExp(r'"[^"]*"'), '')
        .replaceAll(RegExp(r'\[[^\]]*\]'), '');
    return nettoye.contains('d') || nettoye.contains('y');
  }

  final xfs = doc.findAllElements('cellXfs').firstOrNull;
  if (xfs == null) return const {};
  final resultat = <int>{};
  var index = 0;
  for (final xf in xfs.findElements('xf')) {
    if (estDate(int.tryParse(xf.getAttribute('numFmtId') ?? '') ?? 0)) {
      resultat.add(index);
    }
    index++;
  }
  return resultat;
}

int _colonne(String reference) {
  var valeur = 0;
  for (final c in reference.codeUnits) {
    if (c < 65 || c > 90) break;
    valeur = valeur * 26 + c - 64;
  }
  return valeur - 1;
}

List<List<Object?>> _lignes(
  XmlDocument doc,
  List<String> textes,
  Set<int> stylesDate,
) {
  final lignes = <List<Object?>>[];
  for (final ligne in doc.findAllElements('row')) {
    final numero =
        int.tryParse(ligne.getAttribute('r') ?? '') ?? (lignes.length + 1);
    while (lignes.length < numero) {
      lignes.add(<Object?>[]);
    }
    final cellules = lignes[numero - 1];
    var position = 0;
    for (final c in ligne.findElements('c')) {
      final ref = c.getAttribute('r');
      final col = ref != null ? _colonne(ref) : position;
      position = col + 1;
      while (cellules.length <= col) {
        cellules.add(null);
      }
      cellules[col] = _valeur(c, textes, stylesDate);
    }
  }
  return lignes;
}

Object? _valeur(XmlElement c, List<String> textes, Set<int> stylesDate) {
  final type = c.getAttribute('t');
  final v = c.findElements('v').firstOrNull?.innerText;
  switch (type) {
    case 's':
      final i = int.tryParse(v ?? '');
      return i != null && i < textes.length ? textes[i] : null;
    case 'inlineStr':
      return c.findAllElements('t').map((t) => t.innerText).join();
    case 'str':
      return v;
    case 'b':
      return v == '1';
    case 'e':
      return null;
  }
  if (v == null) return null;
  final nombre = double.tryParse(v);
  if (nombre == null) return v;
  final style = int.tryParse(c.getAttribute('s') ?? '');
  if (style != null && stylesDate.contains(style) && nombre >= 1) {
    // Date Excel : nombre de jours depuis le 30/12/1899.
    final jour = DateTime.utc(1899, 12, 30).add(Duration(days: nombre.floor()));
    // Arrondi à la seconde (comme Excel et openpyxl).
    final minutes = ((nombre - nombre.floor()) * 86400).round() / 60;
    return DateExcel(jour.year, jour.month, jour.day, minutes);
  }
  return nombre;
}
