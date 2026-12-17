#pragma once
#include <stdint.h>
#include <stddef.h>
#include <string.h>
namespace cam {
inline bool bearer(const char* header, size_t bytes, const char* token) {
  if (!header || !token || strlen(token)!=64 || bytes!=71 || memcmp(header,"Bearer ",7)!=0)
    return false;
  volatile uint8_t difference=0;
  for (size_t i=0;i<64;++i) difference|=uint8_t(header[7+i]^token[i]);
  return difference==0;
}
struct Retry {
  uint32_t at=0;
  bool ran=false;
  bool due(uint32_t now,uint32_t wait) {
    if (ran && uint32_t(now-at)<wait) return false;
    ran=true; at=now; return true;
  }
};
struct Lifecycle {
  bool initialized=false, serving=false;
  uint32_t address=0;
  Retry camera, link, web;
  template <typename Device>
  void step(Device& d,uint32_t now) {
    const uint32_t ip=d.ip();
    const bool bad=d.cameraFault();
    if (serving && (!ip || ip!=address || bad)) {
      d.stop();
      serving=false;
      address=0;
      web.ran=false;
    }
    if (bad && initialized) { d.release(); initialized=false; }
    if (!initialized && camera.due(now,5000)) initialized=d.init();
    if (!ip) {
      if (link.due(now,20000)) d.connect();
      return;
    }
    if (initialized && !serving && web.due(now,5000)) {
      if (d.start()) { serving=true; address=ip; }
      else d.stop(); // unwind partial startup
    }
  }
};
}
