#pragma once
#include <cstdio>
#include <cstdint>
#include <cstring>
#include <cmath>
#include <string>
#include <cstdarg>
#define PROGMEM
#define HIGH 1
#define LOW 0
#define OUTPUT 1
#define INPUT_PULLUP 2
typedef int adc_attenuation_t; const int ADC_11db=3;
extern unsigned long g_ms; inline unsigned long millis(){return g_ms;}
inline void delay(unsigned long d){g_ms+=d;}
extern int g_mv[40]; extern int g_btn; extern int g_led[40];
inline int32_t analogReadMilliVolts(uint8_t p){return g_mv[p];}
inline void analogReadResolution(uint8_t){} inline void analogSetAttenuation(adc_attenuation_t){}
inline void pinMode(int,int){} inline void digitalWrite(int p,int v){g_led[p]=v;} inline int digitalRead(int){return g_btn;}
class String { public: std::string s; String(){} String(const char*c):s(c){} String(const std::string&x):s(x){}
 String(float v,int d){char b[32];snprintf(b,32,"%.*f",d,v);s=b;} String(double v,int d){char b[32];snprintf(b,32,"%.*f",d,v);s=b;}
 void reserve(int){} String& operator+=(const char*c){s+=c;return *this;} String& operator+=(const String&o){s+=o.s;return *this;}
 String& operator+=(int v){s+=std::to_string(v);return *this;} String& operator+=(unsigned long v){s+=std::to_string(v);return *this;}
 bool operator==(const char*c)const{return s==c;} };
class IPAddress{public: const char* toString()const{return "192.168.4.1";}};
struct SerialC { std::string in;
 void begin(int){} int available(){return in.size();} char read(){char c=in[0];in.erase(0,1);return c;}
 void println(){puts("");} void println(const char*s){if(!quiet||s[0]=='#')puts(s);} void println(const IPAddress&a){puts(a.toString());}
 void print(const char*s){fputs(s,stdout);} void print(float v,int d){printf("%.*f",d,v);}
 void printf(const char*f,...){ if(quiet && f[0]!='#') return; va_list a;va_start(a,f);vprintf(f,a);va_end(a);} bool quiet=false; };
extern SerialC Serial;
