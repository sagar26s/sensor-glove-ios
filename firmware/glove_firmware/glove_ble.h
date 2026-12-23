// glove_ble.h - Bluetooth LE GATT server (arduino-esp32 4.0.0 BLE library).
#pragma once

void bleBegin();   // start the server and advertising; call after gloveBegin()
void bleLoop();    // run queued commands, publish STATE and EVENT; call from loop()
