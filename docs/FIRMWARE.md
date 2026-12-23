# Upload firmware 2.0.0 (Arduino IDE 2.3.8)

1. **Core**: open **Boards Manager** (board icon in the left bar), find **esp32** by Espressif Systems, and check that version **4.0.0** is installed. If not, choose 4.0.0 in the version list and click **Install** ([Arduino](https://docs.arduino.cc/software/ide-v2/tutorials/ide-v2-board-manager/)). If esp32 is not listed, first add `https://espressif.github.io/arduino-esp32/package_esp32_index.json` under *Additional Board Manager URLs* in Preferences ([Espressif](https://github.com/espressif/arduino-esp32/blob/4.0.0/docs/en/installing.rst)). No extra libraries are needed.
2. Open `firmware/glove_firmware/glove_firmware.ino`. The other files in that folder open as tabs; keep them together.
3. Connect the board by USB and select its port. In **Tools** set ([board definitions, core 4.0.0](https://github.com/espressif/arduino-esp32/blob/4.0.0/boards.txt)):

   | Setting | Value |
   |---|---|
   | Board | **ESP32 Dev Module** (also for a NodeMCU-32S) |
   | Partition Scheme | **Huge APP (3MB No OTA/1MB SPIFFS)** |
   | Upload Speed | **921600** (use 115200 if the upload fails) |
   | Flash Mode | leave as is; choose **DIO** if the upload or boot fails |

   Do not pick the *NodeMCU-32S* board entry: its app space is fixed at 1.25 MB with no larger partition option.
4. Click **Upload** (arrow button) ([Arduino](https://docs.arduino.cc/software/ide-v2/tutorials/getting-started/ide-v2-uploading-a-sketch/)).
5. Open **Serial Monitor** (top-right button) and set **115200** baud ([Arduino](https://docs.arduino.cc/software/ide-v2/tutorials/ide-v2-serial-monitor/)). Press the board's **EN** (reset) button ([Espressif](https://docs.espressif.com/projects/esp-dev-kits/en/latest/esp32/esp32-devkitc/user_guide.html)). Expect:

   ```
   # BLE: advertising as SensorGlove
   ```

6. **Recalibrate** after this first flash: hold **BOOT** for 1 s (open hand, then fist), type `c` in the Serial Monitor, or press **Calibrate** in the app.

## Optional: old Wi-Fi web page

Off by default. To run it alongside Bluetooth, in the `glove_config.h` tab change `#define GLOVE_ENABLE_WIFI 0` to `1` and upload again. Join Wi-Fi `SensorGlove` (password `glove1234`) and open `http://192.168.4.1`.
