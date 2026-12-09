#!/usr/bin/env python3
"""Exercise the actual reversal module under C++ API stubs; not MT5."""
from pathlib import Path
import re, subprocess, tempfile
src=Path('Modules/Reversal.mqh').read_text()
src=re.sub(r'\bdouble\s+macd\[\],\s*atr\[\];','vector<double> macd, atr;',src)
src=src.replace('v.detail="rejection="+', 'v.detail=string("rejection=")+')
src=src.replace('hunt.sEvent="FIRED: "+', 'hunt.sEvent=string("FIRED: ")+')
dec=Path('Modules/Decision.mqh').read_text()
start=dec.index('bool ValidDecisionBars('); brace=dec.index('{',start); depth=0
for i in range(brace,len(dec)):
    if dec[i]=='{': depth+=1
    elif dec[i]=='}':
        depth-=1
        if depth==0:
            decision_guard=dec[start:i+1];break
stubs=r'''
#include <vector>
#include <string>
#include <cmath>
#include <algorithm>
#include <cassert>
#include <iostream>
using namespace std;
using datetime=long; using ENUM_TIMEFRAMES=int; using EClockState=int;
const int INVALID_HANDLE=-1, PRICE_CLOSE=0, EMPTY_VALUE=999999, TIME_DATE=1, TIME_SECONDS=2, DC_ER_W=12;
const int CS_CLOSED=0, SYMBOL_SPREAD=1, CLR_UP=1, CLR_DN=2;
const double HN_SPREAD=.1, HN_AT=.5, _Point=.01; int _Digits=2; string _Symbol="X";
struct Rate {double open=100,high=101,low=99,close=100; datetime time=0;}; using MqlRates=Rate;
struct Verdict {bool ready=true;int dir=0,jitter=0;};
struct CPerception {Verdict v;int n=20,nHi=2,nLo=2;vector<Rate> r=vector<Rate>(20);vector<double> atr=vector<double>(20,2),swHiP=vector<double>(10),swLoP=vector<double>(10);vector<int> swHiB=vector<int>(10),swLoB=vector<int>(10);};
struct CHunt {int tf=1,coolBars=0,ce=0;bool fireNow=false,fireBull=false,hasFire=false,coolOn=false;datetime fireT=0,coolT=0;double fireLvl=0,coolLvl=0;string tfName="M5",fireTrig,sEvent,lastKey;};
int failCreation=0, macdCalls=0; int iMACD(string,int,int,int,int,int){macdCalls++;return failCreation ? INVALID_HANDLE : 1;} int iATR(string,int,int){return 2;}
template<class T> int ArraySize(vector<T>&a){return a.size();} template<class T> void ArraySetAsSeries(vector<T>&,bool){}
int mode=1; // -1 falling momentum, +1 rising, 0 missing, 2 zero ATR
int CopyBuffer(int h,int,int,int n,vector<double>&out){if(mode==0)return 0;out.resize(n);for(int i=0;i<n;i++)out[i]=(h==2 ? (mode==2 ? 0 : 1) : (mode<0 ? -1.0 : 1.0)*(n-i));return n;}
bool MathIsValidNumber(double x){return isfinite(x);} double MathAbs(double a){return abs(a);} double MathMax(double a,double b){return max(a,b);} double MathMin(double a,double b){return min(a,b);}
string DoubleToString(double d,int){return to_string(d);} string TimeToString(datetime d,int){return to_string(d);} int iBarShift(string,int,datetime){return 1;} long spread=1; long SymbolInfoInteger(string,int){return spread;}
void Journal_Log(string,string,string){}
'''
tests=r'''
CPerception sell(){CPerception e;for(int i=0;i<20;i++)e.r[i].time=100-i; e.swHiP[0]=110;e.swHiP[1]=105;e.swLoP[0]=100;e.swLoP[1]=95;e.swHiB[0]=8;e.swHiB[1]=13;e.swLoB[0]=9;e.swLoB[1]=14;
 e.r[2]={109,112,107,108,98}; e.r[1]={108,109,105,106,99}; return e;}
CPerception invert(CPerception a){ for(auto &r:a.r){double h=r.high,l=r.low;r.open=200-r.open;r.close=200-r.close;r.high=200-l;r.low=200-h;} auto p=a.swHiP;a.swHiP=a.swLoP;a.swLoP=p;auto b=a.swHiB;a.swHiB=a.swLoB;a.swLoB=b;for(double &x:a.swHiP)x=200-x;for(double &x:a.swLoP)x=200-x;return a;}
int main(){
 CReversal x; x.Configure(1); auto a=sell(); mode=-1;x.Update(a);assert(x.v.state==3 && x.v.dir==-1 && x.v.momentum==-1); assert(x.v.level==107); assert(abs(x.v.macdv+12000)<1e-8 && abs(x.v.signal+11600)<1e-6);
 CReversal y;y.Configure(1);auto b=invert(a);mode=1;y.Update(b);assert(y.v.state==3 && y.v.dir==1 && y.v.momentum==1 && y.v.level==93);
 // Momentum opposition leaves a developing candle story unless the older
 // structural swing has broken. Missing or zero ATR never invents a vote.
 CReversal z;z.Configure(1);mode=1;z.Update(a);assert(z.v.state==2 && z.v.dir==-1);
 CReversal m;m.Configure(1);mode=0;m.Update(a);assert(m.v.state==2 && !m.v.momentumReady);
 mode=2; CReversal zero;zero.Configure(1);zero.Update(a);assert(!zero.v.momentumReady);
 // A stronger structure break confirms without an available indicator.
 auto structural=a;structural.r[1].low=96;structural.r[1].close=98;mode=0;CReversal q;q.Configure(1);q.Update(structural);assert(q.v.state==3);
 // Current bar is never read; fresh rejection alone is only warning.
 auto warn=a;warn.r[1]=warn.r[2];warn.r[1].time=99;mode=-1;CReversal w;w.Configure(1);w.Update(warn);assert(w.v.state==1);
 auto nofollow=a;nofollow.r[1].close=108;CReversal p;p.Configure(1);p.Update(nofollow);assert(p.v.state==1);
 // History pivots confirmed only at/after the rejection are not used.
 auto caus=a;caus.swHiB[0]=3;caus.swHiB[1]=4;CReversal c;c.Configure(1);c.Update(caus);assert(c.v.state==0);
 auto invalid=a;invalid.r[1].close=113;invalid.r[1].high=114;CReversal t;t.Configure(1);t.Update(invalid);assert(t.v.state!=3);
 auto corrupt=a;corrupt.r[1].close=0;CReversal bad;bad.Configure(1);bad.lastBar=98;bad.Update(corrupt);assert(!bad.v.dataReady && bad.v.state==0 && !ValidDecisionBars(corrupt));corrupt.r[1]=a.r[1];bad.Update(corrupt);assert(bad.v.dataReady && bad.v.state==3 && bad.v.actionable && ValidDecisionBars(corrupt));
 auto oldbad=a;oldbad.r[13].high=0;assert(!ValidDecisionBars(oldbad));auto badatr=a;badatr.atr[1]=EMPTY_VALUE;assert(!ValidDecisionBars(badatr));
 auto impossible=a;impossible.r[1].low=200;CReversal broken;broken.Configure(1);broken.Update(impossible);assert(!broken.v.dataReady);
 failCreation=1;CReversal retry;retry.Configure(1);retry.lastBar=98;retry.Update(a);int tried=macdCalls;assert(!retry.v.momentumReady);retry.Update(a);assert(macdCalls==tried);failCreation=0;auto next=a;next.r[1].time=100;next.r[2].time=99;retry.Update(next);assert(retry.v.momentumReady && retry.v.actionable);
 // Order opportunities preserve spread, chop, H4 and cooldown gates.
 CHunt h;CPerception tide;mode=-1;CReversal fire;fire.Configure(1);fire.Update(a);Reversal_Offer(fire.v,a,tide,h,1);assert(!h.fireNow); fire.lastBar=95;fire.Update(a);assert(!fire.v.actionable); fire.lastBar=98;fire.Update(a);Reversal_Offer(fire.v,a,tide,h,1);assert(h.fireNow && !h.fireBull);
 CHunt h2;tide.v.dir=1;Reversal_Offer(fire.v,a,tide,h2,1);assert(!h2.fireNow);tide.v.dir=0;spread=100;Reversal_Offer(fire.v,a,tide,h2,1);assert(!h2.fireNow);spread=1;a.v.jitter=5;Reversal_Offer(fire.v,a,tide,h2,1);assert(!h2.fireNow);a.v.jitter=0;h2.coolOn=true;h2.coolBars=3;h2.coolLvl=fire.v.level;Reversal_Offer(fire.v,a,tide,h2,1);assert(!h2.fireNow);
 cout<<"PASS: source reversal symmetry, causality, readiness, vote and opportunity gates\n";
}
'''
with tempfile.TemporaryDirectory() as tmp:
    p=Path(tmp)/'rev.cpp'; p.write_text(stubs+src+decision_guard+tests)
    exe=Path(tmp)/'rev'
    subprocess.run(['g++','-std=c++17','-Wall','-Wextra','-Werror',str(p),'-o',str(exe)],check=True)
    subprocess.run([str(exe)],check=True)
