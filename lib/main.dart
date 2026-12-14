import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'app/app.dart';
import 'domain/entities/user_settings.dart';
import 'domain/services/job_scheduler.dart';
import 'features/providers.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    final prefs = await SharedPreferences.getInstance();
    final str = prefs.getString('user_settings');
    if (str != null) {
      UserSettingsNotifier.preloadedInitial = UserSettings.fromMap(jsonDecode(str));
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
