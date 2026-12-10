#!/usr/bin/env python3
"""Exercise the ACTUAL stale-identity release + terminal-link source in a C++
MT5-API shim (not MetaEditor, no broker). The user's own screenshot is the
first case: a bare `recovery identity uncertain` row with no live forecast.

The methods are lifted from Modules/Hands.mqh by name, so this test breaks
if the shipped code stops matching the law.
"""
from pathlib import Path
import subprocess, tempfile

src = Path('Modules/Hands.mqh').read_text()


def body(signature):
    start = src.index(signature)
    b = src.index('{', start)
    depth = 0
    for i in range(b, len(src)):
        if src[i] == '{':
            depth += 1
        elif src[i] == '}':
            depth -= 1
            if depth == 0:
                return src[start:i + 1]
    raise ValueError(signature)


tracked = body('bool TrackedObjectLive()')
anymine = body('bool AnyOwnBrokerObject()')
# the release + the surviving block, exactly as Update() orders them
start = src.index('      //--- THE STALE-IDENTITY RELEASE')
end = src.index('      if(!ResolveOpenIntent(dec))')
# the released/blocked verdict is what the shim's Update() returns
release = src[start:end].replace('return;', 'return recoveryBlocked;')
# PersistTicket is a write-only side effect here; the shim records the call.
release = release.replace('PersistTicket();', 'persisted++;')
# the panel row text the user reads
tstart = src.index('   string TerminalLinkText()')
tend = src.index('   // MAY THE HANDS SEND AT ALL?')
linktext = src[tstart:tend]
# MQL concatenates a literal with a string freely; C++ needs the string first.
linktext = linktext.replace('string s = "Terminal: " +', 'string s = string("Terminal: ") +')
linktext = linktext.replace('" | tick " +', 'string(" | tick ") +')
qstart = src.index('   bool TerminalQuote(MqlTick &q)')
qend = src.index('   bool TerminalTradingAllowed()')
quote = src[qstart:qend].replace('return(false);', 'return false;').replace('return(true);', 'return true;')
perstart = qend
perend = src.index('   // The user-facing terminal link line')
perm = src[perstart:perend].replace('return(false);', 'return false;').replace('return(true);', 'return true;')

stub = r'''
#include <string>
#include <cmath>
#include <limits>
#include <cassert>
#include <iostream>
using namespace std; using ulong=unsigned long; using datetime=long;
#define TERMINAL_CONNECTED 1
#define TERMINAL_TRADE_ALLOWED 2
#define MQL_TRADE_ALLOWED 3
#define ACCOUNT_TRADE_EXPERT 4
#define POSITION_SYMBOL 5
#define POSITION_MAGIC 6
#define ORDER_SYMBOL 7
#define ORDER_MAGIC 8
#define POSITION_IDENTIFIER 9
#define HD_QUOTE_MAX_AGE 60
const double EMPTY_VALUE = 1e100;
string _Symbol = "XAUUSDm"; int _Digits = 2; double _Point = 0.01;

// --- the broker the shim can shape
struct MqlTick { double bid, ask; datetime time; };
MqlTick tick; bool tickOK = true;
bool connected = true, algo = true, expertOK = true, acctExpert = true;
long srvNow = 100000;
int positions = 0, orders = 0;
bool trackedPosLive = false, trackedOrdLive = false;
long posMagic = 0, ordMagic = 0;
string posSym = "XAUUSDm", ordSym = "XAUUSDm";

bool SymbolInfoTick(string, MqlTick &q){ if(!tickOK) return false; q = tick; return true; }
bool TerminalInfoInteger(int k){ if(k==TERMINAL_CONNECTED){ return connected; }
  if(k==TERMINAL_TRADE_ALLOWED){ return algo; } return false; }
bool MQLInfoInteger(int){ return expertOK; }
bool AccountInfoInteger(int){ return acctExpert; }
datetime TimeCurrent(){ return srvNow; }
bool MathIsValidNumber(double x){ return isfinite(x); }
string IntegerToString(long i){ return to_string(i); }
string DoubleToString(double v, int d){ (void)d; return to_string((int)v); }
string TimeToString(datetime, int){ return "12:00:00"; }
#define TIME_SECONDS 1
int PositionsTotal(){ return positions; }
int OrdersTotal(){ return orders; }
ulong PositionGetTicket(int){ return 777; }
ulong OrderGetTicket(int){ return 888; }
bool PositionSelectByTicket(ulong){ return trackedPosLive; }
bool OrderSelect(ulong){ return trackedOrdLive; }
string PositionGetString(int){ return posSym; }
string OrderGetString(int){ return ordSym; }
long PositionGetInteger(int k){ if(k==POSITION_MAGIC) return posMagic;
  if(k==POSITION_IDENTIFIER){ return 4004; } return 0; }
long OrderGetInteger(int k){ if(k==ORDER_MAGIC) return ordMagic; return 0; }
bool GlobalVariableSet(string,double){ return true; }
bool GlobalVariableDel(string){ return true; }
void GlobalVariablesFlush(){}
void Journal_Log(string,string,string){}
template<class...T> void Print(T...){}

struct F { bool live=false, trigged=false; int dirn=0; };
struct CDecision { F f; };

struct CHands {
 ulong ticket=0, pendTicket=0; long posId=0; datetime bornAt=0;
 bool recoveryBlocked=false; string tfName="M5", lastEvent; string termNote;
 long magic=865001; int persisted=0;

 TRACKED
 ANYMINE
 QUOTE
 PERM
 // the split gates, lifted verbatim (v5.16)
 bool TerminalCanSend()
  { if(!(bool)TerminalInfoInteger(TERMINAL_CONNECTED)){ termNote="terminal disconnected"; return false; }
    return TerminalTradingAllowed(); }
 bool TerminalReady()
  { MqlTick q; if(!TerminalQuote(q)) return false; return TerminalTradingAllowed(); }
 LINKTEXT
 string BlockedState(){ return "tk=0 ptk=0"; }
 void Compose(CDecision&){}
 void PersistTicket(){}

 bool Update(CDecision &dec){
  RELEASE
  return recoveryBlocked;   // true = still blocked (manual review is the answer)
 }
};
'''


def fill(code, token, value):
    return code.replace(token, value)


stub = fill(stub, ' TRACKED', tracked)
stub = fill(stub, ' ANYMINE', anymine)
stub = fill(stub, ' QUOTE', quote)
stub = fill(stub, ' PERM', perm)
stub = fill(stub, ' LINKTEXT', linktext)
stub = fill(stub, ' RELEASE', release)

main = r'''
int main(){
 CDecision dec; CHands h;
 // ---------------------------------------------------------------
 // 0. THE USER'S SCREENSHOT: blocked, nothing live, nothing tracked,
 //    nothing of ours at the broker -> the row must FREE itself.
 h.recoveryBlocked = true; dec.f.live = false; dec.f.trigged = false;
 assert(h.Update(dec) == false);
 assert(h.recoveryBlocked == false);
 assert(h.lastEvent == "trade: stale identity memory cleared - hands free");
 assert(h.persisted == 1);                 // the stale memory was dropped

 // ---------------------------------------------------------------
 // 1. A LIVE FORECAST that never opened: same release (nothing to protect).
 h = CHands(); h.recoveryBlocked = true; dec = CDecision();
 dec.f.live = true; dec.f.trigged = false;
 assert(h.Update(dec) == false && h.recoveryBlocked == false);

 // ---------------------------------------------------------------
 // 2. A TRIGGED story: its closed trade's history may still be owed -
 //    the block STANDS (manual review stays the answer).
 h = CHands(); h.recoveryBlocked = true; dec = CDecision();
 dec.f.live = true; dec.f.trigged = true;
 assert(h.Update(dec) == true && h.recoveryBlocked == true);
 assert(h.lastEvent == "trade: recovery identity uncertain - manual review required");

 // ---------------------------------------------------------------
 // 3. Our magic still sits at the broker (position or order): protect it.
 h = CHands(); h.recoveryBlocked = true; dec = CDecision();
 positions = 1; posMagic = h.magic;
 assert(h.Update(dec) == true && h.recoveryBlocked == true);
 positions = 0; orders = 1; ordMagic = h.magic;
 h = CHands(); h.recoveryBlocked = true;
 assert(h.Update(dec) == true && h.recoveryBlocked == true);
 orders = 0;

 // ---------------------------------------------------------------
 // 4. A tracked ticket that is still ALIVE at the broker: protect it.
 h = CHands(); h.recoveryBlocked = true; dec = CDecision();
 h.ticket = 777; trackedPosLive = true;
 assert(h.Update(dec) == true && h.recoveryBlocked == true);
 trackedPosLive = false; h.ticket = 888; trackedOrdLive = true;
 h = CHands(); h.recoveryBlocked = true; h.pendTicket = 888;
 assert(h.Update(dec) == true && h.recoveryBlocked == true);
 trackedOrdLive = false;

 // ---------------------------------------------------------------
 // 5. Someone ELSE's magic at the broker: never ours to release on.
 h = CHands(); h.recoveryBlocked = true; positions = 1; posMagic = 999999;
 assert(h.Update(dec) == false && h.recoveryBlocked == false);
 positions = 0;

 // ---------------------------------------------------------------
 // 6. THE TERMINAL LINK text tells the truth it is given.
 h = CHands(); tick = {3800.10, 3800.40,  srvNow - 5};
 string s = h.TerminalLinkText();
 assert(s.find("connected") != string::npos);
 assert(s.find("Algo on") != string::npos);
 assert(s.find("bid ") != string::npos && s.find("ask ") != string::npos);
 tick.time =  srvNow - 600;                  // frozen quote
 s = h.TerminalLinkText();
 assert(s.find("stale") != string::npos);
 assert(s.find("bid ") == string::npos);   // no price is quoted off a frozen tick
 algo = false; tick.time =  srvNow - 5;
 s = h.TerminalLinkText();
 assert(s.find("Algo OFF") != string::npos);
 assert(s.find("Algo Trading is off in the Trade tab") != string::npos);
 algo = true; connected = false;
 s = h.TerminalLinkText();
 assert(s.find("DISCONNECTED") != string::npos);
 connected = true; tickOK = false;
 s = h.TerminalLinkText();
 assert(s.find("no tick") != string::npos);
 tickOK = true;

 // ---------------------------------------------------------------
 // 7. THE RISK SPLIT (v5.16): permissions gate everything, a FRESH QUOTE
 //    gates only new risk. A quiet symbol must never lose protection.
 h = CHands();
 tick = {3800.10, 3800.40, srvNow - 5};
 algo = true; connected = true; expertOK = true; acctExpert = true;
 assert(h.TerminalCanSend() == true && h.TerminalReady() == true);
 tick.time = srvNow - 600;                 // 10 minutes quiet - thin symbol
 assert(h.TerminalCanSend() == true);      // MAY still close / sync stops
 assert(h.TerminalReady() == false);       // may NOT open new risk
 connected = false;
 assert(h.TerminalCanSend() == false);     // a dead terminal blocks all
 connected = true; tick.time = srvNow - 5; algo = false;
 assert(h.TerminalCanSend() == false);     // Algo Trading off blocks all
 algo = true;

 cout << "PASS: stale identities release only when they protect nothing (journaled); "
         "the terminal row names every fault and quotes no frozen price\n";
}
'''

with tempfile.TemporaryDirectory() as d:
    p = Path(d) / 'release.cpp'
    p.write_text(stub + main)
    exe = Path(d) / 'release'
    subprocess.run(['g++', '-std=c++17', '-Wall', '-Wextra', '-Werror', str(p), '-o', str(exe)], check=True)
    subprocess.run([str(exe)], check=True)
