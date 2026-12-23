// glove_protocol.cpp - all multi-byte values are little-endian, written byte by byte.
#include <stdint.h>
#include <stddef.h>
#include <string.h>
#include <math.h>
#include "glove_protocol.h"

static void put16(uint8_t* p, uint16_t v) {
  p[0] = (uint8_t)(v & 0xFF);
  p[1] = (uint8_t)(v >> 8);
}

static void put32(uint8_t* p, uint32_t v) {
  put16(p, (uint16_t)(v & 0xFFFF));
  put16(p + 2, (uint16_t)(v >> 16));
}

// lroundf limited to lo..hi (clamped before rounding so huge values cannot overflow); NaN -> 0
static long roundClamp(float v, long lo, long hi) {
  if (isnan(v)) return 0;
  if (v <= (float)lo) return lo;
  if (v >= (float)hi) return hi;
  return lroundf(v);
}

void encodeState(const GloveSnapshot& s, uint8_t out[STATE_LEN]) {
  memset(out, 0, STATE_LEN);
  out[0] = PROTO_VERSION;
  uint8_t flags = 0;
  if (s.calOpenDone)     flags |= 0x01;
  if (s.calFistDone)     flags |= 0x02;
  if (s.emergencyActive) flags |= 0x04;
  if (s.bent[0])         flags |= 0x08;
  if (s.bent[1])         flags |= 0x10;
  if (s.weak[0])         flags |= 0x20;
  if (s.weak[1])         flags |= 0x40;
  if (s.useReference)    flags |= 0x80;
  out[1] = flags;
  out[2] = s.calState;
  out[3] = s.gesture;
  out[4] = (uint8_t)roundClamp(s.holdFrac * 100.0f, 0, 100);
  out[5] = s.calPct;
  for (int f = 0; f < 2; f++) {
    put16(out + 6 + 2 * f, (uint16_t)(int16_t)roundClamp(s.score[f] * 1000.0f, -32768, 32767));
    uint16_t r = isnan(s.rOhm[f]) ? 0xFFFF : (uint16_t)roundClamp(s.rOhm[f] / 10.0f, 0, 65534);
    put16(out + 10 + 2 * f, r);
  }
  put16(out + 14, s.bootId);
  put32(out + 16, s.lastSeq);
}

void encodeEvent(uint8_t code, bool replay, uint16_t bootId, uint32_t seq, uint32_t ageMs, uint8_t out[EVENT_LEN]) {
  out[0] = PROTO_VERSION;
  out[1] = code;
  out[2] = replay ? 0x01 : 0x00;
  out[3] = 0;
  put16(out + 4, bootId);
  put32(out + 6, seq);
  put32(out + 10, ageMs);
}

bool decodeCommand(const uint8_t* data, size_t len, GloveCommand& out) {
  if (data == nullptr || len == 0) return false;
  uint8_t op = data[0];
  if (op == CMD_CAL_FULL || op == CMD_CAL_ZERO || op == CMD_ACK) {
    if (len != 1) return false;
    out.op = op;
    out.afterSeq = 0;
    return true;
  }
  if (op == CMD_REPLAY) {
    if (len != 5) return false;
    out.op = op;
    out.afterSeq = (uint32_t)data[1] | ((uint32_t)data[2] << 8) | ((uint32_t)data[3] << 16) | ((uint32_t)data[4] << 24);
    return true;
  }
  return false;
}

const char* eventText(uint8_t code) {
  switch (code) {
    case EV_WATER:         return "I need water";
    case EV_WASHROOM:      return "I need to use the washroom";
    case EV_PAIN:          return "I am in pain";
    case EV_EMERGENCY:     return "EMERGENCY - come now";
    case EV_EMERGENCY_ACK: return "Emergency acknowledged";
    default:               return "";
  }
}
