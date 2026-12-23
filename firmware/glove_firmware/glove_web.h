// glove_web.h - optional Wi-Fi hotspot + web page (GLOVE_ENABLE_WIFI = 1).
#pragma once
#include "glove_config.h"
#if GLOVE_ENABLE_WIFI
#include <WiFi.h>
#include <WebServer.h>

void webBegin();
void webLoop();
extern WebServer server;
void handleData();
#endif
