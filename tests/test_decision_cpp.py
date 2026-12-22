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
struct Rate { datetime time=0; };
struct Eye { bool ready=true; int dir=1; };
struct CPerception { Eye v; Rate r[2]; };
struct CHunt { bool fireNow=false, fireBull=false; datetime fireT=0; string lastKey="E"; };
struct Forecast { bool live=false; int dirn=1, votes=2; string line="line", branch="BASE", grade="A", voteTxt="",gateTxt="",lastEvent=""; bool recovered=false; datetime openT=0; };
class CDecision {
public:
 Forecast f; datetime lastFireUsed=0, reversalBar=0; int lastTrend=1, tf=1; string tfName="M5", lastRefusal="";
 bool shouldExit=false, rangeSignal=false; int calls=0;
 void ReadInstruments(CPerception&) {}
 bool SidewaysReversal(CPerception&, int &score, string &detail) { score=80; detail="range"; return rangeSignal; }
 void RunLive(CPerception&,bool,bool) { if(shouldExit) { f.live=false; f.lastEvent="EXIT"; } }
 void Terminate(string reason) { reversalBar=bar; f.live=false; f.lastEvent=reason; }
 bool TryDeclare(CPerception&, CHunt &h) { calls++; f.live=true; f.dirn=h.fireBull?1:-1; return true; }
''' + method + retire_method + r'''
};
int main() {
 CPerception e; e.r[1].time=9; CHunt h; CDecision d;
 d.f.live=true; h.fireNow=true; h.fireT=9; h.fireBull=false;
 d.Update(e,h,CS_OPEN,true,false,false); assert(!d.f.live && d.f.line.empty() && d.reversalBar==10);
 d.Update(e,h,CS_OPEN,true,false,false); assert(!d.f.live && d.calls==0);
 bar=11; e.r[1].time=10; h.fireT=10; d.Update(e,h,CS_OPEN,false,false,false); assert(!d.f.live);
 d.Update(e,h,CS_OPEN,true,false,false); assert(!d.f.live); // blocked signal cannot replay
 bar=12; e.r[1].time=11; h.fireT=11; d.Update(e,h,CS_OPEN,true,false,false); assert(d.f.live && d.calls==1);
 // opposite trend and simultaneous existing exit both retain the bar block
 CDecision x; x.f.live=true; x.lastTrend=1; x.shouldExit=true; e.v.dir=-1; h.fireNow=false;
 x.Update(e,h,CS_OPEN,true,false,false); assert(!x.f.live && x.reversalBar==12 && x.f.lastEvent=="EXIT");
 // Broker-side close ends the forecast and blocks a same-bar declaration.
 CDecision z; z.f.live=true; z.RetireOnTradeClosed("manual");
 assert(!z.f.live && z.f.line.empty() && z.reversalBar==12);
 h.fireNow=true;h.fireT=11;z.Update(e,h,CS_OPEN,true,false,false);assert(z.calls==0);
 // New range reversal retires once and blocks another declaration on this bar.
 CDecision range;range.f.live=true;range.rangeSignal=true;e.v.dir=0;h.fireNow=false;
 range.Update(e,h,CS_OPEN,true,false,false);assert(!range.f.live && range.f.line.empty() && range.reversalBar==12);
 h.fireNow=true;h.fireT=11;range.Update(e,h,CS_OPEN,true,false,false);assert(range.calls==0);
 // Existing opposite opportunity has precedence over a simultaneous range signal.
 CDecision both;both.f.live=true;both.rangeSignal=true;h.fireBull=false;
 both.Update(e,h,CS_OPEN,true,false,false);assert(both.f.lastEvent=="REVERSED: opposite opportunity");
 // moving into range alone does not close
 CDecision y; y.f.live=true; e.v.dir=0; h.fireNow=false; y.Update(e,h,CS_OPEN,true,false,false); assert(y.f.live);
 // 5.8: a RECOVERED trade has no story to reverse - an opposite opportunity,
 // an opposite trend and a range score are all refused as retirement doors.
 CDecision rec; rec.f.live=true; rec.f.recovered=true; rec.lastTrend=1;
 e.v.dir=-1; h.fireNow=true; h.fireT=11; h.fireBull=true; rec.rangeSignal=true;
 rec.Update(e,h,CS_OPEN,true,false,false);
 assert(rec.f.live && rec.reversalBar==0);
 // but a DECLARED forecast in the same position IS retired by that opposite trend
 CDecision decl; decl.f.live=true; decl.lastTrend=1; e.v.dir=-1; h.fireNow=false;
 decl.Update(e,h,CS_OPEN,true,false,false);
 assert(!decl.f.live && decl.f.lastEvent=="REVERSED: opposite trend");
}
'''
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / 'check.cpp'
            path.write_text(cpp)
            subprocess.run(['g++', '-std=c++17', '-Wall', '-Wextra', '-Werror', str(path), '-o', str(Path(tmp) / 'check')], check=True)
            subprocess.run([str(Path(tmp) / 'check')], check=True)

if __name__ == '__main__':
    unittest.main()
