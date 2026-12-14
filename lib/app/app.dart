import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import '../core/utils/app_haptics.dart';
import '../domain/entities/user_settings.dart';
import '../features/providers.dart';
import 'router.dart';
import 'theme/app_theme.dart';
import 'theme/liquid_glass_chrome.dart';

class AppDesktopScrollBehavior extends MaterialScrollBehavior {
  const AppDesktopScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => {
        PointerDeviceKind.touch,
        PointerDeviceKind.mouse,
        PointerDeviceKind.trackpad,
        PointerDeviceKind.stylus,
        PointerDeviceKind.unknown,
      };

  @override
  Widget buildScrollbar(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) {
    switch (getPlatform(context)) {
      case TargetPlatform.linux:
      case TargetPlatform.macOS:
      case TargetPlatform.windows:
        return Scrollbar(
          controller: details.controller,
          thumbVisibility: false,
          interactive: true,
          child: child,
        );
      case TargetPlatform.android:
      case TargetPlatform.fuchsia:
      case TargetPlatform.iOS:
        return child;
    }
  }
}

class AISubMiniApp extends ConsumerWidget {
  const AISubMiniApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    AppHaptics.enabled = settings.enableHaptics;

    final isAmoled =
        settings.brightnessPreference == AppBrightnessPreference.amoled;
    final effectiveThemeMode = isAmoled
        ? ThemeMode.dark
        : switch (settings.brightnessPreference) {
            AppBrightnessPreference.light => ThemeMode.light,
            AppBrightnessPreference.system => ThemeMode.system,
            AppBrightnessPreference.dark ||
            AppBrightnessPreference.amoled =>
              ThemeMode.dark,
          };

    final light = AppTheme.themeFor(
      isDark: false,
      isAmoled: false,
      useLiquidGlass: settings.useLiquidGlass,
    );
    final dark = AppTheme.themeFor(
      isDark: true,
      isAmoled: isAmoled,
      useLiquidGlass: settings.useLiquidGlass,
    );

    return LiquidGlassWidgets.wrap(
      adaptiveQuality: true,
      respectSystemAccessibility: true,
      brightnessResolver: Theme.maybeBrightnessOf,
      theme: const GlassThemeData.ios27(),
      child: MaterialApp.router(
        title: 'AI Sub Mini',
        debugShowCheckedModeBanner: false,
        scrollBehavior: const AppDesktopScrollBehavior(),
        theme: light,
        darkTheme: dark,
        themeMode: effectiveThemeMode,
        themeAnimationDuration: const Duration(milliseconds: 240),
        themeAnimationCurve: Curves.easeOutCubic,
        locale: Locale(settings.appLocaleCode),
        routerConfig: appRouter,
        builder: (context, child) => LiquidGlassBackdropHost(
          enabled: settings.useLiquidGlass,
          isAmoled: isAmoled,
          child: child ?? const SizedBox.shrink(),
        ),
      ),
    );
  }
}
