#include "Arduino.h"
#include "WiFi.h"
#include "Preferences.h"
unsigned long g_ms=0; int g_mv[40]; int g_btn=1; int g_led[40]; SerialC Serial; WiFiC WiFi;
std::map<std::string,std::vector<uint8_t>> Preferences::m;
#include "../glove_firmware/glove_firmware.ino"
#include <random>
std::mt19937 rng(2); std::normal_distribution<double> nz(0,3.0);
double bT=0,bI=0,drift=0; const double BASE[3]={7500,7800,7600}; const double GF[2]={0.06,-0.04};
void setMv(){ double b[2]={bT,bI}; for(int i=0;i<3;i++){double R=BASE[i]*(1+drift)*(i<2?1+GF[i]*b[i]:1); g_mv[PIN_ADC[i]]=(int)lround(3300*8200/(R+8200)+nz(rng));}
 g_mv[36]=(int)(rng()%3300); } // P35 floating (not wired)
void run(unsigned long ms){for(unsigned long t=0;t<ms;t+=5){g_ms+=5;setMv();loop();}}
void pose(double t,double i,unsigned long ms,const char*l){printf("--- %s\n",l);bT=t;bI=i;run(ms);}
int main(){Serial.quiet=true;setMv();setup();run(1000);
 Serial.in="c"; pose(0,0,4300,"cal open"); pose(1,1,5300,"cal fist"); pose(0,0,2000,"open");
 pose(0,1,2000,"index"); pose(0,0,1500,"open");
 pose(1,0,2000,"thumb"); pose(0,0,1500,"open");
 pose(1,1,2200,"both 2.2s then release -> pain"); pose(0,0,1500,"open");
 pose(1,1,1000,"both 1.0s then release -> nothing"); pose(0,0,1500,"open");
 pose(1,0,800,"thumb 0.8s -> nothing"); pose(0,0,1500,"open");
 pose(1,1,4500,"both 4.5s -> emergency only"); pose(0,0,1500,"release (no pain expected)");
 printf("emergency=%d\n",emergencyActive); Serial.in="a"; run(50); printf("after ack: %d\n",emergencyActive);
 handleData(); FILE*f=fopen("d2.json","w");fputs(server.last.c_str(),f);fclose(f);}
