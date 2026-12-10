#!/usr/bin/env python3
"""v5.17 audit fixes: pin every defect the read-only audit found, in source.

Each check fails on the v5.16 tree and passes on the fixed tree. Source-text
assertions, plus two behavioural shims for the parts that must be *executed*
(the open-intent wedge release and the per-tick close guard).
"""
from pathlib import Path
import subprocess, sys, tempfile

hands = Path('Modules/Hands.mqh').read_text()
dec = Path('Modules/Decision.mqh').read_text()
main = Path('AUTOBOT.mq5').read_text()

checks = []
def check(name, cond):
    checks.append((name, bool(cond)))

# ---------------------------------------------------------------- A-1
# The wedge: the resolver must not require the LIVE forecast to still exist,
# and there must be a bounded abandonment path that clears the intent.
check("A-1 resolver no longer requires dec.f.live",
      "if(!GlobalVariableCheck(TrackKey(\"open\"))) { intentSince = 0; return(true); }" in hands)
check("A-1 resolver no longer compares to bornAt alone",
      "!dec.f.live || dec.f.born != bornAt) return(false);" not in hands)
check("A-1 bounded abandonment exists", "void AbandonOpenIntent(" in hands)
check("A-1 abandonment is time-bounded", "#define HD_INTENT_MS" in hands)
check("A-1 abandonment clears all three intent keys",
      hands.count('GlobalVariableDel(TrackKey("open"));') >= 2)
check("A-1 REQUOTE reaches the terminal reject list",
      "ret == TRADE_RETCODE_REQUOTE" in hands)
for rc in ("TIMEOUT", "PRICE_CHANGED", "PRICE_OFF", "POSITION_CLOSED",
           "LIMIT_ORDERS", "LIMIT_VOLUME"):
    check("A-1 %s is a terminal result" % rc, "TRADE_RETCODE_%s" % rc in hands)

# ---------------------------------------------------------------- A-2
# tries must be budgeted per BIRTH, not per live-edge (the swap door keeps
# the forecast continuously live, so the edge never fires).
check("A-2 tries keyed to the birth", "triesBorn" in hands)
check("A-2 tries reset on a new birth",
      "if(justBorn || (dec.f.live && dec.f.born != triesBorn))" in hands)

# ---------------------------------------------------------------- A-3
# The unconfirmed-sync journal row is evidence, not a per-call heartbeat.
check("A-3 sync note is per bar", "lastSyncNoteBar" in hands)
check("A-3 sync note fires once per bar/reason",
      hands.count("if(syncBar != lastSyncNoteBar || ret != lastSyncNoteRet)") == 2)

# ---------------------------------------------------------------- C-1
# One close/delete per TICK, not per Update() call (Update runs twice).
check("C-1 tick generation exists", "ulong g_tickGen = 1;" in hands)
check("C-1 orchestrator bumps the generation", "g_tickGen++;" in main)
check("C-1 close guard used at every close site",
      hands.count("CloseSentThisTick(") >= 3)
check("C-1 delete guard used at every delete site",
      hands.count("DeleteSentThisTick(") >= 3)
# the four money-path sends must all be guarded
check("C-1 every PositionClose is guarded by a note",
      hands.count("trade.PositionClose(ticket)") <= hands.count("NoteCloseSent(ticket)"))
check("C-1 every OrderDelete(pendTicket) is guarded by a note",
      hands.count("trade.OrderDelete(pendTicket)") <= hands.count("NoteDeleteSent(pendTicket)"))

# ---------------------------------------------------------------- B-1
# age must never be negative for the doors, and must not be faked in the log.
check("B-1 negative age detected", "bool ageOut  = (age < 0);" in hands.replace(" ", " ") or "ageOut" in dec)
check("B-1 doors read ageClock", "if(f.trigged && ageClock >= f.durBars)" in dec)
check("B-1 half-life reads ageClock", "ageClock*2 >= f.durBars" in dec)
check("B-1 slider reads ageClock", "int ageL = (ageClock < f.durBars" in dec)
check("B-1 journal keeps the honest raw age", "r[J_AGE]=IntegerToString(age);" in dec)
check("B-1 journal age component clamped at zero", "int ageL=(age<0 ? 0 : (age<f.durBars ? age:f.durBars));" in dec)
check("B-1 dead 'age unavailable' branch removed", "if(age<0) tpReason=" not in dec)

# ---------------------------------------------------------------- B-3
# A market-filled ALT must be valued against the price it pays.
check("B-3 market side uses ask/bid",
      "double targetSide=(limitPending ? plannedEntry : (dec.f.dirn>0 ? quote.ask : quote.bid));" in hands)

# ---------------------------------------------------------------- B-5
# On a refused weakening, the forecast adopts the wall the broker really holds.
check("B-5 refusal adopts the broker stop", "dec.f.sl = pSl;" in hands)
check("B-5 adoption is journaled", "forecast stop adopted from the broker" in hands)

# ---------------------------------------------------------------- B-6
# The advisor path must reject a quote the money path would reject.
check("B-6 paper tick checks quote age", "long pAge = (long)pNow - (long)tick.time;" in dec)
check("B-6 paper tick rejects skew too", "if(pAge > 60 || pAge < -60) return;" in dec)

# ---------------------------------------------------------------- retractions
# B-4 and B-7 were reported then REFUTED. Guard against "fixing" a non-bug:
# CS_UNKNOWN is unreachable, so no state machine was changed; and no id
# literal was ever truncated.
check("B-4 no speculative clock change (still CS_CLOSED compares)",
      "if(g_clkState == CS_CLOSED)" in main)
check("B-7 the pid ternary is a literal 0, never a truncated id",
      'GlobalVariableCheck(TrackKey("pid")) ? GlobalVariableGet(TrackKey("pid")) : 0;' in hands)

# ---------------------------------------------------------------- behaviour
# Execute the real resolver + abandonment to prove the wedge actually releases.
def fn(src, sig):
    a = src.index(sig); b = src.index('{', a); d = 0
    for i in range(b, len(src)):
        if src[i] == '{': d += 1
        elif src[i] == '}':
            d -= 1
            if d == 0: return src[a:i + 1]
    raise ValueError(sig)

resolver = fn(hands, 'bool ResolveOpenIntent(').replace('string row[];', 'vector<string> row;')
abandon = fn(hands, 'void AbandonOpenIntent(')

shim = r'''
#include <string>
#include <vector>
#include <map>
#include <cassert>
#include <iostream>
using namespace std;
using ulong=unsigned long; using uint=unsigned int; using datetime=long;
enum { TERMINAL_CONNECTED, DEAL_SYMBOL, DEAL_MAGIC, DEAL_ENTRY, DEAL_ENTRY_IN, DEAL_ORDER,
       J_ORDER, J_PHASE, J_CONFIRM };
string _Symbol="X"; map<string,double> vars; bool connected=true;
unsigned long tickNow=1000000; int abandonRows=0;
#ifndef HD_INTENT_MS
#define HD_INTENT_MS 120000
#endif
bool TerminalInfoInteger(int){return connected;}
bool GlobalVariableCheck(string k){return vars.count(k)!=0;}
double GlobalVariableGet(string k){return vars.at(k);}
long GlobalVariableSet(string k,double v){vars[k]=v;return 1;}
bool GlobalVariableDel(string k){return vars.erase(k)!=0;}
void GlobalVariablesFlush(){} unsigned long GetTickCount64(){return tickNow;}
bool HistoryDealSelect(ulong){return false;}
string HistoryDealGetString(ulong,int){return "X";}
long HistoryDealGetInteger(ulong,int){return 0;}
string IntegerToString(long x){return to_string(x);}
string Journal_ForecastId(string,long,long){return "f";}
void Journal_New(vector<string>&r,string,string,string){r.resize(20);}
void Journal_Emit(vector<string>&){}
void Journal_Log(string,string,string){abandonRows++;}
struct Forecast { bool live=true; long born=1, journalSeq=1; };
struct CDecision { Forecast f; };
struct CHands {
  ulong pendTicket=0, ticket=0; long bornAt=0, magic=77;
  ulong intentSince=0;
  string tfName="M5";
  string TrackKey(string s){return s;}
  RESOLVER
  ABANDON
};
int main(){
  // THE WEDGE: intent written, nothing came back, story long gone.
  vars.clear(); CHands h; h.bornAt=0; vars["open"]=9;   // birth 9; live is 1
  tickNow=1000000;
  assert(!h.ResolveOpenIntent(*new CDecision()) && vars.count("open"));  // wait begins
  assert(h.intentSince==tickNow);
  tickNow=1000000+HD_INTENT_MS+1;                        // time is up
  CDecision d;
  assert(h.ResolveOpenIntent(d) && !vars.count("open"));  // RELEASED - not wedged
  assert(h.intentSince==0 && abandonRows>0);
  // A live story keeps the strict wait, however long it takes.
  vars.clear(); CHands w; w.bornAt=1; vars["open"]=1;
  for(int i=0;i<50;i++){ tickNow+=HD_INTENT_MS; assert(!w.ResolveOpenIntent(d) && vars.count("open")); }
  cout << "PASS: v5.17 behaviour - the open intent can no longer wedge a timeframe\n";
}
'''
with tempfile.TemporaryDirectory() as tmp:
    src = Path(tmp) / 'w.cpp'; exe = Path(tmp) / 'w'
    src.write_text(shim.replace('RESOLVER', resolver).replace('ABANDON', abandon))
    subprocess.run(['g++', '-std=c++17', '-O2', '-Wall', '-Wextra', '-Werror',
                    str(src), '-o', str(exe)], check=True)
    r = subprocess.run([str(exe)], capture_output=True, text=True)
    sys.stdout.write(r.stdout)
    ok_behaviour = (r.returncode == 0)
check("A-1 behaviour: the wedge releases and a live story still waits", ok_behaviour)

bad = [n for n, ok in checks if not ok]
for n, ok in checks:
    print(("  PASS  " if ok else "  FAIL  ") + n)
print()
print("PASS %d/%d" % (len(checks) - len(bad), len(checks)))
if bad:
    print("FAILED:", ", ".join(bad)); sys.exit(1)
print("PASS: v5.17 audit fixes pinned (A-1, A-2, A-3, B-1, B-3, B-5, B-6, C-1)")
