import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'camera_protocol.dart';
import 'detections.dart';
import 'platform.dart';
import 'voice_service.dart';

class Camera extends ChangeNotifier {
  Camera(this.voice, {this.frameSource});
  // Test injection is only used for snapshots of the live inference pipeline.
  final Stream<Uint8List> Function()? frameSource;
  final Voice voice;
  CameraConfig? config;
  HttpClient? _client;
  int _run = 0, _attempt = 0;
  bool running = false, _busy = false, _closed = false;
  bool get busy => _busy;
  String message = 'Camera not paired';
  String? analysis;
  List<Detection> detections = const [];
  Uint8List? frame;
  final _clock = Stopwatch()..start();
  int _last = -500;
  Timer? _expiry, _frameExpiry, _retry;
  StreamSubscription<Uint8List>? _feed;

  Future<void> load() async {
    try {
      final data = await Device.read('camera');
      if (data != null) {
        config = CameraConfig.restore(data);
        _show('Ready to connect');
      }
    } catch (_) {
      _show('Could not open saved settings. Import the camera files again.');
    }
  }

  void _show(String value) {
    if (_closed) return;
    message = value;
    notifyListeners();
  }

  Future<void> save(CameraConfig? value) async {
    stop();
    await Device.write('camera', value?.encode());
    config = value;
    _show(value == null ? 'Camera removed' : 'Ready to connect');
  }

  void _drop() {
    _expiry?.cancel();
    _frameExpiry?.cancel();
    _retry?.cancel();
    _client?.close(force: true);
    _client = null;
    unawaited(_feed?.cancel());
    _feed = null;
    frame = null;
    detections = const [];
    analysis = null;
    _last = -500;
    voice.stopScene();
  }

  void stop() {
    _run++;
    running = false;
    _drop();
    unawaited(_release());
    _show(config == null ? 'Camera not paired' : 'Stream stopped');
  }

  Future<void> _release() async {
    try {
      await Device.release();
    } catch (_) {}
  }

  void start() {
    if ((config == null && frameSource == null) || running || _closed) {
      return;
    }
    running = true;
    _attempt = 0;
    _open();
  }

  void _open() {
    _drop();
    final run = ++_run;
    _show('Connecting to camera…');
    try {
      final frames =
          frameSource?.call() ?? config!.frames(_client = config!.client());
      _feed = frames.listen(
        (bytes) {
          if (run != _run) return;
          _attempt = 0;
          if (message != 'Live') _show('Live');
          _frameExpiry?.cancel();
          _frameExpiry = Timer(
            const Duration(seconds: 3),
            () => _fail(run, null),
          );
          final now = _clock.elapsedMilliseconds;
          if (_busy || now - _last < 350) return;
          _last = now;
          unawaited(_analyze(run, bytes, now));
        },
        onError: (Object error) => _fail(run, error),
        onDone: () => _fail(run, null),
        cancelOnError: true,
      );
    } catch (e) {
      _fail(run, e);
    }
  }

  Future<void> _analyze(int run, Uint8List jpeg, int start) async {
    _busy = true;
    try {
      final decoded = Detection.decode(await Device.detect(jpeg));
      if (_run != run) return;
      final age = _clock.elapsedMilliseconds - start;
      if (age >= 2000) {
        frame = null;
        detections = const [];
        analysis = 'Processing took too long. Waiting for a new frame.';
        voice.stopScene();
        notifyListeners();
        return;
      }
      frame = jpeg;
      detections = decoded;
      final names = decoded.map((d) => d.title).toSet().take(3);
      analysis = names.isEmpty ? 'No objects identified' : names.join(',');
      voice.scene(names.isEmpty ? null : names.first);
      _expiry?.cancel();
      _expiry = Timer(Duration(milliseconds: 2000 - age), () {
        if (_run != run) return;
        frame = null;
        detections = const [];
        voice.stopScene();
        analysis = 'Waiting for a fresh image';
        notifyListeners();
      });
      notifyListeners();
    } catch (_) {
      if (_run == run) {
        _fail(
          run,
          const FormatException(
            'Image processing failed. Reconnect the camera.',
          ),
        );
      }
    } finally {
      _busy = false;
      if (!_closed && run != _run) notifyListeners();
    }
  }

  void _fail(int run, Object? error) {
    if (run != _run) return;
    final prior = message == 'Live';
    ++_run;
    _drop();
    if (prior) {
      voice.say('Camera stream stopped', Priority.message);
    } else if (_attempt == 0) {
      voice.say('Camera unavailable', Priority.message);
    }
    if (error is FormatException || error is TlsException || _attempt >= 3) {
      running = false;
      unawaited(_release());
      _show(
        error is FormatException
            ? error.message
            : error is TlsException
            ? 'Camera identity could not be verified. Check its address, certificate and phone date.'
            : 'Could not connect. Check Wi-Fi and camera settings.',
      );
      return;
    }
    _retry = Timer(Duration(seconds: 1 << _attempt), _open);
    _attempt++;
    _show('Stream lost. Reconnecting, attempt $_attempt of 3');
  }

  @override
  void dispose() {
    _closed = true;
    stop();
    super.dispose();
  }
}
