import 'dart:async';
import 'dart:io';
import 'package:flutter/services.dart';

class ForegroundServiceBridge {
  static final ForegroundServiceBridge _instance = ForegroundServiceBridge._internal();
  factory ForegroundServiceBridge() => _instance;
  ForegroundServiceBridge._internal();

  static const MethodChannel _channel = MethodChannel('com.aisubtitle.ai_sub_mini/service');
  static const EventChannel _events = EventChannel('com.aisubtitle.ai_sub_mini/service_events');

  StreamSubscription? _eventSub;

  void listenCancelEvents(void Function() onCancelRequested) {
    if (!Platform.isAndroid) return;
    _eventSub?.cancel();
    try {
      _eventSub = _events.receiveBroadcastStream().listen((event) {
        if (event == 'cancel_requested') {
          onCancelRequested();
        }
      }, onError: (_) {});
    } catch (_) {}
  }

  Future<void> startOrUpdate({
    required String title,
    required String stage,
    int progressPercent = -1,
  }) async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod('startOrUpdate', {
        'title': title,
        'stage': stage,
        'progress': progressPercent.clamp(-1, 100),
      });
    } catch (_) {}
  }

  Future<void> stop() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod('stop');
    } catch (_) {}
  }

  void dispose() {
    _eventSub?.cancel();
    _eventSub = null;
  }
}
