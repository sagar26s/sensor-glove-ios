// glove_protocol.h - BLE protocol v1 encoders/decoder. Pure C++, no Arduino code.
#pragma once
#include <stdint.h>
#include <stddef.h>

static const uint8_t  PROTO_VERSION = 1;
static const size_t   STATE_LEN = 20, EVENT_LEN = 14;

enum EventCode : uint8_t { EV_WATER = 1, EV_WASHROOM = 2, EV_PAIN = 3, EV_EMERGENCY = 4, EV_EMERGENCY_ACK = 5 };
enum CmdOp     : uint8_t { CMD_CAL_FULL = 1, CMD_CAL_ZERO = 2, CMD_ACK = 3, CMD_REPLAY = 4 };

struct GloveSnapshot {
  bool calOpenDone, calFistDone, emergencyActive, useReference;
  bool bent[2], weak[2];            // [0] thumb, [1] index
  uint8_t calState, gesture, calPct;
  float holdFrac;                   // 0..1
  float score[2];                   // may be any float; NaN encodes as 0
  float rOhm[2];                    // NaN = no signal
  uint16_t bootId;
  uint32_t lastSeq;
};

struct GloveCommand { uint8_t op; uint32_t afterSeq; };

void encodeState(const GloveSnapshot& s, uint8_t out[STATE_LEN]);
void encodeEvent(uint8_t code, bool replay, uint16_t bootId, uint32_t seq, uint32_t ageMs, uint8_t out[EVENT_LEN]);
bool decodeCommand(const uint8_t* data, size_t len, GloveCommand& out);   // false = ignore
const char* eventText(uint8_t code);                                     // "" for unknown
