#!/usr/bin/env python3
"""Exercise the actual living-TP block with the actual feasibility helper."""
from pathlib import Path
import runpy,subprocess,tempfile
ns=runpy.run_path('sim_tp_source_check.py');base=ns['stub'];helper=ns['method']('bool ConstrainHealthTarget(')
s=Path('Modules/Decision.mqh').read_text();start=s.index('      if(healthOn && f.trigged && f.birthTp > 0 && f.waterMark > 0)',s.index('//--- THE HEALTH SLIDER'));b=s.index('{',start);depth=0
for i in range(b,len(s)):
    if s[i]=='{':depth+=1
    elif s[i]=='}':
        depth-=1
        if depth==0:block=s[start:i+1];break
else:raise RuntimeError('slider missing')
block=block.replace('string no[];', 'vector<string> no(100);').replace('string jr[];', 'vector<string> jr(100);')
# No health proposal itself closes a forecast or bypasses exit gates.
assert 'Terminate(' not in block and 'feasible && MathAbs(want - f.tp)' in block
start_run=s.index('   void RunLive(');end_run=s.index('   // THE COUPLING DOOR',start_run);run=s[start_run:end_run]
for door in ('//--- DEATH', '//--- THE WITHDRAWN DOOR', 'if(chOut)', 'if(f.trigged && ageClock >= f.durBars)', '//--- THE HEALTH SLIDER'):
    assert door in run,door
assert run.index('//--- DEATH')<run.index('if(chOut)')<run.index('if(f.trigged && ageClock >= f.durBars)')<run.index('//--- THE HEALTH SLIDER')
base=base.replace('struct CPerception{int n=80,nHi=0,nLo=0;vector<Rate> r=vector<Rate>(80);', 'struct Verdict{int conf=2,health=0;bool intact=true;};struct CPerception{int n=80,nHi=0,nLo=0;Verdict v;vector<Rate> r=vector<Rate>(80);vector<double> atr=vector<double>(80,2);')
extra=r'''
const double DC_WH_RAIL=.3;const int SYMBOL_TRADE_TICK_VALUE=9,SYMBOL_BID=10,SYMBOL_ASK=11,TIME_DATE=1,TIME_SECONDS=2;
enum {J_OLD_TP,J_BIRTH_TP,J_TP_FLOOR,J_HEALTH_SCORE,J_BAR_TIME,J_EXTRA,J_PHASE,J_CONF_PART,J_HEALTH_PART,J_INTACT_PART,J_AGE_PART,J_ATR,J_WATER,J_WANT_TP,J_HEALTH_ON,J_BID,J_ASK};
vector<string> events;string _lastType;string DoubleToString(double v,int){return to_string(v);}string IntegerToString(int v){return to_string(v);}string TimeToString(long t,int){return to_string(t);}string Journal_Quote(double v){return to_string(v);}string Journal_ForecastId(string,long,long){return "id";}
void Journal_New(vector<string>&,string event,string,string){_lastType=event;}void Journal_Emit(vector<string>&){events.push_back(_lastType);}void Journal_Log(string,string,string){}
struct F{bool trigged=true;int dirn=1,durBars=10;long born=1,journalSeq=1;double birthTp=110,waterMark=104,tp=110,entry=100,lots=1,tpMoney=0;};
'''
cls='struct CDecision {F f;bool healthOn=true;long tpRejectedBorn=0,tpRejectedSeq=0,tpRejectedBar=0;string tpRejectedWhy,tfName="M15";void ComposeLine(){} '+helper+'\n void Slide(CPerception &eye,int ageClock,double atr){'+block+'}\n};'
base=base.replace('struct CDecision{'+ns['methods']+' };',extra+cls);assert 'void Slide(' in base
checks=r'''
int main(){CDecision d;CPerception e;e.r[1].time=123;quote={100,100.2,100};d.Slide(e,2,2);double strong=d.f.tp;assert(strong<110 && strong>104.6);assert(events.back()=="HEALTH_TP");
 e.v.conf=0;e.v.health=2;e.v.intact=false;d.Slide(e,8,2);double weak=d.f.tp;assert(weak<strong && weak>=104.6);
 e.v.conf=2;e.v.health=0;e.v.intact=true;d.Slide(e,2,2);assert(d.f.tp>weak && d.f.tp<=110);
 double prev=d.f.tp;d.healthOn=false;d.Slide(e,2,2);assert(d.f.tp==prev);d.healthOn=true;
 d.f.trigged=false;d.Slide(e,2,2);assert(d.f.tp==prev);d.f.trigged=true;
 d.f.waterMark=111;events.clear();d.Slide(e,2,2);assert(d.f.tp==prev && events.back()=="TP_REFUSED");size_t n=events.size();d.Slide(e,2,2);assert(events.size()==n);
 d.f.waterMark=104;quoteOK=false;d.Slide(e,2,2);assert(d.f.tp==prev);quoteOK=true;
 d.Slide(e,-1,2);assert(d.f.tp==prev && events.back()=="TP_REFUSED");
 e.v.conf=9;d.Slide(e,2,2);assert(d.f.tp==prev && events.back()=="TP_REFUSED");
 cout<<"PASS: actual health slider retains recovery, on/off, pending and infeasible-target behavior\n";}
'''
with tempfile.TemporaryDirectory() as d:
 p=Path(d)/'health.cpp';p.write_text(base+checks);exe=Path(d)/'health'
 subprocess.run(['g++','-std=c++17','-Wall','-Wextra','-Werror',str(p),'-o',str(exe)],check=True)
 subprocess.run([str(exe)],check=True)
