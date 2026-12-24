# Upload firmware 2.0.0 (Arduino IDE 2.3.8)

1. **Core**: open **Boards Manager** (board icon in the left bar), find **esp32** by Espressif Systems, and check that version **4.0.0** is installed. If not, choose 4.0.0 in the version list and click **Install** ([Arduino](https://docs.arduino.cc/software/ide-v2/tutorials/ide-v2-board-manager/)). If esp32 is not listed, first add `https://espressif.github.io/arduino-esp32/package_esp32_index.json` under *Additional Board Manager URLs* in Preferences ([Espressif](https://github.com/espressif/arduino-esp32/blob/4.0.0/docs/en/installing.rst)). No extra libraries are needed.
2. Get the code: open [the repository page](https://github.com/sagar26s/sensor-glove-ios), click **Code > Download ZIP** ([GitHub](https://docs.github.com/en/repositories/working-with-files/using-files/downloading-source-code-archives)) and unzip it. Open `firmware/glove_firmware/glove_firmware.ino` from the unzipped folder. The other files in that folder open as tabs; keep them together.
3. Connect the board by USB. Choose **Tools > Board > esp32 > NodeMCU-32S**, select the port, and leave every other setting at its default.
4. Click **Upload** (arrow button) ([Arduino](https://docs.arduino.cc/software/ide-v2/tutorials/getting-started/ide-v2-uploading-a-sketch/)).
5. Open **Serial Monitor** (top-right button) and set **115200** baud ([Arduino](https://docs.arduino.cc/software/ide-v2/tutorials/ide-v2-serial-monitor/)). Press the board's **EN** (reset) button ([Espressif](https://docs.espressif.com/projects/esp-dev-kits/en/latest/esp32/esp32-devkitc/user_guide.html)). Expect this line (readings follow 10 times a second, so scroll up to find it):

   ```
   # BLE: advertising as SensorGlove
   ```

6. The saved calibration is kept. Re-zero with the hand open each time the glove goes on: short press on **BOOT**, or **Re-zero** in the app. If the Serial Monitor says `Not calibrated`, hold **BOOT** for 1 s (open hand, then fist). Open the hand as soon as `# Fist change` appears; a fist kept closed sends a message.

Settings are in `glove_config.h`; the measured resistor values `R_FIXED` and the pins `PIN_ADC` (thumb GPIO 34, index GPIO 35) are at the top of `glove_core.cpp`.

## Optional: old Wi-Fi web page

Off by default. It runs alongside Bluetooth:

1. In the `glove_config.h` tab change `#define GLOVE_ENABLE_WIFI 0` to `1`.
2. This build is too big for NodeMCU-32S. Choose board **ESP32 Dev Module** and **Tools > Partition Scheme > Huge APP (3MB No OTA/1MB SPIFFS)** ([board definitions, core 4.0.0](https://github.com/espressif/arduino-esp32/blob/4.0.0/boards.txt)), then upload.
3. Join Wi-Fi `SensorGlove` (password `glove1234`) and open `http://192.168.4.1`.
