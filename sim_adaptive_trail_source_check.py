#!/usr/bin/env python3
"""Exercise actual adaptive Decision source with MT5 API stubs, not MetaEditor."""
from pathlib import Path
import subprocess, tempfile
s=Path('Modules/Decision.mqh').read_text()
def method(signature):
    start=s.index(signature); b=s.index('{', start); depth=0
    for i in range(b,len(s)):
        if s[i]=='{': depth+=1
        elif s[i]=='}':
            depth-=1
            if depth==0: return s[start:i+1]
    raise ValueError(signature)
capture=method('void CaptureAdaptiveBasis(')
trail=method('void AdaptiveTrail(').replace('string jr[];', 'vector<string> jr(100);')
stub=r'''
#include <string>
#include <vector>
#include <cmath>
#include <algorithm>
#include <cassert>
#include <iostream>
using namespace std;
const double EMPTY_VALUE=1e100, _Point=.01; const int _Digits=2;
const int SYMBOL_TRADE_TICK_SIZE=1,SYMBOL_TRADE_STOPS_LEVEL=2,SYMBOL_TRADE_FREEZE_LEVEL=3;
enum {J_OLD_SL,J_WANT_SL,J_STOP_CANDIDATE,J_ATR,J_WATER,J_BID,J_ASK,J_PHASE,J_EXTRA};
string _Symbol="X"; double tickSize=.01; long stopLevel=0,freezeLevel=0;
bool MathIsValidNumber(double x){return isfinite(x);} double MathAbs(double x){return abs(x);}
double MathMin(double x,double y){return min(x,y);} double MathMax(double x,double y){return max(x,y);}
double MathFloor(double x){return floor(x);} double MathCeil(double x){return ceil(x);}
double NormalizeDouble(double x,int){return round(x*100)/100;}
double SymbolInfoDouble(string,int){return tickSize;} long SymbolInfoInteger(string,int x){return x==SYMBOL_TRADE_STOPS_LEVEL?stopLevel:freezeLevel;}
string DoubleToString(double x,int){return to_string(x);} string Journal_Quote(double x){return to_string(x);}
void Journal_Log(string,string,string){} void Journal_New(vector<string>&,string,string,string){} void Journal_Emit(vector<string>&){}
string Journal_ForecastId(string,long,long){return "id";}
struct MqlTick{double bid,ask;}; struct Verdict{bool ready=true,intact=true;int dir=0,conf=0,health=0;};
struct CPerception{Verdict v; vector<double> atr=vector<double>(2,2.0);};
struct F{bool live=true,trigged=true,markSeeded=true,adaptiveBasis=false,adaptiveArmed=false,adaptivePaused=false;int dirn=1;long adaptivePid=0,born=1,journalSeq=1;double adaptiveEntry=0,adaptiveRisk=0,adaptiveLots=0,waterMark=100,markCandidate=0,sl=90;};
struct CDecision {F f; bool adaptiveOn=true,trailOn=true,barsOK=true;double adaptiveMinR=.25,adaptiveMaxR=.5,adaptiveCostPoints=10;string tfName="M15";int saves=0;
 bool ValidDecisionBars(CPerception &e){return barsOK && e.atr[1]>0 && isfinite(e.atr[1]);} void Persist(){saves++;} void ComposeLine(){} string SR(double x){return to_string(x);}
 CAPTURE
 TRAIL
};
'''.replace(' CAPTURE',capture).replace(' TRAIL',trail)
test=r'''
int main(){
 CPerception weak;weak.v.dir=0; CPerception strong;strong.v.dir=1;strong.v.conf=2;strong.v.health=0;
 CDecision d;d.CaptureAdaptiveBasis(42,100,90,.01);assert(d.f.adaptiveBasis && d.f.adaptiveRisk==10);
 d.f.markCandidate=102.49;d.AdaptiveTrail(weak,{102.49,102.69},42,100,.01);assert(!d.f.adaptiveArmed && d.f.sl==90);
 d.f.markCandidate=102.5;d.AdaptiveTrail(weak,{102.5,102.7},42,100,.01);assert(d.f.adaptiveArmed && d.f.sl>=101.29 && d.f.sl<=101.31);
 double sl=d.f.sl; d.AdaptiveTrail(weak,{101,101.2},42,100,.01);assert(d.f.sl==sl);
 d.f.markCandidate=104;d.AdaptiveTrail(weak,{104,104.2},42,100,.01);assert(d.f.sl>sl);sl=d.f.sl;
 d.AdaptiveTrail(strong,{104,104.2},42,100,.01);assert(d.f.sl>=sl);
 CDecision conservative;conservative.CaptureAdaptiveBasis(1,100,90,.01);conservative.f.markCandidate=104.99;
 conservative.AdaptiveTrail(strong,{104.99,105.19},1,100,.01);assert(!conservative.f.adaptiveArmed);
 conservative.f.markCandidate=105;conservative.AdaptiveTrail(strong,{105,105.2},1,100,.01);assert(conservative.f.adaptiveArmed);
 CDecision sell;sell.f.dirn=-1;sell.f.sl=110;sell.CaptureAdaptiveBasis(2,100,110,.01);sell.f.markCandidate=97.5;
 sell.AdaptiveTrail(weak,{97.3,97.5},2,100,.01);assert(sell.f.adaptiveArmed && sell.f.sl>=98.69 && sell.f.sl<=98.71);
 CDecision retrace;retrace.CaptureAdaptiveBasis(3,100,90,.01);retrace.f.markCandidate=110;
 retrace.AdaptiveTrail(weak,{102.5,102.7},3,100,.01);assert(retrace.f.adaptiveArmed && retrace.f.sl>=100.1 && retrace.f.sl<100.12);
 CDecision invalid;invalid.CaptureAdaptiveBasis(4,100,90,.01);invalid.f.markCandidate=105;
 invalid.AdaptiveTrail(weak,{106,100},4,100,.01);assert(!invalid.f.adaptiveArmed);
 invalid.barsOK=false;invalid.AdaptiveTrail(weak,{105,105.2},4,100,.01);assert(!invalid.f.adaptiveArmed);
 invalid.barsOK=true;invalid.AdaptiveTrail(weak,{105,105.2},4,100,.02);assert(invalid.f.adaptivePaused && invalid.f.sl==90);
 CDecision noRisk;noRisk.CaptureAdaptiveBasis(5,100,100,.01);assert(noRisk.f.adaptivePaused && !noRisk.f.adaptiveBasis);
 CDecision off;off.trailOn=false;off.CaptureAdaptiveBasis(6,100,90,.01);assert(!off.f.adaptiveBasis);
 CDecision rail;rail.CaptureAdaptiveBasis(7,100,90,.01);rail.f.markCandidate=102.5;stopLevel=300;
 rail.AdaptiveTrail(weak,{102.5,102.7},7,100,.01);assert(!rail.f.adaptiveArmed && rail.f.sl==90);stopLevel=0;
 CDecision badHealth;badHealth.CaptureAdaptiveBasis(8,100,90,.01);badHealth.f.markCandidate=105;CPerception bad=weak;bad.v.conf=99;
 badHealth.AdaptiveTrail(bad,{105,105.2},8,100,.01);assert(!badHealth.f.adaptiveArmed);
 cout<<"PASS: adaptive trail actual source, R/health, BUY/SELL, rails, monotonicity and readiness\n";
}
'''
with tempfile.TemporaryDirectory() as d:
 p=Path(d)/'adaptive.cpp'; p.write_text(stub+test); exe=Path(d)/'adaptive'
 subprocess.run(['g++','-std=c++17','-Wall','-Wextra','-Werror',str(p),'-o',str(exe)],check=True)
 subprocess.run([str(exe)],check=True)
