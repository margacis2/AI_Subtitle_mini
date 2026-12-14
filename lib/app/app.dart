import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../domain/entities/user_settings.dart';
import '../features/providers.dart';
import 'router.dart';
import 'theme/app_theme.dart';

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
    final isAmoled = settings.brightnessPreference == AppBrightnessPreference.amoled;
    final effectiveThemeMode = isAmoled
        ? ThemeMode.dark
        : switch (settings.brightnessPreference) {
            AppBrightnessPreference.light => ThemeMode.light,
            AppBrightnessPreference.system => ThemeMode.system,
            AppBrightnessPreference.dark || AppBrightnessPreference.amoled => ThemeMode.dark,
          };
    final dark = isAmoled ? AppTheme.amoledDarkTheme : AppTheme.darkTheme;

    return MaterialApp.router(
      title: 'AI Sub Mini',
      debugShowCheckedModeBanner: false,
      scrollBehavior: const AppDesktopScrollBehavior(),
      theme: AppTheme.lightTheme,
      darkTheme: dark,
      themeMode: effectiveThemeMode,
      themeAnimationDuration: const Duration(milliseconds: 240),
      themeAnimationCurve: Curves.easeOutCubic,
      locale: Locale(settings.appLocaleCode),
      routerConfig: appRouter,
    );
  }
}
