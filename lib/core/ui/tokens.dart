import 'package:flutter/material.dart';

/// Couleurs et dimensions communes à toute l'application.
abstract final class AppTokens {
  /// Couleur de marque (en-tête des quittances, thème).
  static const brand = Color(0xFF1F4E79);

  // Une couleur par phase du cycle de vie d'un immeuble, utilisée dans les
  // puces, la frise et les cartes.
  static const prospection = Color(0xFF7B5EA7);
  static const acquisition = Color(0xFF2E7D9A);
  static const travaux = Color(0xFFC77700);
  static const location = Color(0xFF2E7D32);
  static const neutral = Color(0xFF6B7280);

  /// Largeur maximale d'un formulaire ou d'une liste simple.
  static const formWidth = 900.0;

  /// Largeur maximale d'une fiche ou d'un tableau de bord.
  static const pageWidth = 1240.0;

  /// Au-delà : barre latérale ; en dessous : barre du bas (iPhone).
  static const wideBreakpoint = 900.0;

  static const radius = 12.0;
}

extension ResponsiveContext on BuildContext {
  bool get isWide => MediaQuery.sizeOf(this).width >= AppTokens.wideBreakpoint;
}
