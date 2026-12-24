"""Compile and exercise the actual CDecision::Update body with C++ stubs.
This is a focused regression check, NOT an MQL compiler or MT5 test.
"""
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]

class TargetSwingTest(unittest.TestCase):
    @unittest.skipUnless(shutil.which('g++'), 'requires g++')
    def test_the_real_target_swing(self):
        """v5.27 THE REACHABLE TARGET: the target is the NEAREST swing beyond
        the entry. The arrays are stored newest-first, so the first entry that
        happens to be past the entry can be a distant older line."""
        source = (ROOT / 'Modules/Decision.mqh').read_text()
        start = source.index('   double TargetSwing(CPerception &eye, int dirn, double entry)')
        end = source.index('\n     }', start) + len('\n     }')
        method = source[start:end]
        cpp = r'''
#include <cassert>
struct CPerception { double swHiP[4]={0,0,0,0}, swLoP[4]={0,0,0,0}; int nHi=0, nLo=0; };
class CDecision {
public:
''' + method + r'''
};
int main() {
 CDecision d; CPerception e;
 // SELL: the farther swing is FIRST in the array (newest-first storage)
 e.nLo=3; e.swLoP[0]=3642.0; e.swLoP[1]=3649.0; e.swLoP[2]=3600.0;
 assert(d.TargetSwing(e,-1,3654.0)==3649.0);      // nearest wins
 // BUY: same law on the other side
 e.nHi=3; e.swHiP[0]=3700.0; e.swHiP[1]=3660.0; e.swHiP[2]=3680.0;
 assert(d.TargetSwing(e,1,3654.0)==3660.0);
 // nothing beyond the entry -> 0, the caller falls back to the ATR reach
 assert(d.TargetSwing(e,1,3710.0)==0.0);
 assert(d.TargetSwing(e,-1,3590.0)==0.0);
 // a line exactly at the entry is not a target: it has no distance
 e.nHi=1; e.swHiP[0]=3654.0;
 assert(d.TargetSwing(e,1,3654.0)==0.0);
 // a flat direction never invents a target
 assert(d.TargetSwing(e,0,3654.0)==0.0);
}
'''
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / 'target.cpp'
            path.write_text(cpp)
            subprocess.run(['g++', '-std=c++17', '-Wall', '-Wextra', '-Werror', str(path),
                            '-o', str(Path(tmp) / 'target')], check=True)
            subprocess.run([str(Path(tmp) / 'target')], check=True)


class DecisionBodyTest(unittest.TestCase):
    @unittest.skipUnless(shutil.which('g++'), 'requires g++')
    def test_actual_decision_update(self):
        source = (ROOT / 'Modules/Decision.mqh').read_text()
        start = source.index('   void Update(CPerception &eye, CHunt &hunt, EClockState clk, bool canDeclare,')
        end = source.index('   // THE CONTRACT - gates first', start)
        method = source[start:source.rfind('   //----------------------------------------------------------------', start, end)]
        # v5.27: the winner's law is one shared function - compile the real one
        w0 = source.index('   bool WinnerProtected(double c1)')
        w1 = source.index('\n     }', w0) + len('\n     }')
        winner = source[w0:w1]
        # v5.27: compile the REAL TrailArmed - the winner's law must not be
        # decided by a stub that says "trailSl > 0"
        a0 = source.index('   bool TrailArmed()')
        a1 = source.index('\n     }', a0) + len('\n     }')
        armed = source[a0:a1]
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
struct Forecast { bool live=false; int dirn=1, votes=2; double entry=0, sl=0, trailSl=0; int durBars=0; string line="line", branch="BASE", grade="A", voteTxt="",gateTxt="",lastEvent=""; bool recovered=false; datetime openT=0; };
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
''' + armed + winner + method + retire_method + r'''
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
 // v5.27: "armed" is the REAL TrailArmed - a trail stop that is WORSE than the
 // plan stop protects nothing, so the winner's law must not fire for it.
 CDecision wa; wa.f.dirn=1; wa.f.sl=60; wa.f.trailSl=55; wa.f.entry=50;
 assert(wa.WinnerProtected(100)==false);
 wa.f.trailSl=65; assert(wa.WinnerProtected(100)==true);    // tighter: protection
 assert(wa.WinnerProtected(40)==false);                      // losing side: none
 wa.f.dirn=-1; wa.f.sl=40; wa.f.trailSl=35;                  // a sell: lower is tighter
 assert(wa.WinnerProtected(40)==true);
 // the same broken structure with nothing against the trade does NOT close it
 CDecision only; only.f.live=true; only.f.dirn=1; only.tideDir=1; only.lastTrend=1;
 only.Update(eb,h,CS_OPEN,true,false,false); assert(only.f.live && only.reversalBar==0);
 // a broken structure with the trade's own trend flipped DOES close it
 CDecision flip; flip.f.live=true; flip.f.dirn=1; flip.tideDir=1; flip.lastTrend=1;
 CPerception et; et.r[1].time=9; et.r[1].close=0; et.nLo=1; et.swLoP[0]=1; et.v.dir=-1;
 flip.Update(et,h,CS_OPEN,true,false,false);
 assert(!flip.f.live && flip.f.lastEvent.find("structure broke with the trend flipped")!= string::npos);
 // v5.27: the SAME protection covers the reversal door - a winner whose stop is
 // already at breakeven is not retired by a swing line, even with the tide against
 CPerception ep; ep.r[1].time=9; ep.r[1].close=100; ep.nLo=1; ep.swLoP[0]=101; ep.v.dir=1;
 CDecision prot; prot.f.live=true; prot.f.dirn=1; prot.f.entry=50; prot.f.trailSl=55;
 prot.f.sl=20; prot.tideDir=-1; prot.lastTrend=1; prot.f.durBars=3;
 prot.Update(ep,h,CS_OPEN,true,false,false);
 assert(prot.f.live && prot.reversalBar==0);   // in profit + armed -> judged by nobody
 // and the protection lapses once the price is back on the losing side
 CDecision prot2; prot2.f.live=true; prot2.f.dirn=1; prot2.f.entry=50; prot2.f.trailSl=55;
 prot2.f.sl=20; prot2.tideDir=-1; prot2.lastTrend=1;
 CPerception el; el.r[1].time=9; el.r[1].close=40; el.nLo=1; el.swLoP[0]=45; el.v.dir=1;
 prot2.Update(el,h,CS_OPEN,true,false,false);
 assert(!prot2.f.live && prot2.f.lastEvent.find("structure broke with the H4 tide")!=string::npos);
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
