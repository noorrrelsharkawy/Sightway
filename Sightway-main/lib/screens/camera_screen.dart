import 'package:material_ui/material_ui.dart';

import '../services/camera_service.dart';
import '../services/camera_protocol.dart';
import '../services/voice_service.dart';
import '../services/platform.dart';
import 'style.dart';

class CameraScreen extends StatefulWidget {
  const CameraScreen({super.key, required this.camera, required this.voice});
  final Camera camera;
  final Voice voice;
  @override
  State<CameraScreen> createState() => _CameraScreenState();
}

class _CameraScreenState extends State<CameraScreen> {
  Camera get camera => widget.camera;
  late final ip = TextEditingController(text: camera.config?.ip);
  String? ca, header, error;
  bool busy = false, _editing = false;
  void _top() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _topKey.currentContext != null) {
        Scrollable.ensureVisible(_topKey.currentContext!, alignment: 0);
      }
    });
  }

  final _topKey = GlobalKey();
  @override
  void dispose() {
    ip.dispose();
    super.dispose();
  }

  Future<void> _task(Future<void> Function() run) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await run();
    } catch (e) {
      error = e is FormatException
          ? e.message
          : 'Unable to read or save settings. Check your files and try again.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _pick(bool pem) => _task(() async {
    final file = await Device.pick();
    if (file == null || !mounted) return;
    if (pem) {
      ca = CameraConfig.validatePem(file);
    } else {
      CameraConfig.validateHeader(file);
      header = file;
    }
  });
  Future<void> _save() => _task(() async {
    if (ca == null || header == null) {
      throw const FormatException('Choose both files for the same camera.');
    }
    final config = CameraConfig.fromFiles(ip.text, ca!, header!);
    await camera.save(config);
    ca = header = null;
    if (mounted) {
      _editing = false;
      camera.start();
      _top();
    }
  });
  Future<void> _forget() => _task(() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: const Text('Remove this camera?'),
        content: const Text('You will need both camera files to reconnect.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    await camera.save(null);
    ca = header = null;
    if (mounted) {
      ip.clear();
      _editing = false;
    }
  });
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([camera, widget.voice]),
    builder: (ctx, _) {
      final configured = camera.config != null;
      final live = camera.frame != null;
      return PageShell('Camera Detection', [
        SizedBox(key: _topKey, height: 1),
        card([
          Row(
            children: [
              badge(Icons.videocam_outlined),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Live Camera', style: strong),
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        camera.message,
                        style: note.copyWith(color: live ? teal : muted),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (camera.running) ...[
            gap,
            ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: ColoredBox(
                color: ink,
                child: AspectRatio(
                  aspectRatio: 4 / 3,
                  child: live
                      ? Image.memory(
                          camera.frame!,
                          gaplessPlayback: true,
                          fit: BoxFit.contain,
                          semanticLabel: 'Live view from the stick camera',
                          errorBuilder: (_, _, _) => const Center(
                            child: Text(
                              'Image unavailable',
                              style: TextStyle(color: Colors.white),
                            ),
                          ),
                        )
                      : const Center(
                          child: CircularProgressIndicator(
                            color: mint,
                            semanticsLabel: 'Waiting for a new frame',
                          ),
                        ),
                ),
              ),
            ),
          ],
          if (configured && !_editing) ...[
            gap,
            action(
              camera.running ? 'Stop Stream' : 'Open Stream',
              camera.running
                  ? Icons.stop_circle_outlined
                  : Icons.play_circle_fill_rounded,
              busy
                  ? null
                  : camera.running
                  ? camera.stop
                  : camera.start,
              outline: camera.running,
            ),
          ],
        ]),
        if (camera.running) ...[
          sectionLabel('Live detections'),
          if (camera.detections.isEmpty)
            card([
              Text(camera.analysis ?? 'Waiting for detections…', style: body),
            ])
          else
            card([
              for (final d in camera.detections.take(5)) ...[
                if (d != camera.detections.first) rule,
                Row(
                  children: [
                    badge(
                      d.side == 'on the left'
                          ? Icons.arrow_back_rounded
                          : d.side == 'on the right'
                          ? Icons.arrow_forward_rounded
                          : Icons.center_focus_strong_rounded,
                      size: 42,
                      fill: sky,
                      color: blue,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(d.title, style: strong),
                          Text(
                            '${(d.score * 100).round()}% confidence',
                            style: note,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ]),
          if (!widget.voice.live) ...[
            gap,
            info(
              'Start Assistance and turn on voice in Settings to hear descriptions.',
            ),
          ],
          gap,
          info(
            'Directions refer to the camera image. Object detection does not measure distance.',
          ),
        ] else if (configured && !_editing) ...[
          sectionLabel('Paired camera'),
          card([
            metric('Local address', camera.config!.ip),
            small,
            info(
              'Connect your phone to the same Wi-Fi network as the camera.',
              icon: Icons.wifi_rounded,
            ),
            gap,
            action(
              'Change Camera',
              Icons.tune_rounded,
              busy ? null : () => setState(() => _editing = true),
              outline: true,
            ),
            TextButton(
              onPressed: busy ? null : _forget,
              child: const Text('Remove Camera', style: TextStyle(color: red)),
            ),
          ]),
        ] else ...[
          sectionLabel(configured ? 'Change Camera' : 'Camera setup'),
          card([
            const Text(
              'Connect to the same Wi-Fi network as the camera. Select the two files from its setup folder.',
              style: body,
            ),
            gap,
            TextField(
              controller: ip,
              autocorrect: false,
              enableSuggestions: false,
              keyboardType: TextInputType.url,
              textInputAction: TextInputAction.done,
              decoration: InputDecoration(
                labelText: 'Camera IPv4 address',
                hintText: '192.168.1.40',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
            ),
            gap,
            action(
              ca == null ? 'Select ca.pem' : 'Certificate selected',
              ca == null
                  ? Icons.verified_user_outlined
                  : Icons.check_circle_outline,
              busy ? null : () => _pick(true),
              outline: true,
            ),
            small,
            action(
              header == null
                  ? 'Select request.header'
                  : 'Authorization selected',
              header == null ? Icons.key_outlined : Icons.check_circle_outline,
              busy ? null : () => _pick(false),
              outline: true,
            ),
            if (error != null) ...[
              gap,
              Semantics(liveRegion: true, child: info(error!, warning: true)),
            ],
            gap,
            action(
              'Save & Open Stream',
              Icons.lock_outline_rounded,
              busy ? null : _save,
            ),
            if (configured)
              TextButton(
                onPressed: busy
                    ? null
                    : () => setState(() {
                        _editing = false;
                        error = null;
                        ca = header = null;
                        ip.text = camera.config!.ip;
                      }),
                child: const Text('Cancel'),
              ),
          ]),
          gap,
          info(
            'Keep your authorization file private. Sightway stores camera credentials encrypted on this phone.',
            icon: Icons.shield_outlined,
          ),
        ],
      ]);
    },
  );
}
