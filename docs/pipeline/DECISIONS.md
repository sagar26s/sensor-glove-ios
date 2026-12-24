# DECISIONS

Each entry gives the decision, the reason, and the rejected alternatives. Facts marked (verified) were checked against primary sources on 2026-12-24.

## 2026-12-24 — D1: Target arduino-esp32 core 4.0.0 and its new `BLE.h` API
- **Decision**: firmware uses `#include <BLE.h>`, `BLE.begin()`, value-type handles, lambda callbacks and `BLEProperty`/`BLEPermission`. CI installs `esp32:esp32@4.0.0`.
- **Why**: the user's IDE has 4.0.0 (verified: tag `4.0.0` exists and is in the Espressif package index). The BLE library was rewritten in 4.0 (verified: `libraries/BLE/MIGRATION.md`, "v3.x `BLEDevice`-based API → v4.0 `BLE`-based API"), so 3.x code would not compile on the user's machine.
- **Rejected**:
  - pinning core 3.3.x on CI: the user would have to downgrade locally, and two cores means two APIs;
  - the external NimBLE-Arduino library: an extra dependency, and the 4.0 core already abstracts the stack;
  - ArduinoBLE: not tuned for ESP32.

## 2026-12-24 — D2: Board = ESP32 Dev Module with Huge APP partition
- **Decision**: CI and the user build with `esp32:esp32:esp32:PartitionScheme=huge_app`. An informational CI job reports whether `nodemcu-32s` (1.25 MB app) would fit.
- **Why**:
  - the `nodemcu-32s` entry fixes `upload.maximum_size=1310720` and has no partition menu (verified in core 4.0.0 `boards.txt`);
  - every BLE example in core 4.0.0 is CI-built with `PartitionScheme=huge_app` (verified, `examples/*/ci.yml`), a strong sign that a Bluedroid image exceeds 1.25 MB;
  - a sketch-folder `partitions.csv` would not lift the IDE's size check.
- **Rejected**:
  - NodeMCU-32S with a custom `partitions.csv`: the IDE still reports "sketch too big";
  - dropping BLE features to fit.

## 2026-12-24 — D3: GATT design = one service, four characteristics, compact binary
- **Decision**: STATE (20 B, Read/Notify, 10 Hz), EVENT (14 B, Read/Notify, per message), COMMAND (Write with response, 1/5 B), INFO (ASCII Read). Little-endian. Every payload is ≤ 20 B, so no MTU negotiation is needed.
- **Why**:
  - binary keeps every payload within the default ATT MTU (23);
  - it is trivially decodable on both sides and testable with byte vectors;
  - splitting state and events lets the app unsubscribe STATE in the background while still being woken for each message.
- **Rejected**:
  - JSON over a notify characteristic: needs a larger MTU or fragmentation, and parsing cost in C;
  - Nordic UART-style text stream: needs framing and is ambiguous;
  - indications for events: a slower ACK per packet. The replay mechanism already gives reliability across disconnects, and within a link the ATT layer is reliable.

## 2026-12-24 — D4: Reliability via bootId + seq + REPLAY (ring of 20)
- **Decision**: each event carries `bootId` + `seq`. STATE carries `lastEventSeq`. The app asks `REPLAY(afterSeq)` after reconnecting or on detecting a gap. Replayed events carry their age, and messages older than 10 min are logged without a notification.
- **Why**: messages sent while the phone was out of range are recovered without new firmware storage, because the existing 20-item log ring is reused.
- **Rejected**:
  - no recovery: messages are silently lost on a short disconnect;
  - NVS-persisted queue: flash wear, more firmware change.

## 2026-12-24 — D5: Keep the Wi-Fi web page as a compile-time fallback, default OFF
- **Decision**: `GLOVE_ENABLE_WIFI` (default 0). When set to 1, BLE and the old AP page run together. CI compiles both.
- **Why**:
  - BLE-only is simpler, uses less power, avoids radio coexistence and needs less flash/RAM;
  - keeping the page compilable gives a known-good fallback if the app is not ready.
- **Rejected**:
  - deleting the web page: loses the fallback;
  - both radios on by default: coexistence time-slicing, extra power, and a larger image for no everyday benefit.

## 2026-12-24 — D6: Gesture logic moved verbatim; transport separated
- **Decision**: split into `glove_core` (original logic, minimal allowed edits), `glove_protocol` (pure encoders), `glove_ble`, `glove_web` and a thin `.ino`. BLE callbacks hand commands to `loop()` through a FreeRTOS queue.
- **Why**:
  - the host harness can keep testing the real logic;
  - core 4.0 docs state that Bluedroid GATTS callbacks run on the BTC task (verified, `docs/backend-bluedroid.md`), so mutating core state there would race with `loop()`.
- **Rejected**:
  - executing commands directly in callbacks: data races;
  - rewriting the logic as a class: a risk to proven behaviour.

## 2026-12-24 — D7: iOS 16, SwiftUI, ObservableObject, Swift 5 mode, JSON file log
- **Decision**:
  - deployment target 16.0;
  - `ObservableObject` / `@Published`;
  - `SWIFT_VERSION 5.0` with minimal concurrency checking;
  - log as a Codable JSON file, settings in UserDefaults;
  - CoreBluetooth on the main queue.
- **Why**: the phone model is unknown. `@Observable` and SwiftData need iOS 17. Swift 6 strict concurrency would cause CI-only errors we cannot iterate on cheaply. Main-queue CoreBluetooth removes threading bugs at our tiny data rate.
- **Rejected**:
  - SwiftData / Core Data: iOS 17, and heavier than needed;
  - iOS 17 minimum: risks excluding the user's phone;
  - a Swift Package-only app: still needs an Xcode project for an `.app` bundle with Info.plist and background modes.

## 2026-12-24 — D8: Project generation with XcodeGen 2.49.1 on macos-26 / Xcode 26.6
- **Decision**: `ios/project.yml` → `xcodegen generate` on CI from the pinned release zip. The generated `.xcodeproj` and Info.plist are not committed.
- **Why**:
  - nobody can open Xcode;
  - XcodeGen generates Info.plist from `info.properties` and sets `TEST_HOST` automatically (verified in XcodeGen docs);
  - 2.49.1 is the latest tag (verified);
  - macos-26 is the current arm64 image, with Xcode 26.6 as default and iPhone 17 simulators (verified, runner-images README).
- **Rejected**:
  - a hand-written `.pbxproj`: fragile;
  - Tuist: heavier;
  - Homebrew xcodegen: unpinned;
  - macos-15: older Xcode, no benefit.

## 2026-12-24 — D9: Unsigned IPA via xcodebuild build + manual Payload zip
- **Decision**: `xcodebuild build -configuration Release -destination generic/platform=iOS CODE_SIGNING_ALLOWED=NO`, then zip `Payload/SensorGlove.app` as `SensorGlove.ipa`. Sideloadly signs it with the free Apple ID.
- **Why**: `xcodebuild -exportArchive` requires signing. A Payload zip is the format Sideloadly accepts.
- **Rejected**: archive + export (needs a team/profile).

## 2026-12-24 — D10: Notifications — categories, custom WAV sounds, scheduled emergency repeats, no entitlements
- **Decision**:
  - `GLOVE_MESSAGE` uses `glove_message.wav`;
  - `GLOVE_EMERGENCY` uses `glove_emergency.wav` (10 s), with interruption level `.timeSensitive` requested in code but no entitlement;
  - 20 pre-scheduled emergency notifications, every 30 s by default, cancelled on acknowledge or clear;
  - the "Acknowledge" action has the `.foreground` option, so it opens the app, which sends ACK;
  - a full-screen in-app alarm loops the sound with `AVAudioSession.playback`;
  - a disconnect alert is scheduled 30 s after link loss.
- **Why**:
  - free Apple IDs cannot sign Critical Alerts, and the Time Sensitive entitlement is uncertain for free accounts;
  - pre-scheduled repeats fire even if iOS suspends the app;
  - a foreground action guarantees the app is running and connected to send the ACK, and requires unlocking, which confirms the caregiver saw it;
  - generated WAVs avoid downloads, and linear PCM WAV under 30 s is an accepted notification sound format.
- **Rejected**:
  - Critical Alerts: not signable;
  - a background action that writes BLE without opening the app: works only if connected and the app is alive, which is harder to guarantee;
  - background audio mode to loop the alarm while locked: an unusual entitlement-free hack, battery-heavy, and fragile;
  - `.caf` generation (`afconvert` is only on macOS).

## 2026-12-24 — D11: Shared normative test vectors written by the planner
- **Decision**: `protocol/test_vectors.json` (plus the reference generator `protocol/make_vectors.py`) is part of the contract and read-only for workers. The C++ harness consumes it through a generated header; Swift tests bundle it as a resource. Vectors avoid .5 rounding ties so float32 (C++) and float64 (Python) agree.
- **Why**: proves the app and firmware agree byte-for-byte without real hardware.
- **Rejected**:
  - each side writing its own vectors: could agree with itself and disagree with the other;
  - a committed generated C++ header: can drift.

## 2026-12-24 — D12: CI economy and push discipline
- **Decision**: path-filtered workflows, `cancel-in-progress`, test + build in one macOS job, only the conductor/validator push at checkpoints, and a 6-iOS-run budget before reporting back.
- **Superseded in part (2026-12-24, D19)**: the 6-run cap is lifted because the repo is now public.
- **Why**: a private repo on the Free plan gets 2,000 included minutes with a 10× macOS multiplier, about 200 macOS minutes a month (verified, GitHub billing docs and third-party summaries).
- **Rejected**: CI on every worker change.

## 2026-12-24 — D13: No BLE pairing/encryption in v1
- **Decision**: open GATT permissions.
- **Why**: bonding with an ESP32 that has no display adds failure modes (stale bonds after reflash, iOS "Forget device" steps) that we cannot test before the deadline. The data is not sensitive, and the range is short.
- **Rejected**: Just Works bonding with encrypted permissions. Candidate for v2.

## 2026-12-24 — Orchestrator review (Phase 2): changes to the plan

### D14: `GloveLinkDelegate` is `@MainActor`; BLE callbacks hop with `MainActor.assumeIsolated`
- **Decision**: INTERFACES §3.3 now declares `@MainActor protocol GloveLinkDelegate`. `GloveBLEManager` stays nonisolated, uses `queue: nil`, and wraps every delegate call in `MainActor.assumeIsolated { }`. `GloveBLEManager.init()` and `NotificationManager.init` have no side effects; live updates default to enabled.
- **Why**: a `@MainActor` `AppModel` conforming to a nonisolated protocol is a diagnostic whose severity in Swift 5 mode on the Xcode 26 compiler we cannot test here. Matching isolation removes the question. `assumeIsolated` is `@available(SwiftStdlib 5.1) @_alwaysEmitIntoClient` (verified, swiftlang/swift `stdlib/public/Concurrency/MainActor.swift`), so it works on iOS 16. It is synchronous, so STATE/EVENT order is kept (a `Task {}` hop could reorder them).
- **Rejected**: `Task { @MainActor in }` hops for BLE data (ordering, and tests would need to await); making `GloveBLEManager` `@MainActor` (the same conformance question, moved to the CoreBluetooth delegates).

### D15: `startEmergencyAlerts(_:repeatSeconds:)`, plus `AppModel.clearError()`
- **Decision**: the repeat interval is passed by AppModel instead of being read by NotificationManager. `clearError()` was added so the UI can dismiss `lastError`.
- **Why**: NotificationManager is nonisolated and cannot synchronously read the `@MainActor` model's settings. Without `clearError()`, the UI could not reset an error once shown.

### D16: Suppress the STATE emergency flag after a local acknowledge until the glove reports it clear
- **Decision**: amendment to INTERFACES §3.4 rule 5 (`suppressStateEmergency`). Also pinned: an alarm raised by STATE gets a synthesized entry that is not logged.
- **Why**: the original rule re-raised the alarm from the next 100 ms STATE frame that was already in flight when the ACK was sent, so the alarm would reappear right after Acknowledge.

### D17: Pinned notification details (test notifications, `willPresent`, `didReceive`, sound assertions)
- **Decision**: test notifications have ids `glove.test.msg` / `glove.test.emg`. The test emergency uses category `GLOVE_STATUS`. `willPresent` suppresses sound only for the prefix `glove.emg.`. `didReceive` uses `Task { @MainActor in … }`. Tests do not compare `UNNotificationSound` instances (no public name); the factory exposes the file-name constants.
- **Why**: without these, the foreground test emergency would be silent, a synchronous call to AppModel from the nonisolated delegate would not compile, and the sound-equality test would rest on undocumented `isEqual`.

### D18: Info.plist keys and project settings pinned (INTERFACES §4.1); firmware header placement pinned (INTERFACES §2.2)
- **Decision**: `CFBundleShortVersionString`/`CFBundleVersion` map to build settings, and a scene manifest is added. Default actor isolation must not be set. Sources are groups, not folder references. On the firmware side: string constants are `#define`s, the `Gest`/`CalState` enums and the needed `extern`s live in `glove_core.h`, and `glove_web.h` includes its libraries inside `#if`.
- **Why**: XcodeGen hard-codes the versions to 1.0/1 otherwise (verified, `InfoPlistGenerator`). The CI build number would be lost. Folder references would put the WAVs in a subfolder that notifications cannot find. In the header, a `const char*` global would be multiply defined across the Arduino translation units.

### D19: CI budget lifted — repo is public
- **Decision**: the user made `sagar26s/sensor-glove-ios` public, so standard runners are free. There is no hard cap on runs. Fixes are still batched (~10–15 min per iOS run). Stop and report after 6 consecutive failing iOS runs.
- **Why**: the conductor relayed the user's decision on 2026-12-24.

### D20: Shared `swift_static_check.sh`; W2 in wave 2; T6 tolerance ±40 ms
- **Decision**: one grep script with the extended banned-API list replaces the inline grep. W2 runs after W1, because its acceptance needs W1's code to compile. The calibration-timing tolerance is widened to ±40 ms.
- **Why**: one list instead of three drifting copies. W2 cannot build or run anything without W1's `.cpp` files. With a 20 ms sampling period and 5 ms harness ticks, the first transition may lag by up to ~25 ms, so ±25 would be flaky.

## 2026-12-24 — Reviewer (Phase 4, round 1)

### D21: A stored acknowledge is sent only after the first STATE proves it still targets the same emergency
- **Decision**: amendment to INTERFACES §3.4 rule 5. The app no longer sends a pending ACK on `.ready`. On the first STATE after each `.ready` it sends the ACK only if the glove still reports the emergency flag with the same `bootId` and `lastEventSeq` has not moved past the acknowledge mark. Otherwise it drops the ACK and lets the STATE flag raise the alarm again. The same check re-sends an ACK that was sent just before a disconnect but did not reach the glove (flag still set on reconnect).
- **Why**: raised by W3. With the old rule, an ACK typed while disconnected was written as soon as the link came back. If the wearer had raised a *new* emergency meanwhile, that ACK cleared it on the glove, and the replay then delivered EMERGENCY followed by EMERGENCY_ACK, so the phone never alarmed. Failing toward a second alarm (the caregiver taps Acknowledge again) is safe; failing toward a silent glove is not. A second gap closed by the same rule: an ACK sent while `.ready` whose write was lost in a disconnect left `suppressStateEmergency` set forever, silencing an emergency the glove still reported.
- **Rejected**:
  - a protocol change (`03 + u32 seq`, firmware clears only that emergency): the most precise fix, but it changes the planner-owned vectors, firmware, harness and both test suites the day before the deadline. Candidate for protocol v2;
  - waiting for the full replay to finish before deciding: there is no end-of-replay marker in protocol v1;
  - persisting `pendingAck` across app launches: a stale ACK from an earlier process is exactly the hazard being removed.

### D22: The emergency alarm is a root overlay, not a `fullScreenCover`
- **Decision**: `RootView` draws `EmergencyAlarmView` in a `ZStack` above the tabs. When an emergency starts, any sheet, alert or dialog is dismissed (INTERFACES §3.7). This replaces the earlier proposal of a 0.6 s delay before presenting the cover.
- **Why**: a cover presented while another presentation is closing can be dropped. An overlay is not a presentation, so it is always there and shows as soon as the sheet has closed. It also removes the `sheetVisible` bookkeeping.
- **Rejected**: the fixed delay (a guess at UIKit's animation time, untestable here).

### D23: `gen_sounds.py --check` compares samples with ±1 LSB tolerance
- **Decision**: CI keeps running `python3 tools/gen_sounds.py --check`. The check compares the WAV header/format/frame count exactly and samples within ±1 LSB, in addition to the existing limit checks.
- **Why**: raised by W6. Byte-identity depends on the platform libm (`math.sin`/`exp`) and could break the iOS job on a runner image update for a non-functional reason. The committed files remain the generated ones.
- **Rejected**: dropping the check to existence/format only (would not catch an un-regenerated edit to the generator); comparing on Linux only (the iOS job is the only CI job that touches the sounds).

### D24: Emergency alerts repeat until acknowledged, and the alarm survives an app relaunch
- **Decision**: a repeating 60 s notification is added to the one-shot series (INTERFACES §3.5), and the active emergency is saved in SettingsStore and restored at launch (§3.4 rule 9).
- **Why**: PROJECT asks for alerts "repeated until acknowledged", but D10 stopped after 20 (about 10 minutes at 30 s). Apple requires 60 s or more for a repeating trigger (verified, UserNotifications docs). Unbounded repeats need the saved alarm: after iOS ends the app, the user must still find the alarm and its Acknowledge button on opening it.
- **Rejected**: 60 one-shot notifications (still ends, and iOS keeps at most 64 pending).

### D25: New, old and finished emergencies are told apart by `seq`
- **Decision**: INTERFACES §3.4 rule 8.
- **Why**: four cases were wrong. (1) A second emergency while the first was unacknowledged gave no new alert. (2) A replayed ACK of an older emergency stopped the alarm for a newer one; in the background nothing raised it again if that emergency was over 10 minutes old. (3) After a reconnect, an emergency already acknowledged on the glove set off a short false alarm. (4) A glove reboot during an emergency silently cancelled the phone alarm.

### D26: Firmware logs an acknowledge when calibration ends an emergency, and retries a failed EVENT notification
- **Decision**: `startCal()` calls `acknowledge()` if an emergency is active; `bleLoop()` keeps an event queued until its notification was accepted.
- **Why**: with STATE unsubscribed in the background, the phone kept alarming after a BOOT long press. The broadcast `notify()` in core 4.0.0 hides send failures, so a congested link could lose an EMERGENCY. Protocol v1 is unchanged. The only visible difference from the old firmware is one extra "Emergency acknowledged" log line.

### D27: The user flashes the NodeMCU-32S board entry (replaces the user-facing part of D2)
- **Decision**: BLE-only firmware is built and documented for **NodeMCU-32S** with default settings. ESP32 Dev Module + Huge APP is needed only for the optional Wi-Fi build.
- **Why**: CI measured the BLE-only image at 1,144,885 bytes, 87 % of 1,310,720. No board or partition change is needed. The NVS partition is at the same address in `default.csv` and `huge_app.csv` (verified, tag 4.0.0), so the saved calibration is kept either way and the "recalibrate after flashing" step goes. The Wi-Fi + BLE image is 1,780,001 bytes and does not fit.

### D28: Link-loss and background-launch rules
- **Decision**: INTERFACES §3.4 rules 6 and 11, and the restored-connection case in §3.3.
- **Why**: switching Bluetooth off gave no warning; a background relaunch left the 10 Hz STATE stream on; after restoration the app relied on an unconfirmed callback for a characteristic that is already notifying.

### D29: CI screenshots and a visual pass
- **Decision**: a test renders the main screens in light and dark mode with mock data (INTERFACES §4.2). W4 applies the UI changes in REVIEW_LOG.
- **Why**: the user asked for a modern, attractive UI, and nobody has seen it rendered. The dark-mode primary button (white on #818CF8, about 3:1) also fails the 4.5:1 contrast guideline.

### D30: One phone at a time (documented, not changed)
- **Decision**: the glove accepts one BLE connection; INSTALL.md says so. The old web page allowed several viewers.
- **Why**: several connections need changes to advertising, notification and command handling that cannot be tested before the deadline.

## 2026-12-24 — Reviewer (Phase 4, round 2)

### D31: A STATE older than the alarm cannot stop it, and a restored alarm learns its coverage from STATE
- **Decision**: INTERFACES §3.4 rules 8 and 9.
- **Why**: raised by W3. A STATE read can be 100 ms old and still show "no emergency"; in the background nothing would raise the alarm again. A restored alarm without a seq could be stopped by a replayed older acknowledge.
- **Rejected**: storing `alarmCovers` (more state to keep in step for a narrower case).

### D32: Second source for "app is active"
- **Decision**: `RootView` also listens to `didBecomeActiveNotification`.
- **Why**: a scene-based app is reported to see `.background` at every launch, so live updates start off and the Live tab depends on this signal.

### D33: The alarm sound restarts itself after an interruption
- **Decision**: the 2 s vibration tick restarts a stopped player.
- **Why**: a call can stop the sound while the app stays active, and foreground emergency notifications are silent by design.
- **Rejected**: an interruption-notification observer (more code; the "ended" notification is not guaranteed).

### Not changed in round 2
A lost ACK write on a live link (deferred) and notification ids per emergency (no fix needed): see REVIEW_LOG round 2, rulings 3 and 5.

## 2026-12-24 — Reviewer (Phase 4, round 3)

### D34: Horizontal hero card on the Live screen
- **Decision**: ring on the left, gesture name and hint on the right (REVIEW_LOG round 3, W4 change 1).
- **Why**: the first CI screenshots showed Calibrate and Re-zero behind the iOS 26 floating tab bar, also when the hero tells the user to tap Calibrate.
- **Rejected**: moving the buttons above the cards (pushes the live finger bars behind the tab bar instead); only shrinking the ring (not enough once a hint is shown).

## 2026-12-24 — Conductor, after final validation of 925a97a (see TEST_REPORT.md)

### D35: Defects S1-S5, M1 and M2 are fixed before delivery
- **S1 (amends INTERFACES §3.4)**: on the first STATE after `.ready` with the emergency flag set while an alarm is active, `alarmCovers = (state.bootId, max(alarmCovers.seq, state.lastEventSeq))`, so coverage never moves down (W3's refinement, accepted: a STATE read can be slightly old, and lowering it would weaken D31); if the active alarm belongs to another `bootId`, a new alarm is raised. An older replayed acknowledge can then no longer stop a live emergency.
- **S2**: a re-zero with no samples for a finger keeps that finger's previous `r0`. A full calibration keeps its existing behaviour. The app warns when a finger has no signal during or after calibration/re-zero.
- **S3 (amends INTERFACES notification rules)**: the foreground emergency notification leaves out its sound only while the in-app alarm loop is actually playing.
- **S4**: gesture logic is unchanged; the app tells the wearer to open the hand as soon as a full calibration ends.
- **M1/M2**: STATE is refreshed while nobody is subscribed; the "advertising" line is printed only after advertising has started.
- **Why now**: S1-S3 can lose or silence an emergency, and a new CI run is needed anyway. Protocol v1 bytes are unchanged.
