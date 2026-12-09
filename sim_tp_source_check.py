#!/usr/bin/env python3
"""Execute actual target-zone and health-rail MQL bodies with C++ API stubs."""
from pathlib import Path
import subprocess, tempfile
s=Path('Modules/Decision.mqh').read_text()
def method(signature):
    start=s.index(signature); b=s.index('{',start); depth=0
    for i in range(b,len(s)):
        if s[i]=='{': depth+=1
        elif s[i]=='}':
            depth-=1
            if depth==0:return s[start:i+1]
    raise ValueError(signature)
methods='\n'.join(method(x) for x in ('bool TargetZoneIntact(', 'bool SelectBirthTarget(', 'bool ConstrainHealthTarget('))
stub=r'''
#include <string>
#include <vector>
#include <cmath>
#include <algorithm>
#include <cassert>
#include <iostream>
using namespace std;
const int PC_SWING_MAX=10, SYMBOL_TRADE_TICK_SIZE=1, SYMBOL_CHART_MODE=2,SYMBOL_CHART_MODE_BID=0,SYMBOL_CHART_MODE_LAST=1,SYMBOL_TRADE_STOPS_LEVEL=3,SYMBOL_TRADE_FREEZE_LEVEL=4;
const double DC_REACH=3, EMPTY_VALUE=1e100, _Point=.01;const int _Digits=2;
string _Symbol="X"; double tickSize=.01;long chartMode=0,stopLevel=0,freezeLevel=0;bool quoteOK=true,modeOK=true,stopsOK=true;
struct MqlTick{double bid,ask,last;};MqlTick quote{100,100.2,100};
double SymbolInfoDouble(string,int){return tickSize;} bool SymbolInfoTick(string,MqlTick &q){q=quote;return quoteOK;}
bool SymbolInfoInteger(string,int property,long &v){if(property==SYMBOL_CHART_MODE){v=chartMode;return modeOK;}v=(property==SYMBOL_TRADE_STOPS_LEVEL?stopLevel:freezeLevel);return stopsOK;}
bool MathIsValidNumber(double x){return isfinite(x);} double MathAbs(double x){return abs(x);}double MathMin(double x,double y){return min(x,y);}double MathMax(double x,double y){return max(x,y);}
double MathFloor(double x){return floor(x);}double MathCeil(double x){return ceil(x);}double NormalizeDouble(double x,int){return round(x*100)/100;}
template<class T> int ArraySize(vector<T>&v){return (int)v.size();}
struct Rate{double open=99,high=100,low=99,close=100;long time=1;};
bool Reversal_ValidCandle(const Rate&r){return r.time>0 && r.open>0 && r.close>0 && r.high>=max(r.open,r.close) && r.low<=min(r.open,r.close) && r.low>0 && isfinite(r.high) && isfinite(r.low);}
struct CPerception{int n=80,nHi=0,nLo=0;vector<Rate> r=vector<Rate>(80);vector<double> swHiP=vector<double>(10),swLoP=vector<double>(10);vector<int> swHiB=vector<int>(10),swLoB=vector<int>(10);};
struct CDecision{ METHODS };
'''.replace(' METHODS',methods)
test=r'''
bool near(double a,double b){return abs(a-b)<1e-6;}
int main(){CDecision d;CPerception e;double tp=0,zone=0;bool reach=false;string kind,why;
 assert(d.SelectBirthTarget(e,1,100,2,tp,reach,kind,zone,why) && near(tp,106) && reach && kind=="ATR reach");
 e.nHi=2;e.swHiP[0]=104;e.swHiB[0]=6;e.r[6].high=104;e.swHiP[1]=102;e.swHiB[1]=12;e.r[12].high=102;
 assert(d.SelectBirthTarget(e,1,100,2,tp,reach,kind,zone,why) && near(tp,101.99) && near(zone,102) && kind=="swing" && !reach);
 e.swHiP[0]=110;e.r[6].high=110;e.swHiP[1]=108;e.r[12].high=108;
 assert(d.SelectBirthTarget(e,1,100,2,tp,reach,kind,zone,why) && near(tp,106) && reach);
 e=CPerception();e.nLo=2;e.swLoP[0]=96;e.swLoB[0]=6;e.r[6].low=96;e.swLoP[1]=98;e.swLoB[1]=12;e.r[12].low=98;
 assert(d.SelectBirthTarget(e,-1,100,2,tp,reach,kind,zone,why) && near(tp,98.21) && near(zone,98) && !reach);
 e=CPerception();e.r[3].high=103;e.r[7].high=103.05;
 assert(d.SelectBirthTarget(e,1,100,2,tp,reach,kind,zone,why) && near(zone,103) && near(tp,102.99) && kind=="wick cluster");
 e.r[5].high=104;e.r[5].close=104;
 assert(d.SelectBirthTarget(e,1,100,2,tp,reach,kind,zone,why) && reach && near(tp,106));
 e=CPerception();e.r[3].low=97;e.r[7].low=96.95;
 assert(d.SelectBirthTarget(e,-1,100,2,tp,reach,kind,zone,why) && near(zone,97) && near(tp,97.21) && kind=="wick cluster");
 e=CPerception();e.nHi=1;e.swHiP[0]=102;e.swHiB[0]=6;e.r[6].high=102;chartMode=SYMBOL_CHART_MODE_LAST;quote={99.8,100.2,100};
 assert(d.SelectBirthTarget(e,1,100,2,tp,reach,kind,zone,why) && near(tp,101.79));
 // LAST-chart level may be below the chart entry number yet above the
 // entry in executable BID terms. It must not be silently skipped.
 e.swHiP[0]=99.8;e.r[6].high=99.8;e.r[6].open=99;e.r[6].close=99;e.r[6].low=98;
 quote={100,100.2,99};assert(d.SelectBirthTarget(e,1,100,2,tp,reach,kind,zone,why) && near(tp,100.79));
 quote.last=0;assert(!d.SelectBirthTarget(e,1,100,2,tp,reach,kind,zone,why));chartMode=0;quote={100,100.2,100};
 e=CPerception();e.nHi=1;e.swHiP[0]=100.005;e.swHiB[0]=6;e.r[6].high=100.005;
 assert(!d.SelectBirthTarget(e,1,100,2,tp,reach,kind,zone,why) && why.find("no executable room")!=string::npos);
 e=CPerception();e.r[30].time=0;assert(!d.SelectBirthTarget(e,1,100,2,tp,reach,kind,zone,why));
 e=CPerception();e.nHi=1;e.swHiP[0]=102;e.swHiB[0]=70;e.r[70].high=102;e.r[65].time=0;
 assert(!d.SelectBirthTarget(e,1,100,2,tp,reach,kind,zone,why));
 e=CPerception();e.r[5].close=104;e.r[5].high=104;assert(!d.TargetZoneIntact(e,1,102,10,.2));
 double want=0;assert(d.ConstrainHealthTarget(1,110,105,50,want,why) && near(want,107.5));
 assert(d.ConstrainHealthTarget(-1,90,95,50,want,why) && near(want,92.5));
 double weak,strong;assert(d.ConstrainHealthTarget(1,110,105,10,weak,why));assert(d.ConstrainHealthTarget(1,110,105,90,strong,why));assert(strong>weak);
 assert(!d.ConstrainHealthTarget(1,110,111,50,want,why));assert(!d.ConstrainHealthTarget(-1,90,89,50,want,why));
 quote={108,108.2,108};assert(!d.ConstrainHealthTarget(1,110,105,0,want,why));
 quote={110,110.2,110};assert(!d.ConstrainHealthTarget(1,110,105,50,want,why));
 quote={100,100.2,100};tickSize=.25;assert(d.ConstrainHealthTarget(1,110,105,51,want,why));assert(near(want,107.5));
 stopsOK=false;assert(!d.ConstrainHealthTarget(1,110,105,50,want,why));stopsOK=true;quoteOK=false;
 assert(!d.SelectBirthTarget(e,1,100,2,tp,reach,kind,zone,why));assert(!d.ConstrainHealthTarget(1,110,105,50,want,why));
 cout<<"PASS: actual TP source: nearer zones, wick clusters, caps, quote basis and health rails\n";
}
'''
with tempfile.TemporaryDirectory() as d:
 p=Path(d)/'tp.cpp';p.write_text(stub+test);exe=Path(d)/'tp'
 subprocess.run(['g++','-std=c++17','-Wall','-Wextra','-Werror',str(p),'-o',str(exe)],check=True)
 subprocess.run([str(exe)],check=True)
