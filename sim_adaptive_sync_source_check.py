#!/usr/bin/env python3
"""Exercise actual broker stop/TP synchronization using controlled API stubs."""
from pathlib import Path
import subprocess, tempfile
s=Path('Modules/Hands.mqh').read_text(); start=s.index('void SyncStops(CDecision &dec)'); b=s.index('{',start); depth=0
for i in range(b,len(s)):
    if s[i]=='{': depth+=1
    elif s[i]=='}':
        depth-=1
        if depth==0: body=s[start:i+1];break
else: raise RuntimeError('method not found')
stub=r'''
#include <string>
#include <vector>
#include <cmath>
#include <algorithm>
#include <cassert>
#include <iostream>
using namespace std; using ulong=unsigned long; using uint=unsigned int; using ENUM_POSITION_TYPE=int;
const int POSITION_SL=1,POSITION_TP=2,POSITION_TYPE=3,POSITION_TYPE_BUY=1,POSITION_TYPE_SELL=2,POSITION_SYMBOL=6,POSITION_MAGIC=7,POSITION_IDENTIFIER=8;
const int SYMBOL_TRADE_STOPS_LEVEL=4,SYMBOL_TRADE_FREEZE_LEVEL=5;
const uint TRADE_RETCODE_DONE=100,TRADE_RETCODE_NO_CHANGES=101,TRADE_RETCODE_INVALID_STOPS=102,TIMEOUT=103;
const double EMPTY_VALUE=1e100,_Point=.01;const int _Digits=2;string _Symbol="X";
using datetime=long; datetime iTime(string,int,int){return 1000;}
struct MqlTick{double bid,ask;};MqlTick quote{100,100.2};double psl=90,ptp=120;int side=POSITION_TYPE_BUY;bool selected=true;
bool PositionSelectByTicket(ulong){return selected;} double PositionGetDouble(int k){return k==POSITION_SL?psl:ptp;} long PositionGetInteger(int k){return k==POSITION_TYPE?side:(k==POSITION_MAGIC?77:44);} string PositionGetString(int){return "X";}
long SymbolInfoInteger(string,int){return 0;} bool SymbolInfoTick(string,MqlTick &q){q=quote;return true;}
bool MathIsValidNumber(double x){return isfinite(x);} double MathAbs(double x){return abs(x);} double MathMax(double x,double y){return max(x,y);} double NormalizeDouble(double x,int){return round(x*100)/100;}
string IntegerToString(int x){return to_string(x);} string DoubleToString(double x,int){return to_string(x);} void Journal_Log(string,string,string){}
struct F{double sl=0,tp=0;bool live=true;long born=1;int dirn=1;};struct CDecision{F f;int saves=0;int tf=5;void ComposeLine(){}void Persist(){saves++;}};
struct Trade{vector<uint> responses;vector<double> requestedSL,requestedTP;uint last=0;
 bool PositionModify(ulong,double sl,double tp){requestedSL.push_back(sl);requestedTP.push_back(tp);last=responses.at(requestedSL.size()-1);if(last==TRADE_RETCODE_DONE){psl=sl;ptp=tp;}return last!=TIMEOUT;}
 uint ResultRetcode(){return last;} string ResultRetcodeDescription(){return "stub";}};
struct CHands{ulong ticket=1;long bornAt=1,magic=77,posId=44;bool recoveryBlocked=false;Trade trade;string tfName="M15",lastEvent;int journals=0;
 datetime lastSyncNoteBar=0;uint lastSyncNoteRet=0;
 void JournalModify(double,double,double,double,bool,uint){journals++;}
 BODY
};
'''.replace(' BODY',body)
test=r'''
int main(){
 CDecision d;d.f={101,99};CHands h;h.trade.responses={TRADE_RETCODE_DONE};h.SyncStops(d);
 assert(h.trade.requestedTP.size()==1 && h.trade.requestedTP[0]==120 && psl==101 && ptp==120 && d.f.tp==99);
 assert(h.lastEvent.find("stops synced")!=string::npos);
 d.f={101,99}; CHands invalidOnly;invalidOnly.SyncStops(d);
 assert(invalidOnly.trade.requestedTP.empty() && ptp==120 && psl==101);
 side=POSITION_TYPE_SELL;psl=110;ptp=80;quote={94.8,95};d.f={99,100};d.f.dirn=-1;CHands sell;sell.trade.responses={TRADE_RETCODE_DONE};sell.SyncStops(d);
 assert(sell.trade.requestedTP.size()==1 && sell.trade.requestedTP[0]==80 && psl==99 && ptp==80);
 side=POSITION_TYPE_BUY;psl=90;ptp=120;quote={100,100.2};d.f={95,110};CHands retry;retry.trade.responses={TRADE_RETCODE_INVALID_STOPS,TRADE_RETCODE_DONE};retry.SyncStops(d);
 assert(retry.trade.requestedTP.size()==2 && retry.trade.requestedTP[0]==110 && retry.trade.requestedTP[1]==120 && psl==95 && ptp==120);
 psl=90;ptp=120;d.f={95,110};CHands unknown;unknown.trade.responses={TIMEOUT};unknown.SyncStops(d);assert(unknown.trade.requestedTP.size()==1 && d.f.sl==95);
 psl=90;ptp=120;d.f={95,110};CHands reject;reject.trade.responses={TRADE_RETCODE_INVALID_STOPS,TRADE_RETCODE_INVALID_STOPS};reject.SyncStops(d);assert(d.f.sl==90 && d.saves>0);
 psl=99;ptp=120;d.f={95,110};CHands stronger;stronger.SyncStops(d);
 // v5.17 (B-5): the refusal stands, but the forecast adopts the wall the
 // broker really holds instead of showing a number that does not exist.
 assert(stronger.trade.requestedTP.empty() && psl==99 && d.f.sl==99 && d.saves>0);
 cout<<"PASS: actual broker sync preserves TP on invalid proposals and never weakens stops\n";
}
'''
with tempfile.TemporaryDirectory() as d:
 p=Path(d)/'sync.cpp';p.write_text(stub+test);exe=Path(d)/'sync'
 subprocess.run(['g++','-std=c++17','-Wall','-Wextra','-Werror',str(p),'-o',str(exe)],check=True)
 subprocess.run([str(exe)],check=True)
