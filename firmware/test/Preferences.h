#pragma once
#include "Arduino.h"
#include <map>
#include <vector>
struct Preferences{ static std::map<std::string,std::vector<uint8_t>> m;
 bool begin(const char*,bool){return true;} void end(){}
 bool isKey(const char*k){return m.count(k);} size_t getBytesLength(const char*k){return m.count(k)?m[k].size():0;}
 size_t putBytes(const char*k,const void*v,size_t n){m[k].assign((const uint8_t*)v,(const uint8_t*)v+n);return n;}
 size_t getBytes(const char*k,void*v,size_t n){memcpy(v,m[k].data(),n);return n;}
 size_t putBool(const char*k,bool v){m[k]={(uint8_t)v};return 1;} bool getBool(const char*k,bool d){return m.count(k)?m[k][0]:d;} };
