import 'dart:io';
import 'package:flutter/services.dart';

class SecureStorageService {
  static final SecureStorageService _instance = SecureStorageService._internal();
  factory SecureStorageService() => _instance;
  SecureStorageService._internal();

  static const MethodChannel _channel = MethodChannel('com.aisubtitle.ai_sub_mini/secure');
  final Map<String, String> _memoryFallback = {};

  Future<void> writeSecret(String key, String value) async {
    if (Platform.isAndroid) {
      try {
        await _channel.invokeMethod('writeSecret', {'key': key, 'value': value});
        return;
      } catch (_) {}
    }
    _memoryFallback[key] = value;
  }

  Future<String?> readSecret(String key) async {
    if (Platform.isAndroid) {
      try {
        return await _channel.invokeMethod<String>('readSecret', {'key': key});
      } catch (_) {}
    }
    return _memoryFallback[key];
  }

  Future<void> deleteSecret(String key) async {
    if (Platform.isAndroid) {
      try {
        await _channel.invokeMethod('deleteSecret', {'key': key});
        return;
      } catch (_) {}
    }
    _memoryFallback.remove(key);
  }
}
