#pragma once
#include "Timing.h"
#ifndef SIGHTWAY_HOST_TEST
#include <Arduino.h>
#include <TinyGPSPlus.h>
#include <BLEDevice.h>
#include <BLEServer.h>
#include <BLE2902.h>
#include <atomic>
#endif

namespace board {
constexpr int TRIG_PIN = 26, ECHO_PIN = 27;
constexpr int WATER_PWR = 32, WATER_SENSOR_PIN = 34;
constexpr int BUZZER_PIN = 13, SOS_PIN = 33, MOTOR_PIN = 25;
constexpr int GPS_RX = 16, GPS_TX = 17;
constexpr int BUZZER_CHANNEL = 0;  // Arduino ESP32 2.0.17 LEDC
constexpr char SERVICE_UUID[] = "6e400001-b5a3-f393-e0a9-e50e24dcca9e";
constexpr char DATA_UUID[] = "6e400003-b5a3-f393-e0a9-e50e24dcca9e";

struct Report {
  uint32_t at, pings, lastGap, maxGap, timeouts, motorEcho, toneEcho;
  int cm, adc;
  bool wet, sos, motor, held;
  uint16_t hz;
};

inline int formatPacket(const Report& r, char (&buf)[20]) {
  return snprintf(buf, sizeof(buf), "D:%d,W:%d,S:%d", r.cm, int(r.wet), int(r.sos));
}

#ifndef SIGHTWAY_HOST_TEST
QueueHandle_t reports = nullptr;
BLECharacteristic* dataChar = nullptr;
std::atomic<bool> phoneConnected{false};

class Events : public BLEServerCallbacks {
  void onConnect(BLEServer*) override { phoneConnected = true; }
  void onDisconnect(BLEServer*) override {
    phoneConnected = false;
    BLEDevice::startAdvertising();
  }
};

// Neither BLE startup nor notify/printing is on the local sensing path.
void reportTask(void*) {
  BLEDevice::init("BlindStick");
  BLEServer* server = BLEDevice::createServer();
  server->setCallbacks(new Events());
  BLEService* service = server->createService(SERVICE_UUID);
  dataChar = service->createCharacteristic(DATA_UUID, BLECharacteristic::PROPERTY_NOTIFY);
  dataChar->addDescriptor(new BLE2902());
  service->start();
  BLEAdvertising* adv = BLEDevice::getAdvertising();
  adv->addServiceUUID(SERVICE_UUID);
  adv->setScanResponse(true);
  BLEDevice::startAdvertising();
  Report r;
  for (;;) {
    if (xQueueReceive(reports, &r, portMAX_DELAY) != pdTRUE) continue;
    char msg[20];
    const int n = formatPacket(r, msg);
    Serial.printf("t=%lu n=%lu gap=%lu max=%lu timeout=%lu motorEcho=%lu toneEcho=%lu %s adc=%d motor=%d held=%d Hz=%u\n",
        (unsigned long)r.at, (unsigned long)r.pings, (unsigned long)r.lastGap,
        (unsigned long)r.maxGap, (unsigned long)r.timeouts,
        (unsigned long)r.motorEcho, (unsigned long)r.toneEcho, msg, r.adc,
        int(r.motor), int(r.held), unsigned(r.hz));
    if (phoneConnected && n > 0 && n < int(sizeof(msg))) {
      dataChar->setValue(reinterpret_cast<uint8_t*>(msg), n);
      dataChar->notify();
    }
  }
}
void startReports() {
  reports = xQueueCreate(1, sizeof(Report));
  if (!reports || xTaskCreate(reportTask, "stick-report", 6144, nullptr, 1, nullptr) != pdPASS) {
    if (reports) vQueueDelete(reports);
    reports = nullptr;
    Serial.println("ERROR: no reporting task. BLE and timing log unavailable.");
  }
}
void publish(const Report& r) {
  if (reports) xQueueOverwrite(reports, &r);
}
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
stick::Alerts alerts;
stick::ObstacleHold obstacle;
stick::Output out{false, 0};
int cm = -1;
uint32_t lastPing = 0, lastGap = 0, maxGap = 0, count = 0, timeouts = 0;
uint32_t lastReport = 0, motorEcho = 0, toneEcho = 0;
bool firstPing = true, sosSinceReport = false;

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
  Serial.println("PHASE 1B BENCH ONLY | start DRY | NO REMOTE SOS");
  lastReport = millis();
  startReports();
}

void measure(uint32_t now) {
  uint32_t width = 0;
  portENTER_CRITICAL(&lock);
  const bool ready = echo.read(micros(), width);
  portEXIT_CRITICAL(&lock);
  if (ready) {
    cm = stick::distance(width);
    obstacle.sample(width);
    if (width == 0) ++timeouts;
    // Count accepted readings while the output command is still active.
    // This is not feedback from a physical motor or microphone.
    if (cm >= 0 && out.motor) ++motorEcho;
    if (cm >= 0 && out.hz) ++toneEcho;
  }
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
  const bool sos = pressed || digitalRead(SOS_PIN) == LOW;
  sosSinceReport = sosSinceReport || sos;
  const bool held = obstacle.activeWarning() && (cm < 0 || cm >= stick::DANGER_CM);
  const stick::Output next = alerts.update(now, cm, water.wet, sos, held);
  if (next.motor != out.motor) digitalWrite(MOTOR_PIN, next.motor ? HIGH : LOW);
  if (next.hz != out.hz) ledcWriteTone(BUZZER_CHANNEL, next.hz);
  out = next;

  // Bound UART work per iteration even with a continuous stream.
  for (int i = 0; i < 32 && gpsSerial.available(); ++i) gps.encode(gpsSerial.read());
  if (stick::elapsed(now, lastReport, stick::REPORT_MS)) {
    lastReport = now;
    publish({now, count, lastGap, maxGap, timeouts, motorEcho, toneEcho, cm, water.last,
             water.wet, sosSinceReport, out.motor, held, out.hz});
    sosSinceReport = false;
  }
  vTaskDelay(1);  // yield for one scheduler tick, independent of the alert length
}
}  // namespace board
