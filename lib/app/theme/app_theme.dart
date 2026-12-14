import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'app_tokens.dart';
import 'liquid_glass_chrome.dart';

class AppTheme {
  AppTheme._();

  static ThemeData get darkTheme {
    const scheme = ColorScheme.dark(
      primary: AppTokens.brandPrimaryLight,
      onPrimary: Colors.white,
      primaryContainer: Color(0xFF1E1B4B),
      onPrimaryContainer: Color(0xFFC7D2FE),
      secondary: AppTokens.brandAccent,
      onSecondary: Colors.white,
      secondaryContainer: Color(0xFF0C4A6E),
      onSecondaryContainer: Color(0xFFE0F2FE),
      surface: AppTokens.darkSurface,
      surfaceContainerHighest: AppTokens.darkSurfaceElevated,
      onSurface: Color(0xFFF1F5F9),
      onSurfaceVariant: Color(0xFF94A3B8),
      outline: AppTokens.darkDivider,
      outlineVariant: Color(0xFF283548),
      error: AppTokens.danger,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: scheme,
      scaffoldBackgroundColor: AppTokens.darkBg,
      dividerTheme: const DividerThemeData(
        color: AppTokens.darkDivider,
        thickness: 1,
        space: 1,
      ),
      cardTheme: CardThemeData(
        color: AppTokens.darkSurface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTokens.radiusLg),
          side: const BorderSide(color: AppTokens.darkDivider, width: 1),
        ),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: AppTokens.darkBg,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          color: Color(0xFFF8FAFC),
          fontSize: 19,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.3,
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: AppTokens.darkSurface,
        surfaceTintColor: Colors.transparent,
        indicatorColor: AppTokens.brandPrimaryLight.withAlpha(42),
        height: 68,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        iconTheme: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return const IconThemeData(color: AppTokens.brandPrimaryLight, size: 22);
          }
          return const IconThemeData(color: Color(0xFF64748B), size: 22);
        }),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return const TextStyle(color: AppTokens.brandPrimaryLight, fontWeight: FontWeight.w700, fontSize: 11);
          }
          return const TextStyle(color: Color(0xFF94A3B8), fontWeight: FontWeight.w500, fontSize: 11);
        }),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: AppTokens.brandPrimary,
          foregroundColor: Colors.white,
          minimumSize: const Size(48, 46),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppTokens.radiusMd)),
          textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: const Color(0xFFE2E8F0),
          side: const BorderSide(color: AppTokens.darkDivider),
          minimumSize: const Size(48, 44),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppTokens.radiusMd)),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppTokens.darkSurface,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppTokens.radiusMd),
          borderSide: const BorderSide(color: AppTokens.darkDivider),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppTokens.radiusMd),
          borderSide: const BorderSide(color: AppTokens.darkDivider),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppTokens.radiusMd),
          borderSide: const BorderSide(color: AppTokens.brandPrimaryLight, width: 1.8),
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      ),
      listTileTheme: const ListTileThemeData(
        minVerticalPadding: 10,
        contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 2),
      ),
    );
  }

  static ThemeData get lightTheme {
    const scheme = ColorScheme.light(
      primary: AppTokens.brandPrimary,
      onPrimary: Colors.white,
      primaryContainer: Color(0xFFE0E7FF),
      onPrimaryContainer: Color(0xFF3730A3),
      secondary: AppTokens.brandAccent,
      onSecondary: Colors.white,
      secondaryContainer: Color(0xFFE0F2FE),
      onSecondaryContainer: Color(0xFF075985),
      surface: AppTokens.lightSurface,
      surfaceContainerHighest: AppTokens.lightSurfaceElevated,
      onSurface: Color(0xFF0F172A),
      onSurfaceVariant: Color(0xFF475569),
      outline: AppTokens.lightDivider,
      outlineVariant: Color(0xFFCBD5E1),
      error: AppTokens.danger,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      colorScheme: scheme,
      scaffoldBackgroundColor: AppTokens.lightBg,
      dividerTheme: const DividerThemeData(
        color: AppTokens.lightDivider,
        thickness: 1,
        space: 1,
      ),
      cardTheme: CardThemeData(
        color: AppTokens.lightSurface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTokens.radiusLg),
          side: const BorderSide(color: AppTokens.lightDivider, width: 1),
        ),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: AppTokens.lightBg,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          color: Color(0xFF0F172A),
          fontSize: 19,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.3,
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: AppTokens.lightSurface,
        surfaceTintColor: Colors.transparent,
        indicatorColor: AppTokens.brandPrimary.withAlpha(30),
        height: 68,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: AppTokens.brandPrimary,
          foregroundColor: Colors.white,
          minimumSize: const Size(48, 46),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppTokens.radiusMd)),
          textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: const Color(0xFF1E293B),
          side: const BorderSide(color: AppTokens.lightDivider),
          minimumSize: const Size(48, 44),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppTokens.radiusMd)),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppTokens.lightSurface,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppTokens.radiusMd),
          borderSide: const BorderSide(color: AppTokens.lightDivider),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppTokens.radiusMd),
          borderSide: const BorderSide(color: AppTokens.lightDivider),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppTokens.radiusMd),
          borderSide: const BorderSide(color: AppTokens.brandPrimary, width: 1.8),
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      ),
    );
  }

  /// True AMOLED Black Material 3 dark theme for OLED battery savings.
  static ThemeData get amoledDarkTheme {
    final base = darkTheme;
    return base.copyWith(
      scaffoldBackgroundColor: Colors.black,
      colorScheme: base.colorScheme.copyWith(
        surface: const Color(0xFF060608),
        surfaceContainerHighest: const Color(0xFF121216),
      ),
      appBarTheme: base.appBarTheme.copyWith(
        backgroundColor: Colors.black,
      ),
      navigationBarTheme: base.navigationBarTheme.copyWith(
        backgroundColor: const Color(0xFF08080A),
      ),
      cardTheme: CardThemeData(
        color: const Color(0xFF0A0A0E),
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTokens.radiusLg),
          side: const BorderSide(color: Color(0xFF1F2430), width: 1),
        ),
      ),
      dialogTheme: const DialogThemeData(
        backgroundColor: Color(0xFF0C0C10),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: Color(0xFF0A0A0E),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),
      extensions: const [LiquidGlassThemeConfig(enabled: false, isAmoled: true)],
    );
  }

  /// Resolves the active [ThemeData] applying Apple Liquid Glass surfaces
  /// globally across every screen, card, app bar, sheet, and dialog when
  /// [useLiquidGlass] is true.
  static ThemeData themeFor({
    required bool isDark,
    required bool isAmoled,
    required bool useLiquidGlass,
  }) {
    final base = !isDark
        ? lightTheme
        : (isAmoled ? amoledDarkTheme : darkTheme);

    if (!useLiquidGlass) {
      return base.copyWith(
        extensions: [
          LiquidGlassThemeConfig(enabled: false, isAmoled: isAmoled),
        ],
      );
    }

    final cardFill = isDark
        ? (isAmoled
            ? Colors.white.withValues(alpha: 0.065)
            : Colors.white.withValues(alpha: 0.09))
        : Colors.white.withValues(alpha: 0.62);
    final rimColor = isDark
        ? Colors.white.withValues(alpha: isAmoled ? 0.16 : 0.22)
        : Colors.white.withValues(alpha: 0.90);
    final sheetFill = isDark
        ? (isAmoled ? const Color(0xEA0B0D14) : const Color(0xE8131A2C))
        : const Color(0xECFFFFFF);
    final inputFill = isDark
        ? Colors.white.withValues(alpha: 0.07)
        : Colors.white.withValues(alpha: 0.68);

    return base.copyWith(
      scaffoldBackgroundColor: Colors.transparent,
      appBarTheme: base.appBarTheme.copyWith(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
      ),
      cardTheme: CardThemeData(
        color: cardFill,
        elevation: 0,
        margin: EdgeInsets.zero,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: rimColor, width: 1.0),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: sheetFill,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(color: rimColor, width: 1.0),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: sheetFill,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          side: BorderSide(color: rimColor, width: 0.9),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: sheetFill,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: rimColor, width: 0.9),
        ),
      ),
      navigationBarTheme: base.navigationBarTheme.copyWith(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
      ),
      inputDecorationTheme: base.inputDecorationTheme.copyWith(
        fillColor: inputFill,
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppTokens.radiusMd),
          borderSide: BorderSide(color: rimColor, width: 1.0),
        ),
      ),
      chipTheme: base.chipTheme.copyWith(
        backgroundColor: cardFill,
        side: BorderSide(color: rimColor, width: 0.9),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(999),
        ),
      ),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: GlassPageTransitionsBuilder(),
          TargetPlatform.iOS: GlassPageTransitionsBuilder(),
          TargetPlatform.windows: GlassPageTransitionsBuilder(),
          TargetPlatform.linux: GlassPageTransitionsBuilder(),
          TargetPlatform.macOS: GlassPageTransitionsBuilder(),
        },
      ),
      extensions: [
        LiquidGlassThemeConfig(enabled: true, isAmoled: isAmoled),
      ],
    );
  }
}
