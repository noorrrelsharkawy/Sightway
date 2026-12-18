import 'dart:typed_data';

import 'package:flutter/services.dart';

class Device {
  static const api = MethodChannel('org.sightway.companion/device');
  static Future<String?> read(String key) =>
      api.invokeMethod<String>('read', key);
  static Future<void> write(String key, String? value) =>
      api.invokeMethod<void>('write', {'key': key, 'value': value});
  static Future<String?> pick() => api.invokeMethod<String>('pick');
  static Future<int> sdk() async => (await api.invokeMethod<int>('sdk'))!;
  static Future<Float32List> detect(Uint8List jpeg) async =>
      (await api.invokeMethod<Float32List>('detect', jpeg))!;
  static Future<void> release() => api.invokeMethod<void>('release');
}
