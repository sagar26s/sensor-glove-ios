# STATUS — 2026-12-24

**Phase:** Review round 2 is done for 9a184a8. Firmware CI is green. The iOS job never got a macOS runner (GitHub capacity), so the Swift changes are not compiled and there are no screenshots yet.
**Next:** retry the iOS run now; small rework for W3, W4 and W5 in parallel (REVIEW_LOG "Round 2"); one push; then screenshot review and final validation.

| Task | Wave | Status | Rework |
|---|---|---|---|
| W1 Firmware refactor + BLE | 1 | round 2 PASS | 1 |
| W2 Firmware harness + vectors gen | 2 (after W1) | round 2 PASS | 1 |
| W3 iOS core + tests | 1 | rework (REVIEW_LOG round 2) | 2 |
| W4 iOS UI | 1 | rework (REVIEW_LOG round 2) | 2 |
| W5 Notifications + sounds + AppDelegate | 1 | rework (REVIEW_LOG round 2) | 2 |
| W6 CI + XcodeGen + docs | 1 | round 2 PASS | 1 |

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
1. The IPA must be downloaded by the user from GitHub: the workspace cannot reach the artifact host.
2. Optional decision: publish the IPA as a GitHub Release for a direct link (REVIEW_LOG, "Decisions for the user").

**Log:**
- 02:08 conductor: repo sagar26s/sensor-glove-ios is now PUBLIC (user decision). Standard GitHub-hosted runners are free, and the 6-run iOS CI budget is lifted (still don't waste runs: ~10–15 min each).
- Orchestrator: plan reviewed; INTERFACES/TASKS/ARCHITECTURE/PLAN/PROJECT amended (D14–D20); 6 briefs written; dispatch recorded in PLAN.md "Dispatch".
