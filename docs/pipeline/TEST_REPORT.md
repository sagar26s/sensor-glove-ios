# TEST REPORT — final validation (Phase 5)

Validator model: Opus 5.6 (`claude-opus-5-6`). Date: 2026-12-24.
Commit: **925a97a** (`main`), exported with `git archive` to a fresh folder. Local tools: g++ 13.3.0, Python 3.13.18, Linux.

## Verdict: NOT READY

The iOS app at 925a97a has never been compiled or tested: GitHub had no free Mac. No code failure was seen. A green iOS run is the only blocker, but four "should fix" defects (S1-S4) affect emergencies and are small; put them in the same push. The last tested app build is 98726fe.

## 1. Results
| # | Check | Result | Evidence |
|---|---|---|---|
| 1 | Firmware host tests | PASSED | 13 passed, 0 failed |
| 2 | Swift static check | PASSED | `clean` |
| 3 | Sounds `--check` | PASSED | message 1.2 s, emergency 10.0 s, 44.1 kHz 16-bit mono |
| 4 | Icon `--check` | PASSED | `icon assets OK` |
| 5 | Vectors reproducible | PASSED | byte-identical to the committed JSON |
| 6 | iOS CI on 925a97a (run 51495573077) | **FAILED, not a code error** | "The job was not acquired by Runner of type hosted even after multiple attempts", plus GitHub's macOS arm64 capacity notice. 0 steps ran, no artifacts |
| 7 | iOS CI on 98726fe (run 51493536303) | PASSED | 59 tests, 0 failures (31+8+5+9+5+1); no Swift compiler warnings (2 harmless AppIntents tool notes) |
| 8 | IPA of 98726fe | PASSED (from the log) | `Payload/SensorGlove.app` with binary, both WAVs, `Assets.car`, icons, `Info.plist`; version 1.0.0, build 3, minimum iOS 16.0, `bluetooth-central`. The file itself was not opened: the host is blocked here |
| 9 | Firmware CI (run 51489955281, 9a184a8) | PASSED | `firmware/`, `protocol/` and workflows unchanged since. Core 4.0.0: NodeMCU-32S 1,145,781 bytes (87 %), Wi-Fi build 1,780,925 bytes (56 %), no compiler warnings, harness 13/13 |
| 10 | 16 screenshots of 925a97a | NOT TESTABLE HERE | the job never ran |
| 11 | 12 screenshots of 98726fe | reviewed, see section 3 | all opened |
| 12 | Protocol agreement | PASSED | section 4 |
| 13 | End-to-end trace | defects S1-S4, M1 | sections 2 and 5 |
| 14 | Real Bluetooth, background wake-up, sounds, Sideloadly | NOT TESTABLE HERE | needs the phone and the glove |

## 2. Defects
### Blocker
**B1. 925a97a has no compiled app, no test result and no screenshots.** Owner: conductor. Re-run the iOS workflow (or push the fixes below). Then check the test count, the IPA and the 16 screenshots.

### Should fix
**S1. A replayed older acknowledge silences an alarm while the glove's emergency is still active.** `AppModel.swift` 145-161 and 292-299. Owner: W3.
1. Emergency seq 1 raises the alarm: `alarmCovers = (boot, 1)`. The link drops; nobody acknowledges on the phone.
2. At the glove, BOOT acknowledges it (seq 2). Later a second emergency starts (seq 3) and stays active.
3. More than 10 minutes after seq 3 the locked phone reconnects. The one STATE read has the flag set and `lastEventSeq` 3. An alarm is already running and `alarmCovers` is not nil, so neither branch at 146/158 runs: coverage stays at 1.
4. Replayed ACK seq 2 is above 1, so line 299 `clearEmergency()` removes all alerts.
5. Replayed emergency seq 3 is older than 10 minutes, so line 276 only logs it. STATE is unsubscribed in the background, so nothing raises the alarm again until the app is opened, a new event arrives, or it reconnects.

Reproduced with a Python port of these rules (the Swift itself cannot run here). Fix, tested in the same port: on the first STATE after `.ready` with the flag set and an alarm running, set `alarmCovers = (state.bootId, state.lastEventSeq)`; if the running alarm has another `bootId`, raise a new one from this STATE. Add a unit test with this order.

**S2. Re-zero while a finger has no signal disables that finger, and the app says "Calibrated".** `glove_core.cpp` 104 and 112-115; `CalibrationView.swift` 126 and 165-170. Owners: W1 and W4.
Order: thumb wire has no contact for the 3 s of a re-zero → `r0[thumb] = 0` is saved → contact returns → the score stays 0 for good. Run on the real firmware code: both fingers then bent for 6 s gave only "I need water", **no emergency**. `weak` is false and the resistance looks normal, so the app shows no warning. This comes from the original firmware, but loose breadboard contacts are a known problem on this glove.
Fix: in a re-zero (`!calGuided`), keep the old `r0[i]` when `calCnt[i] == 0`. In the app, when done, warn if a finger's `Ohms` is nil: "Thumb has no signal. Check the wire and try again."

**S3. The emergency can be silent while the app is on screen but inactive.** `NotificationManager.swift` 104-105, with `setAppActive` (stops the loop when not active). Owner: W5.
Order: the app is open under Control Centre, the app switcher or a system dialog → iOS reports inactive → `setAppActive(false)` stops the loop → an emergency or a repeat arrives → `willPresent` returns no `.sound`. Result: a banner with no sound and no vibration. Apple calls `willPresent` whenever the app is in the foreground, and inactive counts as foreground; not confirmed on a phone. Fix: omit `.sound` only when `alarm.isPlaying` is true.

**S4. Keeping the fist closed after calibration sends a false message.** `CalibrationView.swift` 126. Owner: W4 (text), W6 (docs).
Run on the real firmware code: fist kept 2-3 s after the last step sent "I am in pain"; 4.5 s sent EMERGENCY. The app only says "You can close this screen." Original glove behaviour, so change the text: after a full calibration, "Open the hand now. You can close this screen."

**S5. FIRMWARE.md never says how to get the code onto the laptop.** `docs/FIRMWARE.md` step 2. Owner: W6. Fix in section 6.

### Minor
**M1. A message sent in the last moment before the phone subscribes can be missed.** `glove_ble.cpp` 46 and 112-118. Owner: W1. STATE is refreshed every 100 ms. If an event happens just before the subscription and the phone reads STATE before the next refresh, `lastEventSeq` and the emergency flag are old, and a locked phone reads STATE only once. The window is under 100 ms per reconnect. Fix: when nobody is subscribed, set `lastState = millis() - 100` in `onGloveEvent`, so the next `bleLoop()` refreshes STATE. (`lastState` is declared above it already.)

**M2. "# BLE: advertising as SensorGlove" is printed even if Bluetooth failed to start.** `glove_firmware.ino` 43. Owner: W1. FIRMWARE.md and INSTALL.md use this line as proof. Fix: print it in `bleBegin()` only after `adv.start()` succeeds.

## 3. Screenshots (98726fe, light and dark)
| Screen | Seen |
|---|---|
| Live, connected | Purple card, ring, "Water", last message, finger bars. **Calibrate and Re-zero are behind the tab bar** |
| Live, disconnected | "Reconnecting…", "Waiting for glove", dimmed bars. The "Last known values" note is behind the tab bar |
| Calibration | Ring at 40 %, open hand instead of a percentage |
| Messages, Settings, Alarm | Correct; no text cut off. These screens are unchanged in 925a97a |

925a97a is meant to fix the first three rows. By reading, the change uses only iOS 16 APIs and makes the card about 108 pt shorter, which should bring the buttons above the tab bar on an iPhone 17. **Not confirmed**: it was never rendered. The empty strip at the top is an artefact of the test rendering.

## 4. Protocol agreement
INTERFACES.md, firmware and Swift agree on: five UUIDs; properties (STATE and EVENT read+notify, COMMAND write with response, INFO read); sizes 20 / 14 / 1 or 5 bytes; little-endian order; every field offset and flag bit; commands 01-04; event codes and texts; 0xFFFF = no signal. Both test suites use the same 32 vectors (5 STATE, 6 EVENT, 6 COMMAND, 15 invalid). The advertising packet carries the service UUID (21 of 31 bytes). In the core 4.0.0 source, a per-connection `notify` reports failure and a disconnect removes the subscriber, so the retry queue cannot get stuck.

## 5. Requirements traced
| Requirement | Result |
|---|---|
| Index / thumb / both 1.5 s / both 4 s → the four messages | Correct (harness and app tests) |
| Normal notification and separate emergency sound | Correct in code; to hear on the phone |
| Repeats until acknowledged | Correct: 30 s for about 19 min, then 60 s, no end |
| Acknowledge in the app or from the notification clears the glove | Correct; stored when offline and sent only for the same emergency |
| Calibrate and re-zero from the app | Works; S2, S4 |
| Reconnect and replay (last 20) | Correct except S1, M1 |
| Background or locked | Correct in code except S3 (inactive state); needs the phone |
| Glove reboot | Correct: a running alarm stays until acknowledged; messages from before the reboot are lost (documented) |

## 6. Corrections to the docs
1. **FIRMWARE.md step 2 (S5)**: start with: "Open https://github.com/sagar26s/sensor-glove-ios, click **Code > Download ZIP**, and unzip it."
2. **FIRMWARE.md step 5**: readings follow 10 times a second and push the line away. Say: "scroll up to find".
3. **INSTALL.md section 4 step 7**: say "the app's **Settings** tab" (the steps before it mean the iPhone's Settings). The calibration survives flashing, so say "Re-zero with the hand open (Calibrate if it says Not calibrated)".
4. **INSTALL.md, calibration**: "Open the hand as soon as the tick appears; a fist kept closed sends a message" (S4).

Checked and correct: board, menu and partition names (core 4.0.0 `boards.txt`), artifact name, workflow links, iTunes and iCloud links (as sideloadly.io gives them), 7 days, 3 apps, trust step, step order. Developer Mode steps match Apple's page. That page also says the switch only appears after pairing with a Mac; whether a Sideloadly install makes it appear is not covered there and could not be tested here. The Arduino pages and the remaining Apple pages were not opened.

## 7. Definition of done
| # | Item | Result |
|---|---|---|
| 1 | `firmware.yml` green, harness, both boards on core 4.0.0 | PASSED |
| 2 | `ios.yml` green with tests, Release build and IPA | **FAILED on 925a97a (never ran)**; PASSED on 98726fe |
| 3 | Same vectors in both suites | PASSED (Swift side on 98726fe; those files are unchanged) |
| 4 | INSTALL.md and FIRMWARE.md correct, no redundant steps | FAILED: section 6 |
| 5 | Limitations in INSTALL.md and in the app | PASSED |
| 6 | Phone checklist handed over | Ready: section 8 |

## 8. On-phone checklist (none of this could be tested here)
1. Phone locked, ringer on: both fingers 4 s → emergency notification with the urgent sound, again every 30 s.
2. Tap **Acknowledge** on that notification → alerts stop and the glove's blue LED stops blinking.
3. App open: both fingers 4 s → red screen with looping sound; **Acknowledge** clears the glove.
4. Phone locked: index 1.5 s → "I need water"; thumb → washroom; both 2 s, then release → "I am in pain". The sound differs from the emergency.
5. Live tab: Connected, both bars move, Calibrate and Re-zero visible without scrolling.
6. Calibrate from the app, open the hand at the tick; then Re-zero. Check that both bars still move.
7. Walk away for over 30 s → "Glove disconnected". Send a message while away, come back → it arrives as "received late".
8. Emergency, then press BOOT briefly → the phone's alarm stops by itself.
9. Switch the glove off and on → the app reconnects without repeating old messages.
10. Leave the phone locked for an hour, then send a message → it still arrives.
