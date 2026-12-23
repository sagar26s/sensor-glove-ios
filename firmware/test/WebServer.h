#pragma once
#include "Arduino.h"
#include <map>
struct WebServer{ typedef void(*H)(); std::map<std::string,H> h; std::string last, argv;
 WebServer(int){} void on(const char*p,H f){h[p]=f;} void begin(){} void handleClient(){}
 void send(int,const char*,const char*c){last=c;} void send(int,const char*,const String&c){last=c.s;}
 String arg(const char*){return String(argv);} };
