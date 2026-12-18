import 'dart:async';
import 'dart:typed_data';

import 'package:blind_stick_app/services/camera_service.dart';
import 'package:blind_stick_app/services/platform.dart';
import 'package:blind_stick_app/services/voice_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final b = TestWidgetsFlutterBinding.ensureInitialized();
  late Voice voice;
  late Camera cam;
  late StreamController<Uint8List> frames;
  late Completer<Float32List> inference;
  late int calls;
  final picture = Uint8List.fromList([255, 216, 255, 217]);
  final result = Float32List(1800)..setAll(0, [0, 0, 1, 1, .95, 0]);
  setUp(() {
    calls = 0;
    frames = StreamController<Uint8List>.broadcast();
    voice = Voice();
    cam = Camera(voice, frameSource: () => frames.stream);
    b.defaultBinaryMessenger.setMockMethodCallHandler(Device.api, (call) async {
      if (call.method == 'detect') {
        calls++;
        return inference.future;
      }
      return null;
    });
  });
  tearDown(() async {
    cam.dispose();
    voice.dispose();
    await frames.close();
    b.defaultBinaryMessenger.setMockMethodCallHandler(Device.api, null);
  });
  testWidgets(
    'Dropping camera cancels late detections and limits outstanding work',
    (tester) async {
      inference = Completer<Float32List>();
      cam.start();
      frames.add(picture);
      frames.add(picture);
      await tester.pump();
      expect(calls, 1);
      cam.stop();
      inference.complete(result);
      await tester.pump();
      expect(cam.frame, isNull);
      expect(cam.analysis, isNull);
      expect(cam.running, false);
    },
  );
  testWidgets('Stale image expires and stream retries are cancelled on stop', (
    tester,
  ) async {
    inference = Completer<Float32List>();
    cam.start();
    inference.complete(result);
    frames.add(picture);
    await tester.pump();
    expect(cam.analysis, 'Person in the center');
    await tester.pump(const Duration(seconds: 2));
    expect(cam.frame, isNull);
    expect(cam.analysis, isNot(contains('Person')));
    await tester.pump(const Duration(seconds: 1));
    expect(cam.message, contains('attempt'));
    cam.stop();
    await tester.pump(const Duration(seconds: 8));
    expect(cam.running, false);
    expect(frames.hasListener, false);
  });
  testWidgets('Model errors visible and session closed on failure', (
    tester,
  ) async {
    inference = Completer<Float32List>();
    cam.start();
    frames.add(picture);
    await tester.pump();
    inference.completeError(StateError('simulated inference failure'));
    await tester.pump();
    expect(cam.message, contains('Image processing failed'));
    expect(cam.running, false);
    expect(cam.frame, isNull);
    expect(cam.analysis, isNull);
  });
}
