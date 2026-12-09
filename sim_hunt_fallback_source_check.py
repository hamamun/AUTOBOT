#!/usr/bin/env python3
"""Test actual Hunt trigger/location fallback under C++ stubs, not MT5."""
from pathlib import Path
import subprocess,tempfile
s=Path('Modules/Hunt.mqh').read_text()
anchor=s.index('// A higher-priority pattern')
start=s.index('if(!matched)',anchor);b=s.index('{',start);depth=0
for i in range(b,len(s)):
 if s[i]=='{':depth+=1
 elif s[i]=='}':
  depth-=1
  if depth==0:
   fallback=s[start:i+1];break
program=r'''
#include <string>
#include <cmath>
#include <cassert>
#include <iostream>
using namespace std; double MathAbs(double x){return abs(x);} const double HN_AT=.5;
void check(int side,bool hammer,bool star,bool bullEng,bool bearEng,bool expect,string name){
 bool bullInBr=false,bearInBr=false,decBull=false,decBear=false,twB=false,twT=false;
 bool matched=false,bullSide=false,bearSide=false;double c1=100,atr=2,lvl=0;
 string trig="hammer",lname="",Lnames[1]={"edge"};double Lvls[1]={100};int Lside[1]={side},nL=1;
 FALLBACK
 assert(matched==expect);if(expect){assert(trig==name);assert((bullSide?1:-1)==side);assert(bearSide==!bullSide);assert(lvl==100 && lname=="edge");}
}
int main(){check(-1,true,true,false,false,true,"star");check(-1,true,false,false,true,true,"bearish engulfing");check(1,false,true,true,false,true,"bullish engulfing");check(-1,true,false,true,false,false,"");cout<<"PASS: actual Hunt priority/location fallback on both sides\n";}
'''.replace(' FALLBACK',fallback)
with tempfile.TemporaryDirectory() as td:
 p=Path(td)/'hunt.cpp';p.write_text(program);exe=Path(td)/'hunt'
 subprocess.run(['g++','-std=c++17','-Wall','-Wextra','-Werror',str(p),'-o',str(exe)],check=True)
 subprocess.run([str(exe)],check=True)
