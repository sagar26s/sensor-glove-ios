// glove_core.cpp - glove logic, moved from the single-file sketch. See glove_core.h.
#include <Arduino.h>
#include <Preferences.h>
#include <math.h>
#include "glove_core.h"

float R_FIXED[3] = {8200, 8200, 8200};        // ohms, measured fixed resistors: thumb, index, ref
const int PIN_ADC[NCH] = {34, 35, 36};          // thumb = P34, index = P35, unused reference = VP/36 (ADC1 pins only)
const char* CH_NAME[NCH] = {"thumb", "index", "ref"};

const char* G_NAME[] = {"none", "water", "washroom", "both", "pain", "emergency"};

Preferences prefs;

// ---- live values ----
float histR[NCH][SMOOTH_N];
int   histPos = 0, histFill = 0;
float rNow[NCH];      // smoothed resistance in ohms (NAN = no signal)
float pctNow[NCH];    // % change from the open-hand baseline
float corrNow[NF];    // finger % change minus reference % change
float score[NF];      // 0 = open hand, 1 = fist
bool  bent[NF] = {false, false};
bool  weak[NF] = {false, false};

// ---- calibration ----
float r0[NCH]   = {0, 0, 0};   // open-hand resistance
float dFist[NF] = {0, 0};      // corrected % change at fist
bool  calOpenDone = false, calFistDone = false;
CalState calState = CAL_IDLE;
bool  calGuided = false;
unsigned long calT0 = 0;
double calSum[NCH];
int    calCnt[NCH];

// ---- gestures and messages ----
Gest  candG = G_NONE;
unsigned long candSince = 0;
bool  candFired = false;
float holdFrac = 0;
bool  emergencyActive = false;
unsigned long greenFlashUntil = 0;

LogItem  logBuf[LOG_N];
uint32_t logCount = 0;

unsigned long lastSample = 0, lastPrint = 0;
bool btnPrev = true;
unsigned long btnDownAt = 0;


static GloveEventSink eventSink = nullptr;
static uint16_t bootIdValue = 0;

// ===================== helpers =====================
void addLog(uint8_t code, bool emg) {
  LogItem &it = logBuf[logCount % LOG_N];
  logCount++;
  it.id = logCount;
  it.t = millis();
  it.emg = emg;
  it.code = code;
  strncpy(it.msg, eventText(code), sizeof(it.msg) - 1);
  it.msg[sizeof(it.msg) - 1] = '\0';
  if (eventSink) eventSink(it, false);
}

void saveCal() {
  prefs.begin("glove2", false);
  prefs.putBytes("r0", r0, sizeof(r0));
  prefs.putBytes("dfist", dFist, sizeof(dFist));
  prefs.putBool("open", calOpenDone);
  prefs.putBool("fist", calFistDone);
  prefs.end();
}

void loadCal() {
  prefs.begin("glove2", false);
  if (prefs.isKey("r0") && prefs.getBytesLength("r0") == sizeof(r0)) prefs.getBytes("r0", r0, sizeof(r0));
  if (prefs.isKey("dfist") && prefs.getBytesLength("dfist") == sizeof(dFist)) prefs.getBytes("dfist", dFist, sizeof(dFist));
  calOpenDone = prefs.getBool("open", false);
  calFistDone = prefs.getBool("fist", false);
  prefs.end();
  for (int f = 0; f < NF; f++) weak[f] = calFistDone && fabsf(dFist[f]) < MIN_SWING_PCT;
}

void beginPhase(CalState s) {
  calState = s;
  calT0 = millis();
  for (int i = 0; i < NCH; i++) { calSum[i] = 0; calCnt[i] = 0; }
}

void startCal(bool guided) {
  calGuided = guided;
  if (emergencyActive) acknowledge();
  beginPhase(CAL_OPEN);
  Serial.println(guided ? "# Calibration: hold the hand OPEN and relaxed" : "# Re-zero: hold the hand OPEN and relaxed");
}

void finishPhase() {
  if (calState == CAL_OPEN) {
    for (int i = 0; i < NCH; i++) {
      if (i == REF && !USE_REFERENCE) { r0[i] = 0; continue; }
      if (calCnt[i] > 0) r0[i] = calSum[i] / calCnt[i];
      else { if (calGuided || i >= NF) r0[i] = 0;   // re-zero keeps a finger's previous baseline
             Serial.printf("# No signal on %s during calibration - check its wires\n", CH_NAME[i]); }
    }
    calOpenDone = true;
    Serial.printf("# Open-hand baseline (kOhm): thumb %.2f  index %.2f  ref %.2f\n",
                  r0[0] / 1000, r0[1] / 1000, r0[2] / 1000);
    if (calGuided) {
      beginPhase(CAL_GAP);
      Serial.println("# Now make a FIST");
    } else {
      calState = CAL_IDLE;
      saveCal();
      greenFlashUntil = millis() + 1000;
    }
  } else if (calState == CAL_FIST) {
    for (int f = 0; f < NF; f++) {
      dFist[f] = (calCnt[f] > 0) ? calSum[f] / calCnt[f] : 0;
      weak[f] = fabsf(dFist[f]) < MIN_SWING_PCT;
    }
    calFistDone = true;
    calState = CAL_IDLE;
    saveCal();
    Serial.printf("# Fist change (%%): thumb %.2f  index %.2f\n", dFist[0], dFist[1]);
    for (int f = 0; f < NF; f++)
      if (weak[f]) Serial.printf("# WARNING: %s changes too little - move it over the knuckle and calibrate again\n", CH_NAME[f]);
    greenFlashUntil = millis() + 1000;
  }
}

float readMilliVolts(int pin) {
  long sum = 0;
  for (int k = 0; k < ADC_SAMPLES; k++) sum += analogReadMilliVolts(pin);
  return (float)sum / ADC_SAMPLES;
}

// one reading of all channels, plus calibration bookkeeping
void sampleTick() {
  for (int i = 0; i < NCH; i++) {
    bool ok = false;
    float mv = 0;
    if (i != REF || USE_REFERENCE) {
      mv = readMilliVolts(PIN_ADC[i]);
      ok = (mv > 150 && mv < VCC_MV - 150);       // near 0 = open circuit, near 3.3 V = short
    }
    histR[i][histPos] = ok ? R_FIXED[i] * (VCC_MV - mv) / mv : NAN;
  }
  histPos = (histPos + 1) % SMOOTH_N;
  if (histFill < SMOOTH_N) histFill++;

  for (int i = 0; i < NCH; i++) {
    float s = 0;
    int n = 0;
    for (int k = 0; k < histFill; k++)
      if (!isnan(histR[i][k])) { s += histR[i][k]; n++; }
    rNow[i] = (n > histFill / 2) ? s / n : NAN;
    pctNow[i] = (r0[i] > 0 && !isnan(rNow[i])) ? (rNow[i] - r0[i]) / r0[i] * 100.0f : 0;
  }

  bool refOk = USE_REFERENCE && r0[REF] > 0 && !isnan(rNow[REF]);
  for (int f = 0; f < NF; f++) {
    corrNow[f] = pctNow[f] - (refOk ? pctNow[REF] : 0);
    if (calFistDone && !weak[f] && !isnan(rNow[f]) && fabsf(dFist[f]) > 0.001f) score[f] = corrNow[f] / dFist[f];
    else score[f] = 0;
    if (!bent[f] && score[f] > BEND_ON) bent[f] = true;
    else if (bent[f] && score[f] < BEND_OFF) bent[f] = false;
  }

  unsigned long now = millis();
  if (calState == CAL_OPEN || calState == CAL_FIST) {
    unsigned long el = now - calT0;
    if (el >= CAL_SETTLE_MS + CAL_COLLECT_MS) {
      finishPhase();
    } else if (el >= CAL_SETTLE_MS) {
      if (calState == CAL_OPEN) {
        for (int i = 0; i < NCH; i++)
          if (!isnan(rNow[i])) { calSum[i] += rNow[i]; calCnt[i]++; }
      } else {
        for (int f = 0; f < NF; f++)
          if (!isnan(rNow[f]) && r0[f] > 0) { calSum[f] += corrNow[f]; calCnt[f]++; }
      }
    }
  } else if (calState == CAL_GAP && now - calT0 >= CAL_GAP_MS) {
    beginPhase(CAL_FIST);
    Serial.println("# Hold the FIST...");
  }
}

Gest classify(bool thumb, bool index) {
  if (thumb && index) return G_BOTH;
  if (index)          return G_WATER;
  if (thumb)          return G_WASHROOM;
  return G_NONE;
}

void sendMessage(Gest g) {
  bool emg = (g == G_EMERGENCY);
  uint8_t code = 0;
  if (g == G_WATER)          code = EV_WATER;
  else if (g == G_WASHROOM)  code = EV_WASHROOM;
  else if (g == G_PAIN)      code = EV_PAIN;
  else if (g == G_EMERGENCY) code = EV_EMERGENCY;
  addLog(code, emg);
  if (emg) emergencyActive = true;
  greenFlashUntil = millis() + 1000;
  Serial.printf("# MESSAGE: %s\n", eventText(code));
}

void updateGesture() {
  unsigned long now = millis();
  Gest g = (calState == CAL_IDLE && calFistDone) ? classify(bent[0], bent[1]) : G_NONE;

  if (g != candG) {
    // both fingers held 1.5 s or more, then released before the emergency time -> "pain"
    if (candG == G_BOTH && !candFired && now - candSince >= HOLD_MS && calState == CAL_IDLE)
      sendMessage(G_PAIN);
    candG = g;
    candSince = now;
    candFired = false;
  }

  unsigned long held = now - candSince;
  if (g == G_WATER || g == G_WASHROOM) {
    holdFrac = fminf(1.0f, held / (float)HOLD_MS);
    if (!candFired && held >= HOLD_MS) { candFired = true; sendMessage(g); }
  } else if (g == G_BOTH) {
    holdFrac = fminf(1.0f, held / (float)EMERGENCY_MS);
    if (!candFired && held >= EMERGENCY_MS) { candFired = true; sendMessage(G_EMERGENCY); }
  } else {
    holdFrac = 0;
  }
}

void acknowledge() {
  if (!emergencyActive) return;
  emergencyActive = false;
  addLog(EV_EMERGENCY_ACK, false);
  Serial.println("# Emergency acknowledged");
}

void updateLeds() {
  unsigned long now = millis();
  bool g = false, r = false;
  if (calState == CAL_OPEN)      g = true;                    // keep the hand open
  else if (calState == CAL_GAP)  r = (now / 150) % 2;         // get ready: make a fist
  else if (calState == CAL_FIST) r = true;                    // hold the fist
  else {
    unsigned long held = now - candSince;
    if (emergencyActive) r = (now / 250) % 2;
    if (now < greenFlashUntil)               g = true;                // message sent / calibration done
    else if (!calFistDone)                   g = (now % 2000) < 100;  // short blink = needs calibration
    else if (candG == G_BOTH && !candFired)  g = (held >= HOLD_MS) ? true : (now / 100) % 2;  // steady = "pain" ready on release
    else if (holdFrac > 0 && !candFired)     g = (now / 100) % 2;     // flicker while a gesture is held
  }
  if (USE_ONBOARD_LED) g = g || r;            // one LED shows both green and red signals
  digitalWrite(PIN_GREEN, g ? HIGH : LOW);
  if (!USE_ONBOARD_LED) digitalWrite(PIN_RED, r ? HIGH : LOW);
}

void handleButton() {
  bool b = digitalRead(PIN_BUTTON) == HIGH;
  unsigned long now = millis();
  if (btnPrev && !b) btnDownAt = now;                 // pressed
  if (!btnPrev && b) {                                // released
    unsigned long d = now - btnDownAt;
    if (d >= 1000) startCal(true);
    else if (d >= 50) {
      if (emergencyActive) acknowledge();
      else startCal(false);
    }
  }
  btnPrev = b;
}

void handleSerial() {
  while (Serial.available()) {
    char c = Serial.read();
    if (c == 'c') startCal(true);
    else if (c == 'z') startCal(false);
    else if (c == 'a') acknowledge();
  }
}
// ===================== public API =====================
void gloveBegin(uint16_t bootId) {
  bootIdValue = bootId;
  pinMode(PIN_GREEN, OUTPUT);
  pinMode(PIN_RED, OUTPUT);
  pinMode(PIN_BUTTON, INPUT_PULLUP);
  analogReadResolution(12);
  analogSetAttenuation(ADC_11db);
  for (int i = 0; i < NCH; i++)
    for (int k = 0; k < SMOOTH_N; k++) histR[i][k] = NAN;
  loadCal();
}

void gloveLoop() {
  handleButton();
  handleSerial();

  unsigned long now = millis();
  if (now - lastSample >= SAMPLE_MS) {
    lastSample = now;
    sampleTick();
    updateGesture();
  }
  if (now - lastPrint >= 100) {
    lastPrint = now;
    Serial.printf("%lu,%.1f,%.1f,%.1f,%.2f,%.2f\n", now, rNow[0], rNow[1], rNow[2], score[0], score[1]);
  }
  updateLeds();
}

void gloveSetEventSink(GloveEventSink sink) { eventSink = sink; }

uint16_t gloveBootId() { return bootIdValue; }

bool gloveCommand(const uint8_t* data, size_t len) {
  GloveCommand cmd;
  if (!decodeCommand(data, len, cmd)) {
    Serial.printf("# BLE: ignored command (len %u)\n", (unsigned)len);
    return false;
  }
  switch (cmd.op) {
    case CMD_CAL_FULL: startCal(true); break;
    case CMD_CAL_ZERO: startCal(false); break;
    case CMD_ACK:      acknowledge(); break;
    case CMD_REPLAY: {
      uint32_t first = (logCount > (uint32_t)LOG_N) ? logCount - LOG_N + 1 : 1;
      for (uint32_t id = first; id <= logCount; id++)
        if (id > cmd.afterSeq && eventSink) eventSink(logBuf[(id - 1) % LOG_N], true);
      break;
    }
  }
  return true;
}

// progress of the current calibration phase, 0..100
static uint8_t calPercent() {
  unsigned long total = 0;
  if (calState == CAL_OPEN || calState == CAL_FIST) total = CAL_SETTLE_MS + CAL_COLLECT_MS;
  else if (calState == CAL_GAP) total = CAL_GAP_MS;
  if (total == 0) return 0;
  unsigned long el = millis() - calT0;
  return (el >= total) ? 100 : (uint8_t)(el * 100 / total);
}

GloveSnapshot gloveSnapshot() {
  GloveSnapshot s;
  s.calOpenDone = calOpenDone;
  s.calFistDone = calFistDone;
  s.emergencyActive = emergencyActive;
  s.useReference = USE_REFERENCE;
  for (int f = 0; f < NF; f++) {
    s.bent[f] = bent[f];
    s.weak[f] = weak[f];
    s.score[f] = score[f];
    s.rOhm[f] = rNow[f];
  }
  s.calState = (uint8_t)calState;
  s.gesture = (uint8_t)candG;
  s.calPct = calPercent();
  s.holdFrac = holdFrac;
  s.bootId = bootIdValue;
  s.lastSeq = logCount;
  return s;
}
