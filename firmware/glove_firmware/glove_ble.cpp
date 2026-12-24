// glove_ble.cpp - BLE transport. Callbacks run on the Bluetooth task, so they only
// queue bytes or set flags; all glove logic runs in loop() context through bleLoop().
#include <Arduino.h>
#include <BLE.h>
#include <freertos/FreeRTOS.h>
#include <freertos/queue.h>
#include "glove_config.h"
#include "glove_protocol.h"
#include "glove_core.h"
#include "glove_ble.h"

#if GLOVE_ENABLE_WIFI
#define INFO_TEXT "SensorGlove fw=" FW_VERSION " proto=1 wifi=1"
#else
#define INFO_TEXT "SensorGlove fw=" FW_VERSION " proto=1 wifi=0"
#endif

static const size_t CMD_MAX = 8;
struct CmdMsg { uint8_t len; uint8_t data[CMD_MAX]; };
static QueueHandle_t cmdQueue = nullptr;

struct OutEvent { uint8_t code; bool replay; uint32_t seq; uint32_t t; };
static const int FIFO_N = 32;
static OutEvent fifo[FIFO_N];
static int fifoHead = 0, fifoCount = 0;

static BLEServer bleServer;
static BLECharacteristic stateChr, eventChr, commandChr, infoChr;

static volatile bool connectedFlag = false;
static volatile bool disconnectedFlag = false;

static unsigned long lastState = 0, lastEventSent = 0;

static void encodeOut(const OutEvent& e, uint8_t out[EVENT_LEN]) {
  uint32_t age = millis() - e.t;       // age at the moment of sending
  encodeEvent(e.code, e.replay, gloveBootId(), e.seq, age, out);
}

// called by glove_core in loop() context
static void onGloveEvent(const LogItem& item, bool replay) {
  OutEvent e = { item.code, replay, item.id, item.t };
  uint8_t buf[EVENT_LEN];
  encodeOut(e, buf);
  eventChr.setValue(buf, EVENT_LEN);
  if (!replay && eventChr.getSubscribedCount() == 0) {
    // Not queued: the app asks for a replay later. Make the next bleLoop() refresh the
    // readable STATE, so a phone that is just subscribing does not read an old one.
    // (Not here: sendMessage() sets emergencyActive only after this call.)
    lastState = millis() - 100;
    return;
  }
  if (fifoCount == FIFO_N) {
    fifoHead = (fifoHead + 1) % FIFO_N;
    fifoCount--;
    Serial.println("# BLE: event fifo overflow");
  }
  fifo[(fifoHead + fifoCount) % FIFO_N] = e;
  fifoCount++;
}

void bleBegin() {
  cmdQueue = xQueueCreate(8, sizeof(CmdMsg));
  if (!cmdQueue || !BLE.begin(BLE_DEVICE_NAME)) {
    Serial.println("# BLE: failed to start");
    return;
  }

  bleServer = BLE.createServer();
  bleServer.onConnect([](BLEServer &, const BLEConnInfo &) { connectedFlag = true; });
  bleServer.onDisconnect([](BLEServer &, const BLEConnInfo &, uint8_t) { disconnectedFlag = true; });

  BLEService svc = bleServer.createService(UUID_SERVICE);
  stateChr = svc.createCharacteristic(UUID_STATE, BLEProperty::Read | BLEProperty::Notify, BLEPermission::ReadOpen);
  eventChr = svc.createCharacteristic(UUID_EVENT, BLEProperty::Read | BLEProperty::Notify, BLEPermission::ReadOpen);
  commandChr = svc.createCharacteristic(UUID_COMMAND, BLEProperty::Write, BLEPermission::WriteOpen);
  infoChr = svc.createCharacteristic(UUID_INFO, BLEProperty::Read, BLEPermission::ReadOpen);

  infoChr.setValue(reinterpret_cast<const uint8_t *>(INFO_TEXT), sizeof(INFO_TEXT) - 1);   // no terminator

  commandChr.onWrite([](BLECharacteristic &c, const BLEConnInfo &) {
    size_t n = 0;
    const uint8_t *p = c.getValue(&n);
    if (n > CMD_MAX) return;
    CmdMsg m = {};
    m.len = (uint8_t)n;
    if (n > 0 && p) memcpy(m.data, p, n);
    xQueueSend(cmdQueue, &m, 0);
  });

  gloveSetEventSink(onGloveEvent);

  bleServer.advertiseOnDisconnect(true);
  if (!bleServer.start()) Serial.println("# BLE: server failed to start");

  // advertising packet: flags + service UUID (iOS background scan needs it); scan response: name
  BLEAdvertising adv = BLE.getAdvertising();
  BLEAdvertisementData advData;
  advData.setFlags(BLEAdvFlag::GeneralDisc | BLEAdvFlag::BrEdrNotSupported);
  advData.addServiceUUID(UUID_SERVICE);
  BLEAdvertisementData scanData;
  scanData.setName(BLE_DEVICE_NAME);
  adv.setAdvertisementData(advData);
  adv.setScanResponseData(scanData);
  if (adv.start()) Serial.println("# BLE: advertising as " BLE_DEVICE_NAME);
  else Serial.println("# BLE: advertising failed to start");
}

void bleLoop() {
  if (!cmdQueue) return;

  if (disconnectedFlag) { disconnectedFlag = false; Serial.println("# BLE: phone disconnected"); }
  if (connectedFlag)    { connectedFlag = false;    Serial.println("# BLE: phone connected"); }

  CmdMsg m;
  while (xQueueReceive(cmdQueue, &m, 0) == pdTRUE) gloveCommand(m.data, m.len);

  unsigned long now = millis();
  if (now - lastState >= 100) {
    lastState = now;
    uint8_t buf[STATE_LEN];
    encodeState(gloveSnapshot(), buf);
    stateChr.setValue(buf, STATE_LEN);
    if (stateChr.getSubscribedCount() > 0) stateChr.notify();
  }

  if (fifoCount > 0 && now - lastEventSent >= 20) {
    lastEventSent = now;
    uint8_t buf[EVENT_LEN];
    encodeOut(fifo[fifoHead], buf);
    // Per-connection notify: the broadcast overload returns OK even when a send fails.
    // Sending buf leaves the readable value (the latest event) untouched.
    bool sent = true;                    // no subscriber left: drop, the app asks for a replay
    for (uint16_t conn : eventChr.getSubscribedConnections())
      if (!eventChr.notify(conn, buf, EVENT_LEN)) sent = false;   // e.g. link congested: try again
    if (sent) {
      fifoHead = (fifoHead + 1) % FIFO_N;
      fifoCount--;
    }
  }
}
