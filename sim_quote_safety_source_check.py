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
# v5.14: the terminal link methods are the only quote door now - they ride
# in the shim exactly as OpenFor calls them (no stubbing of their body).
tstart=s.index('   bool TerminalQuote(MqlTick &q)');# only the two gates this sim exercises (the row text is display-only)
tend=s.index('   // The user-facing terminal link line')
term=s[tstart:tend].replace('return(false);','return false;').replace('return(true);','return true;')
stubs=r'''
#include <string>
#include <cmath>
#include <limits>
#include <cassert>
#include <iostream>
using namespace std;using ulong=unsigned long;using ENUM_POSITION_TYPE=int;using datetime=long;
const int POSITION_IDENTIFIER=1,POSITION_TYPE=2,POSITION_TYPE_BUY=1,POSITION_TYPE_SELL=2;
const double EMPTY_VALUE=1e100;string _Symbol="X";
struct MqlTick {double bid,ask;datetime time;};MqlTick input;bool hasQuote=true,hasPosition=true;int side=POSITION_TYPE_BUY;
bool MathIsValidNumber(double x){return isfinite(x);} bool SymbolInfoTick(string,MqlTick&v){v=input;return hasQuote;}
bool connected=true;long quoteAge=0;datetime TimeCurrent(){return 1000;}
bool TerminalInfoInteger(int){return connected;}bool MQLInfoInteger(int){return true;}bool AccountInfoInteger(int){return true;}
string IntegerToString(long i){return to_string(i);}
int _Digits=2; string DoubleToString(double v,int){return to_string((int)v);}
string TimeToString(datetime,int){return "00:00:00";} int TIME_SECONDS=1;
#define TERMINAL_CONNECTED 1
#define TERMINAL_TRADE_ALLOWED 2
#define MQL_TRADE_ALLOWED 3
#define ACCOUNT_TRADE_EXPERT 4
#define HD_QUOTE_MAX_AGE 60
bool PositionSelectByTicket(ulong){return hasPosition;} long PositionGetInteger(int k){return k==POSITION_IDENTIFIER ? 42 : side;}
struct CHands {ulong ticket=1;long observedPid=0;double observedBest=0,observedWorst=0;string lastEvent,termNote;
 @@TERM@@
 OBSERVE
 bool QuoteGate(){ GUARD return true; }
};
'''.replace('@@TERM@@',term).replace(' OBSERVE',observe).replace(' GUARD',open_guard)
tests=r'''
int main(){CHands h;
 input={100,101,990};assert(h.QuoteGate());h.ObservePosition();assert(h.observedBest==100);
 input={200,100,990};assert(!h.QuoteGate());h.ObservePosition();assert(h.observedBest==100);
 input={EMPTY_VALUE,EMPTY_VALUE,990};assert(!h.QuoteGate());h.ObservePosition();assert(h.observedBest==100);
 input={numeric_limits<double>::quiet_NaN(),101,990};assert(!h.QuoteGate());h.ObservePosition();assert(h.observedBest==100);
 input={99,100,990};side=POSITION_TYPE_SELL;h.observedBest=0;h.observedWorst=0;assert(h.QuoteGate());h.ObservePosition();assert(h.observedBest==100);
 hasQuote=false;assert(!h.QuoteGate());h.ObservePosition();assert(h.observedBest==100);
 // v5.14 THE TERMINAL LINK: a frozen tick is not a price, a broken bid/ask
 // pair is not a price, and Algo Trading off in the Trade tab is not a
 // market - every one of them refuses BEFORE anything is sent.
 hasQuote=true;input={100,101,990};assert(h.TerminalQuote(input));   // 10s old: live
 input={100,101,900};assert(!h.TerminalQuote(input));  // 100s old: stale
 input={100,101,1200};assert(!h.TerminalQuote(input)); // ahead of the clock: skew
 connected=false;assert(!h.TerminalQuote(input));      // disconnected
 connected=true;input={100,101,990};side=POSITION_TYPE_BUY;
 assert(h.QuoteGate());                                // the real order door
 assert(h.TerminalTradingAllowed());
 cout<<"PASS: actual real-order quote gate and observed-range guard\n";}
'''
with tempfile.TemporaryDirectory() as td:
 p=Path(td)/'quote.cpp';p.write_text(stubs+tests);exe=Path(td)/'quote'
 subprocess.run(['g++','-std=c++17','-Wall','-Wextra','-Werror',str(p),'-o',str(exe)],check=True)
 subprocess.run([str(exe)],check=True)
