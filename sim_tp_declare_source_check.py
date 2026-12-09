#!/usr/bin/env python3
"""Actual TryDeclare and TP source with synthetic candle/broker data, not MT5."""
from pathlib import Path
import runpy,subprocess,tempfile
ns=runpy.run_path('sim_tp_source_check.py'); base=ns['stub']; select=ns['methods']; declare=ns['method']('bool TryDeclare(')
declare=declare.replace('"vol " +','string("vol ") +').replace('"death: below the " +','string("death: below the ") +').replace('"death: above the " +','string("death: above the ") +')
base=base.replace('struct Rate{double open=99,high=100,low=99,close=100;long time=1;};','struct Rate{double open=99,high=100,low=99,close=100;long time=1,tick_volume=120;};')
old='struct CPerception{int n=80,nHi=0,nLo=0;vector<Rate> r=vector<Rate>(80);vector<double> swHiP=vector<double>(10),swLoP=vector<double>(10);vector<int> swHiB=vector<int>(10),swLoB=vector<int>(10);};'
new='struct Verdict{int dir=1,conf=2,health=0;bool intact=true;double jitter=0;};struct CPerception{int n=80,nHi=0,nLo=0;double volAvg=100;Verdict v;vector<Rate> r=vector<Rate>(80);vector<double> atr=vector<double>(80,2),swHiP=vector<double>(10),swLoP=vector<double>(10);vector<int> swHiB=vector<int>(10),swLoB=vector<int>(10);};'
assert old in base;base=base.replace(old,new)
base=base.replace('double SymbolInfoDouble(string,int){return tickSize;}', 'double SymbolInfoDouble(string,int p){if(p==SYMBOL_TRADE_TICK_SIZE)return tickSize;if(p==11)return 1;if(p==12)return .01;if(p==13)return 100;if(p==14)return .01;return 0;}')
extra=r'''
const int SYMBOL_TRADE_TICK_VALUE=11,SYMBOL_VOLUME_MIN=12,SYMBOL_VOLUME_MAX=13,SYMBOL_VOLUME_STEP=14,SYMBOL_SPREAD=15,ACCOUNT_EQUITY=16;
const double DC_ADX_LVL=25,DC_ER_LVL=.3,DC_SLBUF=.3,DC_MINROOM=1,DC_BREATH=2,DC_RISK=1,DC_COVER=3;
long spread=1;long SymbolInfoInteger(string,int){return spread;}double AccountInfoDouble(int){return 10000;}
string DoubleToString(double x,int){return to_string(x);}string IntegerToString(long x){return to_string(x);}int StringFind(string a,string b){auto n=a.find(b);return n==string::npos ? -1 : (int)n;}
int Clock_SecondsLeft(){return 0;}int PeriodSeconds(int){return 900;}long Journal_NextForecastSeq(string){return 1;}
struct CHunt {bool fireBull=true;string fireTrig="break of";double fireLvl=100;long fireT=1;int noted=0;void NoteForecast(double,int n){noted=n;}};
struct F{string lastEvent,voteTxt,gateTxt,grade,branch,treeTxt;int votes=0,dirn=0,durBars=0,birthConf=0,birthHealth=0;bool live=false,trigged=false,markSeeded=false,ratchetOn=false,adaptiveBasis=false,adaptiveArmed=false,adaptivePaused=false;double entry=0,sl=0,tp=0,lots=0,riskDist=0,oneRmoney=0,tpMoney=0,death=0,breakoutLevel=0,birthTp=0,waterMark=0,markCandidate=0,adaptiveEntry=0,adaptiveRisk=0,adaptiveLots=0;long born=0,journalSeq=0,markBar=0,adaptivePid=0;};
'''
cls='struct CDecision{F f;bool adxReady=true,rsiReady=true,bypassRisk=false;double adx=30,pdi=40,mdi=10,rsi=50,er=.5;int lastEyeDir=0,tf=1;long breakoutJournalBar=0;string tfName="M15";void ComposeLine(){}void JournalForecastData(){} '+select+'\n'+declare+'\n};'
base=base.replace('struct CDecision{'+select+' };',extra+cls)
assert 'bool TryDeclare(' in base
checks=r'''
int main(){CPerception e;CHunt h;CDecision d;e.nLo=2;e.swLoP[0]=95.8;e.swLoB[0]=20;e.r[20].low=95.8;e.swLoP[1]=94;e.swLoB[1]=30;e.r[30].low=94;
 e.nHi=2;e.swHiP[0]=110;e.swHiB[0]=10;e.r[10].high=110;e.swHiP[1]=108;e.swHiB[1]=15;e.r[15].high=108;
 assert(d.TryDeclare(e,h));assert(d.f.live && d.f.tp==106 && d.f.birthTp==106 && d.f.durBars==6 && h.noted==6 && d.f.votes>=3);
 CDecision near;CHunt h2; e.swHiP[1]=102;e.r[15].high=102;assert(!near.TryDeclare(e,h2));assert(near.f.lastEvent.find("no room")!=string::npos && h2.noted==0);
 e.swHiP[1]=108;e.r[15].high=108;e.swLoP[0]=93;e.r[20].low=93;CDecision wide;assert(!wide.TryDeclare(e,h2));assert(wide.f.lastEvent.find("no room")!=string::npos);
 e.swLoP[0]=98;e.r[20].low=98;CDecision shallow;assert(!shallow.TryDeclare(e,h2));assert(shallow.f.lastEvent.find("no breath")!=string::npos);
 e.swLoP[0]=95.8;e.r[20].low=95.8;spread=300;CDecision expensive;assert(!expensive.TryDeclare(e,h2));assert(expensive.f.lastEvent.find("cover costs")!=string::npos);spread=1;
 quoteOK=false;CDecision missing;assert(!missing.TryDeclare(e,h2));assert(missing.f.lastEvent.find("target unavailable")!=string::npos);quoteOK=true;
 CPerception e2;e2.v.dir=-1;e2.nHi=2;e2.swHiP[0]=104.2;e2.swHiB[0]=20;e2.r[20].high=104.2;e2.swHiP[1]=106;e2.swHiB[1]=30;e2.r[30].high=106;
 e2.nLo=2;e2.swLoP[0]=92;e2.swLoB[0]=10;e2.r[10].low=92;e2.swLoP[1]=90;e2.swLoB[1]=15;e2.r[15].low=90;
 CHunt hs;hs.fireBull=false;CDecision sold;sold.pdi=10;sold.mdi=40;assert(sold.TryDeclare(e2,hs) && sold.f.tp==94 && sold.f.durBars==6);
 e2.swLoP[1]=98;e2.r[15].low=98;CDecision sellNear;sellNear.pdi=10;sellNear.mdi=40;assert(!sellNear.TryDeclare(e2,hs));assert(sellNear.f.lastEvent.find("no room")!=string::npos);
 cout<<"PASS: actual TryDeclare retains 1R, breath, spread, votes and duration with new target\n";
}
'''
with tempfile.TemporaryDirectory() as d:
 p=Path(d)/'declare.cpp';p.write_text(base+checks);exe=Path(d)/'declare'
 subprocess.run(['g++','-std=c++17','-Wall','-Wextra','-Werror',str(p),'-o',str(exe)],check=True)
 subprocess.run([str(exe)],check=True)
