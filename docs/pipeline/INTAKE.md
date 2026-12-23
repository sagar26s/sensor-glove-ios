# Intake (written by the conductor, Phase 0) — 2026-12-24

## Goal
A native iOS app ("caregiver app") on the user's iPhone that talks to the existing ESP32 sensor glove over **Bluetooth Low Energy**, replacing the current Wi-Fi hotspot web page (http://192.168.4.1) for everyday use.

The app must:
1. Connect to the glove over BLE (scan, connect, auto-reconnect).
2. Run calibration from the app (full calibration: open hand then fist; and quick re-zero with open hand) — today this is done from the web page or the BOOT button.
3. Show live state: per-finger bend bars, the current gesture and hold progress, connection status, sensor "no signal"/"weak" warnings.
4. Show the communication log (messages from the glove with timestamps).
5. Post **local notifications** for each message the wearer sends, including when the app is in the background or the phone is locked.
6. Emergency: a **separate, high-priority notification with its own urgent sound**, distinct from normal messages, plus an in-app full-screen alarm until acknowledged. Acknowledge from the app must clear the emergency on the glove.
7. Modern, aesthetically pleasing UI (SwiftUI, clean, dark/light mode).

## The glove today (source in firmware/glove_firmware/glove_firmware.ino)
- Board: NodeMCU ESP-32S (ESP-WROOM-32, classic ESP32, BLE 4.2 capable). Arduino IDE 2.3.8 on Windows, **arduino-esp32 core 4.0.0** installed there.
- Sensors: 2 printed graphene strain sensors in voltage dividers (3V3 - sensor - node - 8.2 kΩ - GND). **Thumb = GPIO 34, index = GPIO 35** (GPIO 32/33 have bad breadboard contacts — do not use). Unused reference channel = GPIO 36 (USE_REFERENCE=false). Baselines ≈ 7.2 kΩ and 7.4 kΩ; slow common drift ≈ 0.15–0.2 %/10 min.
- Feedback: on-board blue LED GPIO 2 only (USE_ONBOARD_LED=true). BOOT button GPIO 0 (short press = re-zero / acknowledge emergency, hold ≥1 s = full calibration).
- Gestures (hold logic + hysteresis 0.6/0.4 on a 0..1 bend score; calibration open→fist stored in NVS via Preferences):
  - index bent 1.5 s → "I need water"
  - thumb bent 1.5 s → "I need to use the washroom"
  - both bent ≥1.5 s then released before 4 s → "I am in pain"
  - both bent held 4 s → "EMERGENCY - come now" (stays active until acknowledged)
- Current transport: Wi-Fi SoftAP "SensorGlove"/"glove1234" + WebServer (/, /data JSON, /cal?mode=full|zero, /ack) and Serial CSV log every 100 ms.
- A host-side C++ simulation harness exists in firmware/test/ (mock Arduino/WiFi/WebServer/Preferences headers + sim_glove.cpp that drives calibration and all gestures). It currently passes (4 messages fired). Extend it rather than discard it.

## Hard constraints (decide the approach)
- **No Mac.** User has a Windows laptop (ASUS) and an iPhone with a free Apple ID.
- iOS build path: **GitHub Actions macOS runner** builds an **unsigned .ipa** (xcodebuild with CODE_SIGNING_ALLOWED=NO), user installs with **Sideloadly on Windows** using the free Apple ID (app valid 7 days, max 3 sideloaded apps, Developer Mode on iPhone, iTunes from apple.com). So:
  - The Xcode project must be generated reproducibly on CI (e.g. XcodeGen from a project.yml, or a Swift Package-based app) — nobody can open Xcode.
  - No capabilities that a free Apple ID cannot sign: **no Critical Alerts**, no push notifications, no App Groups requirement. Time Sensitive notifications entitlement may not be signable with a free account — design so the app works without it (use it only if harmless when stripped). Background mode `bluetooth-central` in Info.plist is fine.
  - Custom notification sounds must be bundled audio files (≤30 s, .caf/.wav/.aiff) — generate them in the repo (e.g. synthesize with a script) since we cannot download assets.
  - Emergency sound cannot bypass the iPhone's silent switch (documented limitation).
- **This Linux workspace has no Xcode, no Swift toolchain**, and cannot download the ESP32 Arduino core (espressif.github.io / downloads.arduino.cc blocked by the network allowlist). GitHub is reachable. Therefore:
  - Swift code is verified by **GitHub Actions** (macos runner: generate project, build for device unsigned, build+run unit tests on an iOS Simulator).
  - Firmware is verified locally by the C++ simulation harness (g++ available) and on CI by **arduino-cli compiling for esp32:esp32:nodemcu-32s on an ubuntu runner**.
  - The repo: **sagar26s/sensor-glove-ios** (private; being created by the user now). Until it exists, work locally in /home/claude/sensor-glove; the conductor will push.
- iPhone model / iOS version unknown → target iOS 16.0 or later unless a reason to raise it.
- **Deadline: working build by tomorrow (~24 h).** Keep scope tight; polish after function.
- User preference: instructions to him must be verified and lean (no redundant steps).

## Definition of done
1. Firmware (BLE) compiles for NodeMCU-32S on CI with arduino-esp32 (pin the core to 3.x/4.x as available on CI; note the user's local core is 4.0.0) and passes the extended simulation harness, including BLE command handling (calibrate, re-zero, acknowledge) at the logic level.
2. iOS app builds as an unsigned .ipa artifact on GitHub Actions and its unit tests (protocol decoding, state machine, notification routing) pass on the simulator.
3. App ↔ firmware contract documented in INTERFACES.md and implemented identically on both sides (shared test vectors).
4. Install guide for Windows + Sideloadly + iPhone (verified steps), and a firmware upload note.
5. Known limitations listed honestly (silent switch, 7-day signing, no real-device BLE test possible in CI).

## Repo status (conductor, 01:52)
- /home/claude/sensor-glove IS the git clone of github.com/sagar26s/sensor-glove-ios (private, branch `main`, first commit pushed).
- `git push` works from this folder. `gh api repos/sagar26s/sensor-glove-ios/...` (REST only; no GraphQL, no repo creation) works for reading Actions runs/logs and artifacts, e.g. `gh api repos/sagar26s/sensor-glove-ios/actions/runs`. The git proxy allows at most 2 concurrent git network operations on this repo — only the conductor and the final validator push; workers never push.
