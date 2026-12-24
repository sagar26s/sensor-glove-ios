// Host test harness for the glove firmware logic (run with run_tests.sh).
// The firmware .cpp files are compiled into this one translation unit against the
// mocks in this folder. glove_ble.cpp and the .ino are not built here.
//
// Every test runs in a fork()ed child, so each one starts from the same
// power-on state of all firmware globals and statics, in any order.
#include "Arduino.h"
#include "WiFi.h"
#include "Preferences.h"

unsigned long g_ms = 0;
int g_mv[40];
int g_btn = 1;          // BOOT button released
int g_led[40];
SerialC Serial;
WiFiC WiFi;
std::map<std::string, std::vector<uint8_t>> Preferences::m;

#include "../glove_firmware/glove_protocol.cpp"
#include "../glove_firmware/glove_core.cpp"
#include "../glove_firmware/glove_web.cpp"
#include "generated_vectors.h"

#include <cstdlib>
#include <random>
#include <sys/wait.h>
#include <unistd.h>

// ===================== sensor model =====================
static std::mt19937 rng(2);
static std::normal_distribution<double> nz(0, 3.0);
static double bT = 0, bI = 0, drift = 0;            // thumb / index bend 0..1
static const double BASE[3] = {7500, 7800, 7600};
static const double GF[2] = {0.06, -0.04};
static bool noContact[2] = {false, false};         // loose thumb / index wire

static void setMv() {
  double b[2] = {bT, bI};
  for (int i = 0; i < 3; i++) {
    double R = BASE[i] * (1 + drift) * (i < 2 ? 1 + GF[i] * b[i] : 1);
    g_mv[PIN_ADC[i]] = (int)lround(3300 * 8200 / (R + 8200) + nz(rng));
    if (i < 2 && noContact[i]) g_mv[PIN_ADC[i]] = 0;   // open circuit reads 0 mV
  }
  g_mv[36] = (int)(rng() % 3300);                    // VP floating (not wired)
}

static void step() { g_ms += 5; setMv(); gloveLoop(); webLoop(); }
static void run(unsigned long ms) { for (unsigned long t = 0; t < ms; t += 5) step(); }
static void pose(double t, double i, unsigned long ms) { bT = t; bI = i; run(ms); }

// ===================== event recorder =====================
struct Rec { int code; uint32_t seq; bool replay; std::string msg; };
static std::vector<Rec> events;
static void sink(const LogItem& it, bool replay) { events.push_back({it.code, it.id, replay, it.msg}); }

// ===================== helpers =====================
#define CHECK(cond, why) do { if (!(cond)) return std::string(why) + "  [line " + std::to_string(__LINE__) + ": " #cond "]"; } while (0)
#define TRY(expr) do { std::string e_ = (expr); if (!e_.empty()) return e_; } while (0)

static std::vector<uint8_t> unhex(const char* h) {
  std::vector<uint8_t> out;
  for (; h[0] && h[1]; h += 2) {
    char two[3] = {h[0], h[1], 0};
    out.push_back((uint8_t)strtoul(two, nullptr, 16));
  }
  return out;
}

static std::string hexOf(const uint8_t* p, size_t n) {
  std::string s;
  char two[3];
  for (size_t i = 0; i < n; i++) { snprintf(two, sizeof(two), "%02x", p[i]); s += two; }
  return s;
}

static bool command(const std::vector<uint8_t>& bytes) {
  static const uint8_t none = 0;
  return gloveCommand(bytes.empty() ? &none : bytes.data(), bytes.size());
}

static bool replayAfter(uint32_t after) {
  return command({0x04, (uint8_t)after, (uint8_t)(after >> 8), (uint8_t)(after >> 16), (uint8_t)(after >> 24)});
}

static void boot() {
  Serial.quiet = true;
  Preferences::m.clear();
  setMv();
  Serial.begin(115200);
  gloveBegin(0x1234);
  gloveSetEventSink(sink);
  webBegin();
  run(1000);
}

// full guided calibration, hand open then fist; leaves the hand open and idle
static std::string calibrate() {
  CHECK(command({0x01}), "CAL_FULL refused");
  pose(0, 0, 4300);
  pose(1, 1, 5300);
  pose(0, 0, 2000);
  CHECK(calState == CAL_IDLE && calFistDone, "calibration did not finish");
  CHECK(!weak[0] && !weak[1], "a finger was marked weak");
  CHECK(events.empty(), "calibration produced events");
  return "";
}

static std::string checkEvents(const std::vector<int>& codes, const char* step_) {
  std::string got;
  for (auto& e : events) got += std::to_string(e.code) + "@" + std::to_string(e.seq) + (e.replay ? "r " : " ");
  std::string why = std::string("after '") + step_ + "' got events: " + (got.empty() ? "(none)" : got);
  CHECK(events.size() == codes.size(), why);
  for (size_t i = 0; i < codes.size(); i++)
    CHECK(events[i].code == codes[i] && events[i].seq == i + 1 && !events[i].replay, why);
  return "";
}

// water, washroom, pain, two no-fire cases, then emergency (and no pain on release)
static std::string gestureScenario() {
  pose(0, 1, 2000); pose(0, 0, 1500);
  TRY(checkEvents({1}, "index 2.0s"));
  pose(1, 0, 2000); pose(0, 0, 1500);
  TRY(checkEvents({1, 2}, "thumb 2.0s"));
  pose(1, 1, 2200); pose(0, 0, 1500);
  TRY(checkEvents({1, 2, 3}, "both 2.2s then release"));
  pose(1, 1, 1000); pose(0, 0, 1500);
  TRY(checkEvents({1, 2, 3}, "both 1.0s then release"));
  pose(1, 0, 800); pose(0, 0, 1500);
  TRY(checkEvents({1, 2, 3}, "thumb 0.8s"));
  CHECK(!emergencyActive, "emergency set too early");
  pose(1, 1, 4500);
  TRY(checkEvents({1, 2, 3, 4}, "both 4.5s"));
  pose(0, 0, 1500);
  TRY(checkEvents({1, 2, 3, 4}, "release after emergency"));
  CHECK(emergencyActive, "emergency not latched");
  return "";
}

// ===================== tests =====================
static std::string vectors_state() {
  CHECK(sizeof(STATE_VECS) / sizeof(STATE_VECS[0]) > 0, "no vectors");
  for (const StateVec& v : STATE_VECS) {
    GloveSnapshot s{};
    s.calOpenDone = v.calOpenDone; s.calFistDone = v.calFistDone;
    s.emergencyActive = v.emergencyActive; s.useReference = v.useReference;
    s.bent[0] = v.thumbBent; s.bent[1] = v.indexBent;
    s.weak[0] = v.thumbWeak; s.weak[1] = v.indexWeak;
    s.calState = v.calState; s.gesture = v.gesture; s.calPct = v.calPct;
    s.holdFrac = v.holdFrac;
    s.score[0] = v.scoreThumb; s.score[1] = v.scoreIndex;
    s.rOhm[0] = v.rThumbOhm; s.rOhm[1] = v.rIndexOhm;
    s.bootId = v.bootId; s.lastSeq = v.lastSeq;
    uint8_t out[STATE_LEN];
    memset(out, 0xAA, sizeof(out));
    encodeState(s, out);
    std::string got = hexOf(out, STATE_LEN);
    CHECK(got == v.hex, std::string(v.name) + " got " + got + " want " + v.hex);
  }
  return "";
}

static std::string vectors_event() {
  CHECK(sizeof(EVENT_VECS) / sizeof(EVENT_VECS[0]) > 0, "no vectors");
  for (const EventVec& v : EVENT_VECS) {
    uint8_t out[EVENT_LEN];
    memset(out, 0xAA, sizeof(out));
    encodeEvent(v.code, v.replay, v.bootId, v.seq, v.ageMs, out);
    std::string got = hexOf(out, EVENT_LEN);
    CHECK(got == v.hex, std::string(v.name) + " got " + got + " want " + v.hex);
  }
  return "";
}

static std::string vectors_command() {
  for (const CommandVec& v : COMMAND_VECS) {
    std::vector<uint8_t> b = unhex(v.hex);
    GloveCommand c{0xEE, 0xDEADBEEF};
    CHECK(decodeCommand(b.data(), b.size(), c), std::string(v.name) + " rejected");
    CHECK(c.op == v.op, std::string(v.name) + " wrong op");
    if (v.hasAfterSeq) CHECK(c.afterSeq == v.afterSeq, std::string(v.name) + " wrong afterSeq " + std::to_string(c.afterSeq));
  }
  for (const InvalidVec& v : INVALID_COMMAND_VECS) {
    std::vector<uint8_t> b = unhex(v.hex);
    static const uint8_t none = 0;
    GloveCommand c;
    CHECK(!decodeCommand(b.empty() ? &none : b.data(), b.size(), c), std::string(v.name) + " accepted");
  }
  return "";
}

static std::string event_texts() {
  const char* want[] = {"I need water", "I need to use the washroom", "I am in pain",
                        "EMERGENCY - come now", "Emergency acknowledged"};
  for (int code = 1; code <= 5; code++)
    CHECK(std::string(eventText(code)) == want[code - 1], "wrong text for code " + std::to_string(code));
  CHECK(std::string(eventText(0)).empty() && std::string(eventText(9)).empty(), "unknown code has a text");
  return "";
}

static std::string gestures_serial() {
  boot();
  Serial.in = "c";
  pose(0, 0, 4300);
  pose(1, 1, 5300);
  pose(0, 0, 2000);
  CHECK(calFistDone && calState == CAL_IDLE, "serial 'c' calibration did not finish");
  CHECK(events.empty(), "calibration produced events");
  TRY(gestureScenario());
  Serial.in = "a";
  run(50);
  TRY(checkEvents({1, 2, 3, 4, 5}, "serial a"));
  CHECK(!emergencyActive, "serial 'a' did not clear the emergency");
  for (auto& e : events) CHECK(e.msg == eventText(e.code), "log text differs from eventText");
  return "";
}

static std::string commands_ble() {
  boot();
  TRY(calibrate());
  TRY(gestureScenario());
  CHECK(command({0x03}), "ACK refused");
  CHECK(!emergencyActive, "ACK did not clear the emergency");
  TRY(checkEvents({1, 2, 3, 4, 5}, "ACK command"));

  unsigned long t0 = g_ms;
  CHECK(command({0x02}), "CAL_ZERO refused");
  CHECK((int)calState == 1, "re-zero did not enter OPEN");
  while (calState == CAL_OPEN && g_ms - t0 < 5000) step();
  unsigned long took = g_ms - t0;
  CHECK((int)calState == 0, "re-zero did not return to IDLE (state " + std::to_string(calState) + ")");
  CHECK(took >= 3480 && took <= 3520, "re-zero took " + std::to_string(took) + " ms");
  CHECK(calFistDone && calOpenDone, "re-zero lost the calibration");
  run(1000);
  TRY(checkEvents({1, 2, 3, 4, 5}, "re-zero"));
  return "";
}

static std::string calibration_timing() {
  boot();
  // start at four different phases relative to the 20 ms sampling period
  for (int offset = 0; offset < 4; offset++) {
    pose(0, 0, 1000 + 5 * offset);
    unsigned long t0 = g_ms;
    CHECK(command({0x01}), "CAL_FULL refused");
    GloveSnapshot prev = gloveSnapshot();
    CHECK(prev.calState == CAL_OPEN && prev.calPct == 0, "did not start in OPEN at 0 %");
    const int nextState[3] = {CAL_GAP, CAL_FIST, CAL_IDLE};
    const long due[3] = {3500, 6000, 9500};
    int k = 0;
    while (k < 3 && g_ms - t0 < 12000) {
      if (g_ms - t0 >= 3600) { bT = 1; bI = 1; }        // make the fist during the gap
      step();
      GloveSnapshot s = gloveSnapshot();
      if (s.calState == prev.calState) {
        CHECK(s.calPct >= prev.calPct, "calPct went down in state " + std::to_string(s.calState));
        CHECK(s.calPct <= 100, "calPct above 100");
      } else {
        long at = (long)(g_ms - t0);
        std::string where = "state " + std::to_string(prev.calState) + "->" + std::to_string(s.calState) +
                            " at " + std::to_string(at) + " ms (offset " + std::to_string(5 * offset) + ")";
        CHECK(s.calState == nextState[k], "wrong transition: " + where);
        CHECK(labs(at - due[k]) <= 40, "out of tolerance: " + where);
        CHECK(prev.calPct >= 95, "calPct only " + std::to_string(prev.calPct) + " before " + where);
        k++;
      }
      prev = s;
    }
    CHECK(k == 3, "calibration did not complete, transitions seen: " + std::to_string(k));
    CHECK(prev.calPct == 0 && prev.calFistDone, "wrong snapshot after calibration");
  }
  return "";
}

static std::string checkReplay(uint32_t after, uint32_t first, uint32_t last) {
  events.clear();
  CHECK(replayAfter(after), "REPLAY refused");
  std::string what = "replay after " + std::to_string(after);
  size_t n = (first > last) ? 0 : last - first + 1;
  CHECK(events.size() == n, what + " delivered " + std::to_string(events.size()) + " events, want " + std::to_string(n));
  for (size_t i = 0; i < n; i++)
    CHECK(events[i].seq == first + i && events[i].replay && events[i].code == EV_WATER,
          what + " wrong item " + std::to_string(i) + " (seq " + std::to_string(events[i].seq) + ")");
  return "";
}

static std::string replay() {
  boot();
  TRY(checkReplay(0, 1, 0));                        // empty log
  TRY(calibrate());
  for (int i = 0; i < 25; i++) { pose(0, 1, 2000); pose(0, 0, 1000); }
  CHECK(logCount == 25 && events.size() == 25, "expected 25 messages, got " + std::to_string(logCount));
  TRY(checkReplay(0, 6, 25));
  TRY(checkReplay(23, 24, 25));
  TRY(checkReplay(5, 6, 25));
  TRY(checkReplay(25, 1, 0));
  TRY(checkReplay(0xFFFFFFFFu, 1, 0));
  CHECK(logCount == 25, "replay changed the log");
  gloveSetEventSink(nullptr);
  CHECK(replayAfter(0), "REPLAY without a sink refused");
  return "";
}

static std::string checkInvalidIgnored(const char* when) {
  CalState cs = calState;
  bool emg = emergencyActive;
  uint32_t n = logCount;
  size_t seen = events.size();
  for (const InvalidVec& v : INVALID_COMMAND_VECS) {
    std::string what = std::string(v.name) + " " + when;
    CHECK(!command(unhex(v.hex)), what + ": returned true");
    CHECK(calState == cs, what + ": calState changed");
    CHECK(emergencyActive == emg, what + ": emergencyActive changed");
    CHECK(logCount == n && events.size() == seen, what + ": log or events changed");
  }
  return "";
}

static std::string invalid_commands_ignored() {
  boot();
  TRY(calibrate());
  pose(1, 1, 4500); pose(0, 0, 500);
  CHECK(emergencyActive && calState == CAL_IDLE, "no emergency to protect");
  TRY(checkInvalidIgnored("during an emergency"));
  CHECK(command({0x02}), "CAL_ZERO refused");
  run(1000);
  TRY(checkInvalidIgnored("during calibration"));
  return "";
}

static std::string ack_and_recal_behaviour() {
  boot();
  TRY(calibrate());
  CHECK(command({0x03}) && logCount == 0, "ACK with no emergency logged something");
  pose(1, 1, 4500); pose(0, 0, 500);
  CHECK(emergencyActive, "no emergency");
  CHECK(command({0x02}), "CAL_ZERO refused");
  CHECK(!emergencyActive, "startCal must clear the emergency");
  TRY(checkEvents({4, 5}, "re-zero during emergency"));
  return "";
}

static std::string boot_button() {
  boot();
  TRY(calibrate());
  auto press = [](unsigned long ms) { g_btn = 0; run(ms); g_btn = 1; run(20); };
  press(200);
  CHECK(calState == CAL_OPEN && !calGuided, "short press did not start a re-zero");
  run(4000);
  press(1200);
  CHECK(calState == CAL_OPEN && calGuided, "long press did not start a full calibration");
  pose(0, 0, 4300); pose(1, 1, 5300); pose(0, 0, 2000);
  pose(1, 1, 4500); pose(0, 0, 500);
  CHECK(emergencyActive, "no emergency");
  press(200);
  CHECK(!emergencyActive && calState == CAL_IDLE, "short press did not acknowledge");
  TRY(checkEvents({4, 5}, "button ack"));
  return "";
}

static std::string snapshot_fields() {
  boot();
  TRY(calibrate());
  pose(0, 1, 2000); pose(0, 0, 1500);                // one message, so lastSeq is not 0
  pose(0, 1, 800);
  GloveSnapshot s = gloveSnapshot();
  CHECK(s.gesture == 1, "gesture " + std::to_string(s.gesture));
  CHECK(s.holdFrac > 0 && s.holdFrac <= 1, "holdFrac " + std::to_string(s.holdFrac));
  CHECK(s.bent[1] && !s.bent[0], "bent flags");
  CHECK(!s.weak[0] && !s.weak[1], "weak flags");
  CHECK(s.calOpenDone && s.calFistDone && !s.emergencyActive && !s.useReference, "status flags");
  CHECK(s.calState == 0 && s.calPct == 0, "calibration fields");
  CHECK(s.lastSeq == logCount && logCount == 1, "lastSeq " + std::to_string(s.lastSeq));
  CHECK(s.bootId == 0x1234 && gloveBootId() == 0x1234, "bootId");
  CHECK(s.score[1] > BEND_ON && fabsf(s.score[0]) < BEND_OFF, "scores");
  CHECK(s.rOhm[0] > 7000 && s.rOhm[0] < 8500 && s.rOhm[1] > 7000 && s.rOhm[1] < 8500, "resistances");
  return "";
}

static std::string web_data_json() {
  boot();
  TRY(calibrate());
  TRY(gestureScenario());
  CHECK(command({0x03}), "ACK refused");
  handleData();
  const std::string j = server.last;
  size_t at = 0;
  for (const char* key : {"cal", "cs", "useref", "r", "pct", "score", "bent", "weak", "g", "hold", "emg", "log"}) {
    size_t p = j.find(std::string("\"") + key + "\":", at);   // in the original order
    CHECK(p != std::string::npos, std::string("missing key ") + key + " in " + j);
    at = p;
  }
  CHECK(j.compare(0, 10, "{\"cal\":2,\"") == 0 && j.compare(j.size() - 3, 3, "}]}") == 0, "malformed: " + j);
  CHECK(j.find("\"g\":\"none\"") != std::string::npos && j.find("\"emg\":0") != std::string::npos, "values: " + j);
  size_t p = at;                                              // newest first
  int id = 5;
  for (const char* text : {"Emergency acknowledged", "EMERGENCY - come now", "I am in pain",
                           "I need to use the washroom", "I need water"}) {
    std::string entry = "{\"id\":" + std::to_string(id) + ",\"m\":\"" + text + "\",\"e\":" + (id == 4 ? "1" : "0") + ",\"a\":";
    p = j.find(entry, p);
    CHECK(p != std::string::npos, "missing log entry " + entry + " in " + j);
    id--;
  }
  return "";
}

// a re-zero while one finger has no signal must keep that finger usable
static std::string rezeroWithoutSignal(int f) {
  boot();
  TRY(calibrate());
  const float before = r0[f];
  CHECK(before > 0, "no baseline after calibration");
  noContact[f] = true;
  pose(0, 0, 1000);
  CHECK(isnan(rNow[f]) && !isnan(rNow[1 - f]), "contact loss not simulated");
  CHECK(command({0x02}), "CAL_ZERO refused");
  run(4000);
  CHECK(calState == CAL_IDLE, "re-zero did not finish");
  noContact[f] = false;
  pose(0, 0, 1000);
  CHECK(events.empty(), "events before the gesture");
  pose(1, 1, 4500);
  TRY(checkEvents({4}, "both 4.5s after contact returned"));
  CHECK(emergencyActive, "no emergency");
  CHECK(r0[f] == before, "baseline changed from " + std::to_string(before) + " to " + std::to_string(r0[f]));
  return "";
}

static std::string rezero_no_signal_thumb() { return rezeroWithoutSignal(0); }
static std::string rezero_no_signal_index() { return rezeroWithoutSignal(1); }

// ===================== runner =====================
int main() {
  struct Test { const char* name; std::string (*fn)(); };
  const Test tests[] = {
    {"T1 vectors_state", vectors_state},
    {"T2 vectors_event", vectors_event},
    {"T3 vectors_command", vectors_command},
    {"T4 gestures_serial", gestures_serial},
    {"T5 commands_ble", commands_ble},
    {"T6 calibration_timing", calibration_timing},
    {"T7 replay", replay},
    {"T8 invalid_commands_ignored", invalid_commands_ignored},
    {"T9 snapshot_fields", snapshot_fields},
    {"T10 web_data_json", web_data_json},
    {"T11 event_texts", event_texts},
    {"T12 ack_and_recal_behaviour", ack_and_recal_behaviour},
    {"T13 boot_button", boot_button},
    {"T14 rezero_no_signal_thumb", rezero_no_signal_thumb},
    {"T14 rezero_no_signal_index", rezero_no_signal_index},
  };
  int passed = 0, failed = 0;
  for (const Test& t : tests) {
    fflush(stdout);
    pid_t pid = fork();
    if (pid < 0) { printf("FAIL %s: fork failed\n", t.name); failed++; continue; }
    if (pid == 0) {
      std::string err = t.fn();
      if (err.empty()) printf("PASS %s\n", t.name);
      else printf("FAIL %s: %s\n", t.name, err.c_str());
      fflush(stdout);
      _exit(err.empty() ? 0 : 1);
    }
    int status = 0;
    bool waited = waitpid(pid, &status, 0) == pid;
    if (waited && WIFEXITED(status) && WEXITSTATUS(status) == 0) passed++;
    else {
      if (!waited || !WIFEXITED(status)) printf("FAIL %s: crashed\n", t.name);
      failed++;
    }
  }
  printf("HARNESS: %d passed, %d failed\n", passed, failed);
  return failed ? 1 : 0;
}
