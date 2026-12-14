import 'package:flutter/services.dart';

/// Centralized haptic feedback utility respecting the user's Settings toggle.
class AppHaptics {
  AppHaptics._();

  /// Synced from [UserSettings.enableHaptics]. Defaults to true.
  static bool enabled = true;

  static void selection() {
    if (!enabled) return;
    try {
      HapticFeedback.selectionClick();
    } catch (_) {}
  }

  static void light() {
    if (!enabled) return;
    try {
      HapticFeedback.lightImpact();
    } catch (_) {}
  }

  static void medium() {
    if (!enabled) return;
    try {
      HapticFeedback.mediumImpact();
    } catch (_) {}
  }

  static void heavy() {
    if (!enabled) return;
    try {
      HapticFeedback.heavyImpact();
    } catch (_) {}
  }

  static void vibrate() {
    if (!enabled) return;
    try {
      HapticFeedback.vibrate();
    } catch (_) {}
  }
}
