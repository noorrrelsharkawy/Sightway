import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:permission_handler/permission_handler.dart';

import 'platform.dart';
import 'stick_reading.dart';
import 'voice_service.dart';

class Stick extends ChangeNotifier {
  Stick(this.voice);
  final Voice voice;
  static final service = Guid('6e400001-b5a3-f393-e0a9-e50e24dcca9e');
  static final status = Guid('6e400004-b5a3-f393-e0a9-e50e24dcca9e');
  static final text = Guid('6e400003-b5a3-f393-e0a9-e50e24dcca9e');
  static const stale = Duration(milliseconds: 1500);
  final _clock = Stopwatch()..start();
  final _subscriptions = <StreamSubscription<dynamic>>[];
  PacketWindow _window = PacketWindow();
  BluetoothDevice? _device;
  int _generation = 0;
  Timer? _expiry, _watchdog;
  bool _closed = false, _scanning = false, _foreground = true;
  String? pinned;
  String message = 'Disconnected';
  StickReading? reading;
  bool busy = false, settings = false;
  bool get connected => _device != null && !busy;
  Future<void> load() async {
    pinned = await Device.read('stick');
    if (pinned != null) _show('Saved stick • Disconnected');
  }

  void _show(String s) {
    if (_closed) return;
    message = s;
    notifyListeners();
  }

  void _clear() {
    _expiry?.cancel();
    if (reading != null) {
      reading = null;
      voice.lost();
    }
  }

  void foreground(bool value) {
    _foreground = value;
    if (!value) {
      _clear();
      _watchdog?.cancel();
    } else if (connected) {
      _show('Waiting for a fresh reading');
      _arm(_generation);
    }
  }

  void _arm(int gen) {
    _watchdog?.cancel();
    _watchdog = Timer(const Duration(seconds: 6), () {
      if (gen == _generation && _foreground) {
        disconnect('No recent readings. Reconnect your stick.');
      }
    });
  }

  @visibleForTesting
  bool receive(List<int> data, {bool legacy = false}) {
    if (!_foreground || _closed) return false;
    final packet = StickReading.parse(data, legacy: legacy);
    if (packet == null || !_window.accept(packet, _clock.elapsedMilliseconds)) {
      return false;
    }
    _expiry?.cancel();
    reading = packet;
    _expiry = Timer(stale, () {
      _clear();
      _show('Readings paused. Waiting for new data.');
    });
    if (_device != null) _arm(_generation);
    voice.report(packet);
    _show(legacy ? 'Connected • Legacy firmware' : 'Connected');
    return true;
  }

  Future<void> _access() async {
    if (!await FlutterBluePlus.isSupported) {
      throw 'This phone does not support Bluetooth LE.';
    }
    final old = await Device.sdk() < 31;
    final permissions =
        await (old
                ? [Permission.locationWhenInUse]
                : [Permission.bluetoothScan, Permission.bluetoothConnect])
            .request();
    if (permissions.values.any((p) => !p.isGranted)) {
      settings = permissions.values.any((p) => p.isPermanentlyDenied);
      throw old
          ? 'Allow location access to scan for your stick.'
          : 'Allow nearby devices to connect.';
    }
    if (old && !await Permission.locationWhenInUse.serviceStatus.isEnabled) {
      throw 'Turn on location to scan for your stick.';
    }
    if (await FlutterBluePlus.adapterState
            .where((s) => s != BluetoothAdapterState.unknown)
            .first
            .timeout(const Duration(seconds: 5)) !=
        BluetoothAdapterState.on) {
      throw 'Turn on Bluetooth and try again.';
    }
  }

  Future<void> connect(Future<String?> Function(List<String>) choose) async {
    if (busy || connected || _closed) return;
    busy = true;
    settings = false;
    final gen = ++_generation;
    _window = PacketWindow();
    _show('Checking Bluetooth…');
    try {
      await _access();
      if (gen != _generation) return;
      String? id = pinned;
      if (id == null) {
        _show('Looking for your stick…');
        final devices = <String>{};
        _scanning = true;
        final sub = FlutterBluePlus.onScanResults.listen((list) {
          for (final result in list) {
            if (result.advertisementData.serviceUuids.contains(service)) {
              devices.add(result.device.remoteId.str);
            }
          }
        }, onError: (_) {});
        try {
          await FlutterBluePlus.startScan(
            withServices: [service],
            timeout: const Duration(seconds: 6),
          );
          await FlutterBluePlus.isScanning
              .where((v) => !v)
              .first
              .timeout(const Duration(seconds: 9));
        } finally {
          await sub.cancel();
          if (gen == _generation) {
            _scanning = false;
            await FlutterBluePlus.stopScan();
          }
        }
        if (gen != _generation) return;
        if (devices.isEmpty) {
          throw 'No stick found. Move it closer and disconnect it from other phones.';
        }
        id = await choose(devices.toList());
        if (id == null || !devices.contains(id)) throw 'Selection cancelled';
      }
      if (gen != _generation) return;
      final device = BluetoothDevice.fromId(id);
      _device = device;
      _show('Connecting…');
      await device.connect(timeout: const Duration(seconds: 14), mtu: null);
      if (gen != _generation) return;
      _subscriptions.add(
        device.connectionState.listen((s) {
          if (s == BluetoothConnectionState.disconnected &&
              gen == _generation) {
            disconnect('Connection lost. Reconnect your stick.');
          }
        }),
      );
      final bond = await device.bondState.first.timeout(
        const Duration(seconds: 5),
      );
      if (gen != _generation) return;
      if (bond != BluetoothBondState.bonded) {
        if (pinned != null) {
          throw 'Android pairing was removed. Forget the stick in Settings, then pair again.';
        }
        _show('Enter the pairing code from the Serial Monitor.');
        if (bond == BluetoothBondState.none) {
          await device.createBond(timeout: 55);
        }
        await device.bondState
            .firstWhere((s) => s == BluetoothBondState.bonded)
            .timeout(const Duration(seconds: 55));
      }
      if (gen != _generation) return;
      _subscriptions.add(
        device.bondState.listen((s) {
          if (s == BluetoothBondState.none && gen == _generation) {
            disconnect('Pairing cancelled');
          }
        }),
      );
      final services = await device.discoverServices();
      if (gen != _generation) return;
      final chars = services
          .singleWhere((s) => s.uuid == service)
          .characteristics;
      final v2 = chars.any((c) => c.uuid == status);
      final channel = chars.singleWhere((c) => c.uuid == (v2 ? status : text));
      if (!channel.properties.notify) {
        throw 'The stick does not support sensor updates.';
      }
      _show('Waiting for the first reading…');
      final first = Completer<void>();
      _subscriptions.add(
        channel.onValueReceived.listen(
          (bytes) {
            if (gen != _generation) return;
            if (receive(bytes, legacy: !v2) && !first.isCompleted) {
              first.complete();
            }
          },
          onError: (_) {
            if (gen == _generation) disconnect('Could not receive readings.');
          },
        ),
      );
      if (!await channel.setNotifyValue(true)) {
        throw 'Could not enable sensor updates.';
      }
      await first.future.timeout(const Duration(seconds: 6));
      if (gen != _generation) return;
      if (pinned == null) {
        await Device.write('stick', id);
        if (gen != _generation) return;
        pinned = id;
      }
      busy = false;
      notifyListeners();
    } catch (e) {
      if (gen == _generation) {
        await disconnect(
          e is String ? e : 'Connection failed. Check pairing and try again.',
        );
      }
    }
  }

  Future<void> disconnect([String reason = 'Disconnected']) async {
    final gen = ++_generation;
    _watchdog?.cancel();
    _clear();
    final subs = _subscriptions.toList();
    _subscriptions.clear();
    final device = _device;
    _device = null;
    busy = true;
    final scanning = _scanning;
    _scanning = false;
    _show(reason);
    for (final sub in subs) {
      await sub.cancel();
    }
    try {
      if (scanning) await FlutterBluePlus.stopScan();
    } catch (_) {}
    try {
      await device?.disconnect();
    } catch (_) {}
    if (gen != _generation) return;
    busy = false;
    _show(reason);
  }

  Future<void> forget() async {
    await disconnect();
    try {
      await Device.write('stick', null);
      pinned = null;
      _show('Stick removed');
    } catch (_) {
      _show('Could not forget the stick.');
    }
  }

  @override
  void dispose() {
    _closed = true;
    unawaited(disconnect());
    super.dispose();
  }
}
