"""Exercise actual RunLive duration logic with C++ stubs (not MT5)."""
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]

class DurationBodyTest(unittest.TestCase):
    @unittest.skipUnless(shutil.which('g++'), 'requires g++')
    def test_forecast_duration(self):
        source = (ROOT / 'Modules/Decision.mqh').read_text()
        # v5.24: the duration law is its own method now - the tick path and the
        # heartbeat both call it, so the harness must compile BOTH.
        e0 = source.index('   bool ExpireByDuration()')
        e1 = source.index('   //--- the heartbeat: age the plan', e0)
        expire = source[e0:e1]
        w0 = source.index('   bool WinnerProtected(double c1)')
        w1 = source.index('\n     }', w0) + len('\n     }')
        winner = source[w0:w1]
        # v5.27: the winner's law and the honest clock both read TrailArmed(), so
        # compile the REAL one - a stub here would decide the law for us
        a0 = source.index('   bool TrailArmed()')
        a1 = source.index('\n     }', a0) + len('\n     }')
        armed = source[a0:a1]
        t0 = source.index('   void Tick()', e1)
        t1 = source.index('   //================================================================', t0)
        tick = source[t0:t1]
        start = source.index('   void RunLive(CPerception &eye, bool brokerTracksEntry, bool brokerFilled)')
        end = source.index('   // A confirmed broker-side closure', start)
        method = expire + armed + winner + tick + source[start:end]
        # MQL permits addition of two string literals; use C++ string explicitly.
        method = method.replace('"EXITED " + (chOut ?', 'string("EXITED ") + (chOut ?')
        cpp = r'''
#include <string>
#include <cassert>
using std::string; using datetime = long long;
string _Symbol="X"; int _Digits=2; double _Point=0.01; int shift=1; datetime bar=10;
const int DC_EXPIRY=10;
struct MqlTick { double ask=100,bid=99; }; MqlTick quote; bool quote_ok=true;
bool SymbolInfoTick(string, MqlTick &t){t=quote;return quote_ok;}
long long openStamp=-1; int openShift=99;   // v5.26 C: the open bar's own index
int iBarShift(string,int,datetime t){ return (openStamp>=0 && t==(datetime)openStamp) ? openShift : shift; }
datetime iTime(string,int,int){return bar;}
string IntegerToString(int v){return std::to_string(v);}
double MathAbs(double v){ return v < 0 ? -v : v; }   // v5.27: the R rounding guard
string DoubleToString(double v,int){return std::to_string(v);}
struct Rate { double close=100,high=101,low=99; };
struct CPerception { int n=30,nHi=0,nLo=0; double atr[2]={1,1},swHiP[1]={0},swLoP[1]={0}; Rate r[2]; };
struct Forecast { bool live=true,trigged=true,quoteTriggered=false,recovered=false; int dirn=1,durBars=3; datetime born=1,openT=0;
 double riskDist=10,entry=50,death=10,sl=20,tp=200,oneRmoney=1,tpMoney=1;
 double trailSl=0; int trailVotes=0; string trailGrade=""; datetime trailBar=0;
 string branch="BASE",lastEvent,line="forecast"; };
class CDecision { public:
 Forecast f; int tf=1; datetime reversalBar=0;
 double Chandelier(CPerception&,int dir){return dir>0?0:1000;}
 void Terminate(string ev){f.live=false;f.lastEvent=ev;reversalBar=iTime(_Symbol,tf,0);}
 void Trail(CPerception&) {}   // v5.25: the trail is exercised in its own harness
''' + method + r'''
};
int main(){
 CPerception eye; CDecision d;
 shift=1;d.RunLive(eye,false,false);assert(d.f.live && d.f.lastEvent.find("running 0/3b")==0);
 shift=3;d.RunLive(eye,false,false);assert(d.f.live && d.f.lastEvent.find("running 2/3b")==0);
 shift=4;bar=13;d.RunLive(eye,false,false);assert(!d.f.live && d.f.lastEvent.find("EXPIRED duration (3/3")==0 && d.reversalBar==13 && d.f.line.empty());
 CDecision invalid;shift=-1;invalid.RunLive(eye,false,false);assert(invalid.f.live);
 CDecision pending;pending.f.branch="ALT";pending.f.trigged=false;pending.f.durBars=20;pending.f.entry=50;
 shift=10;pending.RunLive(eye,false,false);assert(pending.f.live);
 shift=11;pending.RunLive(eye,false,false);assert(!pending.f.live && pending.f.lastEvent.find("EXPIRED untriggered")==0);
 // Buy: an old candle high above entry does not trigger if ask is above it.
 CDecision buy; buy.f.branch="ALT";buy.f.trigged=false;buy.f.entry=98;buy.f.durBars=20;
 shift=2;quote.ask=100;buy.RunLive(eye,false,false);assert(!buy.f.trigged);
 quote_ok=false; quote.ask=98;buy.RunLive(eye,false,false);assert(!buy.f.trigged);
 quote_ok=true;buy.RunLive(eye,false,false);assert(buy.f.trigged && buy.f.quoteTriggered);
 // Sell: bid must reach or exceed the sell entry.
 CDecision sell;sell.f.dirn=-1;sell.f.death=200;sell.f.sl=180;sell.f.tp=10;
 sell.f.branch="ALT";sell.f.trigged=false;sell.f.entry=103;sell.f.durBars=20;
 // Avoid an existing chandelier exit in the test stub for sell direction.
 quote.bid=102; sell.RunLive(eye,false,false);assert(!sell.f.trigged);
 quote.bid=103; sell.RunLive(eye,false,false);assert(sell.f.trigged);
 // Auto mode needs broker confirmation, regardless of the quote.
 CDecision autoPending;autoPending.f.branch="ALT";autoPending.f.trigged=false;
 autoPending.f.entry=98;autoPending.f.durBars=20;quote.ask=97;
 autoPending.RunLive(eye,true,false);assert(!autoPending.f.trigged);
 autoPending.RunLive(eye,true,true);assert(autoPending.f.trigged && !autoPending.f.quoteTriggered);
 // On the 10th completed bar, confirmed fill wins over the unfilled limit.
 CDecision race;race.f.branch="ALT";race.f.trigged=false;race.f.durBars=20;
 shift=11;race.RunLive(eye,true,true);assert(race.f.live && race.f.trigged);
 // Estimated-duration expiry always wins, even when a fill appears at expiry.
 CDecision durationRace;durationRace.f.branch="ALT";durationRace.f.trigged=false;
 shift=4;durationRace.RunLive(eye,true,true);assert(!durationRace.f.live);
 CDecision hit;shift=4;hit.f.tp=100;hit.RunLive(eye,false,false);assert(!hit.f.live && hit.f.lastEvent.find("TP REACHED")==0);
 // 5.8: a RECOVERED trade never expires, never "touches" and never exits on a
 // story it does not have - the broker's own SL/TP guard it.
 CDecision rec;rec.f.recovered=true;rec.f.tp=100;rec.f.sl=20;shift=99;bar=200;
 rec.RunLive(eye,false,false);
 assert(rec.f.live && rec.reversalBar==0 && rec.f.lastEvent.find("recovered trade")==0);
 // v5.26 C: the candle that filled the trade cannot retire it - not through
 // the tick path and not through the heartbeat, which only calls Tick().
 CDecision ob; ob.f.durBars=3; ob.f.openT=500; openStamp=500; openShift=0; shift=99;
 assert(ob.ExpireByDuration()==false && ob.f.live);   // 99 bars done, still alive
 ob.Tick(); assert(ob.f.live);                        // the heartbeat obeys too
 openShift=1;                                         // now the open bar has closed
 assert(ob.ExpireByDuration()==true && !ob.f.live && ob.f.lastEvent.find("EXPIRED duration")==0);
 // v5.26 C, the structure door: a broken structure line cannot close the trade
 // on the candle that opened it (the log's same-second XAU round trip).
 CPerception obe; obe.nLo=1; obe.swLoP[0]=101;         // the line sits above the close
 shift=1;
 CDecision cut; cut.f.openT=600; cut.f.sl=20; cut.f.tp=200;
 openStamp=600; openShift=0;
 cut.RunLive(obe,false,false); assert(cut.f.live);    // open bar: not judged
 openShift=1; cut.RunLive(obe,false,false);           // bar closed: judged
 assert(!cut.f.live && cut.f.lastEvent.find("EXITED structure")==0);
 // v5.27 THE WINNER'S LAW: once the trail is armed the stop is at breakeven +
 // spread, so a structure close may not steal the trade - the target gets its
 // chance instead of being cut at +0.1R.
 CDecision win; win.f.openT=600; win.f.sl=20; win.f.tp=200; win.f.trailSl=55;
 openStamp=-1; shift=1;
 win.RunLive(obe,false,false); assert(win.f.live);     // structure broken, winner kept
 // v5.27 THE HONEST CLOCK: a working trade is not retired by the calendar -
 // it gets one extension of the plan's budget; an idle trade does not.
 CDecision ext; ext.f.durBars=3; ext.f.trailSl=55; ext.f.dirn=1; ext.f.sl=20;
 shift=4; ext.RunLive(eye,false,false); assert(ext.f.live);          // 3/3 but working -> budget 6
 shift=7; ext.RunLive(eye,false,false);
 assert(!ext.f.live && ext.f.lastEvent.find("EXPIRED duration (6/6 completed bars)")==0);
 // a trail stop WORSE than the plan stop is not "working": no extension
 CDecision weak; weak.f.durBars=3; weak.f.dirn=1; weak.f.sl=60; weak.f.trailSl=55;
 shift=4; weak.RunLive(eye,false,false);
 assert(!weak.f.live && weak.f.lastEvent.find("EXPIRED duration (3/3 completed bars)")==0);
 CDecision idle; idle.f.durBars=3; idle.f.trailSl=0;
 shift=4; idle.RunLive(eye,false,false); assert(!idle.f.live);      // idle expires as before
 assert(idle.f.lastEvent.find("EXPIRED duration (3/3 completed bars)")==0);
}
'''
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / 'test.cpp'
            path.write_text(cpp)
            subprocess.run(['g++', '-std=c++17', '-Wall', '-Wextra', '-Werror', str(path), '-o', str(Path(tmp) / 'test')], check=True)
            subprocess.run([str(Path(tmp) / 'test')], check=True)

if __name__ == '__main__':
    unittest.main()
