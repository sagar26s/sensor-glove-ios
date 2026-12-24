/*
  glove_firmware.ino  (2-sensor version, firmware 2.0.0)
  Gesture-communication glove: printed graphene strain sensors + ESP32
  Board: Arduino IDE > Tools > Board "NodeMCU-32S", default settings (esp32 core 4.0.0)
  With GLOVE_ENABLE_WIFI = 1: "ESP32 Dev Module" + Partition Scheme "Huge APP (3MB No OTA/1MB SPIFFS)"
  Wiring (each sensor is the top half of a voltage divider):
      3V3 -- sensor --+-- GPIO pin
                      +-- fixed resistor -- GND
      Thumb  -> GPIO 34 (5th pin from 3V3)   Index -> GPIO 35 (6th pin from 3V3)
      Optional wrist reference strip -> GPIO 36 (VP, 3rd pin)  (then set USE_REFERENCE = true)
      Green LED: GPIO 25 -> 220 ohm -> LED long leg; short leg -> GND
      Red LED:   GPIO 26 -> 220 ohm -> LED long leg; short leg -> GND
      No LEDs?   leave USE_ONBOARD_LED = true and the board's own blue LED (GPIO 2) shows everything
  Phone: the SensorGlove iPhone app (Bluetooth LE). Wi-Fi page: GLOVE_ENABLE_WIFI in glove_config.h.
  Gestures:
      index bent, hold 1.5 s              -> "I need water"
      thumb bent, hold 1.5 s              -> "I need to use the washroom"
      both bent, hold 1.5 s, then release -> "I am in pain"
      both bent, keep holding to 4 s      -> EMERGENCY (alarm on the phone until acknowledged)

  BOOT button: short press = re-zero (hand open), hold 1 s+ = full calibration,
               during an EMERGENCY a short press = acknowledge
  Serial (115200): c = full calibration, z = re-zero, a = acknowledge; CSV every 100 ms, # = note
  Settings: glove_config.h (R_FIXED and PIN_ADC are in glove_core.cpp).
*/
#include "glove_config.h"
#include "glove_core.h"
#include "glove_ble.h"
#include "glove_web.h"

void setup() {
  Serial.begin(115200);
  uint16_t bootId = esp_random() & 0xFFFF;
  if (!bootId) bootId = 1;
  gloveBegin(bootId);
  bleBegin();
#if GLOVE_ENABLE_WIFI
  webBegin();
#endif

  delay(300);
  Serial.println();
  Serial.println("# BLE: advertising as " BLE_DEVICE_NAME);
#if GLOVE_ENABLE_WIFI
  Serial.printf("# Gesture glove ready. Wi-Fi: %s  password: %s  page: http://", AP_SSID, AP_PASS);
  Serial.println(WiFi.softAPIP());
#endif
  Serial.println(USE_REFERENCE ? "# Wrist reference strip: ON (GPIO 36)" : "# Wrist reference strip: not used");
  Serial.println(calFistDone ? "# Calibration loaded from memory - short-press BOOT to re-zero"
                             : "# Not calibrated - hold BOOT for 1 s, or press Calibrate on the phone");
  Serial.println("t_ms,R_thumb,R_index,R_ref,score_thumb,score_index");
}

void loop() {
  gloveLoop();
  bleLoop();
#if GLOVE_ENABLE_WIFI
  webLoop();
#endif
}
