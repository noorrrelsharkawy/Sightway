#pragma once
// Included by Timing.h after the common interval constants.
#ifdef __has_include
#if __has_include("Water.local.h")
#include "Water.local.h"
#endif
#endif
#ifndef SW_DRY_EDGE
#define SW_DRY_EDGE 300
#define SW_WET_EDGE 1000
#define SW_CALIBRATED 0
#endif
namespace stick {
static_assert(SW_DRY_EDGE > 0 && SW_DRY_EDGE < 4095 && SW_WET_EDGE > 0 &&
              SW_WET_EDGE < 4095 && SW_DRY_EDGE != SW_WET_EDGE, "Invalid ADC bounds");
enum class WaterState : uint8_t { Uncertain, Dry, Rising, Wet, Rail };
inline const char* waterLabel(WaterState w) {
  switch (w) {
    case WaterState::Dry: return "DRY";
    case WaterState::Rising: return "RISING";
    case WaterState::Wet: return "WET";
    case WaterState::Rail: return "CHECK_ADC";
    default: return "UNCERTAIN";
  }
}
class Water {
  uint32_t poweredAt = 0, roseAt = 0, previousAt = 0;
  bool powered = false, rising = false, drying = false;
 public:
  int last = -1;
  bool wet = false;
  WaterState state = WaterState::Uncertain;
  bool startIfDue(uint32_t now) {
    if (powered || (last >= 0 && !elapsed(now, poweredAt, WATER_MS))) return false;
    powered = true;
    poweredAt = now;
    return true;
  }
  bool ready(uint32_t now) const { return powered && elapsed(now, poweredAt, SETTLE_MS); }
  void sample(uint32_t now, int value) {
    powered = false;
    // A missing series of samples is not a sustained wet or dry observation.
    if (last >= 0 && elapsed(now, previousAt, 2 * WATER_MS)) rising = drying = false;
    previousAt = now;
    last = value;
    if (value <= 0 || value >= 4095) {
      rising = drying = false;
      state = WaterState::Rail;  // can't infer an open wire from ADC alone
      return;                    // keep an already confirmed alarm
    }
    const bool increasing = SW_WET_EDGE > SW_DRY_EDGE;
    const bool high = increasing ? value >= SW_WET_EDGE : value <= SW_WET_EDGE;
    const bool low  = increasing ? value <= SW_DRY_EDGE : value >= SW_DRY_EDGE;
    if (wet) {
      if (low && drying) wet = false;
      drying = low;
      state = wet ? WaterState::Wet : WaterState::Dry;
      return;
    }
    if (high) {
      if (!rising) { roseAt = now; rising = true; }
      if (elapsed(now, roseAt, CONFIRM_MS)) {
        wet = true;
        drying = rising = false;
      }
      state = wet ? WaterState::Wet : WaterState::Rising;
    } else {
      rising = drying = false;
      state = low ? WaterState::Dry : WaterState::Uncertain;
    }
  }
};
}
