#pragma once
#include <stdint.h>
namespace stick {
class Button {
  bool armed = true, releasing = false;
  uint32_t highSince = 0;
 public:
  bool update(uint32_t now, bool edge, bool down) {
    if (edge || down) {
      releasing = false;
      if (!armed) return false;
      armed = false;
      return true;
    }
    if (!armed) {
      if (!releasing) { releasing = true; highSince = now; }
      if (uint32_t(now - highSince) >= 50) armed = true;
    }
    return false;
  }
};
}
