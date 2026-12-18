import 'package:material_ui/material_ui.dart';

import '../services/bluetooth_service.dart';
import '../services/voice_service.dart';
import '../services/camera_service.dart';
import 'diagnostics_screen.dart';
import 'style.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({
    super.key,
    required this.stick,
    required this.voice,
    required this.camera,
  });
  final Stick stick;
  final Voice voice;
  final Camera camera;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([voice, stick]),
    builder: (ctx, _) => PageShell('Settings', [
      heading('Voice Settings'),
      gap,
      card([
        Material(
          type: MaterialType.transparency,
          child: SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Voice Assistance', style: strong),
            subtitle: const Text(
              'Hear alerts and directions in English.',
              style: note,
            ),
            value: voice.enabled,
            onChanged: (enabled) {
              voice.save(sound: enabled);
              if (enabled && stick.reading != null) {
                voice.report(stick.reading!);
              }
            },
          ),
        ),
        rule,
        metric('Speech Speed', voice.rate.toStringAsFixed(2)),
        Semantics(
          label: 'Speech Speed',
          child: Slider(
            min: .2,
            max: .8,
            divisions: 12,
            value: voice.rate,
            label: voice.rate.toStringAsFixed(2),
            semanticFormatterCallback: (v) => v.toStringAsFixed(2),
            onChanged: voice.enabled ? (v) => voice.save(speed: v) : null,
          ),
        ),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: 12,
          runSpacing: 6,
          children: const [
            Text('Slower', style: note),
            Text('Faster', style: note),
          ],
        ),
        if (voice.issue != null) ...[gap, info(voice.issue!, warning: true)],
      ]),
      sectionLabel('Connected devices'),
      card([
        Row(
          children: [
            badge(Icons.bluetooth_rounded),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Blind Stick', style: strong),
                  Text(stick.pinned ?? 'No saved stick', style: note),
                ],
              ),
            ),
          ],
        ),
        if (stick.pinned != null) ...[
          gap,
          action(
            'Forget Stick',
            Icons.link_off_rounded,
            stick.busy
                ? null
                : () async {
                    final ok = await confirm(
                      context,
                      'Forget this stick?',
                      'This disconnects your stick and removes it from Sightway. Android will keep its Bluetooth pairing.',
                      'Forget',
                    );
                    if (ok) await stick.forget();
                  },
            outline: true,
          ),
        ],
      ]),
      sectionLabel('Tools'),
      entry(
        'Diagnostics',
        'Check voice output, vision and sensors',
        Icons.monitor_heart_outlined,
        () => open(
          context,
          DiagnosticsScreen(stick: stick, camera: camera, voice: voice),
        ),
        fill: sky,
        color: blue,
      ),
      gap,
      info(
        'Keep Sightway open and the screen on for voice alerts and camera detection.',
      ),
      gap,
      const Center(child: Text('Sightway  •  1.2.0', style: note)),
    ]),
  );
}
