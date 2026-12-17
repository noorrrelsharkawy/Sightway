#pragma once
#include "Timing.h"
#include "Button.h"
#include "Emergency.h"
#ifndef SIGHTWAY_HOST_TEST
#include <Arduino.h>
#include <TinyGPSPlus.h>
#include <BLEDevice.h>
#include <BLEServer.h>
#include <BLE2902.h>
#include <atomic>
#include <BLESecurity.h>
#include "Network.h"
#endif

namespace board {
constexpr int TRIG_PIN = 26, ECHO_PIN = 27;
constexpr int WATER_PWR = 32, WATER_SENSOR_PIN = 34;
constexpr int BUZZER_PIN = 13, SOS_PIN = 33, MOTOR_PIN = 25;
constexpr int GPS_RX = 16, GPS_TX = 17;
constexpr int BUZZER_CHANNEL = 0;  // Arduino ESP32 2.0.17 LEDC
constexpr char SERVICE_UUID[] = "6e400001-b5a3-f393-e0a9-e50e24dcca9e";
constexpr char DATA_UUID[] = "6e400003-b5a3-f393-e0a9-e50e24dcca9e";

constexpr char STATUS_UUID[] = "6e400004-b5a3-f393-e0a9-e50e24dcca9e";

struct Report {
  uint32_t at, pings, lastGap, maxGap, timeouts, motorEcho, toneEcho;
  int cm, adc;
  bool wet, sos, motor, held;
  uint16_t hz;
  stick::RangeState range;
  stick::WaterState water;
  sos::Status emergency;
  uint16_t sequence;
  bool gpsFresh;
};

inline int formatPacket(const Report& r, char (&buf)[20]) {
  return snprintf(buf, sizeof(buf), "D:%d,W:%d,S:%d", r.cm, r.wet ? 1 : r.water==stick::WaterState::Dry ? 0 : -1, int(r.sos || r.emergency.pending>0));
}

inline void statusPacket(const Report& r, uint8_t (&data)[20]) {
  data[0]=2;
  data[1]=uint8_t(r.range); data[2]=uint8_t(r.water); data[3]=uint8_t(r.emergency.state);
  data[4]=uint8_t(r.cm);
  data[5]=r.emergency.pending;
  data[6]=r.emergency.accepted;
  data[7]=uint8_t(r.sos)|(r.wet<<1)|(r.held<<2)|(r.gpsFresh<<3)|
          (r.emergency.storageError<<4)|(SW_CALIBRATED<<5);
  for (uint8_t i=0;i<4;++i) {
    data[8+i]=uint8_t(r.emergency.id>>(8*i));
    data[12+i]=uint8_t(r.at>>(8*i));
  }
  data[16]=uint8_t(r.sequence); data[17]=uint8_t(r.sequence>>8);
  data[18]=uint8_t(r.timeouts); data[19]=uint8_t(r.timeouts>>8);
}
#ifndef SIGHTWAY_HOST_TEST
#include "Reports.h"
#else
void startReports();
void publish(const Report&);
#endif

HardwareSerial gpsSerial(2);
TinyGPSPlus gps;
portMUX_TYPE lock = portMUX_INITIALIZER_UNLOCKED;
stick::Echo echo;
volatile bool sosEdge = false;
stick::Water water;
stick::Button button;
stick::Alerts alerts;
stick::RangeTracker range;
stick::Output out{false, 0};
int cm = -1;
uint32_t lastPing = 0, lastGap = 0, maxGap = 0, count = 0, timeouts = 0;
uint32_t lastReport = 0, motorEcho = 0, toneEcho = 0;
bool firstPing = true, sosSinceReport = false;
sos::Status emergency{};
uint32_t eventNumber=0;
uint16_t sequence=0;
bool gpsFresh=false;
#if !defined(SIGHTWAY_HOST_TEST)
// Keep an old fix from becoming "new" after a 32-bit millis rollover.
bool fixExpired=true;
#endif

void serviceSOS(bool press,uint32_t now) {
#ifndef SIGHTWAY_HOST_TEST
  if (delivery::states) {
    sos::Status state;
    if (xQueueReceive(delivery::states,&state,0)) emergency=state;
  }
  if (gps.location.isUpdated()) {
    (void)gps.location.lat(); // consume TinyGPS++ update marker
    fixExpired=false;
  }
  if (!gps.location.isValid() || gps.location.age()>sos::MAX_FIX_AGE) fixExpired=true;
  gpsFresh=!fixExpired;
#else
  (void)now;
#endif
  if (!press) return;
  if (++eventNumber==0) ++eventNumber;
  emergency.id=eventNumber;
  emergency.accepted=0;
  emergency.state=sos::State::Local;
#ifndef SIGHTWAY_HOST_TEST
  if (!delivery::presses) return;
  sos::Fix fix{};
  if (gpsFresh) fix={gps.location.lat(),gps.location.lng(),uint32_t(gps.location.age()),true};
  const sos::Press event{eventNumber,now,delivery::epoch(),fix};
  emergency.state=xQueueSend(delivery::presses,&event,0)==pdTRUE ? sos::State::Pending : sos::State::Full;
#endif
}


void IRAM_ATTR onEcho() {
  portENTER_CRITICAL_ISR(&lock);
  echo.edge(digitalRead(ECHO_PIN) == HIGH, micros());
  portEXIT_CRITICAL_ISR(&lock);
}
void IRAM_ATTR onSOS() {
  portENTER_CRITICAL_ISR(&lock);
  sosEdge = true;
  portEXIT_CRITICAL_ISR(&lock);
}

void begin() {
  Serial.begin(115200);
  pinMode(TRIG_PIN, OUTPUT); digitalWrite(TRIG_PIN, LOW);
  pinMode(ECHO_PIN, INPUT);
  pinMode(WATER_PWR, OUTPUT); digitalWrite(WATER_PWR, LOW);
  pinMode(WATER_SENSOR_PIN, INPUT);
  pinMode(BUZZER_PIN, OUTPUT); digitalWrite(BUZZER_PIN, LOW);
  pinMode(MOTOR_PIN, OUTPUT); digitalWrite(MOTOR_PIN, LOW);
  pinMode(SOS_PIN, INPUT_PULLUP);
  ledcSetup(BUZZER_CHANNEL, 1000, 10);
  ledcWrite(BUZZER_CHANNEL, 0);
  ledcAttachPin(BUZZER_PIN, BUZZER_CHANNEL);
  gpsSerial.setRxBufferSize(2048);
  gpsSerial.begin(9600, SERIAL_8N1, GPS_RX, GPS_TX);
  attachInterrupt(digitalPinToInterrupt(SOS_PIN), onSOS, FALLING);
  attachInterrupt(digitalPinToInterrupt(ECHO_PIN), onEcho, CHANGE);
  Serial.println("STAGE 3 BENCH | verify ADC profile before use");
#ifndef SIGHTWAY_HOST_TEST
  eventNumber=esp_random();
  Serial.println(delivery::start() ? "Remote SOS configured, waiting for network and UTC" : "NO REMOTE SOS");
#endif
  lastReport = millis();
  startReports();
}

void measure(uint32_t now) {
  if (firstPing) range.begin(now);
  uint32_t width = 0, ageUs = 0;
  portENTER_CRITICAL(&lock);
  const bool ready = echo.read(micros(), width, &ageUs);
  portEXIT_CRITICAL(&lock);
  if (ready && width == 0) ++timeouts;
  // A pulse buffered before a long stall is not a fresh observation.
  const uint32_t ageMs = ageUs / 1000;
  const uint32_t maxPingAge = stick::RANGE_EXPIRY_MS + stick::TIMEOUT_US / 1000;
  if (ready && ageMs < stick::RANGE_EXPIRY_MS && !stick::elapsed(now, lastPing, maxPingAge)) {
    range.sample(width, now - ageMs);
    // Count accepted readings while the output command is still active.
    // This is not feedback from a physical motor or microphone.
    if (range.cm() >= 0 && out.motor) ++motorEcho;
    if (range.cm() >= 0 && out.hz) ++toneEcho;
  }
  range.advance(now);
  cm = range.cm();
  if (!firstPing && !stick::elapsed(now, lastPing, stick::PING_MS)) return;
  if (!firstPing) {
    lastGap = now - lastPing;
    if (lastGap > maxGap) maxGap = lastGap;
  }
  firstPing = false;
  lastPing = now;
  ++count;
  digitalWrite(TRIG_PIN, LOW);
  delayMicroseconds(2);
  portENTER_CRITICAL(&lock);
  echo.arm(micros());
  digitalWrite(TRIG_PIN, HIGH);
  delayMicroseconds(10);
  digitalWrite(TRIG_PIN, LOW);
  portEXIT_CRITICAL(&lock);
}

void readWater(uint32_t now) {
  if (water.startIfDue(now)) digitalWrite(WATER_PWR, HIGH);
  if (!water.ready(now)) return;
  int sum = 0;
  for (int i = 0; i < 5; ++i) sum += analogRead(WATER_SENSOR_PIN);
  digitalWrite(WATER_PWR, LOW);
  water.sample(now, sum / 5);
}

void tick() {
  const uint32_t now = millis();
  measure(now);
  readWater(now);
  portENTER_CRITICAL(&lock);
  const bool pressed = sosEdge;
  sosEdge = false;
  portEXIT_CRITICAL(&lock);
  const bool sos = button.update(now, pressed, digitalRead(SOS_PIN) == LOW);
  serviceSOS(sos,now);
  sosSinceReport = sosSinceReport || sos;
  const bool held = range.held();
  const stick::Output next = alerts.update(now, cm, water.wet, sos, held,
                                          range.state() == stick::RangeState::Unknown,
                    water.state == stick::WaterState::Rail || (water.last >= 0 && water.state == stick::WaterState::Uncertain));
  if (next.motor != out.motor) digitalWrite(MOTOR_PIN, next.motor ? HIGH : LOW);
  if (next.hz != out.hz) ledcWriteTone(BUZZER_CHANNEL, next.hz);
  out = next;

  // Bound UART work per iteration even with a continuous stream.
  for (int i = 0; i < 32 && gpsSerial.available(); ++i) gps.encode(gpsSerial.read());
  if (stick::elapsed(now, lastReport, stick::REPORT_MS)) {
    lastReport = now;
    publish({now, count, lastGap, maxGap, timeouts, motorEcho, toneEcho, cm, water.last,
             water.wet, sosSinceReport, out.motor, held, out.hz, range.state(), water.state, emergency, ++sequence, gpsFresh});
    sosSinceReport = false;
  }
  vTaskDelay(1);  // yield for one scheduler tick, independent of the alert length
}
}  // namespace board
