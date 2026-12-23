#pragma once
#include "Arduino.h"
#define WIFI_AP 2
struct WiFiC{void mode(int){} bool softAP(const char*,const char*){return true;} IPAddress softAPIP(){return IPAddress();}};
extern WiFiC WiFi;
