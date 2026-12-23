# SensorGlove

[![iOS](https://github.com/sagar26s/sensor-glove-ios/actions/workflows/ios.yml/badge.svg)](https://github.com/sagar26s/sensor-glove-ios/actions/workflows/ios.yml)
[![Firmware](https://github.com/sagar26s/sensor-glove-ios/actions/workflows/firmware.yml/badge.svg)](https://github.com/sagar26s/sensor-glove-ios/actions/workflows/firmware.yml)

A gesture-communication glove (printed graphene strain sensors + ESP32) and its iPhone app for the caregiver. The glove sends messages and emergencies over Bluetooth Low Energy; the app shows them, calibrates the glove and raises an alarm until acknowledged.

- [Install the iPhone app (Windows + Sideloadly)](docs/INSTALL.md), including known limitations
- [Upload the firmware (Arduino IDE)](docs/FIRMWARE.md)

## Layout

| Path | Contents |
|---|---|
| `firmware/glove_firmware/` | ESP32 sketch (esp32 core 4.0.0) |
| `firmware/test/` | Host simulation: `bash firmware/test/run_tests.sh` |
| `firmware/esp32_bringup/` | Board bring-up sketch |
| `ios/` | SwiftUI app (iOS 16+) and tests; `project.yml` for XcodeGen |
| `protocol/` | Bluetooth protocol test vectors shared by firmware and app |
| `tools/` | Generators for the app icon and notification sounds |
| `.github/workflows/` | CI: unsigned IPA and tests; firmware compile and host tests |
