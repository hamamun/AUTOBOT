#!/usr/bin/env python3
"""Exercise the actual target-before-open guard, not a simulated broker."""
from pathlib import Path
import subprocess,tempfile
s=Path('Modules/Hands.mqh').read_text();start=s.index('      // Do not submit a target already behind price');end=s.index('      //--- one attempt per closed bar',start)
body=s[start:end].replace('return;', 'return false;')
stub=r'''
#include <string>
#include <cmath>
#include <cassert>
#include <iostream>
using namespace std;const double _Point=.01,EMPTY_VALUE=1e100;const int _Digits=2,SYMBOL_TRADE_TICK_SIZE=1,SYMBOL_TRADE_STOPS_LEVEL=2;string _Symbol="X";
struct Tick{double bid,ask;};struct F{double tp,entry;bool trigged;int dirn;string branch;};struct CDecision{F f;};
double ts=.01;long stop=0;bool brokerFacts=true;double NormalizeDouble(double x,int){return round(x*100)/100;}bool MathIsValidNumber(double x){return isfinite(x);}
double SymbolInfoDouble(string,int){return ts;}bool SymbolInfoInteger(string,int,long &v){v=stop;return brokerFacts;}void Journal_Log(string,string,string){}
struct CHands{string lastEvent,tfName="M15";bool Check(CDecision &dec,const Tick &quote){ BODY return true; }};
'''.replace(' BODY',body)
test=r'''
int main(){CHands h;CDecision d;Tick q{100,100.2};
 d.f={99.9,100,true,1,"BASE"};assert(!h.Check(d,q));
 d.f={101,100,true,1,"BASE"};assert(h.Check(d,q));
 d.f={101,100,true,-1,"BASE"};assert(!h.Check(d,q));
 d.f={99,100,true,-1,"BASE"};assert(h.Check(d,q));
 d.f={95,90,false,1,"ALT"};assert(h.Check(d,q));
 d.f={105,110,false,-1,"ALT"};assert(h.Check(d,q));
 d.f={89,90,false,1,"ALT"};assert(!h.Check(d,q));
 stop=200;d.f={101,100,true,1,"BASE"};assert(!h.Check(d,q));stop=0;
 ts=0;assert(!h.Check(d,q));ts=.01;brokerFacts=false;assert(!h.Check(d,q));
 cout<<"PASS: actual market and pending TP placement guard\n";
}
'''
with tempfile.TemporaryDirectory() as d:
 p=Path(d)/'guard.cpp';p.write_text(stub+test);exe=Path(d)/'guard'
 subprocess.run(['g++','-std=c++17','-Wall','-Wextra','-Werror',str(p),'-o',str(exe)],check=True)
 subprocess.run([str(exe)],check=True)
