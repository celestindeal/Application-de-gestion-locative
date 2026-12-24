import 'package:flutter/material.dart';

import 'tokens.dart';

/// Couleurs de l'application.
///
/// Gris neutres, un seul accent ; vert, orange et rouge ne servent qu'aux
/// statuts. Accès dans un écran : `context.colors`.
class AppColors extends ThemeExtension<AppColors> {
  const AppColors({
    required this.background,
    required this.sidebar,
    required this.hover,
    required this.selected,
    required this.line,
    required this.lineStrong,
    required this.ink,
    required this.muted,
    required this.accent,
    required this.accentHover,
    required this.onAccent,
    required this.ok,
    required this.warn,
    required this.bad,
    required this.inverse,
    required this.onInverse,
    required this.shadow,
  });

  final Color background;
  final Color sidebar;

  /// Fond d'une ligne survolée / de l'élément courant.
  final Color hover;
  final Color selected;

  /// Ligne de séparation / bordure d'un bouton ou d'un champ.
  final Color line;
  final Color lineStrong;

  final Color ink;

  /// Texte secondaire.
  final Color muted;

  final Color accent;
  final Color accentHover;
  final Color onAccent;

  final Color ok;
  final Color warn;
  final Color bad;

  /// Messages en bas d'écran.
  final Color inverse;
  final Color onInverse;
  final Color shadow;

  static const light = AppColors(
    background: Color(0xFFFFFFFF),
    sidebar: Color(0xFFF8F8F8),
    hover: Color(0xFFF6F6F6),
    selected: Color(0xFFEBEBEB),
    line: Color(0xFFE9E9E9),
    lineStrong: Color(0xFFD9D9D9),
    ink: Color(0xFF1C1C1C),
    muted: Color(0xFF696969),
    accent: AppTokens.brand,
    accentHover: Color(0xFF183E61),
    onAccent: Color(0xFFFFFFFF),
    ok: Color(0xFF23793F),
    warn: Color(0xFFA85A00),
    bad: Color(0xFFC0322B),
    inverse: Color(0xFF222222),
    onInverse: Color(0xFFFFFFFF),
    shadow: Color(0x33000000),
  );

  static const dark = AppColors(
    background: Color(0xFF191919),
    sidebar: Color(0xFF131313),
    hover: Color(0xFF222222),
    selected: Color(0xFF2A2A2A),
    line: Color(0xFF2C2C2C),
    lineStrong: Color(0xFF404040),
    ink: Color(0xFFEDEDED),
    muted: Color(0xFFA3A3A3),
    accent: Color(0xFF8DB8E0),
    accentHover: Color(0xFFA9CAEA),
    onAccent: Color(0xFF10243A),
    ok: Color(0xFF6FBF85),
    warn: Color(0xFFE0A052),
    bad: Color(0xFFEF7B73),
    inverse: Color(0xFFEDEDED),
    onInverse: Color(0xFF1C1C1C),
    shadow: Color(0x99000000),
  );

  static AppColors of(Brightness b) => b == Brightness.dark ? dark : light;

  @override
  AppColors copyWith() => this;

  @override
  AppColors lerp(AppColors? other, double t) =>
      other == null || t < 0.5 ? this : other;
}

/// Espacements, en multiples de 4 px.
abstract final class AppSpace {
  static const xs = 4.0;
  static const s = 8.0;
  static const m = 12.0;
  static const l = 16.0;
  static const xl = 24.0;

  /// Entre deux sections d'une page.
  static const section = 40.0;
}

/// Dimensions des composants.
abstract final class AppSize {
  static const radius = 6.0;

  /// Menus et fenêtres.
  static const radiusLarge = 8.0;

  static const icon = 16.0;

  /// Barre du bas (iPhone).
  static const iconTouch = 20.0;

  /// Hauteur des boutons et champs : à la souris / au doigt.
  static const control = 32.0;
  static const controlTouch = 44.0;

  /// Hauteur minimale d'une ligne de tableau.
  static const row = 44.0;

  /// Pastille de statut.
  static const dot = 7.0;

  static const sidebar = 232.0;

  /// Largeur du libellé d'une ligne « libellé, valeur ».
  static const infoLabel = 144.0;

  /// Colonnes de statut et de montant à droite d'une ligne.
  static const statusColumn = 184.0;
  static const amountColumn = 96.0;

  /// Largeur confortable d'un court texte (fenêtre, écran vide).
  static const reading = 440.0;

  /// Largeur minimale pour poser des champs côte à côte.
  static const fieldRow = 520.0;
  static const bottomBar = 60.0;

  /// Vignette d'une photo.
  static const thumbnail = 80.0;

  /// Largeur de contenu à partir de laquelle un tableau tient sur une ligne,
  /// et deux sections côte à côte.
  static const wideContent = 960.0;

  /// En dessous, un tableau s'empile (iPhone).
  static const narrowContent = 640.0;
}

abstract final class AppMotion {
  static const fast = Duration(milliseconds: 150);
}

/// Thème unique de l'application. Aucune couleur, taille ni marge en dur
/// dans les écrans : tout vient d'ici et des composants de `core/ui/`.
abstract final class AppTheme {
  static const fontFamily = 'Inter';

  /// Chiffres de même largeur, pour les colonnes de montants.
  static const tabular = [FontFeature.tabularFigures()];

  static final _cache = <(Brightness, bool), ThemeData>{};

  /// [touch] : écran tactile étroit, contrôles plus hauts.
  static ThemeData of(Brightness brightness, {bool touch = false}) =>
      _cache.putIfAbsent((brightness, touch), () => _build(brightness, touch));

  static TextTheme _text(AppColors c) {
    TextStyle s(
      double size,
      double height, {
      FontWeight weight = FontWeight.w400,
      Color? color,
      double spacing = 0,
    }) => TextStyle(
      fontFamily: fontFamily,
      fontSize: size,
      height: height / size,
      fontWeight: weight,
      color: color ?? c.ink,
      letterSpacing: spacing,
      leadingDistribution: TextLeadingDistribution.even,
    );
    const semi = FontWeight.w600;
    const medium = FontWeight.w500;
    // Titre de page.
    final page = s(26, 32, weight: semi, spacing: -0.5);
    // Chiffre clé.
    final figure = s(18, 24, weight: semi, spacing: -0.2);
    // Titre de section ou de fenêtre.
    final section = s(16, 24, weight: semi, spacing: -0.15);
    return TextTheme(
      displayLarge: page,
      displayMedium: page,
      displaySmall: page,
      headlineLarge: page,
      headlineMedium: page,
      headlineSmall: page,
      titleLarge: figure,
      titleMedium: section,
      titleSmall: s(14, 20, weight: medium),
      bodyLarge: s(14, 20),
      bodyMedium: s(14, 20),
      bodySmall: s(13, 20, color: c.muted),
      labelLarge: s(13, 20, weight: medium),
      labelMedium: s(13, 20, color: c.muted),
      labelSmall: s(12, 16, color: c.muted),
    );
  }

  static ThemeData _build(Brightness brightness, bool touch) {
    final c = AppColors.of(brightness);
    final text = _text(c);
    final height = touch ? AppSize.controlTouch : AppSize.control;
    final scheme =
        ColorScheme.fromSeed(
          seedColor: AppTokens.brand,
          brightness: brightness,
        ).copyWith(
          primary: c.accent,
          onPrimary: c.onAccent,
          primaryContainer: c.selected,
          onPrimaryContainer: c.ink,
          secondary: c.accent,
          onSecondary: c.onAccent,
          secondaryContainer: c.selected,
          onSecondaryContainer: c.ink,
          error: c.bad,
          surface: c.background,
          onSurface: c.ink,
          onSurfaceVariant: c.muted,
          surfaceContainerLowest: c.background,
          surfaceContainerLow: c.background,
          surfaceContainer: c.background,
          surfaceContainerHigh: c.background,
          surfaceContainerHighest: c.selected,
          surfaceTint: Colors.transparent,
          outline: c.lineStrong,
          outlineVariant: c.line,
          inverseSurface: c.inverse,
          onInverseSurface: c.onInverse,
          shadow: c.shadow,
        );

    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppSize.radius),
    );
    final floating = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppSize.radiusLarge),
      side: BorderSide(color: c.line),
    );
    WidgetStateProperty<Color?> states(Color? normal, Color? hover) =>
        WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.disabled)
              ? null
              : s.contains(WidgetState.hovered) ||
                    s.contains(WidgetState.focused) ||
                    s.contains(WidgetState.pressed)
              ? hover
              : normal,
        );
    ButtonStyle button({double padding = AppSpace.m}) => ButtonStyle(
      minimumSize: WidgetStatePropertyAll(Size(height, height)),
      padding: WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: padding),
      ),
      shape: WidgetStatePropertyAll(shape),
      textStyle: WidgetStatePropertyAll(text.labelLarge),
      iconSize: const WidgetStatePropertyAll(AppSize.icon),
      elevation: const WidgetStatePropertyAll(0),
      overlayColor: const WidgetStatePropertyAll(Colors.transparent),
      splashFactory: NoSplash.splashFactory,
      animationDuration: AppMotion.fast,
      visualDensity: VisualDensity.standard,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );
    OutlineInputBorder field(Color color, [double width = 1]) =>
        OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppSize.radius),
          borderSide: BorderSide(color: color, width: width),
        );

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      fontFamily: fontFamily,
      textTheme: text,
      extensions: [c],
      visualDensity: VisualDensity.standard,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      scaffoldBackgroundColor: c.background,
      canvasColor: c.background,
      splashFactory: NoSplash.splashFactory,
      highlightColor: Colors.transparent,
      splashColor: Colors.transparent,
      hoverColor: c.hover,
      focusColor: c.selected,
      iconTheme: IconThemeData(size: AppSize.icon, color: c.muted),
      dividerTheme: DividerThemeData(color: c.line, space: 1, thickness: 1),
      filledButtonTheme: FilledButtonThemeData(
        style: button().copyWith(
          backgroundColor: states(c.accent, c.accentHover),
          foregroundColor: states(c.onAccent, c.onAccent),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: button().copyWith(
          backgroundColor: states(c.background, c.hover),
          foregroundColor: states(c.ink, c.ink),
          side: WidgetStatePropertyAll(BorderSide(color: c.lineStrong)),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: button(padding: AppSpace.s).copyWith(
          backgroundColor: states(Colors.transparent, c.selected),
          foregroundColor: states(c.muted, c.ink),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: button(padding: 0).copyWith(
          backgroundColor: states(Colors.transparent, c.selected),
          foregroundColor: states(c.muted, c.ink),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        isDense: true,
        filled: true,
        fillColor: c.background,
        hoverColor: c.background,
        contentPadding: EdgeInsets.symmetric(
          horizontal: AppSpace.s + 2,
          // Texte de 20 px : le champ a la hauteur d'un bouton.
          vertical: (height - 20) / 2,
        ),
        border: field(c.lineStrong),
        enabledBorder: field(c.lineStrong),
        focusedBorder: field(c.accent, 1.5),
        errorBorder: field(c.bad),
        focusedErrorBorder: field(c.bad, 1.5),
        labelStyle: text.bodyMedium?.copyWith(color: c.muted),
        hintStyle: text.bodyMedium?.copyWith(color: c.muted),
        helperStyle: text.bodySmall,
        errorStyle: text.bodySmall?.copyWith(color: c.bad),
        suffixStyle: text.bodyMedium?.copyWith(color: c.muted),
        prefixIconColor: c.muted,
        suffixIconColor: c.muted,
        // L'icône ne fait pas grandir le champ.
        prefixIconConstraints: BoxConstraints(
          minWidth: AppSize.control + AppSpace.xs,
          minHeight: height,
        ),
        suffixIconConstraints: BoxConstraints(
          minWidth: AppSize.control + AppSpace.xs,
          minHeight: height,
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: c.background,
        surfaceTintColor: Colors.transparent,
        shadowColor: c.shadow,
        elevation: 8,
        shape: floating,
        menuPadding: const EdgeInsets.symmetric(vertical: AppSpace.xs),
        textStyle: text.bodyMedium,
        labelTextStyle: WidgetStatePropertyAll(text.bodyMedium),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: c.background,
        surfaceTintColor: Colors.transparent,
        shadowColor: c.shadow,
        elevation: 16,
        shape: floating,
        titleTextStyle: text.titleMedium,
        contentTextStyle: text.bodyMedium,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: c.background,
        surfaceTintColor: Colors.transparent,
        dragHandleColor: c.lineStrong,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(AppSize.radiusLarge),
          ),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: c.inverse,
        contentTextStyle: text.bodyMedium?.copyWith(color: c.onInverse),
        closeIconColor: c.onInverse,
        shape: shape,
      ),
      tooltipTheme: TooltipThemeData(
        waitDuration: const Duration(milliseconds: 400),
        textStyle: text.labelSmall?.copyWith(color: c.onInverse),
        decoration: BoxDecoration(
          color: c.inverse,
          borderRadius: BorderRadius.circular(AppSize.radius),
        ),
      ),
      listTileTheme: ListTileThemeData(
        iconColor: c.muted,
        titleTextStyle: text.bodyMedium,
        subtitleTextStyle: text.bodySmall,
        selectedColor: c.accent,
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: AppSize.bottomBar,
        backgroundColor: c.background,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        indicatorColor: Colors.transparent,
        overlayColor: const WidgetStatePropertyAll(Colors.transparent),
        iconTheme: WidgetStateProperty.resolveWith(
          (s) => IconThemeData(
            size: AppSize.iconTouch,
            color: s.contains(WidgetState.selected) ? c.accent : c.muted,
          ),
        ),
        labelTextStyle: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected)
              ? text.labelSmall?.copyWith(
                  color: c.accent,
                  fontWeight: FontWeight.w500,
                )
              : text.labelSmall,
        ),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: c.accent,
        linearTrackColor: c.line,
        linearMinHeight: AppSpace.xs,
      ),
      cardTheme: CardThemeData(
        color: c.background,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: floating,
      ),
      scrollbarTheme: ScrollbarThemeData(
        thumbColor: WidgetStatePropertyAll(c.lineStrong),
        thickness: const WidgetStatePropertyAll(6),
        radius: const Radius.circular(AppSize.radius),
      ),
      tabBarTheme: TabBarThemeData(
        labelStyle: text.titleSmall,
        unselectedLabelStyle: text.bodyMedium,
        labelColor: c.ink,
        unselectedLabelColor: c.muted,
        // Aligne le premier onglet sur le titre de la page.
        labelPadding: const EdgeInsets.only(right: AppSpace.xl),
        indicatorSize: TabBarIndicatorSize.label,
        indicatorColor: c.accent,
        dividerColor: c.line,
        overlayColor: const WidgetStatePropertyAll(Colors.transparent),
        splashFactory: NoSplash.splashFactory,
      ),
      chipTheme: ChipThemeData(
        color: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected)
              ? c.selected
              : s.contains(WidgetState.hovered)
              ? c.hover
              : c.background,
        ),
        surfaceTintColor: Colors.transparent,
        labelStyle: text.labelLarge,
        side: BorderSide(color: c.lineStrong),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppSize.radius),
        ),
        showCheckmark: false,
        padding: EdgeInsets.symmetric(
          horizontal: AppSpace.xs,
          vertical: touch ? AppSpace.s : AppSpace.xs - 1,
        ),
        iconTheme: IconThemeData(size: AppSize.icon, color: c.muted),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: button().copyWith(
          backgroundColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected)
                ? c.selected
                : s.contains(WidgetState.hovered)
                ? c.hover
                : c.background,
          ),
          foregroundColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected) ? c.ink : c.muted,
          ),
          side: WidgetStatePropertyAll(BorderSide(color: c.lineStrong)),
        ),
      ),
      checkboxTheme: CheckboxThemeData(
        side: BorderSide(color: c.lineStrong, width: 1.5),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppSpace.xs),
        ),
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.compact,
        splashRadius: 0,
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? c.onAccent : c.background,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? c.accent : c.lineStrong,
        ),
        trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
        // Pastille de taille constante, comme sur iOS.
        thumbIcon: const WidgetStatePropertyAll(Icon(null)),
        overlayColor: const WidgetStatePropertyAll(Colors.transparent),
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      sliderTheme: SliderThemeData(
        trackHeight: AppSpace.xs,
        activeTrackColor: c.accent,
        inactiveTrackColor: c.line,
        thumbColor: c.accent,
        overlayColor: Colors.transparent,
        tickMarkShape: SliderTickMarkShape.noTickMark,
      ),
      dataTableTheme: DataTableThemeData(
        headingTextStyle: text.bodySmall,
        dataTextStyle: text.bodyMedium?.copyWith(fontFeatures: tabular),
        headingRowHeight: AppSize.control + AppSpace.xs,
        dataRowMinHeight: AppSize.control + AppSpace.xs,
        dataRowMaxHeight: AppSize.control + AppSpace.xs,
        horizontalMargin: AppSpace.s,
        columnSpacing: AppSpace.xl,
        dividerThickness: 1,
        dataRowColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected)
              ? c.selected
              : s.contains(WidgetState.hovered)
              ? c.hover
              : null,
        ),
      ),
      datePickerTheme: DatePickerThemeData(
        backgroundColor: c.background,
        surfaceTintColor: Colors.transparent,
        elevation: 16,
        shape: floating,
        headerHeadlineStyle: text.headlineSmall,
        dividerColor: c.line,
      ),
    );
  }
}

extension AppThemeContext on BuildContext {
  AppColors get colors {
    final theme = Theme.of(this);
    return theme.extension<AppColors>() ?? AppColors.of(theme.brightness);
  }

  TextTheme get text => Theme.of(this).textTheme;
}
