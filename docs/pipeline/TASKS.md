# TASKS (planner, 2026-12-24)

Rules for every worker:
- Read PROJECT.md, then INTERFACES.md (the contract), ARCHITECTURE.md (layout + design system), then your row below.
- Write **only** inside your owned paths. Everything else is read-only, including `docs/pipeline/**` and `protocol/test_vectors.json`.
- Never run `git push`, `git pull` or any git network command. Do not commit unless the orchestrator says so.
- If the contract is impossible or ambiguous, stop and report. Do not improvise a different interface.
- Finish by reporting:
  - the files you changed;
  - each acceptance criterion with how you checked it (command + result), or "CI-only";
  - known risks.

| id | title | depends on | owned files/folders (disjoint) | status | rework |
|---|---|---|---|---|---|
| W1 | Firmware: split logic from transport + BLE GATT server | — | `firmware/glove_firmware/**` | round 1 reviewed: REWORK (REVIEW_LOG.md) | 1 |
| W2 | Firmware host harness + C++ vector generator | W1 (code must exist to build/run; wave 2) | `firmware/test/**`, `protocol/gen_cpp_vectors.py` | round 1 reviewed: REWORK (REVIEW_LOG.md) | 1 |
| W3 | iOS core: protocol, models, BLE manager, EventProcessor, stores, AppModel + tests | — | `ios/SensorGlove/Core/**`, `ios/SensorGloveTests/Core/**` | round 1 reviewed: REWORK (REVIEW_LOG.md) | 1 |
| W4 | iOS UI: design system, screens, app entry | — (codes against INTERFACES §3.4) | `ios/SensorGlove/UI/**`, `ios/SensorGlove/App/SensorGloveApp.swift`, `ios/SensorGloveTests/UI/**` | round 1 reviewed: REWORK (REVIEW_LOG.md) | 1 |
| W5 | iOS notifications, alarm sound, AppDelegate, sound generation | — (codes against INTERFACES §3.3/3.5) | `ios/SensorGlove/Notifications/**`, `ios/SensorGlove/App/AppDelegate.swift`, `ios/SensorGlove/Resources/Sounds/**`, `ios/SensorGloveTests/Notifications/**`, `tools/gen_sounds.py` | round 1 reviewed: REWORK (REVIEW_LOG.md) | 1 |
| W6 | Build: XcodeGen project, CI workflows, assets/icon, docs | — | `ios/project.yml`, `ios/SensorGlove/Resources/Assets.xcassets/**`, `tools/gen_icon.py`, `.github/workflows/**`, `docs/INSTALL.md`, `docs/FIRMWARE.md`, `README.md`, `.gitignore` | round 1 reviewed: REWORK (REVIEW_LOG.md) | 1 |

---

## W1 — Firmware: split logic from transport + BLE GATT server
Owned: `firmware/glove_firmware/**` (create `glove_config.h`, `glove_protocol.h/.cpp`, `glove_core.h/.cpp`, `glove_ble.h/.cpp`, `glove_web.h/.cpp`; rewrite `glove_firmware.ino`).
Context: the original is `glove_firmware.ino` at commit e291390 (`git show e291390:firmware/glove_firmware/glove_firmware.ino`). Target core **arduino-esp32 4.0.0**, using the `#include <BLE.h>` API (INTERFACES §2.3). The 3.x `BLEDevice` API does not exist in 4.0.

Acceptance criteria:
1. Files and APIs exactly as in INTERFACES §2.1–2.5. `glove_firmware.ino` is ≤ 60 lines. `glove_core.*` and `glove_protocol.*` contain no BLE/WiFi/WebServer includes.
2. Logic preservation (INTERFACES §2.2 rule 1): only the allowed edits to the listed function bodies. All constants keep the same values. `git diff e291390 -- …` is reviewable: the moved bodies are textually identical apart from the allowed edits.
3. `glove_protocol.cpp` implements §1.3–1.5 bit-exactly. `lroundf` is used, with clamps as specified. NaN resistance → 0xFFFF; NaN score → 0.
4. `gloveCommand` executes opcodes 1–4 per §1.5, returns false and changes nothing for every invalid vector, and replays per §2.2 rule 2.
5. `glove_ble.cpp`:
   - BLE callbacks only enqueue or set flags;
   - commands are executed in `bleLoop`;
   - STATE is set every 100 ms and notified when subscribed;
   - EVENT FIFO with capacity 32, at most 1 notify per 20 ms, live events queued only when subscribed;
   - INFO string per §1.6;
   - advertising per §1.1;
   - `advertiseOnDisconnect(true)`.
6. `glove_web.cpp`: whole body under `#if GLOVE_ENABLE_WIFI`; page and `/data` JSON byte-identical in format to the original.
7. Local self-check passes (mocks are W2's; read-only for you):
   `cd firmware/glove_firmware && for f in glove_protocol.cpp glove_core.cpp glove_web.cpp; do g++ -std=gnu++17 -fsyntax-only -I../test -DGLOVE_ENABLE_WIFI=1 $f || exit 1; done`.
   If a mock lacks something you legitimately need (e.g. `isnan` overloads), report it to the orchestrator for W2 instead of editing the mocks.
8. CI-only: `arduino-cli compile --fqbn esp32:esp32:esp32:PartitionScheme=huge_app` with core 4.0.0 succeeds for `GLOVE_ENABLE_WIFI` 0 and 1 (firmware.yml).
9. Serial banner per §2.2 rule 3. CSV format unchanged.

## W2 — Firmware host harness + C++ vector generator
Owned: `firmware/test/**` (keep/extend mocks; rewrite `sim_glove.cpp`; add `run_tests.sh`; delete tracked `d2.json`), `protocol/gen_cpp_vectors.py`.

Acceptance criteria:
1. `protocol/gen_cpp_vectors.py` reads `protocol/test_vectors.json` (path relative to the script) and writes C++ arrays to stdout, covering state (input fields + expected bytes), event, command and invalid commands. Python stdlib only.
2. `bash firmware/test/run_tests.sh` works from any cwd. It regenerates `generated_vectors.h`, builds with `g++ -std=gnu++17 -Wall -I. -DGLOVE_ENABLE_WIFI=1`, runs, and exits non-zero on any failure. Last line: `HARNESS: <n> passed, 0 failed`.
3. The harness includes only `glove_protocol.cpp`, `glove_core.cpp` and `glove_web.cpp` (INTERFACES §2.6). It does not need `glove_ble.cpp` or the `.ino`. It provides its own `setup()`-equivalent (`Serial.begin`, `gloveBegin(0x1234)`) and a tick loop (`gloveLoop()`, plus `webLoop()` as a no-op mock).
4. Tests (each prints PASS/FAIL):
   - T1 `vectors_state`: `encodeState` of every state `input` matches the hex.
   - T2 `vectors_event`: `encodeEvent` matches.
   - T3 `vectors_command`: `decodeCommand` matches op/afterSeq; every invalid command is rejected.
   - T4 `gestures_serial`: the original scenario (serial `c`, open/fist, water, washroom, pain, no-fire cases, emergency only, serial `a`). Events reach the sink in order with codes 1, 2, 3, 4, 5, seq 1..5, replay=false.
   - T5 `commands_ble`: the same via `gloveCommand({0x01})`, gestures, then `{0x03}` clears the emergency (sink gets code 5). Then `{0x02}`: `calState` becomes 1, returns to 0 after 3.5 s ±1 tick, and `calFistDone` stays true.
   - T6 `calibration_timing`: after `{0x01}`, `calState` goes 1→2 at 3500 ms, 2→3 at 6000 ms and 3→0 at 9500 ms (±40 ms, measured from the time `gloveCommand` was called; sampling is every 20 ms and the harness ticks every 5 ms). `gloveSnapshot().calPct` rises monotonically within each phase and reaches ≥ 95 just before each transition.
   - T7 `replay`: after 25 messages (loop of index gestures), `{0x04, afterSeq=0}` delivers exactly seq 6..25 with replay=true in ascending order, and `{0x04, afterSeq=23}` delivers 24, 25.
   - T8 `invalid_commands_ignored`: each invalid vector leaves `calState`, `emergencyActive` and `logCount` unchanged.
   - T9 `snapshot_fields`: during an index hold, the snapshot has gesture 1, holdFrac in (0,1], bent[1] true, lastSeq == logCount, bootId 0x1234.
   - T10 `web_data_json`: `handleData()` output still contains the keys `cal, cs, useref, r, pct, score, bent, weak, g, hold, emg, log`, and log entries have the original texts.
5. `.gitignore` additions needed (`firmware/test/generated_vectors.h`, `firmware/test/sim`, `firmware/test/d2.json`) are reported to W6/orchestrator, not edited by W2.
6. If W1 is not finished yet, W2 may write against INTERFACES §2. Final acceptance is a green run against W1's files.

## W3 — iOS core
Owned: `ios/SensorGlove/Core/**`, `ios/SensorGloveTests/Core/**`. Files per INTERFACES §3.1.

Acceptance criteria:
1. All types and signatures in INTERFACES §3.2–3.4 exist with exactly those names. `Services.swift` defines `GloveLink`, `GloveLinkDelegate` and `GloveNotifying`.
2. `GloveProtocol` decodes/encodes per §1.3–1.5 with the strictness rules (exact lengths, version 1, enum ranges). Unknown event codes decode with `kind == nil`.
3. `GloveBLEManager` implements §3.3:
   - restore identifier, saved peripheral id, retrieve/scan order;
   - immediate reconnect on disconnect;
   - `.ready` after the EVENT subscription is confirmed;
   - write with response;
   - `setLiveUpdates` toggles only STATE.
4. `EventProcessor` is a pure value type implementing rule 1. `AppModel` implements rules 2–7. `MessageLogStore` and `SettingsStore` per §3.4.
5. `AppModel.shared` is constructed as specified, using `NotificationManager.shared` (W5) and `GloveBLEManager()`. `start()` does nothing when `XCTestConfigurationFilePath` is set.
6. Tests in `ios/SensorGloveTests/Core/` cover every bullet of PLAN §3.2 for ProtocolVectorTests, EventProcessorTests, AppModelTests and MessageLogStoreTests:
   - `MockLink` and `MockNotifier` live in the test folder;
   - vectors are loaded from the bundled `test_vectors.json` (hex strings parsed in the test);
   - `@MainActor` test classes where AppModel is used.
7. `bash docs/pipeline/swift_static_check.sh ios/SensorGlove/Core ios/SensorGloveTests/Core` prints `clean`. Only iOS 16 APIs, Swift 5 mode, isolation rules of INTERFACES §3/§3.3 (`@MainActor` `GloveLinkDelegate`, `MainActor.assumeIsolated` hops in `GloveBLEManager`). No third-party packages.
8. CI-only: everything compiles and all W3 tests pass in `ios.yml`.

## W4 — iOS UI
Owned: `ios/SensorGlove/UI/**`, `ios/SensorGlove/App/SensorGloveApp.swift`.

Acceptance criteria:
1. `SensorGloveApp.swift` exactly as INTERFACES §3.6 (W4 part).
2. `UI/DesignSystem/Theme.swift` (Palette, Typo, Space) and `UI/DesignSystem/Components.swift` (Card, StatusPill, FingerBar, HoldRing, PrimaryButtonStyle, SecondaryButtonStyle, SectionHeader, event icon mapping) implement ARCHITECTURE §5. Colours adapt to light and dark mode.
3. Screens in `UI/Screens/`: `RootView`, `DashboardView`, `CalibrationView`, `LogView`, `SettingsView`, `EmergencyAlarmView`, with the behaviour in ARCHITECTURE §5 and INTERFACES §3.7:
   - the alarm is a `fullScreenCover` bound to `model.emergencyActive`;
   - calibration mirrors `glove.calState`/`calFraction`;
   - Calibrate and Re-zero are disabled unless `.ready`.
4. The UI uses only the AppModel/SettingsStore/MessageLogStore members listed in INTERFACES §3.4, plus `NotificationManager.shared.postTest(emergency:)`. It adds no new public API to other owners' types. If something is missing, report it; do not extend Core.
5. Accessibility: every icon-only control has an `accessibilityLabel`. Finger bars expose a value ("Thumb 62 percent, bent"). Dynamic Type is not broken (no fixed heights on text containers).
6. `bash docs/pipeline/swift_static_check.sh ios/SensorGlove/UI ios/SensorGlove/App/SensorGloveApp.swift` prints `clean`. Single-parameter `onChange(of:perform:)` only. Nested stores observed per INTERFACES §3.7 pinned patterns.
7. CI-only: compiles in `ios.yml`.

## W5 — iOS notifications, alarm sound, AppDelegate, sounds
Owned: `ios/SensorGlove/Notifications/**`, `ios/SensorGlove/App/AppDelegate.swift`, `ios/SensorGlove/Resources/Sounds/**`, `ios/SensorGloveTests/Notifications/**`, `tools/gen_sounds.py`.

Acceptance criteria:
1. `tools/gen_sounds.py` (Python stdlib only, deterministic, no randomness) writes `ios/SensorGlove/Resources/Sounds/glove_message.wav` and `glove_emergency.wav`:
   - format: 44100 Hz, 16-bit, mono PCM;
   - message: a pleasant two-tone chime of about 1.2 s with soft attack/decay;
   - emergency: 10.0 s of urgent alternating two-tone (e.g. 960/720 Hz, 0.25 s each, with harmonics) at peak ≥ −1 dBFS, no clipping;
   - both must be < 30 s.
   `--check` regenerates in memory and exits non-zero if the committed files differ or violate these limits. Both files are committed.
2. `NotificationManager`, `NotificationContentFactory` and `AlarmSoundPlayer` implement INTERFACES §3.5 exactly (ids, categories, action, sounds, interruption levels, thread ids, 20 emergency requests, `willPresent`/`didReceive` behaviour). `NotificationManager` conforms to `GloveNotifying`. `postTest` fires after 3 s.
3. `AppDelegate.swift` exactly as INTERFACES §3.6 (W5 part).
4. No entitlements are used or required. The `.timeSensitive` level is set in code only.
5. `ios/SensorGloveTests/Notifications/NotificationContentTests.swift` covers PLAN §3.2 (NotificationContentTests), including the sound files being present in the app bundle.
6. `bash docs/pipeline/swift_static_check.sh ios/SensorGlove/Notifications ios/SensorGlove/App/AppDelegate.swift ios/SensorGloveTests/Notifications` prints `clean`. `python3 tools/gen_sounds.py --check` exits 0.
7. CI-only: compiles and tests pass in `ios.yml`.

## W6 — Build: XcodeGen project, CI workflows, assets, docs
Owned: `ios/project.yml`, `ios/SensorGlove/Resources/Assets.xcassets/**`, `tools/gen_icon.py`, `.github/workflows/**`, `docs/INSTALL.md`, `docs/FIRMWARE.md`, `README.md`, `.gitignore`.

Acceptance criteria:
1. `ios/project.yml` (XcodeGen 2.49.1 syntax):
   - project `SensorGlove`; iOS 16.0; `SWIFT_VERSION 5.0`; `SWIFT_STRICT_CONCURRENCY minimal`; `MARKETING_VERSION 1.0.0`;
   - app target `SensorGlove` with sources `SensorGlove` and `info.path: SensorGlove/Info.plist`. Properties: exactly the table in INTERFACES §4.1 (incl. `CFBundleShortVersionString $(MARKETING_VERSION)` and `CFBundleVersion $(CURRENT_PROJECT_VERSION)`, which XcodeGen otherwise hard-codes to 1.0/1);
   - target settings: `PRODUCT_BUNDLE_IDENTIFIER io.github.sagar26s.sensorglove`, `TARGETED_DEVICE_FAMILY 1`, AppIcon/AccentColor asset names;
   - test target `SensorGloveTests` (`bundle.unit-test`, depends on the app, `GENERATE_INFOPLIST_FILE YES`) with `../protocol/test_vectors.json` as a resource;
   - scheme `SensorGlove` that tests `SensorGloveTests`;
   - no entitlements, no packages.
2. `.github/workflows/ios.yml` per PLAN §3.3:
   - runs on `macos-26`; `timeout-minutes: 30`;
   - triggers: push to `main` (paths `ios/**`, `protocol/**`, `tools/gen_sounds.py`, `.github/workflows/ios.yml`) and `workflow_dispatch`; `concurrency` group with `cancel-in-progress: true`;
   - setup: select `Xcode_26.6.app`; pinned XcodeGen zip into `$RUNNER_TEMP` on PATH; `python3 tools/gen_sounds.py --check`; `xcodegen generate --spec ios/project.yml`;
   - test: `set -o pipefail; xcodebuild test -project ios/SensorGlove.xcodeproj -scheme SensorGlove -destination 'platform=iOS Simulator,name=iPhone 17' CODE_SIGNING_ALLOWED=NO`;
   - build: Release for `generic/platform=iOS` with `CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY=""`, `-derivedDataPath build/device`, `CURRENT_PROJECT_VERSION=${{ github.run_number }}`. Build and package run with `if: ${{ !cancelled() }}`, so an IPA is produced even if tests fail; the job still fails;
   - package: `Payload/SensorGlove.app` → `zip -qry SensorGlove.ipa Payload`; assert that `Payload/SensorGlove.app/Info.plist` contains `bluetooth-central` (`plutil -extract UIBackgroundModes json`);
   - upload: `actions/upload-artifact@v7` with name `SensorGlove-ipa` and retention 14.
3. `.github/workflows/firmware.yml` per PLAN §3.3:
   - runs on `ubuntu-24.04`; push paths `firmware/**`, `protocol/**`, `.github/workflows/firmware.yml`, plus `workflow_dispatch`;
   - job `host-tests`: `bash firmware/test/run_tests.sh`;
   - job `compile`: matrix `wifi: [0, 1]`; `arduino/setup-arduino-cli@v2` with `version: 1.6.1`; `actions/cache@v6` on `~/.arduino15/staging` and `~/.arduino15/packages` keyed `esp32-4.0.0`; `core update-index` + `core install esp32:esp32@4.0.0` with `--additional-urls https://espressif.github.io/arduino-esp32/package_esp32_index.json`; `arduino-cli compile --fqbn esp32:esp32:esp32:PartitionScheme=huge_app --build-property "compiler.cpp.extra_flags=-DGLOVE_ENABLE_WIFI=${{ matrix.wifi }}" --output-dir build/wifi${{ matrix.wifi }} --warnings default firmware/glove_firmware`; upload `glove-firmware-bin-wifi${{ matrix.wifi }}`;
   - job `nodemcu-size` (`continue-on-error: true`): compiles `esp32:esp32:nodemcu-32s` with Wi-Fi off and only reports the size.
4. `tools/gen_icon.py` (stdlib zlib/struct PNG writer, deterministic) writes a 1024×1024 opaque RGB `AppIcon.appiconset/icon-1024.png`: brand-indigo rounded-gradient background with a simple white glove/hand glyph or the letters "SG". `Contents.json` is the single-size universal iOS format. It also writes `AccentColor.colorset` (brand #4F46E5 light / #818CF8 dark). `--check` verifies the PNG matches regeneration.
5. `.gitignore` adds `ios/SensorGlove.xcodeproj/`, `ios/SensorGlove/Info.plist`, `build/`, `firmware/test/generated_vectors.h`, `firmware/test/sim`, `firmware/test/d2.json`, `__pycache__/`, `*.ipa`, `DerivedData/`.
6. `docs/INSTALL.md` (Windows, lean, verified against official pages; cite URLs):
   - download the `SensorGlove-ipa` artifact from the Actions run page (signed in to GitHub) and unzip it;
   - install iTunes and iCloud **from apple.com (not the Microsoft Store)** as Sideloadly requires; install Sideloadly from sideloadly.io;
   - connect the iPhone by USB and trust the computer; sideload with the Apple ID;
   - on the iPhone, enable Developer Mode (Settings → Privacy & Security → Developer Mode, restart) and trust the developer profile (Settings → General → VPN & Device Management);
   - first launch: allow Bluetooth and notifications; Settings → Notifications → SensorGlove: Allow, Sounds on, Time Sensitive on if shown;
   - re-sign every 7 days (free Apple ID: max 3 sideloaded apps, app expires after 7 days; data is kept when re-installed over the existing app with the same bundle id);
   - known limitations (PROJECT DoD 5) and troubleshooting (app not finding the glove → Bluetooth on, glove powered, Serial line shows advertising; do not force-quit the app).
7. `docs/FIRMWARE.md`:
   - Arduino IDE 2.3.8 with esp32 core 4.0.0;
   - Board **ESP32 Dev Module**, Partition Scheme **Huge APP (3MB No OTA/1MB SPIFFS)**, upload speed 921600 (drop to 115200 if it fails), Flash Mode DIO if upload/boot fails;
   - open `firmware/glove_firmware/glove_firmware.ino` (all tabs come along); upload;
   - Serial Monitor 115200: expect `# BLE: advertising as SensorGlove`;
   - recalibrate after the first flash; optional Wi-Fi fallback via `#define GLOVE_ENABLE_WIFI 1` in `glove_config.h`.
8. `README.md`: what this is, repo layout, links to INSTALL/FIRMWARE, CI badges for both workflows.
9. Local: the YAML parse check (PLAN §3.1) passes for both workflows and `project.yml`, and `python3 tools/gen_icon.py --check` exits 0. CI-only: both workflows run green once the other tasks are in.

## Agent ids (conductor, for SendMessage resume)
| Task | Agent id | Wave |
|---|---|---|
| W1 | aa7e94d022ddf8d90 | 1 |
| W3 | aa5314e3d355d61dd | 1 |
| W4 | a7365927d3e3d732b | 1 |
| W5 | a9acb5f5611c38694 | 1 |
| W6 | abb0d5f44b08e8c52 | 1 |
| W2 | a3e6fee41251951fc | 2 |
