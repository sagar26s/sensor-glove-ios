# TEST REPORT — final validation (Phase 5), second pass

Validator model: Opus 5.6 (`claude-opus-5-6`). Date: 2026-12-24.
Commit: **803d09b** (`main`), exported with `git archive` to a fresh folder. Local tools: g++ 13.3.0, Python 3.13, Linux.
The first pass covered 925a97a (NOT READY); that version of this report is in commit de09cd5.

## Verdict: READY for delivery

All earlier defects are fixed. Three minor items are left (section 3); none holds back delivery. Real Bluetooth, sounds and the installation on the phone could not be tested here: section 8 comes first after installing.

## 1. Results
| # | Check | Result | Evidence |
|---|---|---|---|
| 1 | Firmware host tests | PASSED | 15 passed, 0 failed, including both T14 loose-wire tests |
| 2 | Swift static check, sounds, icon | PASSED | all clean |
| 3 | Vectors reproducible | PASSED | byte-identical to the committed JSON |
| 4 | iOS CI, run 51501881299 on 803d09b | PASSED | 65 tests, 0 failures (34+8+5+12+5+1); no Swift compiler warnings (2 harmless AppIntents tool notes) |
| 5 | IPA | PASSED (from the log) | version 1.0.0, build 5, minimum iOS 16.0, `bluetooth-central`; app binary, both WAVs, `Assets.car`, icons. The file itself was not opened: the host is blocked here |
| 6 | Firmware CI, run 51501881149 on 803d09b | PASSED | core 4.0.0: NodeMCU-32S 1,145,801 bytes (87 %), Wi-Fi build 1,780,933 bytes (56 %); no compiler warnings; harness 15/15 |
| 7 | 16 screenshots | PASSED | all opened, section 4 |
| 8 | Protocol agreement | PASSED | protocol files unchanged since the first pass, which compared UUIDs, properties, sizes, offsets and commands byte by byte |
| 9 | Real Bluetooth, background wake-up, sounds, Sideloadly | NOT TESTABLE HERE | needs the phone and the glove |

## 2. Earlier defects
| Id | State | How it was checked |
|---|---|---|
| B1 no CI result | Fixed | rows 4-7 |
| S1 old acknowledge silences a live emergency | Fixed | The new test uses the exact order (emergency 1, link lost, STATE flag set with seq 3, replayed acknowledge 2, replayed emergency 3 aged 700 s): the alarm stays, no stop call. Also tested after an app relaunch and after a glove reboot |
| S2 re-zero with a loose wire disables a finger | Fixed | My own first-pass probe now gives EMERGENCY where it gave only "I need water"; T14 covers both fingers. The app shows "Check the wire" (by reading; not in a screenshot) |
| S3 silent emergency while the app is inactive | Fixed in code | Sound is left out only while the in-app alarm is really playing; the choice is unit-tested. Phone check 4 |
| S4 fist kept closed after calibration | Fixed | "Open the hand now." is the first text after a full calibration |
| S5 no download step in FIRMWARE.md | Fixed | step 2 |
| M1 message just before subscribing | Fixed by reading | The next `bleLoop()` refreshes STATE. Deferring it is right: the emergency flag is set only after the event callback |
| M2 "advertising" line printed on failure | Fixed | Printed only after `adv.start()` succeeds |

**D35, coverage = max(old, `lastEventSeq`): right, and better than the plain assignment I proposed.** A live emergency (say seq 5) can arrive before the first STATE, and that STATE can be 100 ms old (seq 4). A plain assignment would lower the coverage to 4, and a clear STATE at seq 4 could then stop the alarm. The maximum is also safe the other way: while the flag is set, every acknowledge up to `lastEventSeq` belongs to an older emergency.

One accepted side effect: if a second emergency starts while the first alarm is still running and the phone is out of range, the running alarm continues instead of restarting its series.

## 3. Remaining items (all minor)
1. **INSTALL.md section 4 step 7**: "Not calibrated" is shown on the **Live** tab, not in Settings, and Re-zero needs a tap on **Start**. (My first-pass wording caused this.) Replace the step with: "Power the glove. When the app's **Live** tab shows **Connected**, tap **Re-zero**, then **Start**, with the hand open. If the tab says Not calibrated, tap **Calibrate** instead, and open the hand as soon as the tick appears (a fist kept closed sends a message)." Step 8 then starts: "In the app's **Settings** tab, tap ...". Owner: W6. Docs only: no new app build.
2. **Developer Mode switch**: the order install, trust, Developer Mode is sensible. No source I could open says whether the switch appears without a Mac, or what to do if it is missing.
3. **INTERFACES.md §3.4**: the D35 line sits between a sentence and its sub-bullets. Move it below them. Cosmetic.

## 4. Screenshots (light and dark)
| Screen | Seen |
|---|---|
| Live, connected | Ring beside "Water", last message, finger bars. Calibrate and Re-zero fully visible above the tab bar |
| Live, both fingers | Red card, "Both fingers", "Release: Pain. Keep holding: Emergency". Buttons visible |
| Live, not calibrated | "No gesture", "Not calibrated — tap Calibrate". Buttons visible |
| Live, disconnected | "Reconnecting…", "Waiting for glove", dimmed bars, "Last known values — not live". Buttons dimmed, just above the tab bar |
| Calibration | Ring shows **40%** during "Make a fist"; three clear steps |
| Messages, Settings, Alarm | Correct |

No text is cut off. The look is modern and consistent in both modes. The empty strip at the top is an artefact of the test rendering. Not shown: the "Check the wire" result, small phones, and very large text sizes (there the buttons may need a scroll).

## 5. Requirements traced
Every gesture, both notification types, repeats until acknowledged, acknowledge from the app and from the notification, calibration, re-zero, reconnect and replay, locked phone, and glove reboot are correct in code. I found no remaining order of events that silences or loses an active emergency while the glove stays on. Documented limits still apply: silent mode, a force-quit or expired app, Bluetooth off, and a glove restart, which clears its messages.

## 6. Docs
FIRMWARE.md and README.md are correct and in order. INSTALL.md is correct except for section 3, item 1. "The newest run with a green tick" is the right build.

## 7. Definition of done
| # | Item | Result |
|---|---|---|
| 1 | `firmware.yml` green, harness, both boards on core 4.0.0 | PASSED |
| 2 | `ios.yml` green with tests, Release build and IPA | PASSED |
| 3 | Same vectors in both suites | PASSED |
| 4 | INSTALL.md and FIRMWARE.md, no redundant steps | PASSED, with one wording fix (section 3, item 1). Not every Apple and Arduino page could be opened from here |
| 5 | Limitations in INSTALL.md and in the app | PASSED |
| 6 | Phone checklist handed over | Ready: section 8 |

## 8. On-phone checklist (none of this could be tested here)
1. Phone locked, ringer on: both fingers 4 s → emergency notification with the urgent sound, again every 30 s.
2. Tap **Acknowledge** on that notification → alerts stop and the glove's blue LED stops blinking.
3. App open: both fingers 4 s → red screen with looping sound; **Acknowledge** clears the glove.
4. App open with Control Centre pulled down: both fingers 4 s → you still hear the urgent sound.
5. Phone locked: index 1.5 s → "I need water"; thumb → washroom; both 2 s, then release → "I am in pain". The sound differs from the emergency.
6. Calibrate from the app and open the hand at the tick, then Re-zero. Both bars on the Live tab still move.
7. Walk away for over 30 s → "Glove disconnected". Send a message while away, come back → it arrives as "received late".
8. Emergency, then press BOOT briefly → the phone's alarm stops by itself.
9. Switch the glove off and on → the app reconnects without repeating old messages.
10. Leave the phone locked for an hour, then send a message → it still arrives.
