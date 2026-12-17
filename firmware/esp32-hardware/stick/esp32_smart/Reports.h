#pragma once
// Within the board namespace. Never notify an unauthenticated connection.
QueueHandle_t reports = nullptr;
BLECharacteristic *legacy = nullptr, *details = nullptr;
BLE2902 *legacyCcc = nullptr, *detailsCcc = nullptr;
std::atomic<bool> secure{false}, linked{false}, pairing{false};
std::atomic<uint32_t> pairAt{0}, connectedAt{0};
std::atomic<bool> enrollmentDenied{false};
bool pairingOpen() {
  return pairing && uint32_t(millis()-pairAt.load()) < 60000;
}
class Security : public BLESecurityCallbacks {
  uint32_t onPassKeyRequest() override { return esp_random()%1000000; }
  bool onConfirmPIN(uint32_t) override { return false; }
  bool onSecurityRequest() override { return pairingOpen() || esp_ble_get_bond_device_num()>0; }
  void onPassKeyNotify(uint32_t key) override {
    // Only reveal a new passkey locally during an intentional enrollment window.
    if (!pairingOpen()) { enrollmentDenied=true; return; }
    Serial.printf("Private pairing code %06lu\n",(unsigned long)key);
  }
  void onAuthenticationComplete(esp_ble_auth_cmpl_t result) override {
    const unsigned need=ESP_LE_AUTH_REQ_SC_MITM;
    const bool ok=result.success && !enrollmentDenied && (result.auth_mode & need)==need;
    secure=ok && linked;
    if (secure) pairing=false;
    else esp_ble_gap_disconnect(result.bd_addr);
  }
};
class Events : public BLEServerCallbacks {
  void onConnect(BLEServer*) override {
    secure=false; enrollmentDenied=false; connectedAt=millis(); linked=true;
  }
  void onDisconnect(BLEServer*) override {
    secure=false;
    linked=false;
    legacyCcc->setNotifications(false);
    detailsCcc->setNotifications(false);
    BLEDevice::startAdvertising();
  }
};
BLECharacteristic* endpoint(BLEService* service,const char* uuid,BLE2902*& descriptor) {
  auto ch=service->createCharacteristic(uuid,BLECharacteristic::PROPERTY_NOTIFY);
  ch->setAccessPermissions(ESP_GATT_PERM_READ_ENC_MITM);
  descriptor=new BLE2902();
  descriptor->setAccessPermissions(ESP_GATT_PERM_READ_ENC_MITM|ESP_GATT_PERM_WRITE_ENC_MITM);
  ch->addDescriptor(descriptor);
  return ch;
}
void reportTask(void*) {
  BLEDevice::init("BlindStick");
  BLEDevice::setSecurityCallbacks(new Security());
  BLEDevice::setEncryptionLevel(ESP_BLE_SEC_ENCRYPT_MITM);
  BLESecurity protection;
  protection.setAuthenticationMode(ESP_LE_AUTH_REQ_SC_MITM_BOND);
  protection.setCapability(ESP_IO_CAP_OUT);
  protection.setKeySize(16);
  uint8_t onlySecure=ESP_BLE_ONLY_ACCEPT_SPECIFIED_AUTH_ENABLE;
  esp_ble_gap_set_security_param(ESP_BLE_SM_ONLY_ACCEPT_SPECIFIED_SEC_AUTH,&onlySecure,sizeof(onlySecure));
  protection.setInitEncryptionKey(ESP_BLE_ENC_KEY_MASK|ESP_BLE_ID_KEY_MASK);
  protection.setRespEncryptionKey(ESP_BLE_ENC_KEY_MASK|ESP_BLE_ID_KEY_MASK);
  BLEServer* server=BLEDevice::createServer();
  server->setCallbacks(new Events());
  BLEService* service=server->createService(SERVICE_UUID);
  legacy=endpoint(service,DATA_UUID,legacyCcc);
  details=endpoint(service,STATUS_UUID,detailsCcc);
  service->start();
  BLEAdvertising* adv=BLEDevice::getAdvertising();
  adv->addServiceUUID(SERVICE_UUID);
  adv->setScanResponse(true);
  BLEDevice::startAdvertising();
  Serial.println("For a new phone type PAIR and Enter on a private USB terminal.");
  char input[10]{};
  unsigned used=0;
  Report r{};
  for (;;) {
    if (xQueueReceive(reports,&r,portMAX_DELAY)!=pdTRUE) continue;
    for (int i=0;i<32 && Serial.available();++i) {
      const int c=Serial.read();
      if (c=='\n' || c=='\r') {
        if (used==4 && !memcmp(input,"PAIR",4)) {
          pairAt=millis(); pairing=true; Serial.println("Pairing window open for 60 seconds");
        }
        used=0;
      } else if (used<sizeof(input)) input[used++]=char(c);
    }
    if (!pairingOpen()) pairing=false;
    if (linked && !secure && (enrollmentDenied || uint32_t(millis()-connectedAt.load())>60000))
      server->disconnect(server->getConnId());
    char msg[20];
    const int n=formatPacket(r,msg);
    Serial.printf("t=%lu n=%lu gap=%lu max=%lu timeout=%lu motorEcho=%lu toneEcho=%lu %s adc=%d motor=%d held=%d Hz=%u range=%s water=%s cal=%d SOS=%s id=%08lX pending=%u acceptedMask=%u storageError=%d\n",
        (unsigned long)r.at,(unsigned long)r.pings,(unsigned long)r.lastGap,
        (unsigned long)r.maxGap,(unsigned long)r.timeouts,
        (unsigned long)r.motorEcho,(unsigned long)r.toneEcho,msg,r.adc,
        int(r.motor),int(r.held),unsigned(r.hz),stick::rangeLabel(r.range),
        stick::waterLabel(r.water),SW_CALIBRATED,sos::name(r.emergency.state),
        (unsigned long)r.emergency.id,unsigned(r.emergency.pending),
        unsigned(r.emergency.accepted),int(r.emergency.storageError));
    if (secure && linked && server->getConnectedCount()==1 && n>0 && n<int(sizeof(msg))) {
      legacy->setValue(reinterpret_cast<uint8_t*>(msg),n);
      legacy->notify();
      uint8_t data[20];
      statusPacket(r,data);
      if (secure && linked) { details->setValue(data,sizeof(data)); details->notify(); }
    }
  }
}
void startReports() {
  reports=xQueueCreate(1,sizeof(Report));
  if (!reports || xTaskCreate(reportTask,"stick-report",7168,nullptr,1,nullptr)!=pdPASS) {
    if (reports) vQueueDelete(reports);
    reports=nullptr;
    Serial.println("ERROR: no reporting task. Local alerts remain active.");
  }
}
void publish(const Report& r) { if (reports) xQueueOverwrite(reports,&r); }
