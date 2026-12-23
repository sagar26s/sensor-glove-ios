// glove_web.cpp - the caregiver web page (Wi-Fi fallback).
#include "glove_config.h"
#if GLOVE_ENABLE_WIFI
#include <math.h>
#include "glove_core.h"
#include "glove_web.h"

WebServer server(80);

// ===================== caregiver web page =====================
const char PAGE[] PROGMEM = R"rawliteral(<!DOCTYPE html>
<html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Sensor Glove</title>
<style>
body{font-family:system-ui,sans-serif;margin:0;background:#f4f5f7;color:#1d1f23}
header{background:#1f3b57;color:#fff;padding:14px 16px;font-size:18px;font-weight:600}
.card{background:#fff;margin:12px;padding:14px;border-radius:12px;box-shadow:0 1px 3px rgba(0,0,0,.08)}
.msg{font-size:28px;font-weight:700;text-align:center;padding:8px 0}
.sub{color:#666;font-size:13px;text-align:center}
.row{display:flex;align-items:center;margin:10px 0}
.lbl{width:64px;font-size:14px}
.bar{flex:1;height:18px;background:#e6e8eb;border-radius:9px;overflow:hidden}
.fill{height:100%;background:#3b82c4;width:0;transition:width .15s}
.fill.on{background:#2e9e5b}
.val{width:100px;text-align:right;font-size:12px;color:#555}
button{font-size:15px;padding:10px 12px;border:0;border-radius:8px;background:#1f3b57;color:#fff;margin:4px}
button.alt{background:#6b7280}
ul{list-style:none;padding:0;margin:6px 0 0}
li{padding:8px 0;border-bottom:1px solid #eee;font-size:15px}
li.e{color:#b91c1c;font-weight:700}
.t{color:#888;font-size:12px;margin-right:8px}
.warn{color:#b45309}
#alarm{display:none;position:fixed;inset:0;background:#b91c1c;color:#fff;text-align:center;padding-top:28vh;font-size:32px;font-weight:800;z-index:9}
#alarm button{background:#fff;color:#b91c1c;font-size:20px;margin-top:30px;padding:16px 28px}
</style></head><body>
<header>Sensor Glove &middot; caregiver view</header>
<div class="card"><div class="msg" id="cur">&mdash;</div><div class="sub" id="status">connecting&hellip;</div>
<div class="bar" style="margin-top:10px;height:8px"><div class="fill" id="hold"></div></div></div>
<div class="card" id="fingers"></div>
<div class="card"><b>Messages</b><ul id="log"></ul></div>
<div class="card">
<button onclick="cal('full')">Calibrate (open, then fist)</button>
<button class="alt" onclick="cal('zero')">Re-zero (open hand)</button>
<button class="alt" id="snd" onclick="enableSound()">Enable alarm sound</button>
<div class="sub" id="raw" style="margin-top:8px"></div></div>
<div id="alarm">EMERGENCY<br><span style="font-size:18px;font-weight:400">The patient is asking for help</span><br>
<button onclick="ack()">Acknowledge</button></div>
<script>
const names=['Thumb','Index'];
const gtext={none:'\u2014',water:'Water',washroom:'Washroom',both:'Pain \u2026 (keep holding = emergency)'};
const cstext=['','Hold the hand OPEN\u2026','Get ready: make a FIST','Hold the FIST\u2026'];
let lastId=0,first=true,ctx=null,beepT=null;
const fd=document.getElementById('fingers');
names.forEach((n,i)=>{fd.innerHTML+=`<div class="row"><div class="lbl">${n}</div><div class="bar"><div class="fill" id="b${i}"></div></div><div class="val" id="v${i}"></div></div>`;});
function enableSound(){ctx=new (window.AudioContext||window.webkitAudioContext)();document.getElementById('snd').textContent='Alarm sound on';}
function beep(){if(!ctx)return;const o=ctx.createOscillator(),g=ctx.createGain();o.frequency.value=880;g.gain.value=0.3;o.connect(g);g.connect(ctx.destination);o.start();o.stop(ctx.currentTime+0.4);}
function cal(m){fetch('/cal?mode='+m);}
function ack(){fetch('/ack');}
function tm(age){return new Date(Date.now()-age*1000).toLocaleTimeString([],{hour:'2-digit',minute:'2-digit',second:'2-digit'});}
async function tick(){
 try{
  const d=await (await fetch('/data')).json();
  document.getElementById('status').textContent=cstext[d.cs]||(d.cal<2?'Not calibrated \u2013 press Calibrate':'Ready');
  document.getElementById('cur').textContent=gtext[d.g]||'\u2014';
  document.getElementById('hold').style.width=(d.hold*100)+'%';
  for(let i=0;i<2;i++){
   const s=Math.max(0,Math.min(1,d.score[i]||0));const b=document.getElementById('b'+i);
   b.style.width=(s*100)+'%';b.className='fill'+(d.bent[i]?' on':'');
   document.getElementById('v'+i).innerHTML=(d.weak[i]?'<span class="warn">weak </span>':'')+(d.r[i]===null?'no signal':d.r[i].toFixed(2)+' k\u03A9');
  }
  document.getElementById('raw').textContent=d.useref?('Wrist reference: '+(d.r[2]===null?'no signal':d.r[2].toFixed(2)+' k\u03A9')):'Wrist reference: not used';
  const ul=document.getElementById('log');
  d.log.slice().reverse().forEach(e=>{
   if(e.id>lastId){
    const li=document.createElement('li');if(e.e)li.className='e';
    li.innerHTML=`<span class="t">${tm(e.a)}</span>${e.m}`;ul.prepend(li);lastId=e.id;
    if(!first&&navigator.vibrate)navigator.vibrate(e.e?[600,200,600,200,600]:200);
   }});
  first=false;
  const al=document.getElementById('alarm');
  if(d.emg){al.style.display='block';if(!beepT)beepT=setInterval(()=>{beep();if(navigator.vibrate)navigator.vibrate(400);},1000);}
  else{al.style.display='none';if(beepT){clearInterval(beepT);beepT=null;}}
 }catch(err){document.getElementById('status').textContent='Connection lost \u2013 retrying\u2026';}
 setTimeout(tick,250);
}
tick();
</script></body></html>)rawliteral";

// ===================== web handlers =====================
String num(float v, int d) {
  if (isnan(v) || isinf(v)) return "null";
  return String(v, d);
}

void handleRoot() {
  server.send(200, "text/html", PAGE);
}

void handleData() {
  String j;
  j.reserve(1200);
  j += "{\"cal\":";  j += calFistDone ? 2 : (calOpenDone ? 1 : 0);
  j += ",\"cs\":";   j += (int)calState;
  j += ",\"useref\":"; j += USE_REFERENCE ? 1 : 0;
  j += ",\"r\":[";
  for (int i = 0; i < NCH; i++) { if (i) j += ","; j += num(rNow[i] / 1000.0f, 2); }
  j += "],\"pct\":[";
  for (int f = 0; f < NF; f++) { if (f) j += ","; j += num(corrNow[f], 2); }
  j += "],\"score\":[";
  for (int f = 0; f < NF; f++) { if (f) j += ","; j += num(score[f], 2); }
  j += "],\"bent\":[";
  for (int f = 0; f < NF; f++) { if (f) j += ","; j += bent[f] ? "1" : "0"; }
  j += "],\"weak\":[";
  for (int f = 0; f < NF; f++) { if (f) j += ","; j += weak[f] ? "1" : "0"; }
  j += "],\"g\":\"";   j += G_NAME[candG];
  j += "\",\"hold\":"; j += String(holdFrac, 2);
  j += ",\"emg\":";    j += emergencyActive ? 1 : 0;
  j += ",\"log\":[";
  int shown = 0;
  for (uint32_t k = 0; k < logCount && shown < 8; k++) {
    const LogItem &it = logBuf[(logCount - 1 - k) % LOG_N];
    if (shown) j += ",";
    j += "{\"id\":";   j += (unsigned long)it.id;
    j += ",\"m\":\"";  j += it.msg;
    j += "\",\"e\":";  j += it.emg ? 1 : 0;
    j += ",\"a\":";    j += (unsigned long)((millis() - it.t) / 1000);
    j += "}";
    shown++;
  }
  j += "]}";
  server.send(200, "application/json", j);
}

void handleCal() {
  if (server.arg("mode") == "zero") startCal(false);
  else startCal(true);
  server.send(200, "text/plain", "ok");
}

void handleAck() {
  acknowledge();
  server.send(200, "text/plain", "ok");
}

// ===================== start / poll =====================
void webBegin() {
  WiFi.mode(WIFI_AP);
  if (!WiFi.softAP(AP_SSID, AP_PASS)) Serial.println("# Wi-Fi hotspot failed to start");
  server.on("/", handleRoot);
  server.on("/data", handleData);
  server.on("/cal", handleCal);
  server.on("/ack", handleAck);
  server.begin();
}

void webLoop() {
  server.handleClient();
}
#endif
