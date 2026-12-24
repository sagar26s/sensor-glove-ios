# ARCHITECTURE (planner, 2026-12-24)

## 1. Components and data flow
```
 graphene sensors ─ADC─▶ ESP32 (glove_core: sampling, calibration, gestures, log ring, LED, BOOT, Serial)
                              │ GloveSnapshot / LogItem sink                ▲ gloveCommand(bytes)
                              ▼                                             │
                        glove_ble (BLE GATT server "SensorGlove")  ── [glove_web: optional Wi-Fi AP page, GLOVE_ENABLE_WIFI=1]
              STATE notify 10 Hz │ EVENT notify per message │ COMMAND write │ INFO read
                                 ▼                          ▼               ▲
 iPhone:  GloveBLEManager (CoreBluetooth, restoration, auto-reconnect)  ── GloveLink protocol
                                 ▼
          AppModel (@MainActor): GloveProtocol decode → EventProcessor (dedupe/replay) → MessageLogStore (JSON file)
                 │                         │                                     │
                 ▼                         ▼                                     ▼
          SwiftUI UI (Live / Messages / Settings / Calibration / EmergencyAlarm)   NotificationManager (UNUserNotificationCenter,
                                                                                    custom sounds, emergency repeats, AlarmSoundPlayer)
```
- The glove is the source of truth for calibration state, gesture state and whether an emergency is active. The app mirrors it and never runs its own gesture logic.
- Messages are reliable across short disconnects via `bootId` + `seq` + REPLAY (ring of 20).
- Background: the app keeps a BLE connection (`bluetooth-central` background mode). EVENT stays subscribed in the background, so iOS wakes the app for each message and the app posts a local notification. STATE (10 Hz) is unsubscribed in the background to save battery.
- Emergency in the background: an immediate time-sensitive notification with `glove_emergency.wav`, then scheduled repeats (every 30 s by default, every 60 s after about 19 minutes) until acknowledged (D24). Because they are scheduled with the system, they keep firing even if iOS suspends the app, and they are cancelled on acknowledge or when the glove reports the emergency cleared.

## 2. Repo layout (exact paths; owner in brackets)
```
README.md                                   [W6] short overview + links
.gitignore                                  [W6]
.github/workflows/ios.yml                   [W6]
.github/workflows/firmware.yml              [W6]
docs/INSTALL.md                             [W6] Windows + Sideloadly + iPhone install guide
docs/FIRMWARE.md                            [W6] Arduino IDE upload note (board, partition, core 4.0.0)
docs/pipeline/*.md                          [planner/orchestrator only]
docs/pipeline/swift_static_check.sh         [orchestrator] banned-API grep for Swift (no toolchain here)
docs/pipeline/briefs/W*.md, reports/W*.md   [orchestrator writes briefs; each worker writes only its own report]
protocol/test_vectors.json                  [planner, read-only] normative vectors
protocol/make_vectors.py                    [planner, read-only] reference generator for the JSON
protocol/gen_cpp_vectors.py                 [W2] JSON → firmware/test/generated_vectors.h
firmware/esp32_bringup/                     [untouched]
firmware/glove_firmware/glove_firmware.ino  [W1]
firmware/glove_firmware/glove_config.h      [W1]
firmware/glove_firmware/glove_protocol.h/.cpp [W1]
firmware/glove_firmware/glove_core.h/.cpp   [W1]
firmware/glove_firmware/glove_ble.h/.cpp    [W1]
firmware/glove_firmware/glove_web.h/.cpp    [W1]
firmware/test/{Arduino.h,Preferences.h,WiFi.h,WebServer.h}  [W2] host mocks (extend as needed)
firmware/test/sim_glove.cpp                 [W2]
firmware/test/run_tests.sh                  [W2]
tools/gen_sounds.py                         [W5]
tools/gen_icon.py                           [W6]
ios/project.yml                             [W6]
ios/SensorGlove/App/SensorGloveApp.swift    [W4]
ios/SensorGlove/App/AppDelegate.swift       [W5]
ios/SensorGlove/Core/*.swift                [W3]
ios/SensorGlove/UI/DesignSystem/*.swift     [W4]  Theme.swift, Components.swift
ios/SensorGlove/UI/Screens/*.swift          [W4]  RootView, DashboardView, CalibrationView, LogView, SettingsView, EmergencyAlarmView
ios/SensorGlove/Notifications/*.swift       [W5]  NotificationManager, NotificationContentFactory, AlarmSoundPlayer
ios/SensorGlove/Resources/Sounds/glove_message.wav    [W5] generated, committed
ios/SensorGlove/Resources/Sounds/glove_emergency.wav  [W5] generated, committed
ios/SensorGlove/Resources/Assets.xcassets/  [W6]  AppIcon (single 1024 png), AccentColor
ios/SensorGloveTests/Core/*.swift           [W3]
ios/SensorGloveTests/Notifications/*.swift  [W5]
Generated, gitignored: ios/SensorGlove.xcodeproj, ios/SensorGlove/Info.plist, build/, firmware/test/sim, firmware/test/generated_vectors.h, firmware/test/d2.json
```

## 3. Tools and libraries (pinned)
| Tool | Version | Why |
|---|---|---|
| arduino-esp32 core | **4.0.0** | Matches the user's local IDE; its new stack-agnostic `BLE.h` API is what we code against (the 3.x `BLEDevice` API is gone in 4.0). |
| BLE stack | Bluedroid (selected by the core for classic ESP32) | No choice needed; API is stack-agnostic. |
| FQBN (CI + user) | `esp32:esp32:esp32:PartitionScheme=huge_app` ("ESP32 Dev Module", "Huge APP (3MB No OTA/1MB SPIFFS)") | The NodeMCU-32S board entry has a fixed 1.25 MB app partition and no partition menu; every BLE example in core 4.0.0 is CI-built with huge_app. The same ESP-WROOM-32 module works with ESP32 Dev Module. **Superseded by D27**: the BLE-only build fits NodeMCU-32S (87 %), so that is the user's and CI's board for Wi-Fi 0; the FQBN in this row is for Wi-Fi 1. |
| arduino-cli | 1.6.1 via `arduino/setup-arduino-cli@v2` | Official action; node24. |
| ESP32 package index | `https://espressif.github.io/arduino-esp32/package_esp32_index.json` | Reachable from GitHub runners (blocked only in this workspace). |
| GitHub runners | `macos-26` (arm64, Xcode 26.6 default) and `ubuntu-24.04` | Current images; macos-26 includes iPhone 17 simulators (iOS 26.x). |
| Xcode | 26.6 (`sudo xcode-select -s /Applications/Xcode_26.6.app`) | Default on macos-26. |
| XcodeGen | 2.49.1 from `https://github.com/yonaskolb/XcodeGen/releases/download/2.49.1/xcodegen.zip` | Reproducible project generation without a Mac; pinned zip (not Homebrew) for determinism. |
| Swift | Swift 5 language mode (`SWIFT_VERSION: 5.0`, `SWIFT_STRICT_CONCURRENCY: minimal`) | Avoid Swift 6 strict-concurrency errors we cannot iterate on locally. |
| iOS target | 16.0 | Unknown phone; SwiftUI NavigationStack/TabView/fullScreenCover all available. |
| Persistence | Codable JSON file (log) + UserDefaults (settings) | Simplest robust option on iOS 16 (SwiftData needs 17). |
| Actions | `actions/checkout@v7`, `actions/upload-artifact@v7`, `actions/cache@v6` | Current majors (verified tags). |
| Sounds | Python 3 stdlib `wave` → 16-bit 44.1 kHz mono PCM `.wav` | iOS accepts linear PCM in wav for notification sounds (< 30 s); no downloads. |

## 4. Key runtime behaviours
- **Firmware loop**: `gloveLoop()` (unchanged timing: 20 ms sampling, 100 ms CSV), `bleLoop()` (commands, 100 ms STATE, ≤1 EVENT per 20 ms). BLE callbacks never touch core state (FreeRTOS queue hand-off).
- **Wi-Fi fallback**: off by default (`GLOVE_ENABLE_WIFI 0`). Setting it to 1 runs BLE and the old web page together (radio coexistence); CI compiles both variants so flipping it is known-good.
- **iOS reconnect**: remember peripheral UUID; pending `connect()` after every disconnect (no timeout, works in background); state restoration identifier `SensorGloveCentral` (iOS relaunches the app for BLE events only if the system — not the user — terminated it).
- **Emergency**: STATE flag is authoritative; EVENT 4 raises immediately; EVENT 5 or flag clear stops alerts; app-side Acknowledge silences locally at once and sends ACK (or sends it on reconnect), and ignores the STATE flag until the glove reports it clear (INTERFACES §3.4 rule 5 amendment).
- **Isolation**: `AppModel` and `GloveLinkDelegate` are `@MainActor`; CoreBluetooth runs on the main queue and hops in with `MainActor.assumeIsolated`; `NotificationManager` is nonisolated and reaches `AppModel` only via `Task { @MainActor in … }`.
- **Unit tests run without Bluetooth**: AppModel takes `GloveLink`/`GloveNotifying` protocols; `AppModel.start()` is skipped under XCTest.

## 5. Design system (W4 implements in `UI/DesignSystem/`; everyone follows)
Tone: calm, clinical-modern, high legibility for a stressed caregiver. Large type, generous spacing, one accent colour, red reserved for emergencies.

**Colours** (`enum Palette` in `Theme.swift`, dynamic light/dark via `UIColor { traits in … }`; hex light / dark):
| Token | Light | Dark | Use |
|---|---|---|---|
| `brand` | #4F46E5 | #818CF8 | primary buttons, selected tab, progress |
| `success` | #16A34A | #4ADE80 | connected, finger bent, calibrated |
| `warning` | #D97706 | #FBBF24 | weak sensor, reconnecting |
| `danger` | #DC2626 | #F87171 | no signal, errors |
| `emergency` | #B91C1C | #B91C1C | full-screen alarm background |
| `background` | `systemGroupedBackground` | same | screen background |
| `card` | `secondarySystemGroupedBackground` | same | cards |
| `track` | `tertiarySystemFill` | same | bar/ring tracks |
Text uses `.primary` / `.secondary`. AccentColor asset (W6) = brand.

**Typography** (`enum Typo`): `display` = `.system(size: 34, weight: .bold, design: .rounded)`; `title` = `.system(.title2, design: .rounded).weight(.semibold)`; `headline` = `.headline`; `body` = `.body`; `caption` = `.caption`; `metric` = `.system(.callout, design: .rounded).monospacedDigit()`. Emergency screen: 44 pt heavy rounded.

**Spacing / shape** (`enum Space`): xs 4, s 8, m 12, l 16, xl 24, xxl 32. Card corner radius 20 (continuous), button radius 14, pills `Capsule`. Card padding 16. Shadow: light mode only, `black.opacity(0.06)`, radius 8, y 2.

**Components** (`Components.swift`):
- `Card { content }` — padded rounded card.
- `StatusPill(text:, color:, systemImage:)` — capsule, colour at 15 % opacity background, colour foreground.
- `FingerBar(name:, score:, bent:, weak:, noSignal:, ohms:)` — label row + 14 pt bar (track + fill clamped 0…1; fill `brand`, `success` when bent); badge "Weak" (warning) / "No signal" (danger); value "7.21 kΩ" (`metric`).
- `HoldRing(progress:, tint:, marker: Double?)` — 120 pt circular progress with optional tick (0.375 for "both").
- `PrimaryButtonStyle` (filled brand, white, height 52, full width), `SecondaryButtonStyle` (brand at 12 % fill, brand text).
- `SectionHeader(title:)`.
- Event icon mapping (SF Symbols available on iOS 16): water `drop.fill`, washroom `toilet.fill`, pain `bandage.fill`, emergency `exclamationmark.triangle.fill`, acknowledged `checkmark.seal.fill`, system `info.circle.fill`, unknown `questionmark.circle.fill`.

**Screens**:
- **Live**: large title "Glove"; `StatusPill` for link state; status card (current gesture name + icon, `HoldRing`, hint "Not calibrated — tap Calibrate" if `!isCalibrated`, "Both fingers: release for Pain, keep holding for Emergency" while gesture == both); fingers card (2 `FingerBar`); last message card (text + relative time); buttons **Calibrate** (primary) and **Re-zero** (secondary), disabled unless `.ready`. Banner when Bluetooth is off or unauthorized.
- **Calibration sheet**: three steps (1 Open hand, 2 Get ready — make a fist, 3 Hold the fist; re-zero shows only step 1), current step highlighted from `glove.calState`, progress ring from `calFraction`, big instruction text; Start sends the command; done when `calState == .idle` after having been non-idle → "Calibrated" with weak warnings if any; Close button.
- **Messages**: `List` grouped by day (Today / Yesterday / date), row = icon + text + time (`HH:mm:ss`), emergency rows in `danger` bold, "received late" caption for replayed entries; empty state text.
- **Settings**: Notifications (Message alerts toggle, Disconnect alert toggle, Emergency repeat 30 s / 60 s picker); Test (Test message notification, Test emergency alert — explain "lock the phone within 3 s"); Glove (status, firmware info, Calibrate, Re-zero, Forget glove); Data (Clear message log with confirmation); About (version; limitations: silent switch, 7-day re-signing, keep the app in memory).
- **Emergency alarm** (root overlay, D22): `emergency` background, white `exclamationmark.triangle.fill` pulsing, "EMERGENCY", "The wearer needs help now", time since, huge white "Acknowledge" button (red text), note "Acknowledging also clears the alarm on the glove."
