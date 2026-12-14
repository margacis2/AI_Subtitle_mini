import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../domain/entities/user_settings.dart';
import '../features/providers.dart';
import 'router.dart';
import 'theme/app_theme.dart';

class AISubMiniApp extends ConsumerWidget {
  const AISubMiniApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final isLiquid = settings.themeStyle == AppThemeStyle.liquidGlass;

    return MaterialApp.router(
      title: 'AI Sub Mini',
      debugShowCheckedModeBanner: false,
      theme: isLiquid ? AppTheme.liquidGlassLightTheme : AppTheme.lightTheme,
      darkTheme: isLiquid ? AppTheme.liquidGlassDarkTheme : AppTheme.darkTheme,
      themeMode: settings.themeMode,
      locale: Locale(settings.appLocaleCode),
      routerConfig: appRouter,
    );
  }
}
