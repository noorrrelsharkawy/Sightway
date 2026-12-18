import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../services/bluetooth_service.dart';
import '../services/camera_service.dart';
import '../services/detections.dart';
import '../services/platform.dart';
import '../services/voice_service.dart';
import 'style.dart';

/// Only this route loads the bundled sample. Results are scoped to its lifetime.
class DiagnosticsScreen extends StatefulWidget {
  final Stick stick;
  final Camera camera;
  final Voice voice;
  const DiagnosticsScreen({
    super.key,
    required this.stick,
    required this.camera,
    required this.voice,
  });
  @override
  State<DiagnosticsScreen> createState() => _DiagnosticsScreenState();
}

class _DiagnosticsScreenState extends State<DiagnosticsScreen>
    with WidgetsBindingObserver {
  int generation = 0;
  List<Detection>? sample;
  bool busy = false;
  String? failure;
  bool get blocked =>
      widget.camera.running || widget.camera.busy || widget.voice.active;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    generation++;
    widget.voice.stopPreview();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      generation++;
      setState(() {
        sample = null;
        failure = null;
        busy = false;
      });
    }
  }

  Future<void> _run() async {
    if (busy || blocked) return;
    final run = ++generation;
    widget.voice.stopPreview();
    setState(() {
      busy = true;
      sample = null;
      failure = null;
    });
    try {
      final data = await rootBundle.load('assets/test_images/bus.jpg');
      if (!mounted || generation != run || blocked) return;
      final output = await Device.detect(Uint8List.sublistView(data));
      if (!mounted || generation != run || blocked) return;
      sample = Detection.decode(output);
    } catch (_) {
      if (mounted && generation == run) {
        failure =
            'The model could not process the sample. Close the app and try again.';
      }
    } finally {
      if (!widget.camera.running) {
        try {
          await Device.release();
        } catch (_) {}
      }
      if (mounted && generation == run) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([widget.voice, widget.camera, widget.stick]),
    builder: (ctx, _) {
      final voice = widget.voice, r = widget.stick.reading, items = sample;
      final passed =
          items != null &&
          items.any((d) => d.label == 'Person') &&
          items.any((d) => d.label == 'Bus');
      final canSpeak = !blocked && !busy && voice.enabled;
      return PageShell('Diagnostics', [
        card([
          heading('Device checks'),
          small,
          const Text(
            'The sample stays on this page. It cannot replace live readings or trigger SOS.',
            style: body,
          ),
          if (blocked) ...[
            gap,
            info(
              'Stop Assistance and close the live camera before running checks.',
              warning: true,
            ),
          ],
        ], color: sky),
        sectionLabel('Voice test'),
        card([
          Text(
            voice.enabled
                ? 'English voice  •  Speed ${voice.rate.toStringAsFixed(2)}'
                : 'Enable Voice Assistance in Settings first.',
            style: body,
          ),
          gap,
          action(
            'Test Voice',
            Icons.volume_up_rounded,
            canSpeak
                ? () => voice.preview(
                    'Welcome to Sightway. Voice assistance is ready.',
                  )
                : null,
          ),
          if (voice.issue != null) ...[
            gap,
            Semantics(
              liveRegion: true,
              child: info(voice.issue!, warning: true),
            ),
          ],
        ]),
        sectionLabel('YOLO Test'),
        card([
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Image.asset(
                  'assets/test_images/bus.jpg',
                  width: 78,
                  height: 94,
                  cacheWidth: 220,
                  fit: BoxFit.cover,
                  semanticLabel: 'Sample photograph of people near a bus',
                ),
              ),
              const SizedBox(width: 14),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Sample image', style: strong),
                    small,
                    Text('bus.jpg', style: note),
                    Text('Look for people and a bus.', style: note),
                  ],
                ),
              ),
            ],
          ),
          gap,
          action(
            busy ? 'Testing…' : 'Test YOLO on bus.jpg',
            Icons.image_search_rounded,
            busy || blocked ? null : _run,
          ),
          if (busy) ...[
            gap,
            const LinearProgressIndicator(semanticsLabel: 'Analyzing sample'),
          ],
          if (failure != null) ...[
            gap,
            Semantics(liveRegion: true, child: info(failure!, warning: true)),
          ],
          if (items != null) ...[
            rule,
            Semantics(
              liveRegion: true,
              child: Text(
                passed ? 'Sample check passed' : 'Unexpected sample result',
                style: strong.copyWith(color: passed ? teal : amber),
              ),
            ),
            small,
            Text('${items.length} objects detected', style: note),
            for (final d in items)
              metric(d.title, '${(d.score * 100).round()}%'),
            small,
            action(
              'Read Result',
              Icons.record_voice_over_outlined,
              canSpeak
                  ? () => voice.preview(
                      'Sample image. ${items.length} objects detected. ${items.map((d) => d.title).join('. ')}',
                    )
                  : null,
              outline: true,
            ),
          ],
        ]),
        sectionLabel('Stick diagnostics'),
        card([
          const Text('Read-only sensor data', style: strong),
          small,
          Text(widget.stick.message, style: note),
          if (r != null) ...[
            rule,
            metric('Protocol', r.legacy ? 'Legacy' : 'BLE v2'),
            metric('Range sensor', r.range.name),
            metric('Water sensor', r.water.name),
            if (!r.legacy) ...[
              metric('Custom calibration', r.calibrated ? 'Yes' : 'No'),
              metric('Report sequence', '${r.sequence}'),
              metric('Echo timeouts (16-bit)', '${r.timeouts}'),
              metric('Board uptime', '${r.uptime ~/ 1000} s'),
              metric('Storage error', r.storageError ? 'Yes' : 'No'),
            ],
          ] else ...[
            small,
            const Text(
              'Connect the stick from Home to inspect live reports.',
              style: note,
            ),
          ],
        ]),
      ]);
    },
  );
}
