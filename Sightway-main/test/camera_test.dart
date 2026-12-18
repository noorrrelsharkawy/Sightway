import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:blind_stick_app/services/camera_protocol.dart';
import 'package:blind_stick_app/services/detections.dart';

void main() {
  const jpg = [255, 216, 7, 255, 217];
  List<int> part(String len) => [
    ...ascii.encode(
      '\r\n--frame\r\nContent-Type: image/jpeg\r\nContent-Length: $len\r\n\r\n',
    ),
    ...jpg,
  ];
  test('Two JPEGs in one chunk and one byte at a time', () async {
    final data = [...part('5'), ...part('5')];
    for (final input in [
      [data],
      data.map((v) => [v]),
    ]) {
      expect(await parseFrames(Stream.fromIterable(input)).toList(), [
        jpg,
        jpg,
      ]);
    }
  });
  test('Reject a malformed, truncated or oversized payload', () async {
    for (final data in [
      part('6'),
      part('0'),
      part('5')..removeLast(),
      part('5')..last = 0,
      part('999999'),
      List.filled(600, 65),
    ]) {
      await expectLater(
        parseFrames(Stream.value(data)).toList(),
        throwsFormatException,
      );
    }
  });
  test('Private camera IP only, no URL tricks or extra headers', () {
    for (final s in [
      '8.8.8.8',
      '172.32.0.1',
      '127.0.0.1',
      '192.168.1.1/path',
      'https://10.0.0.1',
      '10.0.0.1:8443',
      '10.1.1.1@other',
      '::1',
    ]) {
      expect(() => CameraConfig.validateIp(s), throwsFormatException);
    }
    for (final s in ['192.168.1.20', '10.0.0.1', '172.31.0.1']) {
      expect(CameraConfig.validateIp(s), s);
    }
    final h = 'Authorization: Bearer ${'a' * 64}';
    expect(CameraConfig.validateHeader('$h\n').length, 64);
    for (final x in [
      '$h\r\nExtra: value',
      h.substring(1),
      h.substring(0, h.length - 1),
    ]) {
      expect(() => CameraConfig.validateHeader(x), throwsFormatException);
    }
    expect(
      () => CameraConfig.validatePem('-----BEGIN PRIVATE KEY-----'),
      throwsFormatException,
    );
  });
  test('YOLO class order, score, direction, invalid boxes and empty frame', () {
    final y = List<double>.filled(1800, 0);
    y.setAll(0, [
      0,
      0,
      .22,
      1,
      .8,
      0,
      .2,
      0,
      .8,
      1,
      .9,
      5,
      .76,
      0,
      1,
      1,
      .51,
      0,
    ]);
    final d = Detection.decode(y);
    expect(Detection.labels.length, 80);
    expect(d.map((e) => e.title), [
      'Bus in the center',
      'Person on the left',
      'Person on the right',
    ]);
    y[4] = double.nan;
    y[11] = 80;
    y[16] = .4;
    expect(Detection.decode(y), isEmpty);
    expect(Detection.decode(List.filled(1800, 0)), isEmpty);
    expect(() => Detection.decode([1]), throwsFormatException);
  });
}
