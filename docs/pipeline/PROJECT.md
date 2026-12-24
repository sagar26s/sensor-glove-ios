# PROJECT — Sensor Glove caregiver app (read this first)

Updated 2026-12-24 by the planner. It refines INTAKE.md; where the two differ, this file wins.

## Goal
An iPhone app connects to the ESP32 gesture glove over **Bluetooth Low Energy** and replaces the Wi-Fi web page for everyday use. It shows the wearer's messages, calibrates the glove, and raises an alarm that is hard to miss for emergencies.

## Users
- **Caregiver** (iPhone owner): receives messages and emergencies, including when the phone is locked; runs calibration; acknowledges emergencies.
- **Wearer**: uses the glove only (gestures, BOOT button). Glove behaviour must not change.
- **Developer/user (Sagar)**: Windows laptop, no Mac. Installs the app with Sideloadly and flashes the firmware with Arduino IDE 2.3.8 using core 4.0.0.

## Scope (must have by the deadline, about 24 h)
1. Firmware v2.0.0: the same gestures, calibration, LED, BOOT and Serial behaviour, plus a BLE GATT server (INTERFACES §1). The Wi-Fi page stays only as a compile-time option (default off).
2. iOS app (iOS 16+, SwiftUI):
   - scan, connect and auto-reconnect, including in the background;
   - a live dashboard;
   - guided calibration and re-zero;
   - a persistent message log;
   - local notifications for every message;
   - a separate emergency notification with its own sound, repeated until acknowledged;
   - a full-screen in-app alarm;
   - an Acknowledge action that clears the emergency on the glove;
   - settings and test buttons.
3. CI:
   - an unsigned `.ipa` artifact plus unit tests on the simulator (macos-26);
   - a firmware compile with core 4.0.0, plus the host simulation harness (ubuntu-24.04).
4. Docs: an install guide (Windows + Sideloadly + iPhone), a firmware upload note, and known limitations.

Out of scope: App Store/TestFlight, push notifications, Critical Alerts, multiple gloves at once, BLE pairing/encryption, Android, cloud sync, icon polish beyond a generated icon.

## Hard constraints
- No Mac, Xcode or Swift in this workspace. Swift is verified **only** on GitHub Actions. Workers must write conservative Swift (INTERFACES §3 rules).
- The ESP32 core cannot be downloaded here. Firmware logic is verified by the host harness (g++). The BLE transport is verified only by the CI compile.
- Free Apple ID signing:
  - no entitlements file;
  - no Critical Alerts, push or App Groups;
  - the Time Sensitive level is requested in code only, and degrades to the active level without the entitlement;
  - the app expires after 7 days and must be re-sideloaded.
- Notification sounds are bundled 16-bit PCM WAV files under 30 s, generated in the repo. They cannot bypass the silent switch. The in-app alarm (`.playback` audio session) does play while the app is in the foreground.
- Repo: `sagar26s/sensor-glove-ios` (private).
  - Only the conductor and the final validator push. Workers never push or run git network commands.
  - CI results are read via `gh api repos/sagar26s/sensor-glove-ios/actions/...` (REST).
- CI budget: the repo was made **public** on 2026-12-24, so standard GitHub-hosted runners (incl. macOS) are free. Each iOS run still takes ~10–15 min of wall time: push to CI only at checkpoints (PLAN.md) and batch fixes.
- Firmware board setting for the user: **NodeMCU-32S**, default settings (D27; the BLE-only image uses 87 % of its 1.25 MB app slot). Only the optional Wi-Fi build needs ESP32 Dev Module + Huge APP.

## Definition of done
1. `firmware.yml` is green on CI:
   - `firmware/test/run_tests.sh` passes: gestures, calibration timing, BLE command handling at logic level (cal full, re-zero, ack, replay, invalid), and all protocol vectors;
   - `arduino-cli compile` with esp32 core **4.0.0** succeeds for `esp32:esp32:nodemcu-32s` with Wi-Fi off and for `esp32:esp32:esp32:PartitionScheme=huge_app` with Wi-Fi on (D27).
2. `ios.yml` is green on CI:
   - the project is generated with XcodeGen 2.49.1;
   - `SensorGloveTests` pass on the iPhone 17 simulator (protocol vectors, EventProcessor, AppModel routing, log store, notification content);
   - a Release build for `generic/platform=iOS` with signing disabled succeeds;
   - the `SensorGlove-ipa` artifact contains `Payload/SensorGlove.app`.
3. The same `protocol/test_vectors.json` is consumed by both test suites, and both pass.
4. `docs/INSTALL.md` and `docs/FIRMWARE.md` exist. Every step in them has been checked against official sources, and there are no redundant steps.
5. Known limitations are listed in INSTALL.md and in the app's About section: silent switch, 7-day signing, no real-device BLE test in CI, no BLE security, the app must not be force-quit, background relaunch rules.
6. A hardware/phone acceptance checklist (PLAN.md §4) has been handed to the user. These items cannot be verified by the pipeline.
