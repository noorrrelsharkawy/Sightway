import 'dart:io';
import 'package:blind_stick_app/screens/home_screen.dart';
import 'dart:typed_data';

import 'package:blind_stick_app/main.dart';
import 'package:blind_stick_app/services/platform.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  final store = <String, String>{};
  int samples = 0;
  setUp(() {
    store.clear();
    samples = 0;
    binding.defaultBinaryMessenger.setMockMethodCallHandler(Device.api, (
      call,
    ) async {
      if (call.method == 'read') return store[call.arguments];
      if (call.method == 'write') {
        store[call.arguments['key']] = call.arguments['value'];
      }
      if (call.method == 'detect') {
        samples++;
        final out = Float32List(1800);
        out.setAll(0, [0, 0, .3, 1, .9, 0, .2, 0, .8, 1, .82, 5]);
        return out;
      }
      return null;
    });
  });
  Future<void> tap(WidgetTester tester, String label) async {
    final target = find.text(label);
    await tester.scrollUntilVisible(
      target,
      155,
      scrollable: find.byType(Scrollable).first,
      maxScrolls: 35,
    );
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  Future<void> goBack(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Back').first);
    await tester.pumpAndSettle();
  }

  for (final (width, height, scale) in [
    (360, 640, 1.0),
    (360, 640, 1.6),
    (360, 640, 2.0),
    (320, 568, 2.0),
    (640, 360, 1.0),
    (768, 1024, 1.3),
  ]) {
    testWidgets(
      'English layout and navigation at ${width}x$height scale $scale',
      (tester) async {
        tester.view.physicalSize = Size(width.toDouble(), height.toDouble());
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await tester.pumpWidget(const Sightway());
        await tester.pumpAndSettle();
        expect(
          Directionality.of(tester.element(find.text('Welcome!'))),
          TextDirection.ltr,
        );
        expect(find.text('Start Assistance'), findsOneWidget);
        expect(find.text('Assistance Inactive'), findsOneWidget);
        expect(find.text('Test Voice'), findsNothing);
        await tap(tester, 'Camera Detection');
        expect(find.text('Live Camera'), findsOneWidget);
        expect(find.text('Test YOLO on bus.jpg'), findsNothing);
        await tap(tester, 'Save & Open Stream');
        expect(find.textContaining('Choose both files'), findsOneWidget);
        await goBack(tester);
        await tap(tester, 'Settings');
        expect(find.text('Voice Assistance'), findsOneWidget);
        expect(find.text('Test Voice'), findsNothing);
        await tap(tester, 'Diagnostics');
        expect(find.text('Test Voice'), findsOneWidget);
        await tap(tester, 'Test YOLO on bus.jpg');
        expect(samples, 1);
        expect(find.text('Sample check passed'), findsOneWidget);
        expect(find.text('Read Result'), findsOneWidget);
        await goBack(tester);
        await goBack(tester);
        await tap(tester, 'Emergency');
        expect(find.text('Emergency Support'), findsOneWidget);
        await tap(tester, 'Emergency Setup');
        expect(find.textContaining('physical SOS'), findsOneWidget);
        await tester.tap(find.text('Close'));
        await tester.pumpAndSettle();
      },
    );
  }
  testWidgets('Diagnostics cannot inject a sample into camera or home', (
    tester,
  ) async {
    await tester.pumpWidget(const Sightway());
    await tester.pumpAndSettle();
    await tap(tester, 'Settings');
    await tap(tester, 'Diagnostics');
    await tap(tester, 'Test YOLO on bus.jpg');
    expect(find.text('Person on the left'), findsOneWidget);
    expect(find.text('Bus in the center'), findsOneWidget);
    await goBack(tester);
    await tap(tester, 'Diagnostics');
    expect(find.text('Sample check passed'), findsNothing);
    await goBack(tester);
    await goBack(tester);
    expect(find.textContaining('Person on'), findsNothing);
    await tap(tester, 'Camera Detection');
    expect(find.text('Camera not paired'), findsOneWidget);
    expect(find.textContaining('Bus in'), findsNothing);
    expect(find.text('Live detections'), findsNothing);
    expect(samples, 1);
  });
  testWidgets('Active assistance blocks diagnostics and remains on', (
    tester,
  ) async {
    store['voice'] = 'off';
    await tester.pumpWidget(const Sightway());
    await tester.pumpAndSettle();
    await tap(tester, 'Start Assistance');
    await tap(tester, 'Settings');
    await tap(tester, 'Diagnostics');
    expect(find.textContaining('Stop Assistance and close'), findsOneWidget);
    await tap(tester, 'Test YOLO on bus.jpg');
    expect(samples, 0);
    await goBack(tester);
    await goBack(tester);
    expect(find.text('Stop Assistance'), findsOneWidget);
  });
  testWidgets('Mute persists and the SOS shortcut opens status only', (
    tester,
  ) async {
    await tester.pumpWidget(const Sightway());
    await tester.pumpAndSettle();
    await tap(tester, 'Settings');
    await tester.tap(find.text('Voice Assistance'));
    await tester.pumpAndSettle();
    expect(store['voice'], 'off');
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(const Sightway());
    await tester.pumpAndSettle();
    expect(find.textContaining('Voice assistance is off'), findsOneWidget);
    await tester.tap(find.text('SOS').first);
    await tester.pumpAndSettle();
    expect(find.text('No recent SOS data'), findsOneWidget);
    expect(find.text('Get Current Location'), findsOneWidget);
    expect(samples, 0);
  });
  testWidgets('Home renders wet and held alerts and drops expired ESP32 data', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final packets = File('test/fixtures/esp32.csv')
        .readAsLinesSync()
        .map((line) => line.split(',').map(int.parse).toList())
        .toList();
    await tester.pumpWidget(const Sightway());
    await tester.pumpAndSettle();
    final stick = tester.widget<StickCard>(find.byType(StickCard)).stick;
    expect(stick.receive(packets[9]), isTrue);
    await tester.pump();
    expect(find.text('20 cm'), findsOneWidget);
    expect(find.text('Obstacle close.'), findsOneWidget);
    expect(find.text('Water detected'), findsOneWidget);
    expect(find.text('Local alert only. Nothing sent'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 1500));
    expect(find.text('20 cm'), findsNothing);
    expect(find.text('Water detected'), findsNothing);
    expect(find.text('Waiting'), findsNWidgets(3));
    expect(stick.receive(packets[14]), isTrue);
    await tester.pump();
    expect(find.text('No echo'), findsOneWidget);
    expect(find.text('Proximity alert still active.'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 1500));
    expect(find.text('Proximity alert still active.'), findsNothing);
  });
  testWidgets('TalkBack labels and Android action sizes', (tester) async {
    await tester.pumpWidget(const Sightway());
    await tester.pumpAndSettle();
    Future<void> check() async {
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    }

    await check();
    for (final name in ['Camera Detection', 'Settings', 'Emergency']) {
      await tap(tester, name);
      await check();
      if (name == 'Settings') {
        await tap(tester, 'Diagnostics');
        await check();
        await goBack(tester);
      }
      await goBack(tester);
    }
  });
}
