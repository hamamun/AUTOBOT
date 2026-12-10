#!/usr/bin/env python3
"""Full Decision.mqh scope/type sanity in C++ stubs; not MetaEditor."""
from pathlib import Path
import re, subprocess, tempfile
s=Path('Modules/Decision.mqh').read_text()
s=re.sub(r'^#include.*$', '',s,flags=re.M)
s=re.sub(r'\b(string|double)\s+((?:\w+\[\]\s*,\s*)*\w+\[\])\s*;',lambda m:' '.join('vector<'+m[1]+'> '+x.strip()[:-2]+';' for x in m[2].split(',')),s)
# MQL permits concatenation of string expressions without std::string casts.
for literal in ('vol ', 'death: below the ', 'death: above the ', 'WITHDRAWN: the eye turned '):
    s=s.replace('"'+literal+'" +', 'string("'+literal+'") +')
consts=sorted(set(re.findall(r'\b(?:ACCOUNT|DEAL|ORDER|POSITION|SYMBOL|TERMINAL|TIME|J)_[A-Z0-9_]+\b',s)))
stubs='''#include <string>\n#include <vector>\n#include <algorithm>\nusing namespace std; using ulong=unsigned long; using uint=unsigned int; using datetime=long; using ENUM_TIMEFRAMES=int; using EClockState=int;\nconst int CS_CLOSED=0;\n'''+''.join(f'#define {c} {i+1}\n' for i,c in enumerate(consts))+'''
string _Symbol, g_journalSettings; int _Digits; double _Point; double HN_AT=0.5; const double EMPTY_VALUE=1e100; const int PRICE_CLOSE=0, PC_SWING_MAX=10;
struct MqlTick {double bid,ask,last; datetime time;}; bool SymbolInfoTick(string,MqlTick&);
datetime TimeCurrent();
struct Rate {double open,high,low,close; long tick_volume; datetime time;}; bool Reversal_ValidCandle(const Rate&);
struct Verdict {bool ready,intact;int dir,conf,health; double jitter; string line;};
struct CPerception {int n,nHi,nLo; double volAvg; vector<Rate> r;vector<double> atr,swHiP,swLoP;vector<int> swHiB,swLoB;Verdict v;};
struct CHunt {bool fireBull,fireNow; datetime fireT; double fireLvl;string fireTrig; template<class...T> void NoteForecast(T...){} };
string AccountInfoString(int);long AccountInfoInteger(int);double AccountInfoDouble(int); int StringLen(string);unsigned short StringGetCharacter(string,int); string IntegerToString(long);string DoubleToString(double,int); string TimeToString(datetime,int); int StringFind(string,string); template<class...T> string StringFormat(T...){return "";}
int iADX(string,int,int);int iRSI(string,int,int,int);int PeriodSeconds(int);int iBarShift(string,int,datetime);int Clock_SecondsLeft();
long SymbolInfoInteger(string,int);bool SymbolInfoInteger(string,int,long&);double SymbolInfoDouble(string,int);double NormalizeDouble(double,int);double MathAbs(double);double MathFloor(double);double MathCeil(double);bool MathIsValidNumber(double);template<class T,class U> double MathMax(T a,U b){return max((double)a,(double)b);}template<class T,class U> double MathMin(T a,U b){return min((double)a,(double)b);}
template<class T> void ArraySetAsSeries(vector<T>&,bool){} template<class T> int ArraySize(vector<T>&v){return v.size();} int CopyBuffer(int,int,int,int,vector<double>&);
bool GlobalVariableCheck(string);double GlobalVariableGet(string);datetime GlobalVariableSet(string,double);bool GlobalVariableDel(string);
bool HistorySelectByPosition(ulong);int HistoryDealsTotal();ulong HistoryDealGetTicket(int);long HistoryDealGetInteger(ulong,int);double HistoryDealGetDouble(ulong,int);
void Journal_Log(string,string,string);void Journal_New(vector<string>&,string,string,string);void Journal_Emit(vector<string>&);string Journal_ForecastId(string,long,long);long Journal_NextForecastSeq(string);void Journal_PositionDeals(string,long,long,long,bool=false);string Journal_Quote(double);
'''
with tempfile.TemporaryDirectory() as tmp:
 p=Path(tmp)/'decision.cpp';p.write_text(stubs+s)
 subprocess.run(['g++','-std=c++17','-Wall','-Wextra','-Werror','-fsyntax-only',str(p)],check=True)
print('PASS: full Decision C++ scope/type shim (not MetaEditor)')
