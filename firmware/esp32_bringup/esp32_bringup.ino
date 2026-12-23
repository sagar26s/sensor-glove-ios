/*
  esp32_bringup.ino  -  first test for the NodeMCU ESP-32S
  1. The blue LED on the board blinks once a second  -> upload works.
  2. Serial Monitor (115200 baud) prints the voltage on P32, P33, P34, P35
     and, when a sensor divider is connected, the sensor's resistance.

  Pins with nothing connected print random numbers. That is normal.
*/

const int   LED_PIN   = 2;                  // on-board blue LED
const int   ADC_PINS[4] = {32, 33, 34, 35};
const char* NAMES[4]    = {"P32 thumb", "P33 index", "P34 middle", "P35 ref"};

const float VCC_MV  = 3300.0;   // change to your multimeter reading of 3V3 -> GND, in mV
const float R_FIXED = 8200.0;   // ohms, the fixed resistor under each sensor

void setup() {
  Serial.begin(115200);
  pinMode(LED_PIN, OUTPUT);
  analogReadResolution(12);
  analogSetAttenuation(ADC_11db);   // lets the ADC read up to about 3.1 V
  delay(500);
  Serial.println();
  Serial.println("ESP32 bring-up test running");
}

void loop() {
  static bool led = false;
  led = !led;
  digitalWrite(LED_PIN, led ? HIGH : LOW);

  for (int i = 0; i < 4; i++) {
    long sum = 0;
    for (int k = 0; k < 32; k++) sum += analogReadMilliVolts(ADC_PINS[i]);
    float mv = sum / 32.0;

    Serial.print(NAMES[i]);
    Serial.print(": ");
    Serial.print(mv, 0);
    Serial.print(" mV");
    if (mv > 150 && mv < VCC_MV - 150) {
      float r = R_FIXED * (VCC_MV - mv) / mv;
      Serial.print(" = ");
      Serial.print(r / 1000.0, 2);
      Serial.print(" kOhm");
    }
    Serial.print("   |   ");
  }
  Serial.println();
  delay(500);
}
