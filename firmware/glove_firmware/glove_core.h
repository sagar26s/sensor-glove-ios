// glove_core.h - sensing, calibration, gestures, LED, BOOT button, Serial and message log.
// No radio code here: BLE (glove_ble) and Wi-Fi (glove_web) sit on top of this.
#pragma once
#include "glove_config.h"
#include "glove_protocol.h"

enum Gest { G_NONE, G_WATER, G_WASHROOM, G_BOTH, G_PAIN, G_EMERGENCY };
enum CalState { CAL_IDLE = 0, CAL_OPEN = 1, CAL_GAP = 2, CAL_FIST = 3 };

struct LogItem { uint32_t id; uint32_t t; bool emg; uint8_t code; char msg[40]; };
typedef void (*GloveEventSink)(const LogItem& item, bool replay);

void gloveBegin(uint16_t bootId);      // pins, ADC, history, saved calibration
void gloveLoop();                      // button, serial, sampling, gestures, CSV, LEDs
bool gloveCommand(const uint8_t* data, size_t len);   // call from loop context only; false if ignored
void gloveSetEventSink(GloveEventSink sink);          // one sink (BLE); nullptr allowed
GloveSnapshot gloveSnapshot();
uint16_t gloveBootId();

void startCal(bool guided);
void acknowledge();

extern const int PIN_ADC[NCH];
extern const char* G_NAME[];
extern float rNow[NCH], pctNow[NCH], corrNow[NF], score[NF];
extern bool bent[NF], weak[NF];
extern bool calOpenDone, calFistDone, emergencyActive;
extern CalState calState;
extern Gest candG;
extern float holdFrac;
extern LogItem logBuf[LOG_N];
extern uint32_t logCount;
