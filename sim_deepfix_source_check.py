#!/usr/bin/env python3
"""Run actual Decision/Hands method bodies in a C++ MT5-API shim, not MT5."""
from pathlib import Path
import subprocess
import tempfile


def function(source, signature):
    start = source.index(signature)
    brace = source.index('{', start)
    depth = 0
    for i in range(brace, len(source)):
        if source[i] == '{': depth += 1
        elif source[i] == '}':
            depth -= 1
            if depth == 0: return source[start:i+1]
    raise ValueError(signature)


dec = Path('Modules/Decision.mqh').read_text()
hands = Path('Modules/Hands.mqh').read_text()
paper = function(dec, 'void ObservePaperTick(')
adopt = function(hands, 'bool AdoptFilterFill(')
dealwire = function(hands, 'long DealPositionId(')
finish = function(hands, 'bool FinishPendingFill(')
reconcile = function(hands, 'bool ReconcilePending(')
closed_history = function(hands, 'bool PositionClosedInHistory(')
position_gone = function(hands, 'void OnPositionGone(')

shim = r'''
#include <cassert>
#include <iostream>
#include <string>
#include <cmath>
#include <limits>
#include <algorithm>
using namespace std;
using ulong=unsigned long;
using datetime=long;
const int _Digits=2; const double EMPTY_VALUE=1e100;
bool MathIsValidNumber(double x){return isfinite(x);}
string _Symbol="X";
string DoubleToString(double p,int) { return to_string(p); }
void Journal_Log(string,string,string){}
struct MqlTick { double bid=0, ask=0; datetime time=0; };
datetime g_svNow=0;                  // settable shim clock (0 preserves old tests)
datetime TimeCurrent(){return g_svNow;}
struct Forecast { bool live=true,trigged=false; int dirn=1; string branch="ALT",lastEvent="";
  double entry=100,sl=90,tp=110,waterMark=0,riskDist=10; long born=1; };
struct CDecision {
 Forecast f; int persisted=0,retired=0; string tfName="M5";
 void Persist(){persisted++;}
 void Terminate(string s){ f.live=false; f.lastEvent=s; retired++; }
 void ForceRetire(string s){if(f.live) Terminate(s);}
 string SR(double v){return to_string(v);}
 PAPER
};
enum ENUM_ORDER_STATE { ORDER_STATE_PLACED, ORDER_STATE_PARTIAL, ORDER_STATE_FILLED,
 ORDER_STATE_CANCELED, ORDER_STATE_EXPIRED, ORDER_STATE_REJECTED };
enum ENUM_DEAL_ENTRY { DEAL_ENTRY_IN, DEAL_ENTRY_OUT, DEAL_ENTRY_OUT_BY };
enum ENUM_DEAL_TYPE { DEAL_TYPE_BUY, DEAL_TYPE_SELL };
enum { TERMINAL_CONNECTED, POSITION_IDENTIFIER, POSITION_SYMBOL, POSITION_MAGIC,
 ORDER_SYMBOL, ORDER_MAGIC, ORDER_POSITION_ID, ORDER_STATE, DEAL_ENTRY,
 ORDER_VOLUME_INITIAL, ORDER_VOLUME_CURRENT, DEAL_TYPE, DEAL_VOLUME, SYMBOL_VOLUME_STEP,
 DEAL_PROFIT, DEAL_REASON, DEAL_REASON_TP, DEAL_REASON_SL, DEAL_REASON_CLIENT, DEAL_REASON_EXPERT,
 DEAL_SYMBOL, DEAL_MAGIC, DEAL_ORDER, DEAL_POSITION_ID };
bool connected=true, active=false, history=false, position=false, historyPosition=false, exitDeal=false;
long orderId=123, pid=0, magicId=77, positionId=0, positionMagic=77;
ulong dealOrderId=0; long dealPosId=0;
string orderSymbol="X",positionSymbol="X";
ENUM_ORDER_STATE state=ORDER_STATE_PLACED;
bool TerminalInfoInteger(int){ return connected; }
bool OrderSelect(ulong t){return active && (long)t==orderId;}
string OrderGetString(int){return orderSymbol;}
long OrderGetInteger(int k){return k==ORDER_MAGIC ? magicId : (k==ORDER_STATE ? (long)state : pid);}
double initialVolume=1, remainingVolume=1;
double OrderGetDouble(int k){return k==ORDER_VOLUME_INITIAL ? initialVolume : remainingVolume;}
bool HistoryOrderSelect(ulong t){return history && (long)t==orderId;}
string HistoryOrderGetString(ulong,int){return orderSymbol;}
long HistoryOrderGetInteger(ulong,int k){return k==ORDER_MAGIC ? magicId : (k==ORDER_POSITION_ID ? pid : (long)state);}
double HistoryOrderGetDouble(ulong,int k){return k==ORDER_VOLUME_INITIAL ? initialVolume : remainingVolume;}
int PositionsTotal(){return position ? 1:0;}
ulong PositionGetTicket(int){return position ? 500:0;}
long PositionGetInteger(int k){return k==POSITION_MAGIC ? positionMagic : positionId;}
string PositionGetString(int){return positionSymbol;}
bool HistorySelectByPosition(ulong id){return historyPosition && (long)id==pid;}
bool HistorySelect(datetime,datetime){return true;}
int HistoryDealsTotal(){return exitDeal?2:(historyPosition?1:0);}
ulong HistoryDealGetTicket(int i){return 100+i;}
string HistoryDealGetString(ulong,int){return "X";}
long HistoryDealGetInteger(ulong d,int key){
 return key==DEAL_MAGIC ? magicId : (key==DEAL_ORDER ? (long)dealOrderId :
 (key==DEAL_POSITION_ID ? dealPosId :
 (key==DEAL_TYPE ? (long)DEAL_TYPE_BUY :
 (key==DEAL_REASON ? (long)DEAL_REASON_TP :
 (long)(d==100 ? DEAL_ENTRY_IN : DEAL_ENTRY_OUT)))));}
double entryVolume=1, exitVolume=1;
double HistoryDealGetDouble(ulong d,int key){return key==DEAL_PROFIT ? 3 : (d==100 ? entryVolume : exitVolume);}
double SymbolInfoDouble(string,int){return .01;}
double MathAbs(double a){return abs(a);}
double MathMax(double a,double b){return max(a,b);}
bool filterCancel=false;
bool GlobalVariableCheck(string){return filterCancel;}
void Journal_PositionDeals(string,long,long,long){}
struct CHands {
 ulong ticket=0,pendTicket=123; long posId=0,bornAt=1,magic=77,positionBorn=1,positionSeq=1; string tfName="M5",lastEvent="";
 bool recoveryBlocked=false;
 int persisted=0,links=0,closed=0;
 void JournalObserved(long){}
 string FilterKey(string s){return s;}
 void JournalPositionLink(CDecision&,ulong){links++;}
 void JournalPendingRecovery(CDecision&,ulong){}
 void JournalClosed(long,string){closed++;}
 void PersistTicket(){persisted++;}
 DEALWIRE
 FINISH
 ADOPT
 CLOSED_HISTORY
 RECONCILE
 POSITION_GONE
};
'''
main = r'''
int main(){
  MqlTick q{100.8,101.2}; CDecision d;
  // v5.17 (B-6): a STALE quote is not a price. time==0 means "unset" and is
  // treated as usable (the pre-existing behaviour); a quote stamped well in
  // the past must never fire a simulated touch.
  // A stale quote must not TRIGGER an ALT either - on its own object, so
  // the sequence below keeps its original expectations.
  { CDecision staleCase; staleCase.f.entry=100.4;
    g_svNow=1000000;
    MqlTick stale{100.1,100.4}; stale.time=g_svNow-3600;
    staleCase.ObservePaperTick(stale); assert(!staleCase.f.trigged);
    stale.time=g_svNow; staleCase.ObservePaperTick(stale); assert(staleCase.f.trigged);
    g_svNow=0; }
  d.f.entry=100.4;
  q={100.8,100.4}; d.ObservePaperTick(q); assert(!d.f.trigged);
  q={100.1,EMPTY_VALUE}; d.ObservePaperTick(q); assert(!d.f.trigged);
  q={numeric_limits<double>::quiet_NaN(),100.0}; d.ObservePaperTick(q); assert(!d.f.trigged);
  q={100.1,100.4}; d.ObservePaperTick(q); assert(d.f.trigged && d.f.live);
  d.f.sl=100.4; q={102.6,102.7}; d.ObservePaperTick(q); assert(d.f.live);
  q={100.4,100.5}; d.ObservePaperTick(q); assert(!d.f.live);
  CDecision s; s.f.dirn=-1; s.f.entry=108;
  q={105.2,105.4}; s.ObservePaperTick(q); assert(!s.f.trigged);
  q={108,108.2}; s.ObservePaperTick(q); assert(s.f.trigged);
  s.f.sl=109; s.f.tp=100; q={108.8,109}; s.ObservePaperTick(q); assert(!s.f.live);
  CDecision target; target.f.branch="BASE"; target.f.trigged=true;
  q={110,110.2}; target.ObservePaperTick(q); assert(!target.f.live);
  CDecision shortTarget; shortTarget.f.branch="BASE"; shortTarget.f.dirn=-1;
  shortTarget.f.trigged=true; shortTarget.f.sl=120; shortTarget.f.tp=90;
  q={89.8,90}; shortTarget.ObservePaperTick(q); assert(!shortTarget.f.live);
  CDecision d2; CHands h;
  connected=false; assert(!h.ReconcilePending(d2) && h.pendTicket==123 && d2.f.live);
  connected=true; assert(!h.ReconcilePending(d2) && h.pendTicket==123);
  active=true; assert(h.ReconcilePending(d2) && h.pendTicket==123 && !d2.f.trigged);
  state=ORDER_STATE_PARTIAL; assert(!h.ReconcilePending(d2) && !d2.f.trigged);
  state=ORDER_STATE_PLACED; remainingVolume=.5; assert(!h.ReconcilePending(d2));
  remainingVolume=1; pid=44; position=true; positionId=45;
  assert(!h.ReconcilePending(d2) && !d2.f.trigged);
  positionId=44; assert(h.ReconcilePending(d2) && d2.f.trigged && h.ticket==500 && h.pendTicket==123);
  active=false; history=true; state=ORDER_STATE_FILLED;
  assert(h.ReconcilePending(d2) && h.pendTicket==0 && h.ticket==500);
  CHands cancel; CDecision noFill; pid=0; position=false; state=ORDER_STATE_CANCELED;
  remainingVolume=.5; assert(!cancel.ReconcilePending(noFill) && noFill.f.live);
  remainingVolume=1; assert(cancel.ReconcilePending(noFill) && !noFill.f.live && cancel.pendTicket==0);
  // FIX-6b: a terminal CANCELED record after a PARTIAL fill with no
  // ORDER_POSITION_ID - the entry-deal wire must answer here too, exactly
  // as on the active branch; a bare false would strand the fill forever.
  CHands cancelWire; CDecision cancelFill; pid=0; state=ORDER_STATE_CANCELED;
  remainingVolume=.5; dealOrderId=123; dealPosId=44;
  position=true; positionId=44; historyPosition=true;
  assert(cancelWire.ReconcilePending(cancelFill) && cancelWire.pendTicket==0 &&
         cancelWire.ticket==500 && cancelFill.f.trigged);
  // same record with no deal: unresolved stays unresolved (fail closed)
  CHands cancelBlind; CDecision cancelNoFill; pid=0; dealOrderId=0; dealPosId=0;
  assert(!cancelBlind.ReconcilePending(cancelNoFill) && cancelBlind.pendTicket==123 &&
         cancelNoFill.f.live);
  // restore the defaults the later scenarios were written against
  remainingVolume=1; position=false; positionId=0; historyPosition=false;
  state=ORDER_STATE_CANCELED;
  CHands filtered; CDecision filterStory; filterCancel=true;
  assert(filtered.ReconcilePending(filterStory) && filterStory.f.live); filterCancel=false;
  CHands missing; CDecision filled; pid=44; state=ORDER_STATE_FILLED;
  assert(!missing.ReconcilePending(filled) && filled.f.live && missing.pendTicket==123);
  historyPosition=true; exitDeal=true; exitVolume=.5;
  assert(!missing.ReconcilePending(filled) && filled.f.live && missing.pendTicket==123);
  exitVolume=1;
  assert(missing.ReconcilePending(filled) && !filled.f.live && missing.closed==1);
  CHands swap; CDecision newStory; newStory.f.born=2; pid=0; state=ORDER_STATE_CANCELED;
  assert(swap.ReconcilePending(newStory) && newStory.f.live && !newStory.f.trigged);
 CHands gone; CDecision live; gone.ticket=500; gone.posId=44; pid=44; exitVolume=.5;
 gone.OnPositionGone(live); assert(gone.ticket==500 && live.f.live);
 exitVolume=1; gone.OnPositionGone(live); assert(gone.ticket==0 && !live.f.live);
 CHands oldStory; CDecision fresh; oldStory.ticket=500; oldStory.posId=44; fresh.f.born=2;
 oldStory.OnPositionGone(fresh); assert(oldStory.ticket==0 && fresh.f.live);
 // FIX-6 (the bug): the fill happened but the ORDER RECORD cannot answer -
 // the entry deal (DEAL_ORDER -> DEAL_POSITION_ID) must still detect it.
 CHands wire; CDecision wireStory;
 active=false; history=false; position=true; positionId=44; pid=44;
 historyPosition=true; exitDeal=false; filterCancel=false;
 dealOrderId=123; dealPosId=44;
 assert(wire.ReconcilePending(wireStory) && wire.pendTicket==0 &&
        wire.ticket==500 && wireStory.f.trigged && wireStory.f.live);
 // no deal either: unresolved stays unresolved (fail closed, never cleared)
 CHands noWire; CDecision noWireStory;
 dealOrderId=0; dealPosId=0;
 assert(!noWire.ReconcilePending(noWireStory) && noWire.pendTicket==123 && noWireStory.f.live);
 // FILLED order record that never carries ORDER_POSITION_ID (some servers)
 CHands pidZero; CDecision pidZeroStory;
 history=true; state=ORDER_STATE_FILLED; pid=0; dealOrderId=123; dealPosId=44;
 assert(pidZero.ReconcilePending(pidZeroStory) && pidZero.pendTicket==0 &&
        pidZero.ticket==500 && pidZeroStory.f.trigged);
 // FILLED with no id and no deal: still fail closed (the old stuck path,
 // now honestly waiting instead of pretending a cancel)
 CHands blind; CDecision blindStory;
 pid=0; dealOrderId=0; dealPosId=0;
 assert(!blind.ReconcilePending(blindStory) && blind.pendTicket==123 && blindStory.f.live);
 // an ACTIVE order showing execution with no position id: same wire
 CHands activeWire; CDecision activeWireStory;
 active=true; history=false; state=ORDER_STATE_PARTIAL; pid=0; remainingVolume=.5;
 dealOrderId=123; dealPosId=44; position=true; positionId=44;
 assert(activeWire.ReconcilePending(activeWireStory) && activeWire.pendTicket==123 &&
        activeWire.ticket==500 && activeWireStory.f.trigged);
 cout << "PASS: extracted paper touch and broker-order reconciliation methods in C++ shim\n";
}
'''
code = (shim.replace('PAPER', paper).replace('ADOPT', adopt).replace('CLOSED_HISTORY', closed_history)
        .replace('DEALWIRE', dealwire).replace('FINISH', finish)
        .replace('RECONCILE', reconcile).replace('POSITION_GONE', position_gone)) + main
with tempfile.TemporaryDirectory() as tmp:
    src = Path(tmp) / 'source.cpp'; exe = Path(tmp) / 'source'
    src.write_text(code)
    subprocess.run(['g++','-std=c++17','-O2','-Wall','-Wextra','-Werror',str(src),'-o',str(exe)],check=True)
    subprocess.run([str(exe)],check=True)
