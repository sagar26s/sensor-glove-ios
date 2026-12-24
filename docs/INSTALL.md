# Install SensorGlove on your iPhone (Windows + Sideloadly)

You need: a Windows PC, an iPhone on iOS 16 or later, a USB cable, an Apple ID, a GitHub account, and the glove running firmware 2.0.0 ([FIRMWARE.md](FIRMWARE.md)).

## 1. Download the app file

1. Sign in to GitHub. Artifacts can only be downloaded while signed in, even from a public repository ([GitHub Docs](https://docs.github.com/en/actions/how-tos/manage-workflow-runs/download-workflow-artifacts)).
2. Open [the iOS workflow](https://github.com/sagar26s/sensor-glove-ios/actions/workflows/ios.yml), click the newest run with a green tick, and under **Artifacts** click `SensorGlove-ipa`.
3. Unzip the download. You get `SensorGlove.ipa`. Keep this file: you reuse it every time you re-sign.

The artifact is deleted after 14 days. If it is gone, open the workflow page and use **Run workflow** to build a new one.

## 2. Prepare the PC (once)

1. Sideloadly needs the **web versions** of iTunes and iCloud. If you have the Microsoft Store versions, uninstall them first ([sideloadly.io](https://sideloadly.io/), "Before you install").
   - [iTunes 64-bit, from apple.com](https://www.apple.com/itunes/download/win64)
   - [iCloud, from Apple's download server](https://updates.cdn-apple.com/2020/windows/001-39935-20200911-1A70AA56-F448-11EA-8CC0-99D41950005E/iCloudSetup.exe) (the link sideloadly.io gives)
2. Install [Sideloadly for Windows](https://sideloadly.io/) (download it only from sideloadly.io).

## 3. Sideload

1. Connect the iPhone by USB, unlock it, and tap **Trust** when it asks to trust this computer ([Apple](https://support.apple.com/en-us/109054)).
2. Open Sideloadly, drag `SensorGlove.ipa` into it, enter your Apple ID, and start the sideload ([sideloadly.io](https://sideloadly.io/)). Leave automatic refresh on if you want it (see section 5).

## 4. Set up the iPhone

1. **Trust your developer profile**: Settings > General > **VPN & Device Management**, tap the Apple ID email you used, then trust it ([Sideloadly FAQ](https://sideloadly.io/faq)). Stay online for this; on iOS 18 and later the button can be **Allow & Restart** ([Apple](https://support.apple.com/en-us/118254)).
2. **Developer Mode**: Settings > Privacy & Security > scroll down to **Developer Mode** > on ([Sideloadly FAQ](https://sideloadly.io/faq)). Tap **Restart**; after the restart tap **Enable** and enter your passcode ([Apple](https://developer.apple.com/documentation/xcode/enabling-developer-mode-on-a-device)).
3. Open **SensorGlove** and allow **Bluetooth** and **Notifications**.
4. Settings > Notifications > **SensorGlove**: **Allow Notifications** on, sounds on, and **Time Sensitive Notifications** on if that switch is shown ([Apple](https://support.apple.com/guide/iphone/change-notification-settings-iph7c3d96bab/ios)).
5. If you use a Focus (Do Not Disturb, Sleep, ...): Settings > Focus > choose it > **Apps**, and allow SensorGlove ([Apple](https://support.apple.com/guide/iphone/allow-or-silence-notifications-for-a-focus-iph21d43af5b/ios)).
6. Turn Silent mode off and the volume up. In Silent mode the iPhone does not play alert sounds ([Apple](https://support.apple.com/guide/iphone/silence-iphone-iph81c7fd7d1/ios)).
7. Power the glove. When the app shows **Connected**, open the app's **Settings** tab and tap **Re-zero** with the hand open. Flashing keeps the calibration, so tap **Calibrate** instead only if the app says Not calibrated; then open the hand as soon as the tick appears (a fist kept closed sends a message).
8. In the same tab, tap **Test emergency alert** and lock the phone within 3 seconds to hear it.

You do not pair the glove in the iPhone's Bluetooth settings; the app connects by itself.

## 5. Every 7 days: re-sign

With a free Apple ID the app stops working 7 days after it is signed, and you can have at most 3 sideloaded apps on the phone ([Apple](https://developer.apple.com/help/account/basics/about-your-developer-account/), [Sideloadly FAQ](https://sideloadly.io/faq)).

- Manual: repeat section 3 with the same Apple ID. Install **over** the existing app (do not delete it) and do not change the bundle ID, so the message log and settings are kept ([Sideloadly FAQ](https://sideloadly.io/faq)).
- Automatic: with automatic refresh on, Sideloadly's background service re-signs the app when the PC can reach the phone by USB or Wi-Fi ([Sideloadly FAQ](https://sideloadly.io/faq); the FAQ also shows how to enable Wi-Fi sync in iTunes).

## Known limitations

- **Silent mode** mutes notification sounds, emergencies included ([Apple](https://support.apple.com/guide/iphone/silence-iphone-iph81c7fd7d1/ios)). The full-screen alarm inside the app is designed to sound while the app is open on screen.
- **No Critical Alerts, no Time Sensitive entitlement**: a Focus can silence the alerts unless you allow the app (section 4).
- **Emergency alerts repeat** until you acknowledge them in the app or on the glove (every 30 s, after about 19 minutes every 60 s; with the 60 s setting, every 60 s throughout).
- **One phone at a time**: a second phone cannot connect while the first is connected.
- **7-day signing**: an expired app cannot alert you. Re-sign before it expires.
- **Do not force-quit the app** (do not swipe it away in the app switcher). iOS then does not relaunch it for Bluetooth events until you open it again ([Apple QA1962](https://developer.apple.com/library/archive/qa/qa1962/_index.html)).
- **Background relaunch rules** ([Apple QA1962](https://developer.apple.com/library/archive/qa/qa1962/_index.html)):
  - if iOS removes the app from memory, it can relaunch it for a Bluetooth event;
  - after you switch Bluetooth off and on, it does **not** relaunch it: open the app again;
  - after a phone restart, not before you have unlocked the phone once.
- **Missed messages**: after a disconnect the app recovers at most the last 20 events, and messages older than 10 minutes are logged without a notification. Restarting the glove clears its list.
- **No Bluetooth security**: the glove has no pairing or encryption, so anyone nearby with a BLE tool could read it or send it commands.
- **Not tested on real hardware by CI**: the automated builds use a simulator. Check Bluetooth, locked-phone alerts and sounds on your phone before relying on them.

## Troubleshooting

| Problem | What to do |
|---|---|
| Sideloadly does not see the iPhone | Unlock it and accept **Trust**; try another cable or port; reinstall the web versions of iTunes and iCloud and reboot ([Sideloadly FAQ](https://sideloadly.io/faq)). |
| "Maximum 3 apps" or App ID limit | Remove another sideloaded app, or wait a few days: these are Apple's free-account limits ([Sideloadly FAQ](https://sideloadly.io/faq)). |
| App will not open | Check section 4, steps 1 and 2. If 7 days have passed, re-sign. |
| App does not find the glove | Bluetooth on; Settings > SensorGlove > Bluetooth allowed; glove powered; no other phone connected to it; Serial Monitor shows `# BLE: advertising as SensorGlove` ([FIRMWARE.md](FIRMWARE.md)). |
| No sound | Silent mode off, volume up ([Apple](https://support.apple.com/guide/iphone/silence-iphone-iph81c7fd7d1/ios)); notification and Focus settings (section 4). |
