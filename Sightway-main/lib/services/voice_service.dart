import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';

import 'stick_reading.dart';
import 'platform.dart';

enum Priority { preview, scene, message, obstacle, sos }

class Voice extends ChangeNotifier {
  final FlutterTts _tts = FlutterTts();
  bool enabled = true, active = false, foreground = true;
  String? issue;
  double rate = 0.45;
  Future<void>? _init;
  int _ticket = 0;
  Priority? _speaking;
  String? _lastScene, _lastEvent, _lastAlert;
  final _clock = Stopwatch()..start();
  int _lastAlertAt = -6000, _sceneAt = -6000;
  bool _hazard = false;
  bool get live => enabled && active && foreground;
  Future<void> load() async {
    enabled = await Device.read('voice') != 'off';
    rate = (double.tryParse(await Device.read('rate') ?? '') ?? 0.45).clamp(
      .2,
      .8,
    );
    notifyListeners();
  }

  Future<void> _prepare() async {
    await _tts.awaitSpeakCompletion(true);
    final voices = ((await _tts.getVoices) as List)
        .whereType<Map>()
        .where(
          (v) =>
              v['locale'].toString().split('-').first == 'en' &&
              v['network_required'] == '0',
        )
        .toList();
    if (voices.isEmpty) throw StateError('English offline voice required');
    final best = voices.firstWhere(
      (v) => v['locale'] == 'en-US',
      orElse: () => voices.first,
    );
    if (await _tts.setVoice({
          'name': best['name'] as String,
          'locale': best['locale'] as String,
        }) !=
        1) {
      throw StateError('Voice not installed');
    }
  }

  void _cancel() {
    _ticket++;
    if (_speaking != null) unawaited(_stop());
    _speaking = null;
  }

  Future<void> _stop() async {
    try {
      await _tts.stop();
    } catch (_) {}
  }

  void preview(String text) {
    if (!active && enabled && foreground) {
      say(text, Priority.preview, manual: true);
    }
  }

  void stopPreview() {
    if (_speaking == Priority.preview) _cancel();
  }

  void stopScene() {
    _lastScene = null;
    if (_speaking == Priority.scene) _cancel();
  }

  void reset() {
    _cancel();
    _lastScene = _lastAlert = _lastEvent = null;
    _hazard = false;
  }

  void setActive(bool value) {
    active = value;
    reset();
    notifyListeners();
  }

  void setForeground(bool value) {
    foreground = value;
    if (!value) reset();
  }

  Future<void> save({bool? sound, double? speed}) async {
    enabled = sound ?? enabled;
    rate = speed ?? rate;
    reset();
    notifyListeners();
    try {
      await Device.write('voice', enabled ? 'on' : 'off');
      await Device.write('rate', rate.toString());
    } catch (_) {
      issue = 'Could not save voice settings.';
      notifyListeners();
    }
  }

  Future<void> say(
    String message,
    Priority priority, {
    bool manual = false,
  }) async {
    if (!enabled ||
        !foreground ||
        (!active && !manual) ||
        (_speaking?.index ?? -1) > priority.index) {
      return;
    }
    final ticket = ++_ticket;
    final wasSpeaking = _speaking != null;
    _speaking = priority;
    try {
      if (wasSpeaking) await _stop();
      if (ticket != _ticket) return;
      await (_init ??= _prepare()).timeout(const Duration(seconds: 5));
      if (ticket != _ticket) return;
      await _tts.setSpeechRate(rate);
      if (ticket != _ticket) return;
      if (issue != null) {
        issue = null;
        notifyListeners();
      }
      final ok = await _tts.speak(message).timeout(const Duration(seconds: 12));
      if (ok != 1 && ticket == _ticket) throw StateError('TTS unavailable');
    } catch (_) {
      if (ticket != _ticket) return;
      _init = null;
      issue =
          'Install an offline English voice in Android speech settings, then try again.';
      notifyListeners();
    } finally {
      if (ticket == _ticket) _speaking = null;
    }
  }

  void lost() {
    reset();
    say('Stick readings stopped', Priority.obstacle);
  }

  void report(StickReading r) {
    if (!live) return;
    final now = _clock.elapsedMilliseconds;
    final warnings = [
      if (r.near) 'Obstacle close' else if (r.caution) 'Obstacle ahead',
      if (r.wet)
        'Water detected'
      else if (r.water == WaterState.rising)
        'Possible water',
      if (r.water == WaterState.rail) 'Check the water sensor',
      if (r.range == RangeState.unknown) 'Distance unknown',
    ].join(',');
    _hazard = warnings.isNotEmpty;
    final code =
        '${r.event}-${r.sos.index}-${r.storageError}-${r.legacy && r.pressed}';
    if (_lastEvent != code &&
        (r.sos != Sos.idle || r.pressed || r.storageError)) {
      _lastEvent = code;
      _lastAlert = warnings;
      _lastAlertAt = now;
      say(
        [
          if (_hazard) warnings,
          r.emergency,
          if (r.storageError && r.sos != Sos.storage) 'Storage error',
        ].join(','),
        Priority.sos,
      );
      return;
    }
    _lastEvent = code;
    if (!_hazard) {
      if (_speaking == Priority.obstacle) _cancel();
      _lastAlert = null;
      return;
    }
    if (_speaking == Priority.sos) {
      // A newly detected hazard must not wait for a long status announcement.
      if (warnings != _lastAlert && (r.near || r.wet)) {
        _lastAlert = warnings;
        _lastAlertAt = now;
        say('$warnings,${r.emergency}', Priority.sos);
      }
      return;
    }
    if (_lastAlert != warnings ||
        (now - _lastAlertAt >= 5000 && _speaking == null)) {
      _lastAlert = warnings;
      _lastAlertAt = now;
      say(warnings, Priority.obstacle);
    }
  }

  void scene(String? description) {
    if (description == null) {
      stopScene();
      return;
    }
    final now = _clock.elapsedMilliseconds;
    if (_speaking == Priority.scene && _lastScene != description) stopScene();
    if (!live ||
        _hazard ||
        _speaking != null ||
        now - _sceneAt < 2500 ||
        (_lastScene == description && now - _sceneAt < 9000)) {
      return;
    }
    _lastScene = description;
    _sceneAt = now;
    say(description, Priority.scene);
  }

  @override
  void dispose() {
    reset();
    super.dispose();
  }
}
