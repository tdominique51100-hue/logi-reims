// Thème de l'appli : les puces choisies (bleu nuit) restent lisibles.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logi_reims/ecrans/commun.dart';

void main() {
  test('puce choisie : texte et coche blancs sur bleu nuit', () {
    final puces = themeLogiReims().chipTheme;
    expect(puces.selectedColor, cBleuNuit);
    final texte = puces.labelStyle?.color;
    expect(texte, isA<WidgetStateColor>());
    final couleur = texte! as WidgetStateColor;
    expect(couleur.resolve({WidgetState.selected}), Colors.white);
    expect(couleur.resolve(<WidgetState>{}), cEncre);
    expect(puces.checkmarkColor, Colors.white);
  });
}
