import 'package:flutter/material.dart';

/// Design tokens. Screens use these names, never raw colour values.
class AppColors {
  static const accent = Color(0xFF145A4A);
  static const accentHover = Color(0xFF0F473A);
  static const navy = Color(0xFF0E3F34);
  static const accentSoft = Color(0xFFE3EFEA);

  static const bg = Color(0xFFF7F7F2);
  static const surface = Colors.white;
  static const surfaceAlt = Color(0xFFEFEFE8);

  static const ink = Color(0xFF18211F);
  static const muted = Color(0xFF4A5753);
  static const faint = Color(0xFF66726E);
  static const line = Color(0xFFE2E2D8);

  /// Tangerine: counts and highlights, with Ink text on it.
  static const highlight = Color(0xFFF08A3C);

  // Status only, never decoration.
  static const success = Color(0xFF267A4B);
  static const warning = Color(0xFFB45309);
  static const danger = Color(0xFFB42318);
}

class AppSpace {
  static const double xs = 4, sm = 8, md = 12, lg = 16, xl = 24, xxl = 32, xxxl = 40;
}

class AppRadius {
  static const double control = 8, card = 12;
}

class AppBreakpoints {
  /// From here up: a sidebar instead of the bottom bar.
  static const double desktop = 800;

  /// From here up: the sidebar starts expanded.
  static const double wide = 1100;

  /// A content area this wide shows tables instead of cards.
  static const double table = 720;
}

/// Money and quantities line up when every digit is the same width.
const tabularFigures = [FontFeature.tabularFigures()];

class AppTheme {
  static const fontFamily = 'Inter';

  static RoundedRectangleBorder _rounded(double r) => RoundedRectangleBorder(borderRadius: BorderRadius.circular(r));

  static OutlineInputBorder _input(Color color, [double width = 1]) =>
      OutlineInputBorder(borderRadius: BorderRadius.circular(AppRadius.control), borderSide: BorderSide(color: color, width: width));

  static ThemeData get light => ThemeData(
        useMaterial3: true,
        fontFamily: fontFamily,
        scaffoldBackgroundColor: AppColors.bg,
        colorScheme: ColorScheme.fromSeed(
          seedColor: AppColors.accent,
          primary: AppColors.accent,
          surface: AppColors.surface,
          onSurface: AppColors.ink,
          error: AppColors.danger,
        ),
        dividerTheme: const DividerThemeData(color: AppColors.line, space: 1, thickness: 1),
        appBarTheme: const AppBarTheme(
          backgroundColor: AppColors.surface,
          foregroundColor: AppColors.ink,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          scrolledUnderElevation: 0,
          centerTitle: false,
          shape: Border(bottom: BorderSide(color: AppColors.line)),
          titleTextStyle: TextStyle(fontFamily: fontFamily, color: AppColors.ink, fontSize: 20, fontWeight: FontWeight.w600),
        ),
        elevatedButtonTheme: ElevatedButtonThemeData(
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.accent,
            foregroundColor: Colors.white,
            disabledBackgroundColor: AppColors.accent.withValues(alpha: 0.4),
            disabledForegroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            minimumSize: const Size(64, 44),
            elevation: 0,
            shape: _rounded(AppRadius.control),
            textStyle: const TextStyle(fontFamily: fontFamily, fontWeight: FontWeight.w600, fontSize: 15),
          ).copyWith(
            backgroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.disabled)
                ? AppColors.accent.withValues(alpha: 0.4)
                : s.contains(WidgetState.hovered) || s.contains(WidgetState.pressed)
                    ? AppColors.accentHover
                    : AppColors.accent),
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            backgroundColor: AppColors.surface,
            foregroundColor: AppColors.ink,
            side: const BorderSide(color: AppColors.line),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            minimumSize: const Size(64, 44),
            shape: _rounded(AppRadius.control),
            textStyle: const TextStyle(fontFamily: fontFamily, fontWeight: FontWeight.w600, fontSize: 14),
          ),
        ),
        textButtonTheme: TextButtonThemeData(
          style: TextButton.styleFrom(
            foregroundColor: AppColors.accent,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            textStyle: const TextStyle(fontFamily: fontFamily, fontWeight: FontWeight.w600, fontSize: 14),
          ),
        ),
        badgeTheme: const BadgeThemeData(backgroundColor: AppColors.highlight, textColor: AppColors.ink),
        floatingActionButtonTheme: FloatingActionButtonThemeData(
          backgroundColor: AppColors.accent,
          foregroundColor: Colors.white,
          elevation: 2,
          shape: _rounded(AppRadius.card),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: AppColors.surface,
          border: _input(AppColors.line),
          enabledBorder: _input(AppColors.line),
          focusedBorder: _input(AppColors.accent, 1.6),
          errorBorder: _input(AppColors.danger),
          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          labelStyle: const TextStyle(fontFamily: fontFamily, color: AppColors.muted),
          hintStyle: const TextStyle(fontFamily: fontFamily, color: AppColors.muted),
        ),
        chipTheme: ChipThemeData(
          showCheckmark: false,
          color: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? AppColors.ink : AppColors.surface),
          labelStyle: TextStyle(fontFamily: fontFamily, 
            fontSize: 13,
            fontWeight: FontWeight.w500,
            color: WidgetStateColor.resolveWith((s) => s.contains(WidgetState.selected) ? Colors.white : AppColors.ink),
          ),
          side: const BorderSide(color: AppColors.line),
          shape: _rounded(AppRadius.control),
        ),
        cardTheme: CardThemeData(color: AppColors.surface, elevation: 0, shape: _rounded(AppRadius.card)),
        dialogTheme: DialogThemeData(backgroundColor: AppColors.surface, surfaceTintColor: Colors.transparent, shape: _rounded(AppRadius.card)),
        bottomSheetTheme: const BottomSheetThemeData(
          backgroundColor: AppColors.surface,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
        ),
        popupMenuTheme: PopupMenuThemeData(color: AppColors.surface, surfaceTintColor: Colors.transparent, shape: _rounded(12)),
        snackBarTheme: SnackBarThemeData(behavior: SnackBarBehavior.floating, shape: _rounded(12), backgroundColor: AppColors.ink),
      );
}
