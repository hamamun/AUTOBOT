#!/usr/bin/env python3
"""Exercise the actual open-intent resolver in a C++ stub, not in MT5."""
from pathlib import Path
import subprocess, tempfile


def function(source, signature):
    start = source.index(signature); brace = source.index('{', start); depth = 0
    for i in range(brace, len(source)):
        if source[i] == '{': depth += 1
        elif source[i] == '}':
            depth -= 1
            if depth == 0: return source[start:i+1]
    raise ValueError(signature)


source = Path('Modules/Hands.mqh').read_text()
body = function(source, 'bool ResolveOpenIntent(').replace('string row[];', 'vector<string> row;')
observed = function(source, 'void RestoreObserved(')
shim = r'''
#include <string>
#include <vector>
#include <map>
#include <cassert>
#include <iostream>
using namespace std;
using ulong=unsigned long;
using datetime=long;
enum { TERMINAL_CONNECTED, DEAL_SYMBOL, DEAL_MAGIC, DEAL_ENTRY, DEAL_ENTRY_IN, DEAL_ORDER,
       J_ORDER, J_PHASE, J_CONFIRM };
string _Symbol="X";
map<string,double> vars;
bool connected=true, dealAvailable=false;
long dealMagic=77, dealEntry=DEAL_ENTRY_IN, dealOrder=123;
string dealSymbol="X", journalOrder="";
bool TerminalInfoInteger(int){return connected;}
bool GlobalVariableCheck(string k){return vars.count(k)!=0;}
double GlobalVariableGet(string k){return vars.at(k);}
long GlobalVariableSet(string k,double v){vars[k]=v; return 1;}
bool GlobalVariableDel(string k){return vars.erase(k)!=0;}
void GlobalVariablesFlush(){}
bool HistoryDealSelect(ulong n){return dealAvailable && n==456;}
string HistoryDealGetString(ulong,int){return dealSymbol;}
long HistoryDealGetInteger(ulong,int k){return k==DEAL_MAGIC ? dealMagic : (k==DEAL_ENTRY ? dealEntry : dealOrder);}
string IntegerToString(long x){return to_string(x);}
string Journal_ForecastId(string,long,long){return "f";}
void Journal_New(vector<string>&r,string,string,string){r.resize(20);}
void Journal_Emit(vector<string>&r){journalOrder=r[J_ORDER];}
struct Forecast { bool live=true; long born=1,journalSeq=1; };
struct CDecision {Forecast f;};
struct CHands {
  ulong pendTicket=0; long bornAt=1,magic=77,posId=44,observedPid=0,positionBorn=0,positionSeq=0;
  bool observedGap=false; double observedBest=0,observedWorst=0; string tfName="M5";
  string TrackKey(string s){return s;}
  RESOLVER
  OBSERVED
};
'''
main = r'''
int main(){
 CDecision d; CHands h; vars["open"]=1; vars["deal"]=456;
 assert(!h.ResolveOpenIntent(d) && vars.count("open") && h.pendTicket==0);
 dealAvailable=true; dealMagic=78;
 assert(!h.ResolveOpenIntent(d) && vars.count("open") && h.pendTicket==0);
 dealMagic=77; dealEntry=1;
 assert(!h.ResolveOpenIntent(d) && vars.count("open"));
 dealEntry=DEAL_ENTRY_IN;
 assert(h.ResolveOpenIntent(d) && h.pendTicket==123 && vars["ptk"]==123);
 assert(!vars.count("open") && !vars.count("deal") && journalOrder=="123");
 vars.clear(); CHands h2; vars["open"]=1; vars["reqorder"]=987;
 CDecision other; other.f.born=2;
 assert(!h2.ResolveOpenIntent(other) && vars.count("open"));
 assert(h2.ResolveOpenIntent(d) && h2.pendTicket==987 && journalOrder=="987");
 assert(!vars.count("open") && !vars.count("reqorder"));
 // Interrupted after ticket persistence but before clearing intent.
 vars.clear(); CHands restarted; vars["open"]=1; vars["reqorder"]=987;
 vars["ptk"]=987; restarted.pendTicket=987;
 connected=false; assert(!restarted.ResolveOpenIntent(d) && vars.count("open"));
 connected=true; assert(restarted.ResolveOpenIntent(d) && !vars.count("open"));
 // Never replace a different already tracked order.
 vars.clear(); CHands conflict; conflict.pendTicket=111; vars["open"]=1; vars["reqorder"]=987;
 assert(!conflict.ResolveOpenIntent(d) && vars.count("open") && conflict.pendTicket==111);
 vars.clear(); CHands recovered; vars["obsPid"]=44; vars["obsBorn"]=1; vars["obsSeq"]=1;
 vars["obsBest"]=110; vars["obsWorst"]=90;
 recovered.RestoreObserved(d);
 assert(recovered.observedGap && recovered.positionBorn==1 && recovered.positionSeq==1);
 assert(recovered.observedBest==110 && recovered.observedWorst==90);
 vars["obsSeq"]=2; CHands wrongStory; wrongStory.RestoreObserved(d);
 assert(wrongStory.observedBest==0 && wrongStory.observedWorst==0);
 cout << "PASS: extracted intent resolution and observed-range restart checks\n";
}
'''
with tempfile.TemporaryDirectory() as tmp:
    src=Path(tmp)/'test.cpp'; exe=Path(tmp)/'test'; src.write_text(shim.replace('RESOLVER',body).replace('OBSERVED',observed)+main)
    subprocess.run(['g++','-std=c++17','-O2','-Wall','-Wextra','-Werror',str(src),'-o',str(exe)],check=True)
    subprocess.run([str(exe)],check=True)
