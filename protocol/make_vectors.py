#!/usr/bin/env python3
# Reference generator for protocol/test_vectors.json (planner-owned, normative). Run: python3 protocol/make_vectors.py
import json, struct, math
def clamp(v,lo,hi): return max(lo,min(hi,v))
def rnd(x): return int(math.floor(x+0.5)) if x>=0 else -int(math.floor(-x+0.5))  # lround semantics
def enc_state(i):
    f=0
    for bit,k in [(0,'calOpenDone'),(1,'calFistDone'),(2,'emergencyActive'),(3,'thumbBent'),(4,'indexBent'),(5,'thumbWeak'),(6,'indexWeak'),(7,'useReference')]:
        if i[k]: f|=1<<bit
    hold=clamp(rnd(i['holdFrac']*100),0,100)
    sc=[clamp(rnd(s*1000),-32768,32767) for s in (i['scoreThumb'],i['scoreIndex'])]
    rr=[]
    for r in (i['rThumbOhm'],i['rIndexOhm']):
        rr.append(0xFFFF if r is None else clamp(rnd(r/10),0,65534))
    b=struct.pack('<BBBBBBhhHHHI',1,f,i['calState'],i['gesture'],hold,i['calPct'],sc[0],sc[1],rr[0],rr[1],i['bootId'],i['lastSeq'])
    assert len(b)==20
    d=dict(version=1,calOpenDone=i['calOpenDone'],calFistDone=i['calFistDone'],emergencyActive=i['emergencyActive'],
           thumbBent=i['thumbBent'],indexBent=i['indexBent'],thumbWeak=i['thumbWeak'],indexWeak=i['indexWeak'],useReference=i['useReference'],
           calState=i['calState'],gesture=i['gesture'],holdPct=hold,calPct=i['calPct'],thumbScoreMilli=sc[0],indexScoreMilli=sc[1],
           thumbOhms=None if rr[0]==0xFFFF else rr[0]*10, indexOhms=None if rr[1]==0xFFFF else rr[1]*10,bootId=i['bootId'],lastEventSeq=i['lastSeq'])
    return b.hex(), d
base=dict(calOpenDone=False,calFistDone=False,emergencyActive=False,thumbBent=False,indexBent=False,thumbWeak=False,indexWeak=False,useReference=False,
          calState=0,gesture=0,holdFrac=0.0,calPct=0,scoreThumb=0.0,scoreIndex=0.0,rThumbOhm=7500.0,rIndexOhm=7800.0,bootId=0x1234,lastSeq=0)
states=[
 ("idle_uncalibrated",{}),
 ("calibrated_index_holding",dict(calOpenDone=True,calFistDone=True,indexBent=True,gesture=1,holdFrac=0.53,scoreThumb=0.012,scoreIndex=0.874,rThumbOhm=7512.0,rIndexOhm=7493.0,bootId=0xBEEF,lastSeq=2)),
 ("emergency_clamped_nosignal",dict(calOpenDone=True,calFistDone=True,emergencyActive=True,thumbBent=True,indexBent=True,thumbWeak=True,gesture=3,holdFrac=1.0,scoreThumb=-1.5,scoreIndex=40.0,rThumbOhm=None,rIndexOhm=700000.0,bootId=0x0001,lastSeq=70000)),
 ("calibrating_gap",dict(calOpenDone=True,calState=2,calPct=40,bootId=0xA5A5,lastSeq=5)),
 ("full_flags_fist_phase",dict(calOpenDone=True,calFistDone=True,thumbWeak=True,indexWeak=True,useReference=True,calState=3,calPct=100,scoreThumb=-0.0004,scoreIndex=0.0006,rThumbOhm=12346.0,rIndexOhm=4.0,bootId=0xFFFF,lastSeq=0xFFFFFFFF)),
]
out={"_comment":"NORMATIVE protocol v1 test vectors (see docs/pipeline/INTERFACES.md). Hex is lowercase, no spaces. 'input' = values fed to the firmware encoder (C++ encodeState/encodeEvent); 'decoded' = exact values the app decoder (Swift) must produce. Do not edit without updating INTERFACES.md and both implementations.",
     "protocolVersion":1,"state":[],"event":[],"command":[],"invalid":[]}
for n,o in states:
    i=dict(base); i.update(o); h,d=enc_state(i)
    out["state"].append({"name":n,"input":i,"hex":h,"decoded":d})
def enc_event(code,replay,boot,seq,age):
    return struct.pack('<BBBBHII',1,code,1 if replay else 0,0,boot,seq,age).hex()
for n,(c,r,b,s,a) in {"water_live":(1,False,0x1234,1,0),"washroom_live":(2,False,0x1234,2,1500),"pain_live":(3,False,0x1234,3,20),
    "emergency_replayed":(4,True,0xBEEF,300,125000),"emergency_ack":(5,False,0xBEEF,301,42),"unknown_code_9":(9,False,0x0102,0x01020304,0xFFFFFFFF)}.items():
    out["event"].append({"name":n,"input":{"code":c,"replay":r,"bootId":b,"seq":s,"ageMs":a},"hex":enc_event(c,r,b,s,a),
        "decoded":{"version":1,"code":c,"replay":r,"bootId":b,"seq":s,"ageMs":a}})
for n,op,after,h in [("calibrate_full",1,None,"01"),("re_zero",2,None,"02"),("ack_emergency",3,None,"03"),
                    ("replay_after_0",4,0,"04"+struct.pack('<I',0).hex()),("replay_after_258",4,258,"04"+struct.pack('<I',258).hex()),
                    ("replay_after_max",4,0xFFFFFFFF,"04"+struct.pack('<I',0xFFFFFFFF).hex())]:
    out["command"].append({"name":n,"op":op,"afterSeq":after,"hex":h})
inv=[("command","empty",""),("command","op_zero","00"),("command","op_unknown_05","05"),("command","op_ff","ff"),("command","cal_full_with_extra_byte","0100"),
     ("command","ack_with_extra_byte","0300"),("command","replay_too_short","040100"),("command","replay_too_long","040000000000"),
     ("state","state_too_short",out["state"][0]["hex"][:-2]),("state","state_too_long",out["state"][0]["hex"]+"00"),
     ("state","state_bad_version","02"+out["state"][0]["hex"][2:]),("state","state_bad_calstate","0100"+"04"+out["state"][0]["hex"][6:]),
     ("state","state_bad_gesture","010000"+"06"+out["state"][0]["hex"][8:]),
     ("event","event_too_short",out["event"][0]["hex"][:-2]),("event","event_bad_version","00"+out["event"][0]["hex"][2:])]
for k,n,h in inv: out["invalid"].append({"kind":k,"name":n,"hex":h})
json.dump(out,open(__import__('os').path.join(__import__('os').path.dirname(__import__('os').path.abspath(__file__)),'test_vectors.json'),'w'),indent=2)
for s in out["state"]: print(s["name"],s["hex"])
for s in out["event"]: print(s["name"],s["hex"])
for s in out["command"]: print(s["name"],s["hex"])
