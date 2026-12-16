#pragma once
#include <stdint.h>

// Hardware-independent part of the timing experiment. All elapsed times use
// unsigned subtraction so one counter rollover cannot freeze the scheduler.
namespace stick {
constexpr uint32_t PING_MS = 80;
constexpr uint32_t TIMEOUT_US = 30000;
constexpr uint32_t WATER_MS = 300;
constexpr uint32_t SETTLE_MS = 10;
constexpr uint32_t CONFIRM_MS = 1500;
constexpr uint32_t REPORT_MS = 300;
constexpr int LIMIT_CM = 150;
constexpr int DANGER_CM = 50;

inline bool elapsed(uint32_t now, uint32_t since, uint32_t period) {
  return uint32_t(now - since) >= period;
}

// Called only while holding the ESP32 input lock. No GPIO or I/O in this type.
class Echo {
  enum class State : uint8_t { Idle, WaitRise, WaitFall, Complete };
  State state = State::Idle;
  uint32_t startUs = 0, riseUs = 0, widthUs = 0;

 public:
  void arm(uint32_t us) {
    startUs = us;
    state = State::WaitRise;
  }
  inline __attribute__((always_inline)) void edge(bool high, uint32_t us) {
    if (uint32_t(us - startUs) >= TIMEOUT_US) return;
    if (high && state == State::WaitRise) {
      riseUs = us;
      state = State::WaitFall;
    } else if (!high && state == State::WaitFall) {
      widthUs = us - riseUs;
      state = State::Complete;
    }
  }
  bool read(uint32_t us, uint32_t& width) {
    if (state == State::Idle) return false;
    if (state != State::Complete && !elapsed(us, startUs, TIMEOUT_US)) return false;
    width = state == State::Complete ? widthUs : 0;
    state = State::Idle;
    return true;
  }
};

inline int distance(uint32_t widthUs) {
  const int cm = int(widthUs / 58);
  return widthUs && cm <= LIMIT_CM ? cm : -1;
}

// Keep the local warning independent of the raw D value sent to Android.
// Enter on the first near echo. Reject one isolated transition into the
// Android caution band. Only measured echoes count as evidence of clearance.
class ObstacleHold {
  bool active = false, oneCaution = false;
 public:
  void sample(uint32_t widthUs) {
    if (widthUs == 0) {
      oneCaution = false;
      return;  // no echo cannot clear a previous warning
    }
    const uint32_t cm = widthUs / 58;
    if (cm < DANGER_CM) {
      active = true;
      oneCaution = false;
    } else if (cm >= 100 || oneCaution) {
      // 100 cm is the upper bound of the original Android caution band.
      // A real echo beyond LIMIT_CM still counts, unlike a timeout.
      active = false;
      oneCaution = false;
    } else {
      oneCaution = active;
    }
  }
  bool activeWarning() const { return active; }
};

// Same thresholds and dry-start requirement as the source sketch.
// Power and sampling are split. The 10 ms settling time never pauses other jobs.
class Water {
  uint32_t poweredAt = 0, roseAt = 0;
  bool powered = false, rising = false;
  float baseline = 0;
  int peak = 0;
 public:
  int last = -1;
  bool wet = false;
  bool startIfDue(uint32_t now) {
    if (powered || (last >= 0 && !elapsed(now, poweredAt, WATER_MS))) return false;
    powered = true;
    poweredAt = now;
    return true;
  }
  bool ready(uint32_t now) const {
    return powered && elapsed(now, poweredAt, SETTLE_MS);
  }
  void sample(uint32_t now, int value) {
    powered = false;
    if (last < 0) baseline = value;
    last = value;
    if (wet) {
      if (value > peak) peak = value;
      if (value < peak * 0.65f || value < 300) {
        wet = false;
        baseline = value;
        rising = false;
      }
      return;
    }
    if (value - baseline > 1000 && value > 600) {
      if (!rising) {
        roseAt = now;
        rising = true;
      }
      if (elapsed(now, roseAt, CONFIRM_MS)) {
        wet = true;
        peak = value;
      }
    } else {
      rising = false;
      if (value < baseline) baseline = value;
      else baseline += (value - baseline) * 0.01f;
    }
  }
};

enum class Alert : uint8_t { Quiet, Obstacle, Water, Sos };
struct Output {
  bool motor;
  uint16_t hz;
};

class Alerts {
  Alert mode = Alert::Quiet;
  uint32_t start = 0;
 public:
  Alert current() const { return mode; }
  Output update(uint32_t now, int cm, bool wet, bool press, bool hold = false) {
    // The original order (SOS, water, obstacle) and pulse lengths are retained.
    // A short press gets one full SOS pattern, even if released during the pulse.
    const bool sos = press || (mode == Alert::Sos && !elapsed(now, start, 500));
    const Alert next = sos ? Alert::Sos : wet ? Alert::Water :
        (hold || (cm >= 0 && cm < DANGER_CM)) ? Alert::Obstacle : Alert::Quiet;
    if (next != mode) {
      start = now;
      mode = next;
    }
    const uint32_t age = now - start;
    if (mode == Alert::Obstacle) {
      const uint32_t t = age % 700;
      if (t < 300) return {true, 0};
      if (t < 400) return {false, 600};
    } else if (mode == Alert::Water) {
      const uint32_t t = age % 1400;
      if (t < 400 || (t >= 500 && t < 900)) return {true, 0};
      if (t >= 900 && t < 1100) return {false, 800};
    } else if (mode == Alert::Sos) {
      const uint32_t t = age % 800;
      if (t < 200) return {true, 1000};
      if (t < 300) return {true, 0};
      if (t < 500) return {true, 1500};
    }
    return {false, 0};
  }
};
}  // namespace stick
