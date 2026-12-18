import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';

import '../services/bluetooth_service.dart';
import '../services/camera_service.dart';
import '../services/voice_service.dart';
import '../services/stick_reading.dart';
import 'assistance_card.dart';
import 'camera_screen.dart';
import 'settings_screen.dart';
import 'emergency_screen.dart';
import 'style.dart';

class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> with WidgetsBindingObserver {
  final Voice voice = Voice();
  late final Stick stick = Stick(voice);
  late final Camera camera = Camera(voice);
  bool ready = false, resumeCamera = false, loadFailed = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _restore();
  }

  Future<void> _restore() async {
    try {
      await Future.wait([voice.load(), stick.load(), camera.load()]);
    } catch (_) {
      loadFailed = true;
    }
    if (mounted) setState(() => ready = true);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      voice.setForeground(false);
      stick.foreground(false);
      resumeCamera = camera.running;
      if (camera.running) camera.stop();
    } else if (state == AppLifecycleState.resumed) {
      voice.setForeground(true);
      stick.foreground(true);
      if (resumeCamera) {
        camera.start();
        resumeCamera = false;
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    voice.setForeground(false);
    stick.dispose();
    camera.dispose();
    voice.dispose();
    super.dispose();
  }

  void _assist() {
    voice.setActive(!voice.active);
    if (voice.active) {
      final reading = stick.reading;
      if (reading != null) voice.report(reading);
      if (camera.config != null) camera.start();
      voice.say(
        reading == null
            ? 'Assistance started. No stick readings.'
            : 'Assistance started.',
        Priority.message,
      );
    } else {
      if (camera.running) camera.stop();
      voice.say('Assistance stopped.', Priority.message, manual: true);
    }
  }

  void _emergency() => open(context, EmergencyScreen(stick: stick));
  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: ListenableBuilder(
        listenable: Listenable.merge([voice, stick, camera]),
        builder: (ctx, _) => scrollPage([
          Row(
            children: [
              const Expanded(child: Wordmark()),
              const SizedBox(width: 8),
              Semantics(
                label: 'Emergency assistance',
                button: true,
                excludeSemantics: true,
                onTap: _emergency,
                child: TextButton(
                  onPressed: _emergency,
                  style: TextButton.styleFrom(
                    backgroundColor: rose,
                    foregroundColor: red,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  child: const Text(
                    'SOS',
                    style: TextStyle(fontWeight: FontWeight.w900, fontSize: 17),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 22),
          heading(
            'Welcome!',
            style: title.copyWith(fontSize: 30, letterSpacing: -1),
          ),
          const SizedBox(height: 3),
          const Text('Your smart mobility companion', style: note),
          gap,
          AssistanceCard(
            active: voice.active,
            sound: voice.enabled,
            connected: stick.reading != null,
            toggle: ready ? _assist : null,
          ),
          if (loadFailed) ...[
            small,
            info('Some preferences could not be loaded.', warning: true),
          ],
          if (voice.issue != null) ...[
            small,
            info(voice.issue!, warning: true),
          ],
          if (camera.running || (voice.active && camera.config != null)) ...[
            small,
            Semantics(
              liveRegion: true,
              child: info(camera.message, icon: Icons.videocam_outlined),
            ),
          ],
          sectionLabel('Blind Stick Connection'),
          StickCard(stick: stick, ready: ready),
          sectionLabel('Main Features'),
          entry(
            'Camera Detection',
            'View the live feed and detections',
            Icons.videocam_outlined,
            () => open(context, CameraScreen(camera: camera, voice: voice)),
          ),
          const SizedBox(height: 10),
          entry(
            'Settings',
            'Manage voice and device preferences',
            Icons.tune_rounded,
            () => open(
              context,
              SettingsScreen(stick: stick, voice: voice, camera: camera),
            ),
            color: blue,
            fill: sky,
          ),
          const SizedBox(height: 10),
          entry(
            'Emergency',
            'Check SOS status and your location',
            Icons.sos_rounded,
            _emergency,
            color: red,
            fill: rose,
          ),
          gap,
          info(
            'Keep the app open for spoken alerts. Silence does not mean the path is clear.',
          ),
        ], id: 'home'),
      ),
    ),
  );
}

class StickCard extends StatelessWidget {
  const StickCard({super.key, required this.stick, required this.ready});
  final Stick stick;
  final bool ready;
  Future<String?> _choose(BuildContext context, List<String> ids) async {
    if (!context.mounted) return null;
    return showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Choose your stick'),
        children: [
          for (final id in ids)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, id),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Text('BlindStick\n$id', style: body),
              ),
            ),
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
  }

  void _help(BuildContext context) => showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      scrollable: true,
      title: const Text('Pair your stick'),
      content: const Text(
        '1. Connect the stick to a computer and open Serial Monitor at 115200 baud.\n\n2. Send PAIR followed by Enter. Within 60 seconds, tap Connect Blind Stick and choose your device.\n\n3. Enter the six-digit code from the monitor in the Android prompt. Keep this code private.\n\nAllow Nearby devices. Android 11 and earlier also require location for scanning.',
        style: body,
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Close'),
        ),
      ],
    ),
  );
  @override
  Widget build(BuildContext context) {
    final r = stick.reading;
    final items = [
      (
        Icons.straighten_rounded,
        'Distance',
        r?.distance ?? 'Waiting',
        r?.near == true || r?.caution == true,
      ),
      (
        Icons.water_drop_outlined,
        'Water Sensor',
        r?.moisture ?? 'Waiting',
        r?.wet == true ||
            r?.water == WaterState.rail ||
            r?.water == WaterState.rising,
      ),
      (
        Icons.sos_rounded,
        'SOS Status',
        r == null
            ? 'Waiting'
            : r.legacy
            ? (r.pressed ? 'Signal' : 'Unknown')
            : r.sos == Sos.idle && !r.pressed
            ? 'Inactive'
            : r.sos == Sos.pending
            ? 'Pending'
            : r.sos == Sos.local
            ? 'Local only'
            : r.sos == Sos.accepted
            ? 'Accepted'
            : 'Check SOS',
        r != null && (r.sos != Sos.idle || r.pressed || r.storageError),
      ),
    ];
    return card([
      Row(
        children: [
          badge(
            r != null
                ? Icons.bluetooth_connected_rounded
                : Icons.bluetooth_rounded,
            size: 44,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Bluetooth Status', style: strong),
                const SizedBox(height: 3),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    stick.message,
                    style: note.copyWith(color: r == null ? muted : teal),
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Pairing instructions',
            onPressed: () => _help(context),
            icon: const Icon(Icons.help_outline_rounded, color: muted),
          ),
        ],
      ),
      rule,
      LayoutBuilder(
        builder: (ctx, c) {
          final compact =
              c.maxWidth < 286 ||
              MediaQuery.textScalerOf(ctx).scale(14) > 16 ||
              items.any((i) => i.$3.length > 12);
          if (compact) {
            return Column(
              children: [
                for (final item in items)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    child: Row(
                      children: [
                        Icon(item.$1, color: item.$4 ? red : teal),
                        const SizedBox(width: 12),
                        Expanded(
                          child: metric(
                            item.$2,
                            item.$3,
                            color: item.$4 ? red : ink,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final item in items)
                Expanded(
                  child: Semantics(
                    label: '${item.$2}, ${item.$3}',
                    excludeSemantics: true,
                    child: Column(
                      children: [
                        Icon(item.$1, size: 26, color: item.$4 ? red : teal),
                        const SizedBox(height: 6),
                        Text(
                          item.$2,
                          style: note.copyWith(fontSize: 13),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          item.$3,
                          style: strong.copyWith(
                            fontSize: 15,
                            color: item.$4 ? red : ink,
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          );
        },
      ),
      if (r != null && (r.near || r.caution)) ...[
        gap,
        info(
          r.held
              ? 'Proximity alert still active.'
              : r.near
              ? 'Obstacle close.'
              : 'Obstacle ahead.',
          warning: true,
        ),
      ],
      if (r != null && !r.legacy && !r.calibrated) ...[
        small,
        info('Water sensor needs calibration.', warning: true),
      ],
      if (r != null && (r.sos != Sos.idle || r.pressed || r.storageError)) ...[
        small,
        Semantics(
          liveRegion: true,
          child: info(
            r.storageError ? 'SOS storage error. ${r.emergency}' : r.emergency,
            warning: true,
          ),
        ),
      ],
      gap,
      action(
        stick.busy
            ? 'Connecting…'
            : stick.connected
            ? 'Disconnect'
            : 'Connect Blind Stick',
        stick.connected
            ? Icons.bluetooth_disabled_rounded
            : Icons.bluetooth_rounded,
        !ready || stick.busy
            ? null
            : () => stick.connected
                  ? stick.disconnect()
                  : stick.connect((ids) => _choose(context, ids)),
        outline: true,
      ),
      if (stick.settings)
        TextButton(
          onPressed: openAppSettings,
          child: const Text('Open Android Settings'),
        ),
    ]);
  }
}
