import 'package:flutter/material.dart';

/// Repères communs qui ne dépendent pas du thème.
abstract final class AppTokens {
  /// Couleur de marque : accent de l'application, en-tête des PDF.
  static const brand = Color(0xFF1F4E79);

  /// Largeur maximale d'un formulaire ou d'une fiche de lecture.
  static const formWidth = 760.0;

  /// Largeur maximale d'une page à tableaux.
  static const pageWidth = 1240.0;

  /// Au-delà : barre latérale ; en dessous : barre du bas (iPhone).
  static const wideBreakpoint = 900.0;

  /// À partir de là, deux colonnes tiennent à côté de la barre latérale.
  static const columnsBreakpoint = 1200.0;
}

extension ResponsiveContext on BuildContext {
  bool get isWide => MediaQuery.sizeOf(this).width >= AppTokens.wideBreakpoint;

  /// Assez large pour deux colonnes dans une page.
  bool get hasColumns =>
      MediaQuery.sizeOf(this).width >= AppTokens.columnsBreakpoint;
}
