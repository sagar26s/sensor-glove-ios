// glove_config.h - all tunables (check before uploading).
// The measured fixed resistors (R_FIXED) and the ADC pins (PIN_ADC) are arrays,
// so they are defined near the top of glove_core.cpp - edit them there.
#pragma once

// 0 = Bluetooth only (default). 1 = also run the old Wi-Fi hotspot web page.
#ifndef GLOVE_ENABLE_WIFI
#define GLOVE_ENABLE_WIFI 0
#endif

#define FW_VERSION      "2.0.0"

// ---- Bluetooth LE (must match the iPhone app) ----
#define BLE_DEVICE_NAME "SensorGlove"
#define UUID_SERVICE    "E7450001-7C7D-4347-B16C-30016B22A55A"
#define UUID_STATE      "E7450002-7C7D-4347-B16C-30016B22A55A"
#define UUID_EVENT      "E7450003-7C7D-4347-B16C-30016B22A55A"
#define UUID_COMMAND    "E7450004-7C7D-4347-B16C-30016B22A55A"
#define UUID_INFO       "E7450005-7C7D-4347-B16C-30016B22A55A"

// ---- Wi-Fi fallback (used only when GLOVE_ENABLE_WIFI is 1) ----
#define AP_SSID         "SensorGlove"
#define AP_PASS         "glove1234"           // must be 8 or more characters

static const float VCC_MV = 3300.0;                  // multimeter reading between 3V3 and GND, in millivolts
static const bool USE_REFERENCE = false;             // true only when the wrist reference strip is wired to GPIO 36 (VP)
static const bool USE_ONBOARD_LED = true;            // true = no external LEDs: all signals on the board's blue LED (GPIO 2)
static const int PIN_GREEN  = USE_ONBOARD_LED ? 2 : 25;
static const int PIN_RED    = 26;
static const int PIN_BUTTON = 0;                     // the board's BOOT button

static const int   ADC_SAMPLES   = 32;               // ADC reads averaged per reading
static const int   SMOOTH_N      = 10;               // readings in the moving average
static const unsigned long SAMPLE_MS    = 20;        // one reading every 20 ms (50 per second)
static const float BEND_ON       = 0.60;             // score above this = finger bent
static const float BEND_OFF      = 0.40;             // score below this = finger straight again
static const unsigned long HOLD_MS      = 1500;      // hold a gesture this long to send it
static const unsigned long EMERGENCY_MS = 4000;      // keep both fingers bent this long for EMERGENCY
static const float MIN_SWING_PCT = 0.5;              // finger changing less than this % from open to fist is "weak"
// =====================================================================

static const int NF = 2;                              // fingers: 0 = thumb, 1 = index
static const int NCH = 3;                             // channels: thumb, index, reference
static const int REF = 2;

static const unsigned long CAL_SETTLE_MS  = 500;
static const unsigned long CAL_COLLECT_MS = 3000;
static const unsigned long CAL_GAP_MS     = 2500;
static const int LOG_N = 20;
