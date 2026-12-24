"""Compile and exercise the actual CDecision::Update body with C++ stubs.
This is a focused regression check, NOT an MQL compiler or MT5 test.
"""
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]

class DecisionBodyTest(unittest.TestCase):
    @unittest.skipUnless(shutil.which('g++'), 'requires g++')
    def test_actual_decision_update(self):
        source = (ROOT / 'Modules/Decision.mqh').read_text()
        start = source.index('   void Update(CPerception &eye, CHunt &hunt, EClockState clk, bool canDeclare,')
        end = source.index('   // THE CONTRACT - gates first', start)
        method = source[start:source.rfind('   //----------------------------------------------------------------', start, end)]
        retire_start = source.index('   void RetireOnTradeClosed(string reason)')
        retire_end = source.index('   void Terminate(string ev)', retire_start)
        retire_method = source[retire_start:retire_end]
        cpp = r'''
#include <string>
#include <cassert>
using std::string;
using datetime = long long;
enum EClockState { CS_OPEN, CS_CLOSED };
string _Symbol="X"; long long bar=10;
long long iTime(string, int, int) { return bar; }
long long iBarShift(string, int, long long) { return 0; }   // v5.26 C: the open-bar law
string IntegerToString(int n) { return std::to_string(n); }
void Journal_Log(string,string,string) {}
string Panel_Clean(string s) { return s; }   // v5.20: markers stripped for the journal
struct Rate { datetime time=0; double close=0, high=0, low=0; };
struct Eye { bool ready=true; int dir=1; };
struct CPerception { Eye v; Rate r[2]; int nLo=0, nHi=0; double swLoP[1]={0}, swHiP[1]={0}; };
struct CHunt { bool fireNow=false, fireBull=false; datetime fireT=0; string lastKey="E"; };
struct Forecast { bool live=false; int dirn=1, votes=2; string line="line", branch="BASE", grade="A", voteTxt="",gateTxt="",lastEvent=""; bool recovered=false; datetime openT=0; };
class CDecision {
public:
 Forecast f; datetime lastFireUsed=0, reversalBar=0; int lastTrend=1, tf=1; string tfName="M5", lastRefusal="";
 int tideDir=0; bool tideIntact=false;   // v5.27: the H4 tide, set by the orchestrator
 bool shouldExit=false, rangeSignal=false; int calls=0;
 void ReadInstruments(CPerception&) {}
 bool SidewaysReversal(CPerception&, int &score, string &detail) { score=80; detail="range"; return rangeSignal; }
 void RunLive(CPerception&,bool,bool) { if(shouldExit) { f.live=false; f.lastEvent="EXIT"; } }
 void Terminate(string reason) { reversalBar=bar; f.live=false; f.lastEvent=reason; }
 bool TryDeclare(CPerception&, CHunt &h) { calls++; f.live=true; f.dirn=h.fireBull?1:-1; return true; }
''' + method + retire_method + r'''
};
int main() {
 // ---- v5.27 THE REVERSAL LAW: a candle pattern may not retire a trade ----
 CPerception e; e.r[1].time=9; CHunt h; CDecision d;
 d.f.live=true; h.fireNow=true; h.fireT=9; h.fireBull=false;
 d.Update(e,h,CS_OPEN,true,false,false);
 assert(d.f.live && d.lastFireUsed==9);      // the fire is CONSUMED, the trade lives
 d.Update(e,h,CS_OPEN,true,false,false); assert(d.f.live && d.calls==0);
 // an existing exit still closes (RunLive owns the stop / target / death)
 CDecision x; x.f.live=true; x.lastTrend=1; x.shouldExit=true; e.v.dir=-1; h.fireNow=false;
 x.Update(e,h,CS_OPEN,true,false,false); assert(!x.f.live && x.f.lastEvent=="EXIT");
 // Broker-side close ends the forecast and blocks a same-bar declaration.
 CDecision z; z.f.live=true; z.RetireOnTradeClosed("manual");
 assert(!z.f.live && z.f.line.empty() && z.reversalBar==10);
 h.fireNow=true;h.fireT=9;z.Update(e,h,CS_OPEN,true,false,false);assert(z.calls==0);
 // a broken structure with the tide AGAINST the trade IS a real reversal
 CPerception eb; eb.r[1].time=9; eb.r[1].close=0; eb.nLo=1; eb.swLoP[0]=1; eb.v.dir=1;
 CDecision rev; rev.f.live=true; rev.f.dirn=1; rev.tideDir=-1; rev.lastTrend=1; h.fireNow=false;
 bar=13; rev.Update(eb,h,CS_OPEN,true,false,false);
 assert(!rev.f.live && rev.reversalBar==13 &&
        rev.f.lastEvent.find("structure broke with the H4 tide")!= string::npos && rev.f.line.empty());
 // the same broken structure with nothing against the trade does NOT close it
 CDecision only; only.f.live=true; only.f.dirn=1; only.tideDir=1; only.lastTrend=1;
 only.Update(eb,h,CS_OPEN,true,false,false); assert(only.f.live && only.reversalBar==0);
 // a broken structure with the trade's own trend flipped DOES close it
 CDecision flip; flip.f.live=true; flip.f.dirn=1; flip.tideDir=1; flip.lastTrend=1;
 CPerception et; et.r[1].time=9; et.r[1].close=0; et.nLo=1; et.swLoP[0]=1; et.v.dir=-1;
 flip.Update(et,h,CS_OPEN,true,false,false);
 assert(!flip.f.live && flip.f.lastEvent.find("structure broke with the trend flipped")!= string::npos);
 // a range score alone is journaled, not fatal; with the structure broken it closes
 CDecision range;range.f.live=true;range.rangeSignal=true;e.v.dir=0;h.fireNow=false;
 CPerception er; er.r[1].time=9; er.r[1].close=0; er.v.dir=0;
 range.Update(er,h,CS_OPEN,true,false,false); assert(range.f.live && range.reversalBar==0);
 CDecision range2;range2.f.live=true;range2.rangeSignal=true;range2.f.dirn=1;
 range2.Update(eb,h,CS_OPEN,true,false,false);
 assert(!range2.f.live && range2.f.lastEvent.find("sideways score")!= string::npos);
 // 5.8: a RECOVERED trade has no story to reverse - every door stays shut.
 CDecision rec; rec.f.live=true; rec.f.recovered=true; rec.lastTrend=1; rec.tideDir=-1;
 e.v.dir=-1; h.fireNow=true; h.fireT=9; h.fireBull=true; rec.rangeSignal=true;
 rec.Update(e,h,CS_OPEN,true,false,false);
 assert(rec.f.live && rec.reversalBar==0);
}
'''
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / 'check.cpp'
            path.write_text(cpp)
            subprocess.run(['g++', '-std=c++17', '-Wall', '-Wextra', '-Werror', str(path), '-o', str(Path(tmp) / 'check')], check=True)
            subprocess.run([str(Path(tmp) / 'check')], check=True)

if __name__ == '__main__':
    unittest.main()
