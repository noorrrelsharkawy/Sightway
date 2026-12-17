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
constexpr uint32_t MOTOR_MS = 300;
constexpr uint32_t NEAR_CUE_MS = MOTOR_MS + 100;
// Bench settings, pending physical validation. Permit one whole near cue
// (motor followed by tone) but never replay indefinitely from stale distance.
constexpr uint32_t RANGE_EXPIRY_MS = NEAR_CUE_MS;
constexpr uint32_t UNKNOWN_REPEAT_MS = 3000;
constexpr uint16_t UNKNOWN_HZ = 1200;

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
  bool read(uint32_t us, uint32_t& width, uint32_t* ageUs = nullptr) {
    if (state == State::Idle) return false;
    if (state != State::Complete && !elapsed(us, startUs, TIMEOUT_US)) return false;
    width = state == State::Complete ? widthUs : 0;
    if (ageUs) *ageUs = width ? us - (riseUs + widthUs) : 0;
    state = State::Idle;
    return true;
  }
};

inline int distance(uint32_t widthUs) {
  const int cm = int(widthUs / 58);
  return widthUs && cm <= LIMIT_CM ? cm : -1;
}

enum class RangeState : uint8_t { Waiting, Measured, Far, Miss, Unknown };

inline const char* rangeLabel(RangeState state) {
  switch (state) {
    case RangeState::Waiting:  return "WAIT";
    case RangeState::Measured: return "OK";
    case RangeState::Far:      return "FAR";
    case RangeState::Miss:     return "MISS";
    case RangeState::Unknown:  return "UNKNOWN";
  }
  return "UNKNOWN";
}

// Raw distance and local warning are intentionally independent. A timeout
// invalidates D immediately. It never counts as positive evidence of clearance.
class RangeTracker {
  RangeState state_ = RangeState::Waiting;
  uint32_t lastEchoAt = 0, lastNearAt = 0;
  bool active = false, oneCaution = false;
  int cm_ = -1;

 public:
  void begin(uint32_t now) {
    *this = RangeTracker{};
    lastEchoAt = now;  // also bounds the initial wait if no pulse ever arrives
  }

  // Run even when the next ping is still in flight. No counting loop iterations.
  void advance(uint32_t now) {
    if (elapsed(now, lastEchoAt, RANGE_EXPIRY_MS)) {
      state_ = RangeState::Unknown;
      cm_ = -1;
    }
    // Do not refresh a previous near reading with alternating misses and
    // isolated caution readings. Caution itself isn't a close observation.
    if (active && elapsed(now, lastNearAt, RANGE_EXPIRY_MS)) {
      active = false;
      oneCaution = false;
    }
  }

  void sample(uint32_t widthUs, uint32_t now) {
    advance(now);
    cm_ = distance(widthUs);
    if (!widthUs) {
      oneCaution = false;
      if (state_ != RangeState::Unknown) state_ = RangeState::Miss;
      return;
    }
    lastEchoAt = now;
    state_ = cm_ < 0 ? RangeState::Far : RangeState::Measured;
    if (cm_ >= 0 && cm_ < DANGER_CM) {
      active = true;
      lastNearAt = now;
      oneCaution = false;
    } else if (state_ == RangeState::Far || cm_ >= 100 || oneCaution) {
      active = false;
      oneCaution = false;
    } else {
      oneCaution = active;
    }
  }

  int cm() const { return cm_; }
  RangeState state() const { return state_; }
  bool activeWarning() const { return active; }
  bool held() const { return active && (cm_ < 0 || cm_ >= DANGER_CM); }
};

 }  // namespace stick
#include "Water.h"
namespace stick {

enum class Alert : uint8_t {
  Quiet, Obstacle, Water, Sos, NoRange, Both, WetNoRange, CheckWater
};
struct Output { bool motor; uint16_t hz; };

class Alerts {
  Alert mode = Alert::Quiet;
  uint32_t start = 0, pressedAt = 0;
  bool acknowledgement = false;
  static Output noRange(uint32_t t) {
    if (t < 500 && t % 200 < 100) return {true, UNKNOWN_HZ};
    return {false, 0};
  }
  static Output water(uint32_t t) {
    if (t < 400 || (t >= 500 && t < 900)) return {true, 0};
    if (t >= 900 && t < 1100) return {false, 800};
    return {false, 0};
  }
  Output pattern(uint32_t age) const {
    if (mode == Alert::Obstacle) {
      const uint32_t t = age % 700;
      if (t < MOTOR_MS) return {true, 0};
      if (t < NEAR_CUE_MS) return {false, 600};
    } else if (mode == Alert::NoRange) return noRange(age % UNKNOWN_REPEAT_MS);
    else if (mode == Alert::Water) return water(age % 1400);
    else if (mode == Alert::Both) {
      // Short obstacle tap and low tone, then the two long wet pulses.
      const uint32_t t = age % 1800;
      if (t < 300) return {true, 600};
      if (t >= 400) return water(t - 400);
    } else if (mode == Alert::WetNoRange) {
      const uint32_t t = age % 2200;
      if (t < 1400) return water(t);
      return noRange(t - 1400);
    } else if (mode == Alert::CheckWater) {
      if (age % 3000 < 150) return {true, 1800};
    }
    return {false, 0};
  }
 public:
  Alert current() const { return acknowledgement ? Alert::Sos : mode; }
  Output update(uint32_t now, int cm, bool wet, bool press, bool hold = false,
                bool unknown = false, bool checkWater = false) {
    const bool close = hold || (cm >= 0 && cm < DANGER_CM);
    const Alert next = wet ? (close ? Alert::Both : unknown ? Alert::WetNoRange : Alert::Water)
                     : unknown ? Alert::NoRange : close ? Alert::Obstacle
                     : checkWater ? Alert::CheckWater : Alert::Quiet;
    if (next != mode) { start = now; mode = next; }
    Output out = pattern(now - start);
    if (press) { pressedAt = now; acknowledgement = true; }
    if (acknowledgement) {
      const uint32_t t = now - pressedAt;
      if (t >= 500) acknowledgement = false;
      else {
        // Preserve the hazard vibration. Acknowledge ONLY the local press.
        if (mode == Alert::Quiet) out.motor = true;
        if (t < 200) out.hz = 1000;
        else if (t >= 300) out.hz = 1500;
      }
    }
    return out;
  }
};
}  // namespace stick
