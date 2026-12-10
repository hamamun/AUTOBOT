#!/usr/bin/env python3
"""Exercise actual Decision Update / watermark bodies under API stubs, not MT5."""
from pathlib import Path
import re,subprocess,tempfile
src=Path('Modules/Decision.mqh').read_text()
def body(signature):
 start=src.index(signature); b=src.index('{',start);depth=0
 for i in range(b,len(src)):
  if src[i]=='{': depth+=1
  if src[i]=='}':
   depth-=1
   if depth==0:return src[start:i+1]
 raise ValueError(signature)
update=body('void Update(CPerception &eye, CHunt &hunt, EClockState clk)')
update=update.replace('string br[];', 'vector<string> br(80);')
mark=body('void ObserveWatermark(')
stub=r'''
#include <string>
#include <vector>
#include <cassert>
#include <cmath>
#include <iostream>
using namespace std; using datetime=long; using EClockState=int;
const int CS_CLOSED=0, TIME_DATE=1,TIME_SECONDS=2,_Digits=2,DC_MINAGE=3; const double EMPTY_VALUE=1e100;
enum {J_BAR_TIME,J_CLOSE,J_PHASE,J_EXTRA}; string _Symbol="X";
string DoubleToString(double x,int){return to_string(x);} string TimeToString(long x,int){return to_string(x);} string IntegerToString(int x){return to_string(x);} int iBarShift(string,int,long){return 4;}
template<class T> int ArraySize(vector<T>&v){return v.size();} bool MathIsValidNumber(double x){return isfinite(x);} void Journal_Log(string,string,string){} string Journal_ForecastId(string,long,long){return "id";} void Journal_New(vector<string>&,string,string,string){} void Journal_Emit(vector<string>&){}
struct Rate{double open=0,close=0;long time=0;};struct Verdict{bool ready=true;};struct CPerception{Verdict v;int n=20;vector<Rate> r=vector<Rate>(20);vector<double> atr=vector<double>(20,1);};
struct CHunt{bool fireNow=false,fireBull=false;long fireT=0;};struct MqlTick{double bid,ask;};
struct F{bool live=true,trigged=true,markSeeded=false;int dirn=1,votes=3;string branch="BASE",grade="B",lastEvent,voteTxt,gateTxt,treeTxt,line;double entry=100,breakoutLevel=0,waterMark=100,markCandidate=0;long born=10,journalSeq=1,markBar=0;};
struct CDecision{F f;double lockEntry=100;int reversalState=0,reversalDir=0,tf=1;bool reversalActive=false;bool allowNew=true;long reversalBar=0,reversalRejection=0,breakoutJournalBar=0,lastFireUsed=0;string tfName="M5";bool declared=false;int run=0;
 bool barsOK=true; bool ValidDecisionBars(CPerception&){return barsOK;} void ReadInstruments(CPerception&){} void RunLive(CPerception&){run++;} void Persist(){} void Terminate(string s){f.live=false;f.lastEvent=s;} bool TryDeclare(CPerception&,CHunt&){return declared;}
 UPDATE
 MARK
};
'''.replace(' UPDATE',update).replace(' MARK',mark)
test=r'''
int main(){CPerception eye;eye.r[1]={100,98,13};eye.r[2]={100,99,12};CHunt h;
 CDecision d;d.reversalActive=true;d.f.breakoutLevel=100;d.Update(eye,h,1);assert(!d.f.live && d.lastFireUsed==13 && d.f.lastEvent.find("breakout failed")!=string::npos);
 CDecision off;off.f.breakoutLevel=100;off.Update(eye,h,1);assert(off.f.live && off.run==1);
 CDecision badBars;badBars.barsOK=false;badBars.reversalActive=true;badBars.f.breakoutLevel=100;badBars.Update(eye,h,1);assert(badBars.f.live && badBars.run==0);
 CDecision one;one.reversalActive=true;one.f.breakoutLevel=100;eye.r[2].time=10;one.Update(eye,h,1);assert(one.f.live);
 eye.r[2].time=12;CDecision r;r.reversalState=3;r.reversalDir=-1;r.reversalBar=13;r.reversalRejection=11;r.Update(eye,h,1);assert(!r.f.live && r.lastFireUsed==13);
 CDecision born;born.reversalState=3;born.reversalDir=-1;born.reversalBar=13;born.reversalRejection=10;born.Update(eye,h,1);assert(born.f.live);
 CDecision m;MqlTick q{101,101.1};m.ObserveWatermark(q,20);assert(m.f.waterMark==100);q={103,103.1};m.ObserveWatermark(q,20);assert(m.f.waterMark==100);q={101,101.1};m.ObserveWatermark(q,21);assert(m.f.waterMark==103);q={200,100};m.ObserveWatermark(q,22);assert(m.f.waterMark==103);
 CDecision s;s.f.dirn=-1;s.ObserveWatermark({98,98.1},20);s.ObserveWatermark({97,97.1},20);s.ObserveWatermark({99,99.1},21);assert(s.f.waterMark==97.1);
 CDecision pending;pending.f.trigged=false;pending.ObserveWatermark({110,111},20);assert(pending.f.waterMark==100 && pending.f.markBar==0);
 CDecision fill;fill.lockEntry=99;fill.ObserveWatermark({98,99},20);assert(fill.f.waterMark==99 && fill.f.markSeeded);
 CDecision resumed;resumed.f.markSeeded=true;resumed.f.markBar=20;resumed.f.markCandidate=105;resumed.ObserveWatermark({99,100},23);assert(resumed.f.waterMark==105);
 CDecision sell;sell.f.dirn=-1;sell.reversalActive=true;sell.f.breakoutLevel=100;eye.r[1]={100,102,13};eye.r[2]={100,101,12};sell.Update(eye,h,1);assert(!sell.f.live);
 cout<<"PASS: source lifecycle withdrawal, first-bar protection, and quote-only watermarks\n";}
'''
with tempfile.TemporaryDirectory() as tmp:
 p=Path(tmp)/'life.cpp';p.write_text(stub+test); exe=Path(tmp)/'life'
 subprocess.run(['g++','-std=c++17','-Wall','-Wextra','-Werror',str(p),'-o',str(exe)],check=True)
 subprocess.run([str(exe)],check=True)
