import 'dart:typed_data';

enum RangeState { waiting, measured, far, miss, unknown }

enum WaterState { uncertain, dry, rising, wet, rail }

enum Sos {
  idle,
  local,
  pending,
  accepted,
  failed,
  unconfirmed,
  expired,
  full,
  interrupted,
  storage,
}

/// Wire layout in firmware/esp32-hardware/stick/esp32_smart/Board.h.
class StickReading {
  final RangeState range;
  final WaterState water;
  final Sos sos;
  final int? centimeters;
  final int flags, event, uptime, pending, accepted, timeouts;
  final int? sequence;
  const StickReading._(
    this.range,
    this.water,
    this.sos,
    this.centimeters,
    this.flags,
    this.event,
    this.uptime,
    this.pending,
    this.accepted,
    this.timeouts,
    this.sequence,
  );

  bool get legacy => sequence == null;
  bool get pressed => flags & 1 != 0;
  bool get wet => flags & 2 != 0 || water == WaterState.wet;
  bool get held => flags & 4 != 0;
  bool get gps => flags & 8 != 0;
  bool get storageError => flags & 16 != 0;
  bool get calibrated => flags & 32 != 0;
  bool get near => held || (centimeters ?? 151) < 50;
  bool get caution => !near && (centimeters ?? 151) < 100;
  String get distance => switch (range) {
    RangeState.waiting => 'Waiting',
    RangeState.measured => '$centimeters cm',
    RangeState.far => 'Over 150 cm',
    RangeState.miss => 'No echo',
    RangeState.unknown => 'Unknown',
  };
  String get moisture => switch (water) {
    WaterState.wet => 'Water detected',
    WaterState.rail => wet ? 'Water alert. Check sensor' : 'Check sensor',
    _ when wet => 'Water alert',
    WaterState.dry => 'Dry',
    WaterState.rising => 'Possible water',
    _ => 'Uncertain',
  };
  String get emergency {
    if (legacy) {
      return pressed
          ? 'SOS signal. Delivery unknown'
          : 'No delivery details on legacy firmware';
    }
    return switch (sos) {
      Sos.idle => pressed ? 'SOS button pressed' : 'No active request',
      Sos.local => 'Local alert only. Nothing sent',
      Sos.pending => 'SOS pending',
      Sos.accepted => 'Server accepted the request. Delivery unconfirmed',
      Sos.failed => 'SOS request failed',
      Sos.unconfirmed => 'Delivery unconfirmed',
      Sos.expired => 'Request expired',
      Sos.full => 'SOS queue full',
      Sos.interrupted => 'Request interrupted',
      Sos.storage => 'SOS storage error',
    };
  }

  static final _legacy = RegExp(r'^D:(-1|[0-9]{1,3}),W:(-1|[01]),S:([01])$');
  static StickReading? parse(List<int> data, {bool legacy = false}) {
    if (legacy) {
      if (data.length < 11 || data.length > 14) return null;
      final m = _legacy.firstMatch(String.fromCharCodes(data));
      if (m == null || m.end != data.length) return null;
      final cm = int.parse(m[1]!);
      if (cm > 150) return null;
      final water = switch (m[2]) {
        '0' => WaterState.dry,
        '1' => WaterState.wet,
        _ => WaterState.uncertain,
      };
      return StickReading._(
        cm < 0 ? RangeState.unknown : RangeState.measured,
        water,
        Sos.idle,
        cm < 0 ? null : cm,
        m[3] == '1' ? 1 : 0,
        0,
        0,
        0,
        0,
        0,
        null,
      );
    }
    if (data.length != 20 ||
        data[0] != 2 ||
        data.any((v) => v < 0 || v > 255) ||
        data[1] >= RangeState.values.length ||
        data[2] >= WaterState.values.length ||
        data[3] >= Sos.values.length ||
        data[5] > 4 ||
        data[6] > 7 ||
        data[7] > 63) {
      return null;
    }
    final range = RangeState.values[data[1]];
    if (range == RangeState.measured ? data[4] > 150 : data[4] != 255) {
      return null;
    }
    final b = ByteData.sublistView(Uint8List.fromList(data));
    return StickReading._(
      range,
      WaterState.values[data[2]],
      Sos.values[data[3]],
      data[4] == 255 ? null : data[4],
      data[7],
      b.getUint32(8, Endian.little),
      b.getUint32(12, Endian.little),
      data[5],
      data[6],
      b.getUint16(18, Endian.little),
      b.getUint16(16, Endian.little),
    );
  }
}

/// Reset only when starting a new BLE session. Replays cannot extend freshness.
class PacketWindow {
  int? _seq, _time;
  int _lag = 0, _arrival = 0;
  bool accept(StickReading r, int now) {
    if (r.legacy) return true;
    if (_seq != null) {
      final step = (r.sequence! - _seq!) & 0xffff;
      final elapsed = (r.uptime - _time!) & 0xffffffff;
      if (step == 0 ||
          step >= 0x8000 ||
          elapsed == 0 ||
          elapsed >= 0x80000000) {
        return false;
      }
      _lag = (_lag + now - _arrival - elapsed).clamp(0, 0x7fffffff);
    }
    _seq = r.sequence;
    _time = r.uptime;
    _arrival = now;
    return _lag < 1500;
  }
}
