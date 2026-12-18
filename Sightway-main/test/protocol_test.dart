import 'dart:io';
import 'dart:typed_data';

import 'package:blind_stick_app/services/bluetooth_service.dart';
import 'package:blind_stick_app/services/stick_reading.dart';
import 'package:blind_stick_app/services/voice_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';

List<int> frame({
  int event = 1,
  int seq = 1,
  int ms = 300,
  int range = 1,
  int cm = 120,
  int flags = 0,
  int sos = 0,
}) {
  final b = ByteData(20);
  b.buffer.asUint8List().setAll(0, [2, range, 1, sos, cm, 0, 0, flags]);
  b.setUint32(8, event, Endian.little);
  b.setUint32(12, ms, Endian.little);
  b.setUint16(16, seq, Endian.little);
  return b.buffer.asUint8List();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('Reports emitted by the real ESP32 sketch in host mode', () {
    final packets = File('test/fixtures/esp32.csv')
        .readAsLinesSync()
        .map(
          (line) =>
              StickReading.parse(line.split(',').map(int.parse).toList())!,
        )
        .toList();
    final w = PacketWindow();
    for (final r in packets) {
      expect(w.accept(r, r.uptime), true);
    }
    expect(packets.length, 29);
    expect(packets.first.pressed, true);
    expect(packets.first.sos, Sos.local);
    expect(packets[9].wet && packets[9].near, true);
    expect(packets[14].centimeters, isNull);
    expect(packets[14].held, true);
    expect(packets[16].range, RangeState.unknown);
    expect(packets.last.water, WaterState.dry);
    expect(packets.last.centimeters, 140);
    expect(packets.last.timeouts, 21);
  });
  test('Strict V2 bounds and sentinels', () {
    for (final bad in [
      <int>[],
      frame().sublist(0, 19),
      [...frame(), 1],
      frame()..[0] = 1,
      frame(range: 5),
      frame(range: 2),
      frame(cm: 151),
      frame(cm: 255),
      frame()..[2] = 5,
      frame(sos: 10),
      frame()..[5] = 5,
      frame()..[6] = 8,
      frame(flags: 64),
    ]) {
      expect(StickReading.parse(bad), isNull, reason: bad.toString());
    }
    for (final n in [0, 49, 50, 99, 100, 150]) {
      final r = StickReading.parse(frame(cm: n))!;
      expect(r.near, n < 50);
      expect(r.caution, n >= 50 && n < 100);
    }
  });
  test('No legacy downgrade on V2 stream, negative readings are unknown', () {
    final src = 'D:-1,W:-1,S:1'.codeUnits;
    expect(StickReading.parse(src), isNull);
    final r = StickReading.parse(src, legacy: true)!;
    expect(r.centimeters, isNull);
    expect(r.water, WaterState.uncertain);
    expect(r.emergency, contains('unknown'));
    for (final s in [
      'D:1,W:0',
      'D:-2,W:0,S:0',
      'D:151,W:1,S:0',
      'D:34,W:1,S:0x',
      'D:2,W:2,S:1',
    ]) {
      expect(StickReading.parse(s.codeUnits, legacy: true), isNull);
    }
    expect(
      StickReading.parse('D:150,W:-1,S:0'.codeUnits, legacy: true)!.centimeters,
      150,
    );
  });
  test('All event states distinct, acceptance is not delivery', () {
    final states = <String>{};
    for (int i = 0; i < 10; i++) {
      final r = StickReading.parse(
        frame(sos: i, event: 0xfedcba98, flags: 63)
          ..[5] = 4
          ..[6] = 5,
      )!;
      expect(r.event, 0xfedcba98);
      expect(
        r.gps && r.storageError && r.calibrated && r.held && r.wet && r.pressed,
        true,
      );
      expect(r.accepted, 5);
      states.add(r.emergency);
      if (i == 3) expect(r.emergency, contains('unconfirmed'));
    }
    expect(states.length, 10);
  });
  test('Wrap, duplicates, reordering and delayed packets', () {
    final w = PacketWindow();
    bool check(int s, int t, int at) =>
        w.accept(StickReading.parse(frame(seq: s, ms: t))!, at);
    expect(check(65535, 0xffffff00, 0), true);
    expect(check(0, 44, 300), true);
    expect(check(0, 44, 500), false);
    expect(check(65535, 100, 560), false);
    expect(check(1, 12, 590), false);
    expect(check(1, 344, 3000), false);
    expect(check(10, 3044, 3050), true);
  });
  testWidgets('Duplicate packets cannot renew a stale reading', (tester) async {
    final v = Voice();
    final s = Stick(v);
    expect(s.receive(frame()), true);
    await tester.pump(const Duration(milliseconds: 1400));
    expect(s.receive(frame()), false);
    expect(s.reading, isNotNull);
    await tester.pump(const Duration(milliseconds: 101));
    expect(s.reading, isNull);
    expect(s.receive(frame(seq: 2, ms: 1800)), true);
    await s.disconnect();
    expect(s.reading, isNull);
    s.dispose();
    v.dispose();
  });
  testWidgets(
    'Voice prioritizes hazards and suppresses duplicates, mute and background',
    (tester) async {
      final log = <String>[];
      const channel = MethodChannel('flutter_tts');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'getVoices') {
          return [
            {'locale': 'en-US', 'name': 'test', 'network_required': '0'},
          ];
        }
        if (call.method == 'speak') log.add(call.arguments.toString());
        return 1;
      });
      final voice = Voice()..setActive(true);
      final r = StickReading.parse(frame(flags: 2, cm: 10))!;
      voice.report(r);
      await tester.pump();
      voice.report(r);
      voice.scene('Car');
      await tester.pump();
      expect(log.length, 1);
      expect(log.first, contains('Obstacle close'));
      expect(log.first, contains('Water detected'));
      voice.setForeground(false);
      voice.report(StickReading.parse(frame(sos: 3))!);
      voice.setForeground(true);
      voice.setActive(false);
      voice.report(r);
      await tester.pump();
      expect(log.length, 1);
      voice.dispose();
      messenger.setMockMethodCallHandler(channel, null);
    },
  );
}
