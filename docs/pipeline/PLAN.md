# PLAN (planner, 2026-12-24)

## 1. Milestones
| # | Milestone | Exit criterion |
|---|---|---|
| M0 | Planning done | These files + `protocol/test_vectors.json` exist (now) |
| M1 | Wave 1 code complete | W1, W3, W4, W5, W6 report done with local self-checks passing |
| M2 | Firmware verified locally | W2 `run_tests.sh` green against W1's refactor |
| M3 | CI checkpoint 1 | Conductor pushes once; both workflows run; failures triaged to owners |
| M4 | CI green | Rework loop until both workflows pass; reviewer pass |
| M5 | Final validation + delivery | Fresh validator re-runs local checks, confirms CI green on the final SHA, downloads artifacts, hands the user INSTALL.md + checklist §4 |

## 2. Waves
**Wave 1 (parallel, start immediately):** W1 firmware refactor + BLE · W3 iOS core + tests · W4 iOS UI · W5 notifications + sounds + AppDelegate · W6 CI + XcodeGen + docs + icon.
**Wave 2 (after W1 done):** W2 firmware harness + vector generator (its build and every test need W1's `.cpp` files; see Dispatch below).
**Integration:** orchestrator checks file ownership (no worker touched another's paths), runs all local checks (below), then asks the conductor to commit + push **once** (CI checkpoint 1).

### CI validation loop (conductor-driven; workers never push)
1. Conductor commits all wave output on `main` and pushes; records the SHA.
2. Poll: `gh api "repos/sagar26s/sensor-glove-ios/actions/runs?head_sha=<SHA>" --jq '.workflow_runs[] | {id,name,status,conclusion}'` every ~60 s.
3. On failure: `gh api repos/sagar26s/sensor-glove-ios/actions/runs/<id>/jobs --jq '.jobs[] | {id,name,conclusion}'`, then `gh api repos/sagar26s/sensor-glove-ios/actions/jobs/<job_id>/logs > /tmp/<job>.log` and grep `error:` / `FAIL` / `** BUILD FAILED **` / `Testing failed`.
4. Map each error to the owning task by file path (TASKS.md ownership), create a rework item (rework += 1) with the exact log excerpt. Errors in generated files or project settings → W6. Missing/mismatched API across tasks → check INTERFACES.md; the side that deviates fixes it.
5. Batch all fixes, then push again. **Budget (updated 2026-12-24, repo is now public → standard runners are free): no hard run cap, but each iOS run costs ~10–15 min of wall time, so batch fixes; if 6 consecutive iOS runs fail, stop and report to the user.** `ios.yml` uses `concurrency: cancel-in-progress` and path filters; trigger manually with `gh api -X POST repos/sagar26s/sensor-glove-ios/actions/workflows/ios.yml/dispatches -f ref=main` if a path filter skipped a needed run.
6. Artifacts: `gh api repos/sagar26s/sensor-glove-ios/actions/runs/<id>/artifacts` → `archive_download_url` → `gh api <url> > SensorGlove-ipa.zip`. **From this workspace the download is refused** (the artifact storage host is not on the network allowlist, checked 2026-12-24): verify the IPA from the job log, and the user downloads it from GitHub.

## 3. Test plan
### 3.1 Local (this workspace) — run by workers, orchestrator, reviewer, validator
| Check | Command | Owner |
|---|---|---|
| Firmware host harness (gestures, calibration timing, commands, replay, vectors, web JSON) | `bash firmware/test/run_tests.sh` → exit 0 and `HARNESS: n passed, 0 failed` | W2 (W1 self-check: syntax-only compile, see TASKS) |
| Vectors reproducible | `python3 protocol/make_vectors.py && git diff --exit-code protocol/test_vectors.json` | orchestrator |
| Sounds valid + reproducible | `python3 tools/gen_sounds.py --check` | W5 |
| Icon generator runs | `python3 tools/gen_icon.py --check` | W6 |
| Workflow + project YAML parse | `python3 -c "import yaml,sys;[yaml.safe_load(open(f)) for f in sys.argv[1:]]" .github/workflows/*.yml ios/project.yml` | W6 |
| Swift static sanity (no toolchain) | `bash docs/pipeline/swift_static_check.sh` must print `SWIFT STATIC CHECK: clean` (extended banned-API list, see INTERFACES §3) | W3/W4/W5, reviewer |
| Ownership | `git status --porcelain` paths ⊆ task's owned paths | orchestrator |

### 3.2 Unit tests (CI, iOS simulator) — `SensorGloveTests`
- **ProtocolVectorTests (W3)**: every `state`/`event` vector decodes to exactly `decoded`; every `command` vector: `GloveCommand.data` hex equals `hex` and `decodeCommand` round-trips; every `invalid` vector throws / returns nil.
- **EventProcessorTests (W3)**: in-order acceptance; duplicate ignored; replayed duplicates ignored; gap → replay(afterSeq: hc) and rate-limit 5 s; new bootId resets; first STATE with `lastEventSeq > hc` → replay; ring loss → one system entry with correct N.
- **AppModelTests (W3)** with `MockLink` + `MockNotifier`: message → `postMessage`; replay older than 10 min → logged, no notification; `messageAlerts=false` → no notification; EMERGENCY event → `startEmergencyAlerts` once (second STATE with flag doesn't repeat); flag clear → `stopEmergencyAlerts`; EVENT 5 → stop + `.acknowledged` entry; `acknowledgeEmergency()` when ready → sends `.acknowledgeEmergency`; when disconnected → pendingAck, sent on next ready, STATE flag doesn't re-raise; ready→disconnected → `scheduleDisconnectAlert(after: 30)`, ready → `cancelDisconnectAlert`; commands when not ready → `lastError`.
- **MessageLogStoreTests (W3)**: round-trip through a temp file; cap 500; corrupt file → empty.
- **NotificationContentTests (W5)**: message request (category, sound name `glove_message.wav`, thread id, interruption level `.active`); emergency requests (20, ids `glove.emg.0…19`, first trigger nil, k-th interval `k*repeat`, `.timeSensitive`, sound `glove_emergency.wav`, category `GLOVE_EMERGENCY`); disconnect request; both sound files exist in the app bundle (`Bundle.main.url(forResource:)`).

### 3.3 CI
- `firmware.yml` (ubuntu-24.04): job `host-tests` (run_tests.sh); job `compile` (matrix wifi 0/1) with core 4.0.0 FQBN `esp32:esp32:esp32:PartitionScheme=huge_app`, prints sketch size, uploads `.bin`; job `nodemcu-size` (continue-on-error) compiles `esp32:esp32:nodemcu-32s` to report whether the BLE build fits 1.25 MB.
- `ios.yml` (macos-26): XcodeGen → `xcodebuild test` (iPhone 17 simulator) → `xcodebuild build` Release generic iOS unsigned → `Payload/` zip → `SensorGlove.ipa` artifact (retention 14 days).

### 3.4 Requires real hardware / the user's phone (cannot be checked by the pipeline) — user acceptance checklist
1. Flash firmware (FIRMWARE.md); Serial Monitor shows `# BLE: advertising as SensorGlove`.
2. Sideload the IPA (INSTALL.md); app opens; grant Bluetooth + notifications.
3. App finds and connects to "SensorGlove"; Live tab shows finger bars moving when fingers bend.
4. Full calibration from the app: steps follow the glove LED; "Calibrated" shown; re-zero works.
5. Index hold → "I need water" in log + notification; thumb → washroom; both 2 s release → pain.
6. Lock the phone; repeat a message → lock-screen notification with the message sound.
7. Both fingers 4 s → emergency: phone locked → emergency notification with the urgent sound, repeats until acknowledged; unlocked → full-screen alarm with looping sound.
8. Acknowledge from the notification action and (separately) from the alarm screen → glove LED stops blinking red; log shows "Emergency acknowledged".
9. BOOT short press during emergency → app alarm clears on its own.
10. Walk out of range ≥ 30 s → "Glove disconnected" notification; come back → reconnects automatically; a message sent while away appears as "received late".
11. Power-cycle the glove → app reconnects; seq restart handled (no duplicate notifications).
12. Settings → Test emergency alert with the phone locked → distinct urgent sound (ringer on).

## 4. Risks and mitigations
| Risk | Impact | Mitigation |
|---|---|---|
| Swift compile errors only visible on CI; each iOS run ~10–15 min wall time | High | Conservative Swift rules; exact shared signatures in INTERFACES (incl. isolation rules §3/§3.3); banned-API grep; batch fixes; repo is public (2026-12-24) so minutes are free, but wall time still matters. |
| BLE 4.0 API details (adv data, callback signatures) wrong | Medium | API copied from core 4.0.0 headers/examples; documented fallback advertising calls; CI compile is the gate. |
| BLE + Wi-Fi image too big / RAM | Medium | Wi-Fi off by default; huge_app partition; CI compiles both. |
| Board settings differ from the user's working setup | Low | Same board entry as before (NodeMCU-32S, D27). |
| Background delivery: iOS does not relaunch a force-quit app | Medium | Documented ("don't swipe the app away"). A force-quit app cannot schedule a disconnect alert, so nothing warns the caregiver. |
| Time Sensitive needs entitlement | Low | Requested in code, degrades to active; repeated emergency notifications + distinct sound. |
| Silent switch mutes notification sounds | Medium | Documented; vibration still occurs; in-app alarm uses `.playback` when foreground. |
| 7-day free signing expiry | Medium | INSTALL.md re-sign procedure; About screen reminder. |
| Flashing wipes NVS calibration | Low | Does not happen with default settings: the NVS partition address is the same in both schemes (D27). Only "Erase All Flash" clears it. |
| macos-26 image Xcode default changes | Low | Pin `Xcode_26.6.app`; simulator chosen by name `iPhone 17` (OS = latest installed). |

## 5. Cannot be verified in this workspace
- Any Swift compilation, XcodeGen generation, simulator tests, IPA packaging (CI only).
- ESP32 compilation with core 4.0.0 and the BLE transport file (CI only).
- Real BLE behaviour: advertising/discovery, iOS background wake-ups, state restoration, reconnect timing, notification sounds/levels on a real iPhone, Sideloadly installation, Developer Mode prompts (user only, §3.4).
- Sensor/LED behaviour on hardware (user only).

## Dispatch (orchestrator, 2026-12-24)
Briefs: `docs/pipeline/briefs/W<n>.md`. Reports: `docs/pipeline/reports/W<n>.md`. Every cross-task dependency of the wave-1 tasks is pinned in INTERFACES.md (§2.2 placement block, §3.3 isolation, §3.4 amendments, §3.5, §3.7 patterns, §4.1), so all of them start now in parallel.

| Wave | Tasks | Starts when | Notes |
|---|---|---|---|
| 1 | **W1, W3, W4, W5, W6** | now, in parallel | W3/W4/W5 code against INTERFACES §3 and do not wait for each other. W6 does not need the Swift files to exist. |
| 2 | **W2** | as soon as W1 reports done; does not wait for W3–W6 | needs W1's `glove_protocol.cpp`, `glove_core.cpp`, `glove_web.cpp` to build and run the harness |
| Integration | orchestrator local checks (§3.1, incl. `bash docs/pipeline/swift_static_check.sh` and an ownership check of `git status --porcelain`) → conductor pushes CI checkpoint 1 | all of W1–W6 done | rework items go back to the owning task (TASKS.md ownership) |

Per-task deliverable (one line each):
- W1: firmware split into config/protocol/core/ble/web + thin `.ino`; BLE GATT server on core 4.0.0; Wi-Fi page behind `GLOVE_ENABLE_WIFI`.
- W2: `gen_cpp_vectors.py` + `run_tests.sh` + rewritten `sim_glove.cpp` (T1–T10, incl. vectors, BLE commands, replay, calibration timing).
- W3: Swift protocol/models/services, `GloveBLEManager`, `EventProcessor`, log/settings stores, `AppModel` + 4 test suites.
- W4: `SensorGloveApp`, design system, Live/Calibration/Messages/Settings/Emergency screens.
- W5: `NotificationManager`, `NotificationContentFactory`, `AlarmSoundPlayer`, `AppDelegate`, generated WAVs + `gen_sounds.py`, notification tests.
- W6: `project.yml`, `ios.yml`, `firmware.yml`, icon/AccentColor + `gen_icon.py`, `.gitignore`, README/INSTALL/FIRMWARE docs.
