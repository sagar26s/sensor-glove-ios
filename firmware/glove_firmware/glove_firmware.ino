/*
  glove_firmware.ino  (2-sensor version)
  Gesture-communication glove: printed graphene strain sensors + ESP32
  Board: NodeMCU ESP-32S  (Arduino IDE: Tools > Board > esp32 > "NodeMCU-32S" or "ESP32 Dev Module")

  Wiring (each sensor is the top half of a voltage divider):
      3V3 ── sensor ──┬── GPIO pin
                      └── fixed resistor ── GND
      Thumb  -> GPIO 34 (5th pin from 3V3)   Index -> GPIO 35 (6th pin from 3V3)
      Optional wrist reference strip -> GPIO 36 (VP, 3rd pin)  (then set USE_REFERENCE = true)
      Green LED: GPIO 25 -> 220 ohm -> LED long leg; short leg -> GND
      Red LED:   GPIO 26 -> 220 ohm -> LED long leg; short leg -> GND
      No LEDs?   leave USE_ONBOARD_LED = true and the board's own blue LED (GPIO 2) shows everything

  Phone: join Wi-Fi "SensorGlove" (password glove1234), open http://192.168.4.1

  Gestures:
      index bent, hold 1.5 s              -> "I need water"
      thumb bent, hold 1.5 s              -> "I need to use the washroom"
      both bent, hold 1.5 s, then release -> "I am in pain"
      both bent, keep holding to 4 s      -> EMERGENCY (alarm on the phone until acknowledged)

  BOOT button on the board:
      short press  = re-zero with the hand open (do this each time the glove goes on)
      hold 1 s+    = full calibration (open hand, then fist)
      during an EMERGENCY, short press = acknowledge
  Serial Monitor (115200): type c = full calibration, z = re-zero, a = acknowledge
  Serial output is CSV every 100 ms for logging. Lines starting with # are notes.
*/

#include <WiFi.h>
#include <WebServer.h>
#include <Preferences.h>
#include <math.h>

// ================= SETTINGS (check before uploading) =================
const char* AP_SSID = "SensorGlove";
const char* AP_PASS = "glove1234";            // must be 8 or more characters

const float VCC_MV = 3300.0;                  // multimeter reading between 3V3 and GND, in millivolts
float R_FIXED[3] = {8200, 8200, 8200};        // ohms, measured fixed resistors: thumb, index, ref

const bool USE_REFERENCE = false;             // true only when the wrist reference strip is wired to GPIO 36 (VP)

const int PIN_ADC[3] = {34, 35, 36};          // thumb = P34, index = P35, unused reference = VP/36 (ADC1 pins only)
const bool USE_ONBOARD_LED = true;            // true = no external LEDs: all signals on the board's blue LED (GPIO 2)
const int PIN_GREEN  = USE_ONBOARD_LED ? 2 : 25;
const int PIN_RED    = 26;
const int PIN_BUTTON = 0;                     // the board's BOOT button

const int   ADC_SAMPLES   = 32;               // ADC reads averaged per reading
const int   SMOOTH_N      = 10;               // readings in the moving average
const unsigned long SAMPLE_MS    = 20;        // one reading every 20 ms (50 per second)
const float BEND_ON       = 0.60;             // score above this = finger bent
const float BEND_OFF      = 0.40;             // score below this = finger straight again
const unsigned long HOLD_MS      = 1500;      // hold a gesture this long to send it
const unsigned long EMERGENCY_MS = 4000;      // keep both fingers bent this long for EMERGENCY
const float MIN_SWING_PCT = 0.5;              // finger changing less than this % from open to fist is "weak"
// =====================================================================

const int NF = 2;                              // fingers: 0 = thumb, 1 = index
const int NCH = 3;                             // channels: thumb, index, reference
const int REF = 2;
const char* CH_NAME[NCH] = {"thumb", "index", "ref"};

enum Gest { G_NONE, G_WATER, G_WASHROOM, G_BOTH, G_PAIN, G_EMERGENCY };
const char* G_NAME[] = {"none", "water", "washroom", "both", "pain", "emergency"};
const char* G_TEXT[] = {"", "I need water", "I need to use the washroom", "",
                        "I am in pain", "EMERGENCY - come now"};

enum CalState { CAL_IDLE = 0, CAL_OPEN = 1, CAL_GAP = 2, CAL_FIST = 3 };
const unsigned long CAL_SETTLE_MS  = 500;
const unsigned long CAL_COLLECT_MS = 3000;
const unsigned long CAL_GAP_MS     = 2500;

WebServer server(80);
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

const int LOG_N = 20;
struct LogItem { uint32_t id; uint32_t t; bool emg; char msg[40]; };
LogItem  logBuf[LOG_N];
uint32_t logCount = 0;

unsigned long lastSample = 0, lastPrint = 0;
bool btnPrev = true;
unsigned long btnDownAt = 0;

// ===================== caregiver web page =====================
const char PAGE[] PROGMEM = R"rawliteral(<!DOCTYPE html>
<html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Sensor Glove</title>
<style>
body{font-family:system-ui,sans-serif;margin:0;background:#f4f5f7;color:#1d1f23}
header{background:#1f3b57;color:#fff;padding:14px 16px;font-size:18px;font-weight:600}
.card{background:#fff;margin:12px;padding:14px;border-radius:12px;box-shadow:0 1px 3px rgba(0,0,0,.08)}
.msg{font-size:28px;font-weight:700;text-align:center;padding:8px 0}
.sub{color:#666;font-size:13px;text-align:center}
.row{display:flex;align-items:center;margin:10px 0}
.lbl{width:64px;font-size:14px}
.bar{flex:1;height:18px;background:#e6e8eb;border-radius:9px;overflow:hidden}
.fill{height:100%;background:#3b82c4;width:0;transition:width .15s}
.fill.on{background:#2e9e5b}
.val{width:100px;text-align:right;font-size:12px;color:#555}
button{font-size:15px;padding:10px 12px;border:0;border-radius:8px;background:#1f3b57;color:#fff;margin:4px}
button.alt{background:#6b7280}
ul{list-style:none;padding:0;margin:6px 0 0}
li{padding:8px 0;border-bottom:1px solid #eee;font-size:15px}
li.e{color:#b91c1c;font-weight:700}
.t{color:#888;font-size:12px;margin-right:8px}
.warn{color:#b45309}
#alarm{display:none;position:fixed;inset:0;background:#b91c1c;color:#fff;text-align:center;padding-top:28vh;font-size:32px;font-weight:800;z-index:9}
#alarm button{background:#fff;color:#b91c1c;font-size:20px;margin-top:30px;padding:16px 28px}
</style></head><body>
<header>Sensor Glove &middot; caregiver view</header>
<div class="card"><div class="msg" id="cur">&mdash;</div><div class="sub" id="status">connecting&hellip;</div>
<div class="bar" style="margin-top:10px;height:8px"><div class="fill" id="hold"></div></div></div>
<div class="card" id="fingers"></div>
<div class="card"><b>Messages</b><ul id="log"></ul></div>
<div class="card">
<button onclick="cal('full')">Calibrate (open, then fist)</button>
<button class="alt" onclick="cal('zero')">Re-zero (open hand)</button>
<button class="alt" id="snd" onclick="enableSound()">Enable alarm sound</button>
<div class="sub" id="raw" style="margin-top:8px"></div></div>
<div id="alarm">EMERGENCY<br><span style="font-size:18px;font-weight:400">The patient is asking for help</span><br>
<button onclick="ack()">Acknowledge</button></div>
<script>
const names=['Thumb','Index'];
const gtext={none:'\u2014',water:'Water',washroom:'Washroom',both:'Pain \u2026 (keep holding = emergency)'};
const cstext=['','Hold the hand OPEN\u2026','Get ready: make a FIST','Hold the FIST\u2026'];
let lastId=0,first=true,ctx=null,beepT=null;
const fd=document.getElementById('fingers');
names.forEach((n,i)=>{fd.innerHTML+=`<div class="row"><div class="lbl">${n}</div><div class="bar"><div class="fill" id="b${i}"></div></div><div class="val" id="v${i}"></div></div>`;});
function enableSound(){ctx=new (window.AudioContext||window.webkitAudioContext)();document.getElementById('snd').textContent='Alarm sound on';}
function beep(){if(!ctx)return;const o=ctx.createOscillator(),g=ctx.createGain();o.frequency.value=880;g.gain.value=0.3;o.connect(g);g.connect(ctx.destination);o.start();o.stop(ctx.currentTime+0.4);}
function cal(m){fetch('/cal?mode='+m);}
function ack(){fetch('/ack');}
function tm(age){return new Date(Date.now()-age*1000).toLocaleTimeString([],{hour:'2-digit',minute:'2-digit',second:'2-digit'});}
async function tick(){
 try{
  const d=await (await fetch('/data')).json();
  document.getElementById('status').textContent=cstext[d.cs]||(d.cal<2?'Not calibrated \u2013 press Calibrate':'Ready');
  document.getElementById('cur').textContent=gtext[d.g]||'\u2014';
  document.getElementById('hold').style.width=(d.hold*100)+'%';
  for(let i=0;i<2;i++){
   const s=Math.max(0,Math.min(1,d.score[i]||0));const b=document.getElementById('b'+i);
   b.style.width=(s*100)+'%';b.className='fill'+(d.bent[i]?' on':'');
   document.getElementById('v'+i).innerHTML=(d.weak[i]?'<span class="warn">weak </span>':'')+(d.r[i]===null?'no signal':d.r[i].toFixed(2)+' k\u03A9');
  }
  document.getElementById('raw').textContent=d.useref?('Wrist reference: '+(d.r[2]===null?'no signal':d.r[2].toFixed(2)+' k\u03A9')):'Wrist reference: not used';
  const ul=document.getElementById('log');
  d.log.slice().reverse().forEach(e=>{
   if(e.id>lastId){
    const li=document.createElement('li');if(e.e)li.className='e';
    li.innerHTML=`<span class="t">${tm(e.a)}</span>${e.m}`;ul.prepend(li);lastId=e.id;
    if(!first&&navigator.vibrate)navigator.vibrate(e.e?[600,200,600,200,600]:200);
   }});
  first=false;
  const al=document.getElementById('alarm');
  if(d.emg){al.style.display='block';if(!beepT)beepT=setInterval(()=>{beep();if(navigator.vibrate)navigator.vibrate(400);},1000);}
  else{al.style.display='none';if(beepT){clearInterval(beepT);beepT=null;}}
 }catch(err){document.getElementById('status').textContent='Connection lost \u2013 retrying\u2026';}
 setTimeout(tick,250);
}
tick();
</script></body></html>)rawliteral";

// ===================== helpers =====================
void addLog(const char* m, bool emg) {
  LogItem &it = logBuf[logCount % LOG_N];
  logCount++;
  it.id = logCount;
  it.t = millis();
  it.emg = emg;
  strncpy(it.msg, m, sizeof(it.msg) - 1);
  it.msg[sizeof(it.msg) - 1] = '\0';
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
  emergencyActive = false;
  beginPhase(CAL_OPEN);
  Serial.println(guided ? "# Calibration: hold the hand OPEN and relaxed" : "# Re-zero: hold the hand OPEN and relaxed");
}

void finishPhase() {
  if (calState == CAL_OPEN) {
    for (int i = 0; i < NCH; i++) {
      if (i == REF && !USE_REFERENCE) { r0[i] = 0; continue; }
      if (calCnt[i] > 0) r0[i] = calSum[i] / calCnt[i];
      else { r0[i] = 0; Serial.printf("# No signal on %s during calibration - check its wires\n", CH_NAME[i]); }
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
  addLog(G_TEXT[g], emg);
  if (emg) emergencyActive = true;
  greenFlashUntil = millis() + 1000;
  Serial.printf("# MESSAGE: %s\n", G_TEXT[g]);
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
  addLog("Emergency acknowledged", false);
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

// ===================== web handlers =====================
String num(float v, int d) {
  if (isnan(v) || isinf(v)) return "null";
  return String(v, d);
}

void handleRoot() {
  server.send(200, "text/html", PAGE);
}

void handleData() {
  String j;
  j.reserve(1200);
  j += "{\"cal\":";  j += calFistDone ? 2 : (calOpenDone ? 1 : 0);
  j += ",\"cs\":";   j += (int)calState;
  j += ",\"useref\":"; j += USE_REFERENCE ? 1 : 0;
  j += ",\"r\":[";
  for (int i = 0; i < NCH; i++) { if (i) j += ","; j += num(rNow[i] / 1000.0f, 2); }
  j += "],\"pct\":[";
  for (int f = 0; f < NF; f++) { if (f) j += ","; j += num(corrNow[f], 2); }
  j += "],\"score\":[";
  for (int f = 0; f < NF; f++) { if (f) j += ","; j += num(score[f], 2); }
  j += "],\"bent\":[";
  for (int f = 0; f < NF; f++) { if (f) j += ","; j += bent[f] ? "1" : "0"; }
  j += "],\"weak\":[";
  for (int f = 0; f < NF; f++) { if (f) j += ","; j += weak[f] ? "1" : "0"; }
  j += "],\"g\":\"";   j += G_NAME[candG];
  j += "\",\"hold\":"; j += String(holdFrac, 2);
  j += ",\"emg\":";    j += emergencyActive ? 1 : 0;
  j += ",\"log\":[";
  int shown = 0;
  for (uint32_t k = 0; k < logCount && shown < 8; k++) {
    const LogItem &it = logBuf[(logCount - 1 - k) % LOG_N];
    if (shown) j += ",";
    j += "{\"id\":";   j += (unsigned long)it.id;
    j += ",\"m\":\"";  j += it.msg;
    j += "\",\"e\":";  j += it.emg ? 1 : 0;
    j += ",\"a\":";    j += (unsigned long)((millis() - it.t) / 1000);
    j += "}";
    shown++;
  }
  j += "]}";
  server.send(200, "application/json", j);
}

void handleCal() {
  if (server.arg("mode") == "zero") startCal(false);
  else startCal(true);
  server.send(200, "text/plain", "ok");
}

void handleAck() {
  acknowledge();
  server.send(200, "text/plain", "ok");
}

// ===================== setup / loop =====================
void setup() {
  Serial.begin(115200);
  pinMode(PIN_GREEN, OUTPUT);
  pinMode(PIN_RED, OUTPUT);
  pinMode(PIN_BUTTON, INPUT_PULLUP);
  analogReadResolution(12);
  analogSetAttenuation(ADC_11db);
  for (int i = 0; i < NCH; i++)
    for (int k = 0; k < SMOOTH_N; k++) histR[i][k] = NAN;
  loadCal();

  WiFi.mode(WIFI_AP);
  if (!WiFi.softAP(AP_SSID, AP_PASS)) Serial.println("# Wi-Fi hotspot failed to start");
  server.on("/", handleRoot);
  server.on("/data", handleData);
  server.on("/cal", handleCal);
  server.on("/ack", handleAck);
  server.begin();

  delay(300);
  Serial.println();
  Serial.printf("# Gesture glove ready. Wi-Fi: %s  password: %s  page: http://", AP_SSID, AP_PASS);
  Serial.println(WiFi.softAPIP());
  Serial.println(USE_REFERENCE ? "# Wrist reference strip: ON (GPIO 36)" : "# Wrist reference strip: not used");
  Serial.println(calFistDone ? "# Calibration loaded from memory - short-press BOOT to re-zero"
                             : "# Not calibrated - hold BOOT for 1 s, or press Calibrate on the phone");
  Serial.println("t_ms,R_thumb,R_index,R_ref,score_thumb,score_index");
}

void loop() {
  server.handleClient();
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
