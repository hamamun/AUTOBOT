#!/usr/bin/env python3
"""Exercise the real Hands quote guards in a C++ MT5-API shim, not MT5."""
from pathlib import Path
import subprocess,tempfile
s=Path('Modules/Hands.mqh').read_text()
def body(signature):
 start=s.index(signature);b=s.index('{',start);depth=0
 for i in range(b,len(s)):
  if s[i]=='{':depth+=1
  elif s[i]=='}':
   depth-=1
   if depth==0:return s[start:i+1]
 raise ValueError(signature)
observe=body('void ObservePosition()')
start=s.index('      MqlTick quote;',s.index('void OpenFor('));end=s.index('      //--- close-only symbols',start)
open_guard=s[start:end].replace('return;', 'return false;')
stubs=r'''
#include <string>
#include <cmath>
#include <limits>
#include <cassert>
#include <iostream>
using namespace std;using ulong=unsigned long;using ENUM_POSITION_TYPE=int;
const int POSITION_IDENTIFIER=1,POSITION_TYPE=2,POSITION_TYPE_BUY=1,POSITION_TYPE_SELL=2;
const double EMPTY_VALUE=1e100;string _Symbol="X";
struct MqlTick {double bid,ask;};MqlTick input;bool hasQuote=true,hasPosition=true;int side=POSITION_TYPE_BUY;
bool MathIsValidNumber(double x){return isfinite(x);} bool SymbolInfoTick(string,MqlTick&v){v=input;return hasQuote;}
bool PositionSelectByTicket(ulong){return hasPosition;} long PositionGetInteger(int k){return k==POSITION_IDENTIFIER ? 42 : side;}
struct CHands {ulong ticket=1;long observedPid=0;double observedBest=0,observedWorst=0;string lastEvent;
 OBSERVE
 bool QuoteGate(){ GUARD return true; }
};
'''.replace(' OBSERVE',observe).replace(' GUARD',open_guard)
tests=r'''
int main(){CHands h;
 input={100,101};assert(h.QuoteGate());h.ObservePosition();assert(h.observedBest==100);
 input={200,100};assert(!h.QuoteGate());h.ObservePosition();assert(h.observedBest==100);
 input={EMPTY_VALUE,EMPTY_VALUE};assert(!h.QuoteGate());h.ObservePosition();assert(h.observedBest==100);
 input={numeric_limits<double>::quiet_NaN(),101};assert(!h.QuoteGate());h.ObservePosition();assert(h.observedBest==100);
 input={99,100};side=POSITION_TYPE_SELL;h.observedBest=0;h.observedWorst=0;assert(h.QuoteGate());h.ObservePosition();assert(h.observedBest==100);
 hasQuote=false;assert(!h.QuoteGate());h.ObservePosition();assert(h.observedBest==100);
 cout<<"PASS: actual real-order quote gate and observed-range guard\n";}
'''
with tempfile.TemporaryDirectory() as td:
 p=Path(td)/'quote.cpp';p.write_text(stubs+tests);exe=Path(td)/'quote'
 subprocess.run(['g++','-std=c++17','-Wall','-Wextra','-Werror',str(p),'-o',str(exe)],check=True)
 subprocess.run([str(exe)],check=True)
