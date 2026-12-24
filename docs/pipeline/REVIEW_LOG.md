# REVIEW LOG

Reviewer: Phase 4, round 1, 2026-12-24. Reviewed commit: 92feba1. Contract changes from this review: INTERFACES.md §1.5, §2.2, §2.3, §3.1, §3.3, §3.4 (rules 5, 6, 8–11), §3.5, §3.7, §4.2; DECISIONS D21–D30. Protocol v1 (bytes and vectors) is unchanged.

## CI results (92feba1)
| Run | Result |
|---|---|
| Firmware 51435704642 | Success: host tests, Wi-Fi 0, Wi-Fi 1, nodemcu-size |
| iOS 51435704878 | Success: 43 tests, 0 failures; Release device build; IPA packaged (432,728-byte artifact). No hang: the test step took 3 min 34 s, most of it build and simulator start. No Swift compiler warnings, so the completion-handler signatures are fine with the Xcode 26.6 SDK. |

| Firmware image | Size | Board limit |
|---|---|---|
| BLE only, NodeMCU-32S | 1,144,885 bytes | 87 % of 1,310,720: **fits** |
| BLE only, huge_app | 1,144,901 bytes | 36 % of 3,145,728 |
| BLE + Wi-Fi, huge_app | 1,780,001 bytes | 56 % of 3,145,728; does not fit NodeMCU-32S |

Global RAM: 44,224 bytes (BLE), 67,584 bytes (BLE + Wi-Fi), of 327,680.

## Planning audit
| # | Finding | Severity | Decision | Who |
|---|---|---|---|---|
| P1 | Emergency alerts stopped after 20 (about 10 min), although PROJECT says "repeated until acknowledged" | High | Fix now: D24 | W5, W3 |
| P2 | If iOS ended the app during an emergency, reopening it showed no alarm while alerts kept coming | High | Fix now: saved alarm, D24 | W3 |
| P3 | A second emergency while the first was unacknowledged caused no new alert | High | Fix now: D25 | W3, W5 |
| P4 | A replayed acknowledge of an older emergency stopped the alarm of a newer one | High | Fix now: D25 | W3 |
| P5 | An acknowledge stored while disconnected could clear a newer emergency (raised by W3) | High | Fix now: D21 kept; it now runs before the replay request | W3 |
| P6 | A glove reboot during an emergency silently cancelled the phone alarm | Medium | Fix now: D25 | W3 |
| P7 | After a reconnect, an emergency already acknowledged on the glove set off a short false alarm | Medium | Fix now: posted as a normal late message, D25 | W3 |
| P8 | Calibration on the glove ended an emergency without an event, so a phone in the background kept alarming | Medium | Fix now: D26 | W1, W2 |
| P9 | Core 4.0.0's broadcast `notify()` returns OK even when a send fails, so a congested link could lose an EMERGENCY | Medium | Fix now: retry, D26 | W1 |
| P10 | Turning phone Bluetooth off gave no disconnect alert | Medium | Fix now: D28 | W3 |
| P11 | The alarm cover could be dropped when a dialog was open | Medium | Fix now: overlay, D22 replaced | W4 |
| P12 | If notifications are denied or silenced, the app says nothing | Medium | Fix now: banner | W4 |
| P13 | The board advice was wrong: BLE-only fits NodeMCU-32S, and flashing does not erase the calibration | Medium | Fix now: fewer steps, D27 | W6, W1 |
| P14 | After a background relaunch the 10 Hz STATE stream stayed on | Low | Fix now: one line, D28 | W3 |
| P15 | After restoration, `.ready` depended on a callback for an already active subscription | Low | Fix now: D28. I found no documentation saying whether iOS repeats the callback; the fix works either way | W3 |
| P16 | Nobody has seen the UI rendered | Medium | Fix now: CI screenshots, D29 | W4, W6 |
| P17 | PLAN claimed a disconnect alert after a force-quit (raised by W6) | Low | Fixed in PLAN | done |
| P18 | One phone at a time; the old web page allowed several | Low | Document: D30 | W6 |
| P19 | The artifact host is blocked here, so the pipeline cannot download the IPA | Medium | Fixed in PLAN; CI prints the IPA contents | W6 |
| P20 | A reboot can draw the same random `bootId` (1 in 65,535), and events would then look like duplicates | Low | Defer: the obvious check would misfire on a STATE up to 100 ms old. Protocol v2: longer id | – |
| P21 | No bonding or encryption | Low for a demo | Defer: D13 stands, already documented | – |
| P22 | If the glove disconnects while the app is not running, a relaunch schedules no disconnect alert | Low | Defer | – |
| P23 | First connection to a glove with more than 20 events logs "missed" messages | Low | Defer: cosmetic | – |

Sound as planned: characteristic layout, 20-byte payloads (no MTU dependence), little-endian vectors, the replay ring, FreeRTOS hand-off, iOS 16 target, XcodeGen, unsigned IPA. EVENT order is safe because CoreBluetooth and the model share the main queue.

## Rulings on worker questions
- **W3** stored acknowledge: D21. Changing the protocol to carry the acknowledged seq is the better long-term fix, but not a day before the deadline.
- **W3/W5** leftover repeats and background-only cases: P1, P2, P8. `@Sendable`: no change, CI is clean.
- **W6** sound check: keep D23 (±1). CI passes today, but a later runner image could break the user's own rebuild for a rounding difference. Force-quit wording: fixed. Links: sideloadly.io lists the same iTunes and iCloud installer addresses, and its FAQ and Apple QA1962 support the statements that cite them. Not checked: the installers were not downloaded, and Apple's Silent-mode page returned only its menu and summary, not the article text.
- **W4** alarm versus sheets: D22 (overlay). About text: change 8 below.
- **W1** `R_FIXED`/`PIN_ADC`: documented by W6 change 1. Thumb = GPIO 34 and index = GPIO 35 match the user's wiring in code, header and mocks.

---

### W1 - round 1 - REWORK
Checked: all firmware files; a scripted comparison with e291390 (only `addLog`, `sendMessage`, `acknowledge`, `setup`, `loop` differ, all as allowed; web page and constants identical); BLE calls against the 4.0.0 sources; CI compile and sizes.
Required changes:
1. `glove_core.cpp`, `startCal`: replace `emergencyActive = false;` with `if (emergencyActive) acknowledge();` (P8). I tried this on a copy: with W2's change the harness passes 13/13.
2. `glove_ble.cpp`, end of `bleLoop`: replace the FIFO block with the code below (P9). The overload and `getSubscribedConnections()` are in the 4.0.0 header.
   ```cpp
   if (fifoCount > 0 && now - lastEventSent >= 20) {
     lastEventSent = now;
     uint8_t buf[EVENT_LEN];
     encodeOut(fifo[fifoHead], buf);
     bool sent = true;                    // no subscriber left: drop, the app asks for a replay
     for (uint16_t conn : eventChr.getSubscribedConnections())
       if (!eventChr.notify(conn, buf, EVENT_LEN)) sent = false;   // e.g. link congested: try again
     if (sent) {
       fifoHead = (fifoHead + 1) % FIFO_N;
       fifoCount--;
     }
   }
   ```
3. `glove_firmware.ino` header: the board line becomes `Board: Arduino IDE > Tools > Board "NodeMCU-32S", default settings (esp32 core 4.0.0)`, and the next line `With GLOVE_ENABLE_WIFI = 1: "ESP32 Dev Module" + Partition Scheme "Huge APP (3MB No OTA/1MB SPIFFS)"`. Keep the file at 60 lines or fewer (D27).
Notes for integration: change 2 is compile-checked only by CI. W2 depends on change 1.

### W2 - round 1 - REWORK (one line)
Checked: generator, harness, mocks; 13/13 pass locally and on CI; W2's mutation runs show that the tests can fail.
Required changes:
1. `sim_glove.cpp`, `ack_and_recal_behaviour`: the last check becomes `TRY(checkEvents({4, 5}, "re-zero during emergency"));`; remove the "no ACK event" comment. Run after W1 change 1.
Notes for integration: `glove_ble.cpp` is not covered by any local test.

### W3 - round 1 - REWORK
Checked: all Core files and four suites; CoreBluetooth delegate spellings; isolation; weak delegate; 36 of the 43 CI tests are W3's and assert real values.
Required changes:
1. `SettingsStore.swift`: add `activeEmergency` as in INTERFACES §3.4 (computed property, `JSONEncoder`/`JSONDecoder`, key `emergency.active`).
2. `AppModel.swift`: implement rules 5 (D21 amendment), 6, 8, 9, 10 and 11. Structure to follow:
   ```swift
   private var alarmCovers: (bootId: UInt16, seq: UInt32)?

   // end of init, after link.delegate = self
   lastMessage = log.entries.first { $0.kind == .message || $0.kind == .emergency }
   if let saved = settings.activeEmergency {
       emergencyEntry = saved
       emergencyActive = true
       if let bootId = saved.bootId, let seq = saved.seq { alarmCovers = (bootId: bootId, seq: seq) }
   }

   // handle(_:now:)
   case .emergency:
       guard fresh, !isAlreadyAcknowledged(event) else { break }
       if endedBeforeSync(event) {
           notifier.postMessage(entry)
           break
       }
       suppressStateEmergency = false
       pendingAck = false
       if emergencyActive, let covered = alarmCovers,
          covered.bootId == event.bootId, event.seq <= covered.seq {
           if (emergencyEntry?.seq ?? 0) < event.seq { setEmergencyEntry(entry) }
       } else {
           raiseEmergency(entry, covers: (bootId: event.bootId, seq: event.seq))
       }
   case .acknowledged:
       if emergencyActive, let covered = alarmCovers,
          covered.bootId == event.bootId, event.seq <= covered.seq { break }
       if emergencyActive { clearEmergency() } else { notifier.stopEmergencyAlerts() }

   private func endedBeforeSync(_ event: GloveEvent) -> Bool {
       guard event.replay, let state = lastSeenState, state.bootId == event.bootId else { return false }
       return !state.emergencyActive && state.lastEventSeq >= event.seq
   }
   ```
   - `setEmergencyEntry(_: LogEntry?)` sets `emergencyEntry` and `settings.activeEmergency`; use it for every change of the entry, including `clearEmergency()` and `acknowledgeEmergency()`.
   - `raiseEmergency(_:covers:)` loses its `guard !emergencyActive` (the STATE path already checks) and always calls `startEmergencyAlerts`. The STATE path passes `(state.bootId, state.lastEventSeq)`. Clearing and acknowledging set `alarmCovers = nil`.
   - STATE with the flag clear while an alarm runs: call `clearEmergency()` only if `emergencyEntry?.bootId` is nil or equals `state.bootId`.
   - Remove the ACK send from `linkDidChangeState`. In `linkDidReceiveState`, on the first STATE, settle the pending acknowledge (D21) before `synchronize(with:)`.
   - Rule 11 needs `import UIKit`.
3. `GloveBLEManager.swift`: move the body after the `guard error == nil, characteristic.isNotifying` check of `didUpdateNotificationStateFor` into `private func becomeReady(_ peripheral: CBPeripheral)`, which starts with `guard state != .ready else { return }`. In `didDiscoverCharacteristicsFor`, after `setNotifyValue(true, for: event)`, add `if event.isNotifying { becomeReady(peripheral) }` (P15).
4. `AppModelTests.swift`: let `makeModel` accept an optional `UserDefaults` and log URL. Change `testAcknowledgeWhileDisconnectedIsSentOnNextReady`: nothing is sent on `.ready`; after STATE(emergency, lastSeq 1), `sent == [.acknowledgeEmergency, .replay(afterSeq: 0)]`. Add tests for:
   - a stored acknowledge with a newer event (STATE lastSeq 2): not sent, alarm raised again;
   - a stored acknowledge with another bootId: not sent, alarm raised;
   - an acknowledge sent before a disconnect, flag still set afterwards: sent again, no alarm;
   - EMERGENCY seq 1, then seq 2 without acknowledge: `startEmergencyAlerts` called twice, entry seq 2;
   - STATE(emergency, lastSeq 1), then EVENT seq 1: one alert, entry seq 1;
   - STATE(emergency, lastSeq 3), then replayed EMERGENCY 1, ACK 2, EMERGENCY 3 aged 700,000 ms: alarm still active, one alert;
   - STATE(clear, lastSeq 2), then replayed EMERGENCY 1 and ACK 2: no emergency, one `postMessage`, two log entries;
   - alarm active, STATE(clear) with a new bootId: alarm stays;
   - a second model on the same defaults starts with the alarm active; a clear STATE ends it, and a third model starts without it;
   - `.ready` → `.poweredOff` schedules the disconnect alert; `.ready` → `.scanning` does not;
   - `lastMessage` is restored from the log.
Notes for integration: signatures used by W4 and W5 do not change.

### W4 - round 1 - REWORK
Checked: all UI files; only iOS 16 APIs by reading (`toilet.fill` from memory, not looked up); observation of nested stores; no retain cycles. Compiles on CI. Structure, accessibility labels and Dynamic Type handling are good. Visually it is a plain set of equal grey cards, and two colour choices have low contrast.
Required changes, function:
1. `RootView.swift`: alarm overlay (INTERFACES §3.7, D22):
   ```swift
   ZStack {
     tabs  // with .tint, .sheet(item: $calibration), .alert, .onAppear as today
       .accessibilityHidden(model.emergencyActive)
     if model.emergencyActive {
       EmergencyAlarmView().environmentObject(model)
         .accessibilityAddTraits(.isModal)
         .transition(.opacity).zIndex(1)
     }
   }
   .animation(.easeOut(duration: 0.2), value: model.emergencyActive)
   .onChange(of: model.emergencyActive) { active in if active { calibration = nil } }
   ```
   Remove `sheetVisible`, `alarmBinding` and the cover. If an emergency can already be active at launch (it is restored, D24), this needs no extra code.
2. `EmergencyAlarmView.swift`: keep the screen on while visible: `UIApplication.shared.isIdleTimerDisabled = true` in `onAppear`, `false` in `onDisappear`. Otherwise auto-lock stops the looping sound.
3. `DashboardView.swift`: a warning card "Notifications are off" with "Open Settings" when `authorizationStatus == .denied`, or "Notification sound is off" when `soundSetting == .disabled`. Read `UNUserNotificationCenter.current().getNotificationSettings`, set the `@State` on the main queue, and refresh in `onAppear` and on `UIApplication.didBecomeActiveNotification` (P12).
Required changes, appearance:
4. `Theme.swift`, `Components.swift`: add `Palette.brandFill` = #4F46E5 in both modes and use it for `PrimaryButtonStyle`. White on the dark-mode brand #818CF8 is 2.98:1; on #4F46E5 it is 6.29:1.
5. `StatusPill` and `FingerBadge`: keep the coloured icon and tint, but draw the text in `.primary`. In light mode the coloured text is about 2.5:1 for success and warning.
6. `DashboardView.swift`: make the status card the hero.
   - Connected: diagonal gradient #4F46E5 → #7C3AED with white ring, icon and text; from 37.5 % of a "both" hold, gradient #DC2626 → #B91C1C. Animate the change (0.25 s). Not connected: the plain `Card`. White on all four colours is at least 4.8:1.
   - Ring 160 pt with a 14 pt line: add `size` (default 120), `lineWidth` and `trackColor` parameters to `HoldRing`; derive the tick offset from `size`.
   - Order: pill, banners, hero, last message, fingers, actions.
   - Calibrate and Re-zero side by side with `ViewThatFits` (HStack, else VStack), so the page fits one screen.
   - Last message: "2 min ago" from `RelativeDateTimeFormatter` inside `TimelineView(.periodic(from: .now, by: 30))`, instead of the ticking "2 min, 13 sec ago".
7. `LogView.swift`: icon in a 36 pt circle filled with the event tint at 15 %; time in `Typo.caption` with monospaced digits. `CalibrationView.swift`: when done, primary button "Done" (closes) and secondary "Start again".
8. `SettingsView.swift`: put the limitations in a `DisclosureGroup("Limitations")`, and add a footer to the repeat picker: "Alerts repeat until you acknowledge. After about 19 minutes they come every 60 s." Replace the fourth limitation with: "iOS may reopen the app for glove messages if the system closed it, but not after you force-quit it or switch Bluetooth off and on. After restarting the phone, unlock it and open the app." Add: "Only one phone can be connected to the glove at a time."
9. New `ios/SensorGloveTests/UI/ScreenshotTests.swift` (INTERFACES §4.2): skip without `SCREENSHOT_DIR`; build an `AppModel` with `MockLink`/`MockNotifier` (W3's `Mocks.swift`), temporary defaults and log file; feed `0113000135000c006a03ef02ed02efbe02000000` and a few events. Render Live connected, Live disconnected, Calibration, Messages, Settings and the alarm, each light and dark, in a `UIWindow` on the connected scene, with a short run-loop wait and `drawHierarchy(afterScreenUpdates: true)` into a scale-1 JPEG (quality 0.6). Assert each image is written and not empty.
Notes for integration: W3 is changing `AppModelTests`, not the mocks' API.

### W5 - round 1 - REWORK
Checked: manager, factory, player, delegate, tests, generator (check passes here and on the macOS runner); sound format and length; `AppDelegate` order; identifiers and removal.
Required changes:
1. `NotificationContentFactory.swift`: new series per INTERFACES §3.5 (P1). `emergencyIds` = `glove.emg.0`…`glove.emg.19` + `glove.emg.r`.
2. `NotificationManager.swift`: remove the private `emergencyActive` flag and its early return in `startEmergencyAlerts`. Re-adding a request with the same identifier replaces the pending one and alerts again (Apple docs, `UNNotificationRequest.init`), which is what P3 needs.
3. `AlarmSoundPlayer.swift`: while looping, also vibrate every 2 s (`import AudioToolbox`, repeating `Timer` with `[weak self]`, `AudioServicesPlaySystemSound(kSystemSoundID_Vibrate)`); invalidate it in `stop()`. The old web page also vibrated during an alarm.
4. `NotificationContentTests.swift`: 30 s mode: 21 requests in the order 0, 1…19, r; intervals `60*k - 30`; `r` at 60 s with `repeats == true`. 60 s mode: 2 requests (0, r). `emergencyIds.count == 21`.
5. `tools/gen_sounds.py --check`: compare format and frame count exactly and samples within ±1 (D23).
Notes for integration: protocol signatures are unchanged.

### W6 - round 1 - REWORK
Checked: project.yml against the CI result; both workflows (actionlint clean); assets (icon viewed: clean and legible); every documentation step; links as listed under "Rulings".
Required changes:
1. `docs/FIRMWARE.md` (D27):
   - Step 3: board **NodeMCU-32S**, select the port, leave everything else at its default. Remove the settings table and the "Do not pick NodeMCU-32S" text (corrected in round 2: 921600 is the default for ESP32 Dev Module; NodeMCU-32S defaults to 115200, which is slower but works).
   - Step 6: "The saved calibration is kept. Re-zero with the hand open each time the glove goes on: short press on BOOT, or Re-zero in the app. If the Serial Monitor says 'Not calibrated', hold BOOT for 1 s."
   - Wi-Fi section: this build needs **ESP32 Dev Module** with Partition Scheme **Huge APP (3MB No OTA/1MB SPIFFS)**.
   - Add one line: settings are in `glove_config.h`; the measured resistor values `R_FIXED` and the pins `PIN_ADC` (thumb GPIO 34, index GPIO 35) are at the top of `glove_core.cpp`.
2. `firmware.yml`: matrix with `include`: `{wifi: 0, fqbn: "esp32:esp32:nodemcu-32s"}` and `{wifi: 1, fqbn: "esp32:esp32:esp32:PartitionScheme=huge_app"}`; use `matrix.fqbn`; delete the `nodemcu-size` job. The board the user flashes is then a real gate.
3. `ios.yml`: screenshots per INTERFACES §4.2 (create the folder, `TEST_RUNNER_SCREENSHOT_DIR`, upload with `if: ${{ !cancelled() }}` and `if-no-files-found: warn`, print base64). In "Package IPA", also print `unzip -l SensorGlove.ipa` and the plist's version, build number and minimum iOS version, and fail if either `.wav` or `Assets.car` is missing.
4. `docs/INSTALL.md`: replace the "Emergency repeats stop" limitation with "Emergency alerts repeat until you acknowledge them in the app or on the glove (every 30 s, after about 19 minutes every 60 s)." Add "One phone at a time: a second phone cannot connect while the first is connected."
Notes for integration: the change to the Silent-mode link is optional; the statement is right, but I could not read that page's article text.

---

## Rework order
In parallel: W1, W3, W4, W5, W6 (disjoint files, no signature changes). After W1: W2. Then local checks, one push, reviewer round 2 with the screenshots.

## Decisions for the user
- Optional: publish `SensorGlove.ipa` as a GitHub Release. It would give a direct link without GitHub sign-in, unzipping or the 14-day limit. It is a public download, so the user should decide. Not needed for the demo.

## Not checked
- BLE, background wake-ups, sounds and vibration on a real iPhone and glove (user checklist, PLAN §3.4).
- The IPA file itself: its download host is blocked here. CI confirmed the build, the `bluetooth-central` mode and the upload.
- The UI as rendered: read as code only, until the screenshots exist.
- The Swift snippets above: written by hand, not compiled.

---

# Round 2 (2026-12-24, commit 9a184a8)

## CI results
| Run | Result |
|---|---|
| Firmware 51489955281 | Success: host tests 13/13; Wi-Fi 0 on `nodemcu-32s` 1,145,781 bytes (87 % of 1,310,720); Wi-Fi 1 on huge_app 1,780,925 bytes (56 %) |
| iOS 51489955373 | **Did not run.** GitHub never assigned a macOS runner: "The job was not acquired by Runner of type hosted even after multiple attempts", with a notice about macOS arm64 capacity. Zero steps ran. This is not a code error. |

So the Swift code of 9a184a8 has not been compiled, its tests have not run, and **there are no screenshots**. The visual review is still open. The last green app build is 92feba1.

To retry without a new commit (conductor): `gh api -X POST repos/sagar26s/sensor-glove-ios/actions/runs/51489955373/rerun-failed-jobs`. Start it now: it can show compile errors and screenshots while the small rework below is done. A later push cancels it.

Local checks at 9a184a8: harness 13/13, Swift static check clean, sound and icon checks OK, actionlint clean.

## Rulings
1. **Stale clear STATE: approved, fix now** (D31). One extra condition; it prevents a silently stopped alarm.
2. **Restored coverage: fix now, without new storage** (D31). The first STATE with the flag set fills a missing `alarmCovers` before replayed events arrive. Not covered: iOS ending the app in the middle of a replay. Deferred.
3. **Lost ACK write on a live link: deferred.** The write is confirmed by the glove, a lost link is already handled by D21, a new emergency still alarms, and the caregiver has already responded. What remains is that the glove's LED keeps blinking.
4. **`applicationState` at launch: add one line** (D32). A developer report on Apple's forums ([thread 790322](https://developer.apple.com/forums/thread/790322)) says it is `.background` in `didFinishLaunching` for every launch of a scene-based app. If so, live updates start off on each launch and depend on the later "active" signal, so that signal gets a second source.
5. **Stop then restart with the same ids: no change.** A new emergency needs a new 4 s hold, so the removal has seconds to finish. Fresh ids would need a lookup of old ids before each removal, which adds more risk than it removes. Keep it on the phone checklist.
6. **Sound after an interruption: fix now** (D33). An incoming call shown as a banner can leave the app active, and foreground emergency notifications carry no sound of their own. Three lines.
7. **EVENT retry path: safe by reading.** `characteristicSendNotify` (core 4.0.0) takes short locks, submits once and returns; it does not wait. `bleLoop` tries once per 20 ms, so sampling and STATE continue. The FIFO is bounded and drops the oldest entry. A disconnect removes the subscriber, which empties the queue. Retrying ends when the link recovers or drops. It has still never run.
8. **Upload speed: W6 is right**, the record above is corrected (D27 itself did not mention it). W6's INSTALL.md sentence for the 60 s setting is correct and better than mine.

### W1 - round 2 - PASS
Checked: diff against round 1 changes 1-3; CI compile for both boards; the BLE send path in the 4.0.0 sources.

### W2 - round 2 - PASS
Checked: diff; 13/13 locally and on CI.

### W3 - round 2 - REWORK (small)
Checked: round 1 changes 1-4 are all in the diff and follow the contract, by reading only. The extra `isAppActive != true` check in `start()` is fine.
Required changes:
1. `AppModel.swift`, `linkDidReceiveState`, flag-clear branch: replace the inner bootId `if` with `if endsAlarm(state) { clearEmergency() }` and add:
   ```swift
   /// A rebooted glove, or a STATE read taken before the alarm's event, must not stop the alarm.
   private func endsAlarm(_ state: GloveState) -> Bool {
       if let alarmBoot = emergencyEntry?.bootId, alarmBoot != state.bootId { return false }
       if let covered = alarmCovers, covered.bootId == state.bootId,
          state.lastEventSeq < covered.seq { return false }
       return true
   }
   ```
2. Same method, flag-set branch, after the `if !suppressStateEmergency && !emergencyActive { ... }` block:
   ```swift
   else if emergencyActive && alarmCovers == nil && emergencyEntry?.bootId == state.bootId {
       // Restored alarm without a seq: replayed older ACKs must not stop it.
       alarmCovers = (bootId: state.bootId, seq: state.lastEventSeq)
   }
   ```
3. Tests: (a) EMERGENCY seq 5, then STATE(clear, lastSeq 4) keeps the alarm, and STATE(clear, lastSeq 5) ends it; (b) alarm raised by STATE(emergency, lastSeq 3), second model on the same defaults, `.ready`, STATE(emergency, lastSeq 3), replayed ACK seq 2: the alarm stays.

### W4 - round 2 - REWORK (one line); appearance not judged yet
Checked: round 1 changes 1-9 are all in the diff, by reading only. The added `init(initialTab:)`, badge icons and "Emergency repeat" section are fine.
Required changes:
1. `RootView.swift`, next to the tabs' `.onAppear`: `.onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in model.scenePhaseChanged(isActive: true) }`.
Open: review of the 12 screenshots when the iOS job runs.

### W5 - round 2 - REWORK (small)
Checked: round 1 changes 1-5 are in the diff; the check tolerance was tested by W5 with altered files. Removing only the unused ids before re-adding is right.
Required changes:
1. `AlarmSoundPlayer.swift`, timer block: use `guard let self = self else { timer.invalidate(); return }`, vibrate, then:
   ```swift
   // A call can stop the sound while the app stays active; fails harmlessly during the call.
   if let player = self.player, !player.isPlaying {
       try? AVAudioSession.sharedInstance().setActive(true)
       player.play()
   }
   ```

### W6 - round 2 - PASS (new iOS steps not run yet)
Checked: round 1 changes 1-4 are in the diff; actionlint clean; the firmware matrix ran on CI. The screenshot, print and IPA-content steps have not run.

## Next
W3, W4 and W5 in parallel (disjoint files), one push, then: iOS job green, screenshots reviewed, IPA contents read from the log. If macOS runners stay unavailable, keep retrying; the 92feba1 IPA works as a fallback build but lacks the emergency fixes.

---

# Round 3 (2026-12-24, commit 98726fe)

## CI: iOS run 51493536303 passed
- 59 tests, 0 failures. Release build and packaging succeeded. No Swift compiler warnings (only two "no AppIntents framework" notes from a build tool, harmless).
- IPA, from the log: version 1.0.0, build 3, minimum iOS 16.0, background mode `bluetooth-central`; contains the app binary, both `.wav` files, `Assets.car`, the icons and `Info.plist`. The IPA itself was not opened (download host blocked here).

## Screenshots (all 12 opened)
| Screen | Seen, light and dark | Defects |
|---|---|---|
| live-connected | "Connected" pill, indigo-violet hero with ring at about half and "Water", last message, two finger bars | **Calibrate and Re-zero lie behind the floating tab bar.** They can be reached only by scrolling, and look like an overlap bug |
| live-disconnected | "Reconnecting…", plain card "Waiting for glove", dimmed finger bars | The "Last known values" note is behind the tab bar; same cause |
| messages | Grouped by day, tinted round icons, red emergency row, "received late" | None |
| settings | Clear sections, toggles, repeat picker with explanation, test buttons | None. Rows showing through the glass tab bar are normal iOS 26 scrolling |
| calibration | Ring at 40 %, "Make a fist", three steps with progress | The ring shows an **open hand** while the text says to make a fist |
| alarm | Red screen, large triangle, "EMERGENCY", elapsed time, large white Acknowledge button | None. Same in both modes by design |

Overall: modern, consistent and readable in both modes; nothing is cut off apart from the Live screen. The missing status bar (clock, battery) is a test-render artefact. Not shown by these images: the red "both fingers" hero, the uncalibrated hint, the notification banners, large text sizes and small phones.

### W3 - round 3 - PASS
Checked: changes 1-3 match the diff; both new tests assert the right behaviour and pass on CI.

### W4 - round 3 - REWORK (layout only)
Checked: the round 2 change is in the diff and compiles; screenshots above.
Required changes:
1. `DashboardView.swift`: make the hero horizontal, so the whole Live page, buttons included, fits above the tab bar. It saves about 108 pt; the buttons need about 65.
   ```swift
   private var statusContent: some View {
     HStack(spacing: Space.l) {
       holdRing                                   // size 104, lineWidth 11, icon 38 pt
       VStack(alignment: .leading, spacing: Space.s) {
         Text(statusTitle)
           .font(Typo.display)
           .foregroundColor(isReady ? Color.white : Color.primary)
           .lineLimit(2)
           .minimumScaleFactor(0.7)
         statusHint
       }
       Spacer(minLength: 0)
     }
   }
   ```
   Change the hints' `multilineTextAlignment` to `.leading`. Shorten the "both" hint to "Release: Pain. Keep holding: Emergency" (the title already says "Both fingers").
2. `CalibrationView.swift`, `ringCenter`: while running in `.gap` or `.fist`, show the percentage (`Text("\(Int((ringProgress * 100).rounded()))%")`, `Typo.title.monospacedDigit()`, brand colour) instead of the open hand. Keep the hand for idle and `.open`.
3. `ScreenshotTests.swift`: add two screens, each with a new connected model: `live-uncalibrated` with STATE `01000000000000000000ee020c03341200000000`, and `live-both` with STATE `011b00033c0052038403ee020c03efbe02000000` (calibrated, both bent, hold 60 %).

### W5 - round 3 - PASS
Checked: the diff matches the round 2 change; `stop()` clears the timer and the player, so the sound cannot restart after Acknowledge. No automated test covers the sound; phone checklist.

### W6 - round 3 - PASS
Checked: screenshot, print and IPA-content steps all ran and gave the expected output.

## Status
Function and safety are ready for final validation: firmware (9a184a8, unchanged since) and the app logic in 98726fe. The W4 change is visual only. After it: one push, check the 16 screenshots (Live screens first), then final validation. If time runs out, 98726fe can be delivered as it is; the buttons work after a short scroll.
