# STATUS — 2026-12-24

**Phase:** Planning is done (planner, Phase 1).
**Next:** the orchestrator.
1. Launch wave 1: W1, W3, W4, W5, W6.
2. Launch W2 when W1 reports done.
3. Run the local checks in PLAN §3.1.
4. Ask the conductor for CI checkpoint 1 (PLAN §2 loop).

| Task | Status | Rework |
|---|---|---|
| W1 Firmware refactor + BLE | todo | 0 |
| W2 Firmware harness + vectors gen | todo (after W1) | 0 |
| W3 iOS core + tests | todo | 0 |
| W4 iOS UI | todo | 0 |
| W5 Notifications + sounds + AppDelegate | todo | 0 |
| W6 CI + XcodeGen + docs | todo | 0 |

**Contract artifacts:**
- `docs/pipeline/INTERFACES.md`
- `protocol/test_vectors.json` (read-only)
- `protocol/make_vectors.py`

**Baseline:** the original harness passes locally (4 messages + ack). The original firmware is at commit e291390.

**Open items for the user (do not block wave 1):**
1. **CI minutes.** The private repo on the Free plan gives about 200 macOS minutes a month, roughly 20 iOS runs. There are two options:
   - make `sagar26s/sensor-glove-ios` **public** until delivery (standard runners are free for public repos);
   - accept the 6-run budget.
   Please decide before CI checkpoint 1.
2. **Arduino IDE board setting.** Flash with **ESP32 Dev Module + Partition Scheme "Huge APP"**, not "NodeMCU-32S". Its 1.25 MB app slot is likely too small for BLE on core 4.0.0. The CI `nodemcu-size` job will confirm.
3. **Recalibrate after flashing.** Changing the partition scheme may erase the stored calibration.
