import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app_haptics.dart';

/// Shared helper to open external HTTPS URLs cleanly across Android and desktop
/// without duplicating MethodChannel/Process boilerplate across screens.
class ExternalUrlLauncher {
  ExternalUrlLauncher._();

  static const MethodChannel _hwChannel =
      MethodChannel('com.aisubtitle.ai_sub_mini/hardware');

  static Future<void> openUrl(BuildContext context, String url) async {
    AppHaptics.light();
    try {
      if (Platform.isAndroid) {
        await _hwChannel.invokeMethod('openExternalUrl', {'url': url});
      } else if (Platform.isWindows) {
        await Process.run('cmd', ['/c', 'start', '', url]);
      } else if (Platform.isLinux) {
        await Process.run('xdg-open', [url]);
      } else if (Platform.isMacOS) {
        await Process.run('open', [url]);
      }
    } catch (e) {
      await Clipboard.setData(ClipboardData(text: url));
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Could not launch browser ($e). URL copied to clipboard.',
            ),
          ),
        );
      }
    }
  }

  static Future<void> copyUrl(BuildContext context, String url) async {
    AppHaptics.selection();
    await Clipboard.setData(ClipboardData(text: url));
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('URL copied to clipboard')),
      );
    }
  }
}
