// Build with -I pointing at firmware/esp32-hardware/tests, then redirect stdout
// to test/fixtures/esp32.csv. Compiles the actual sketch against its host shim.
#define SIGHTWAY_HOST_TEST
#include "host.h"
#include "../stick/esp32_smart/esp32_smart.ino"
namespace board {
void startReports() {}
void publish(const Report& r) {
  uint8_t packet[20]; statusPacket(r,packet);
  for(int i=0;i<20;i++) printf("%d%c",int(packet[i]),i==19?'\n':',');
}
}
int main(){
  adcValue=2200; echoWidth=20*58; setup(); pins[33]=false; irq[33]();
  while(millis()<4300) loop();
  echoWidth=0; pins[33]=true;
  while(millis()<6000) loop();
  adcValue=100; echoWidth=140*58;
  while(millis()<8800) loop();
}
