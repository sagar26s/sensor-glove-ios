# STATUS — 2026-12-24

**Phase:** Orchestration is done (orchestrator, Phase 2). The plan was reviewed and the contracts were tightened (DECISIONS D14–D20). Briefs are written.
**Next:** the conductor dispatches **workers, wave 1: W1, W3, W4, W5, W6** in parallel (briefs in `docs/pipeline/briefs/`).
- Then **wave 2: W2** as soon as W1 reports done.
- Then integration: run the local checks in PLAN §3.1 (including `bash docs/pipeline/swift_static_check.sh`) and the ownership check, then CI checkpoint 1 (PLAN §2 loop).

| Task | Wave | Status | Rework |
|---|---|---|---|
| W1 Firmware refactor + BLE | 1 | todo (brief ready) | 0 |
| W2 Firmware harness + vectors gen | 2 (after W1) | todo (brief ready) | 0 |
| W3 iOS core + tests | 1 | todo (brief ready) | 0 |
| W4 iOS UI | 1 | todo (brief ready) | 0 |
| W5 Notifications + sounds + AppDelegate | 1 | todo (brief ready) | 0 |
| W6 CI + XcodeGen + docs | 1 | todo (brief ready) | 0 |

**Contract artifacts:**
- `docs/pipeline/INTERFACES.md`, amended 2026-12-24 by the orchestrator. Changes:
  - §2.2 header placement;
  - §3 banned APIs and test-class rule;
  - §3.3 `@MainActor` delegate and `assumeIsolated`, plus `startEmergencyAlerts(_:repeatSeconds:)`;
  - §3.4 `clearError()` and the ack-suppression amendment;
  - §3.5 test notifications, `willPresent`/`didReceive`, factory constants;
  - §3.7 SwiftUI patterns;
  - §4.1 Info.plist and build settings.
- `protocol/test_vectors.json` (read-only; verified reproducible with `make_vectors.py` on 2026-12-24)
- `docs/pipeline/swift_static_check.sh` (new; shared banned-API check)

**Baseline:** the original harness passes locally (4 messages + ack). The original firmware is at commit e291390.

**CI budget:** the repo is **public** (user decision, relayed by the conductor at 02:08), so standard runners are free and the 6-run cap is lifted (D19). Batch fixes anyway, since each iOS run takes ~10–15 min. Stop and report after 6 consecutive failing iOS runs.

**Open items for the user (none block wave 1):**
1. **Arduino IDE board setting.** Flash with **ESP32 Dev Module + Partition Scheme "Huge APP"**, not "NodeMCU-32S". Its 1.25 MB app slot is likely too small for BLE on core 4.0.0. The CI `nodemcu-size` job will confirm.
2. **Recalibrate after flashing.** Changing the partition scheme may erase the stored calibration.

**Log:**
- 02:08 conductor: repo sagar26s/sensor-glove-ios is now PUBLIC (user decision). Standard GitHub-hosted runners are free, and the 6-run iOS CI budget is lifted (still don't waste runs: ~10–15 min each).
- Orchestrator: plan reviewed; INTERFACES/TASKS/ARCHITECTURE/PLAN/PROJECT amended (D14–D20); 6 briefs written; dispatch recorded in PLAN.md "Dispatch".
