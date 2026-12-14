import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'app/app.dart';
import 'core/utils/app_haptics.dart';
import 'domain/entities/user_settings.dart';
import 'domain/services/job_scheduler.dart';
import 'features/providers.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await LiquidGlassWidgets.initialize(
      warmUpMode: GlassWarmUpMode.auto,
    );
  } catch (_) {}
  try {
    final prefs = await SharedPreferences.getInstance();
    final str = prefs.getString('user_settings');
    if (str != null) {
      final loaded = UserSettings.fromMap(jsonDecode(str));
      UserSettingsNotifier.preloadedInitial = loaded;
      AppHaptics.enabled = loaded.enableHaptics;
    }
  } catch (_) {}
  try {
    await JobScheduler().recoverOrphanedJobs();
  } catch (_) {}
  runApp(
    const ProviderScope(
      child: AISubMiniApp(),
    ),
  );
}
