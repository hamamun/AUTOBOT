#!/usr/bin/env python3
"""Exercise actual indicator reads and five-vote expressions with C++ stubs."""
from pathlib import Path
import re, subprocess, tempfile
s=Path('Modules/Decision.mqh').read_text()
def body(signature):
 start=s.index(signature);b=s.index('{',start);depth=0
 for i in range(b,len(s)):
  if s[i]=='{':depth+=1
  elif s[i]=='}':
   depth-=1
   if depth==0:return s[start:i+1]
 raise ValueError(signature)
read=body('void ReadInstruments(CPerception &eye)')
read=read.replace('double b0[], b1[], b2[];', 'vector<double> b0,b1,b2;').replace('double rb[];', 'vector<double> rb;')
start=s.index('      bool vVol   =',s.index('bool TryDeclare('));end=s.index('      if(votes >= 2)',start)
votes=s[start:end].replace('"vol " +','string("vol ") +')
stubs=r'''
#include <vector>
#include <string>
#include <cmath>
#include <cassert>
#include <iostream>
using namespace std; const double EMPTY_VALUE=1e100,DC_ADX_LVL=25,DC_ER_LVL=.3;const int DC_ER_W=12;
struct Rate {double close=0;long tick_volume=0;};struct Verdict {int dir=0;};struct CPerception {vector<Rate> r=vector<Rate>(20); double volAvg=100;Verdict v;};
struct F {int votes=0; string voteTxt;};
struct Buffer {bool ok=true;double value=0;}; Buffer vals[4];
template<class T> void ArraySetAsSeries(vector<T>&,bool){} double MathAbs(double v){return abs(v);} bool MathIsValidNumber(double v){return isfinite(v);}
int CopyBuffer(int h,int b,int,int,vector<double>&a){int i=(h==2?3:b);if(!vals[i].ok)return 0;a=vector<double>{0,vals[i].value,0};return 3;}
struct CDecision {int hADX=1,hRSI=2;double adx,pdi,mdi,rsi,er;bool adxReady,rsiReady;F f;
 READ
 void Vote(CPerception &eye,bool bull){int dirn=(bull?1:-1);
 VOTES
 }
};
'''.replace(' READ',read).replace(' VOTES',votes)
tests=r'''
int main(){CPerception eye;eye.r[1].tick_volume=120;eye.v.dir=1;for(int i=1;i<=13;i++)eye.r[i].close=200-i;
 vals[0].value=30;vals[1].value=40;vals[2].value=10;vals[3].value=30;
 CDecision d;d.ReadInstruments(eye);d.Vote(eye,true);assert(d.adxReady && d.rsiReady && d.f.votes==5);
 vals[2].ok=false;d.ReadInstruments(eye);d.Vote(eye,true);assert(!d.adxReady && d.f.votes==4 && d.f.voteTxt.find("adx UNAVAILABLE")!=string::npos);
 vals[2].ok=true;vals[1].value=EMPTY_VALUE;d.ReadInstruments(eye);d.Vote(eye,true);assert(!d.adxReady && d.f.votes==4);
 vals[1].value=40;vals[3].value=-1;d.ReadInstruments(eye);d.Vote(eye,true);assert(!d.rsiReady && d.f.votes==4 && d.f.voteTxt.find("rsi UNAVAILABLE")!=string::npos);
 vals[3].value=65;d.ReadInstruments(eye);d.Vote(eye,true);assert(d.rsiReady && d.f.voteTxt.find("rsi FAIL")!=string::npos);
 vals[0].value=25;d.ReadInstruments(eye);d.Vote(eye,true);assert(d.adxReady && d.f.voteTxt.find("adx FAIL")!=string::npos);
 cout<<"PASS: actual five-vote readiness, invalid readings and unchanged valid thresholds\n";}
'''
with tempfile.TemporaryDirectory() as td:
 p=Path(td)/'read.cpp';p.write_text(stubs+tests);exe=Path(td)/'read'
 subprocess.run(['g++','-std=c++17','-Wall','-Wextra','-Werror',str(p),'-o',str(exe)],check=True)
 subprocess.run([str(exe)],check=True)
