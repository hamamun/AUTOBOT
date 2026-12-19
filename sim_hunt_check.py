# Independent scenario simulator for Modules/Hunt.mqh (v5.18 logic, ported 1:1).
# v5.18: the 20-bar zone cooldown is GONE (the user's rule) - a fired zone may
# fire again on the next closed bar; the forecast's own life is what keeps the
# bot quiet, and a retired forecast frees the next candle (decision side).
# CONVENTION: scenarios list candles CHRONOLOGICALLY (oldest first, LAST = bar 1,
# the just-closed candle). The sim converts to MQL series order. Expected verdicts
# come from abb.md Ch4, NOT from the code.
import math
ATR=0.8; POINT=0.01; DIGITS=2; HN_AT=0.5; HN_SPREAD=0.10
EPS=1e-9
def dbl(x): return f"{x:.2f}"
class Verdict:
    def __init__(s, ready=True, dir=0, line="", jitter=0, health=1, intact=True,
                 ceilPx=0.0, floorPx=0.0):
        s.ready=ready; s.dir=dir; s.line=line; s.jitter=jitter
        s.health=health; s.intact=intact; s.ceilPx=ceilPx; s.floorPx=floorPx
class Eye:
    def __init__(s, chrono, verdict, swHiP, swLoP, atr=ATR, volavg=100):
        dicts=[{'o':o,'h':h,'l':l,'c':c,'tv':tv} for (o,h,l,c,tv) in chrono]
        s.r=[None]+dicts[::-1]           # chronological -> MQL series order
        s.v=verdict; s.swHiP=swHiP; s.swLoP=swLoP
        s.nHi=len(swHiP); s.nLo=len(swLoP); s.atr=[None,atr]; s.volAvg=volavg
class Hunt:
    def __init__(s, name, spread_pts, yH, yL):
        s.name=name; s.spread=spread_pts; s.yH=yH; s.yL=yL
        s.hasFire=False; s.fireT=0; s.fireLvl=0.0; s.lastKey=""
        s.journal=[]; s.watch=""; s.need=""; s.event=""
    def Update(s, eye, tide_dir, tide_ready=True, clk="OPEN", t=1):
        s.watch=s.need=s.event=""; s.fireNow=False
        v=eye.v
        if not v.ready: s.watch="warming up..."; return
        if clk=="CLOSED": s.watch="paused - market closed"; return
        atr=eye.atr[1]; c1=eye.r[1]['c']
        if s.spread*POINT >= HN_SPREAD*atr:
            s.watch=f"skip: spread blown out ({s.spread} pts)"; return
        if v.jitter>=5:
            s.watch=f"skip: chop veto (jitter {v.jitter}/10)"; return
        L=[]
        if v.dir>0 and eye.nHi>=1 and eye.nLo>=1:
            leg=eye.swHiP[0]-eye.swLoP[0]
            L+=[("HL line",eye.swLoP[0],1),("PB zone lo",eye.swHiP[0]-leg*0.618,1),
                ("PB zone hi",eye.swHiP[0]-leg*0.382,1)]
        if v.dir<0 and eye.nHi>=1 and eye.nLo>=1:
            leg=eye.swHiP[0]-eye.swLoP[0]
            L+=[("LH line",eye.swHiP[0],-1),("PB zone lo",eye.swLoP[0]+leg*0.382,-1),
                ("PB zone hi",eye.swLoP[0]+leg*0.618,-1)]
        if v.dir==0 and v.ceilPx>0 and v.floorPx>0:
            L+=[("ceiling",v.ceilPx,-1),("floor",v.floorPx,1)]
        if c1>0:
            grid=(10.0**math.floor(math.log(c1)/math.log(10)))/100.0
            base=math.floor(c1/grid)*grid
            c00=base if abs(c1-base)<=abs(c1-(base+grid)) else base+grid
            b50=base+0.5*grid
            c50=b50 if abs(c1-b50)<=abs(c1-(b50+grid)) else b50+grid
            if abs(c1-c00)<=HN_AT*atr+EPS: L.append(("round 00",c00,0))
            if abs(c1-c50)<=HN_AT*atr+EPS: L.append(("round 50",c50,0))
        if s.yH>0 and abs(c1-s.yH)<=HN_AT*atr+EPS: L.append(("yesterday high",s.yH,-1))
        if s.yL>0 and abs(c1-s.yL)<=HN_AT*atr+EPS: L.append(("yesterday low",s.yL,1))
        r=eye.r
        o1,h1,l1,cl1=r[1]['o'],r[1]['h'],r[1]['l'],r[1]['c']
        o2,h2,l2,cl2=r[2]['o'],r[2]['h'],r[2]['l'],r[2]['c']
        h3,l3=r[3]['h'],r[3]['l']; h4,l4=r[4]['h'],r[4]['l']; h5,l5=r[5]['h'],r[5]['l']
        rg1=h1-l1; bd1=abs(cl1-o1)
        wU1=h1-max(o1,cl1); wL1=min(o1,cl1)-l1; bd2=abs(cl2-o2)
        hammer= rg1>0 and bd1<=rg1/3 and wL1>=2*bd1
        star  = rg1>0 and bd1<=rg1/3 and wU1>=2*bd1
        bullEng= cl1>o1 and cl2<o2 and bd1>=bd2 and o1<=cl2 and cl1>=o2
        bearEng= cl1<o1 and cl2>o2 and bd1>=bd2 and o1>=cl2 and cl1<=o2
        inA=h2<=h3 and l2>=l3; inB=h3<=h4 and l3>=l4; inC=h4<=h5 and l4>=l5
        bullInBr=(inA and cl1>h3) or (inB and cl1>h4 and cl2<=h4 and cl2>=l4) or \
                 (inC and cl1>h5 and cl2<=h5 and cl2>=l5)
        bearInBr=(inA and cl1<l3) or (inB and cl1<l4 and cl2>=l4 and cl2<=h4) or \
                 (inC and cl1<l5 and cl2>=l5 and cl2<=h5)
        volOK= eye.volAvg>0 and r[1]['tv']>=1.2*eye.volAvg
        decBull= rg1>0 and bd1>=0.60*rg1 and wU1<=0.15*rg1 and wL1<=0.15*rg1 and \
                 cl1>o1 and v.dir>0 and v.health<=1 and volOK
        decBear= rg1>0 and bd1>=0.60*rg1 and wU1<=0.15*rg1 and wL1<=0.15*rg1 and \
                 cl1<o1 and v.dir<0 and v.health<=1 and volOK
        brLvl=0; brName=""; brSide=0
        if v.dir>0 and eye.nHi>=1 and cl1>eye.swHiP[0] and cl2<=eye.swHiP[0]:
            brLvl=eye.swHiP[0]; brName="HH"; brSide=1
        if v.dir<0 and eye.nLo>=1 and cl1<eye.swLoP[0] and cl2>=eye.swLoP[0]:
            brLvl=eye.swLoP[0]; brName="LL"; brSide=-1
        if v.dir==0 and v.ceilPx>0 and v.floorPx>0:
            if cl1>v.ceilPx and cl2<=v.ceilPx: brLvl=v.ceilPx; brName="ceiling"; brSide=1
            if cl1<v.floorPx and cl2>=v.floorPx: brLvl=v.floorPx; brName="floor"; brSide=-1
        twB=twT=False; a02=0.2*atr
        for i in range(1,7):
            for j in range(i+1,7):
                rgi=r[i]['h']-r[i]['l']; rgj=r[j]['h']-r[j]['l']
                if rgi<=0 or rgj<=0: continue
                wLi=min(r[i]['o'],r[i]['c'])-r[i]['l']; wLj=min(r[j]['o'],r[j]['c'])-r[j]['l']
                wUi=r[i]['h']-max(r[i]['o'],r[i]['c']); wUj=r[j]['h']-max(r[j]['o'],r[j]['c'])
                if abs(r[i]['l']-r[j]['l'])<=a02+EPS and wLi>=0.3*rgi and wLj>=0.3*rgj: twB=True
                if abs(r[i]['h']-r[j]['h'])<=a02+EPS and wUi>=0.3*rgi and wUj>=0.3*rgj: twT=True
        trig=""; bullSide=False
        for cond,nm,bs in [(hammer,"hammer",1),(star,"star",-1),
            (bullEng,"bullish engulfing",1),(bearEng,"bearish engulfing",-1),
            (bullInBr,"bullish inside-break",1),(bearInBr,"bearish inside-break",-1),
            (decBull,"decisive bull candle",1),(decBear,"decisive bear candle",-1),
            (twB,"bottom tweezer",1),(twT,"top tweezer",-1)]:
            if trig=="" and cond: trig=nm; bullSide=(bs==1); break
        nAt=0; wname=""; wprice=0.0
        for nm,lv,sd in L:
            if abs(c1-lv)<=HN_AT*atr+EPS:
                nAt+=1
                if wname=="": wname=nm; wprice=lv
        lvl=0.0; lname=""; matched=False
        if trig!="":
            want=1 if bullSide else -1
            for nm,lv,sd in L:
                if (sd==0 or sd==want) and abs(c1-lv)<=HN_AT*atr+EPS:
                    lvl=lv; lname=nm; matched=True; break
        if not matched and brLvl>0:
            dirOK=(v.dir>=0) if brSide>0 else (v.dir<=0)
            if dirOK:
                lvl=brLvl; lname=brName; matched=True
                trig=("bullish break of " if brSide>0 else "bearish break of ")+brName
                bullSide=(brSide>0)
        if matched:
            momentum=("inside-break" in trig) or ("decisive" in trig) or ("break of" in trig)
            tSide=1 if bullSide else -1
            if momentum and tide_ready and tide_dir!=0 and tide_dir!=tSide:
                matched=False
                s.watch="skip: against the H4 tide - pullbacks only (rejections still hunted)"
        if matched:
            gr="A" if nAt>=2 else "B"
            isBreak="break of" in trig          # T5 names its own level
            where="" if isBreak else " @ "+lname
            sameBar = (s.hasFire and t==s.fireT)
            if not sameBar:
                s.hasFire=True; s.fireT=t; s.fireLvl=lvl
                key=f"{s.name}|{trig}|{dbl(lvl)}"     # one journal row per episode
                if key!=s.lastKey:
                    s.lastKey=key
                    s.journal.append(f"{s.name}: {trig}{' ' if isBreak else ' at '+lname+' '}{dbl(lvl)} [{gr}]")
                s.fireNow=True
            s.event=f"FIRED: {trig}{where} {dbl(lvl)} [{gr}]"
        elif s.watch=="":
            s.lastKey=""                     # leaving the zone ends the fire episode
            if wname!="":
                dw={1:"UP",-1:"DOWN",0:"RANGE"}[v.dir]
                iw="edges" if v.dir==0 else ("intact" if v.intact else "BROKEN")
                s.watch=f"watching: {wname} {dbl(wprice)} ({dw}, {iw})"
                if "line" in wname or "PB zone" in wname:
                    s.need="need: rejection / engulfing / inside-break / tweezer"
                elif "ceiling" in wname or "floor" in wname:
                    s.need="need: pin / engulfing / tweezer at the edge"
                else:
                    s.need="need: rejection / break with the verdict"
            else:
                s.watch="no location in play"
R=[]
def check(n,g,e): R.append((n,"PASS" if e in g else "FAIL",g,e))
def J(h): return " | ".join(h.journal)
up=Verdict(dir=1,line="UP strong - young - intact - pullback normal",jitter=0,health=1,intact=True)
# S1: uptrend, pullback into the HL, hammer closes AT the HL -> FIRED [B]
e1=Eye([(5992.2,5992.8,5991.4,5992.4,100),(5991.8,5992.4,5990.9,5992.0,100),
        (5991.4,5992.0,5990.6,5991.8,100),(5991.0,5991.6,5990.4,5991.2,100),
        (5990.2,5990.9,5989.8,5990.5,100),(5990.4,5991.0,5989.6,5990.7,150)],
       up,swHiP=[6002.0],swLoP=[5990.4])
hA=Hunt("M15",5,6010.0,5989.0); hA.Update(e1,1,t=100)
check("S1 hammer at HL fires [B]",hA.event,"FIRED: hammer @ HL line 5990.40 [B]")
check("S1 journal row exact",J(hA),"M15: hammer at HL line 5990.40 [B]")
# S2 (v5.18, the user's rule): 3 bars later the same zone fires AGAIN - no
# 20-bar lock. The journal keeps ONE row for the episode (same zone+trigger).
b2=Eye([(5992.4,5993.0,5991.8,5992.6,100),(5992.0,5992.6,5991.4,5992.2,100),
        (5991.6,5992.2,5991.0,5991.8,100),(5991.2,5991.8,5990.6,5991.4,100),
        (5990.9,5991.5,5990.3,5991.1,100),(5990.6,5991.0,5989.5,5990.7,150)],
       up,swHiP=[6002.0],swLoP=[5990.4])
hA.Update(b2,1,t=103)
check("S2 the same zone fires again on a later bar (no 20-bar lock)",hA.event,
      "FIRED: hammer @ HL line 5990.40 [B]")
check("S2 the re-fire is offered to the decision",str(hA.fireNow),"True")
check("S2 journal keeps one row for the episode",str(len(hA.journal)),"1")
# S2b: a second call inside the SAME bar re-paints FIRED but never fires twice
hA.Update(b2,1,t=103)
check("S2b same bar never fires twice",str(hA.fireNow),"False")
check("S2b the fire bar keeps showing FIRED",hA.event,"FIRED: hammer @ HL line 5990.40 [B]")
# S2c: leaving the zone ends the episode - coming back journals a new row
far=Eye([(6000.4,6000.9,5999.6,6000.5,100),(6000.0,6000.5,5999.4,6000.2,100),
         (5999.6,6000.1,5999.0,5999.8,100),(5999.2,5999.8,5998.6,5999.4,100),
         (5998.9,5999.5,5998.3,5999.1,100),(5998.6,5999.0,5998.0,5998.7,150)],
        up,swHiP=[6002.0],swLoP=[5990.4])
hA.Update(far,1,t=104)
hA.Update(b2,1,t=105)
check("S2c re-entering the zone journals a new episode",str(len(hA.journal)),"2")
# S3/S4: downtrend, close breaks the LL; momentum trigger meets the FLOW gate
dn=Verdict(dir=-1,line="DOWN strong - young - intact - pullback normal",jitter=0,health=1,intact=True)
e3=Eye([(5986.6,5987.2,5986.0,5986.8,100),(5986.2,5986.8,5985.6,5986.4,100),
        (5985.8,5986.4,5985.2,5986.0,100),(5985.4,5985.9,5985.0,5985.2,100),
        (5985.2,5985.7,5984.8,5985.3,100),(5984.9,5985.4,5984.0,5984.5,150)],
       dn,swHiP=[6010.0],swLoP=[5985.0])
h3=Hunt("M5",5,6012.0,5984.0); h3.Update(e3,+1,t=200)
check("S3 momentum vs tide refused (message survives)",h3.watch,"skip: against the H4 tide")
check("S3 nothing fired",h3.event,"")
h4=Hunt("M5",5,6012.0,5984.0); h4.Update(e3,-1,t=200)
check("S4 structure break with tide fires",h4.event,"FIRED: bearish break of LL 5985.00 [B]")
# S5/S6: context skips
h5=Hunt("M15",30,6010.0,5989.0); h5.Update(e1,1,t=100)
check("S5 spread skip",h5.watch,"skip: spread blown out (30 pts)")
e6=Eye([(5992.2,5992.8,5991.4,5992.4,100),(5991.8,5992.4,5990.9,5992.0,100),
        (5991.4,5992.0,5990.6,5991.8,100),(5991.0,5991.6,5990.4,5991.2,100),
        (5990.2,5990.9,5989.8,5990.5,100),(5990.4,5991.0,5989.6,5990.7,150)],
       Verdict(dir=1,line="UP weak",jitter=6,health=1,intact=True),swHiP=[6002.0],swLoP=[5990.4])
h6=Hunt("M15",5,6010.0,5989.0); h6.Update(e6,1,t=100)
check("S6 chop veto",h6.watch,"skip: chop veto (jitter 6/10)")
# S7: compression inside a mother bar, break at +3, AT a round 00 -> FLOW gate then FIRED
e7=Eye([(5998.0,6000.5,5997.0,5999.0,100),(5996.5,6000.0,5996.5,5997.0,100),
        (5996.6,5999.0,5996.6,5997.0,100),(5997.2,5998.5,5996.8,5997.4,100),
        (5997.0,5999.8,5996.4,5997.0,100),(5999.8,6000.9,5999.5,6000.3,160)],
       Verdict(dir=1,line="UP moderate - mature - intact - pullback normal",jitter=1,health=1,intact=True),
       swHiP=[6002.0],swLoP=[5990.4])
h7=Hunt("M15",5,6010.0,5989.0); h7.Update(e7,-1,t=300)
check("S7a inside-break vs tide refused",h7.watch,"skip: against the H4 tide")
h7b=Hunt("M15",5,6010.0,5989.0); h7b.Update(e7,1,t=300)
check("S7b inside-break fires at round 00",h7b.event,"FIRED: bullish inside-break @ round 00 6000.00 [B]")
# S8: range, double test at the ceiling, yesterday high stacks -> grade A
rgv=Verdict(dir=0,line="RANGE floor 5989.40 ceiling 6032.70 - 4 touches",jitter=0,health=1,intact=True,ceilPx=6032.7,floorPx=5989.4)
e8=Eye([(6030.6,6031.4,6030.2,6030.8,100),(6031.0,6031.8,6030.6,6031.2,100),
        (6031.4,6032.2,6031.05,6031.6,100),(6031.8,6032.6,6031.30,6032.0,100),
        (6032.2,6032.8,6031.55,6032.4,100),(6031.9,6032.9,6031.8,6032.4,150)],
       rgv,swHiP=[6032.7,6032.6],swLoP=[5989.4])
h8=Hunt("M15",5,6032.5,5989.0); h8.Update(e8,1,t=400)
check("S8 tweezer + stacked location [A]",h8.event,"FIRED: top tweezer @ ceiling 6032.70 [A]")
# S9: mid-leg, no location near, no trigger -> silence
e9=Eye([(5995.0,5995.6,5994.6,5995.2,100),(5995.2,5995.8,5994.8,5995.4,100),
        (5995.4,5996.0,5995.0,5995.6,100),(5995.5,5996.1,5995.1,5995.7,100),
        (5995.6,5996.1,5995.3,5995.8,100),(5995.7,5996.2,5995.4,5996.0,100)],
       up,swHiP=[6002.0],swLoP=[5990.4])
h9=Hunt("M15",5,6010.0,5989.0); h9.Update(e9,1,t=500)
check("S9 no location -> silence",h9.watch,"no location in play")
# S10: price AT the HL but an ordinary candle -> the WAIT (watching + need)
e10=Eye([(5992.0,5992.6,5991.6,5992.4,100),(5991.6,5992.2,5991.2,5992.0,100),
        (5991.2,5991.8,5990.8,5991.6,100),(5990.8,5991.4,5990.4,5991.2,100),
        (5990.6,5991.0,5990.2,5990.9,100),(5990.4,5991.0,5990.0,5990.8,100)],
        up,swHiP=[6002.0],swLoP=[5990.4])
h10=Hunt("M15",5,6010.0,5989.0); h10.Update(e10,1,t=600)
check("S10 watching names the line",h10.watch,"watching: HL line 5990.40 (UP, intact)")
check("S10 need-row names the triggers",h10.need,"need: rejection / engulfing / inside-break / tweezer")
# S11/S12: honest idle states
h11=Hunt("M15",5,6010.0,5989.0)
h11.Update(Eye([(5990,5991,5989,5990.5,100)],Verdict(ready=False),swHiP=[],swLoP=[]),1,t=700)
check("S11 warming up",h11.watch,"warming up...")
h12=Hunt("M15",5,6010.0,5989.0); h12.Update(e1,1,clk="CLOSED",t=800)
check("S12 market closed pause",h12.watch,"paused - market closed")
allok=True
for n,v,g,e in R:
    allok &= (v=="PASS")
    print(f"  {v:<5} {n:<44} -> {g[:76]}")
print("\n  FIRES journaled: S1, S4, S7b, S8 (+S2c re-entry) | no zone cooldown: a fired zone may fire on the next bar")
print("  SIMULATION VERDICT:", "ALL CHECKS PASS - THE HUNT BEHAVES EXACTLY AS THE CONTRACT SAYS" if allok else "MISMATCH - SEE ABOVE")
