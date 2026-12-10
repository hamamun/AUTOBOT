#!/usr/bin/env python3
"""Whole Hands.mqh C++ scope/type sanity with MQL API stubs, not MQL compilation."""
from pathlib import Path
import re, subprocess, tempfile
s=Path('Modules/Hands.mqh').read_text()
s=re.sub(r'^#include.*$', '',s,flags=re.M)
s=re.sub(r'\bstring\s+(\w+)\[\];',r'vector<string> \1;',s)
# MQL permits direct string concatenation; C++ needs a std::string operand.
s=s.replace('line += " (" + (gap >= 0', 'line += string(" (") + (gap >= 0')
s=s.replace('string s = "Terminal: " +\n', 'string s = string("Terminal: ") +\n')
s=s.replace('                 " | tick " + (qOK', '                 string(" | tick ") + (qOK')
constants=sorted(set(re.findall(r'\b(?:ACCOUNT|DEAL|ORDER|POSITION|SYMBOL|TERMINAL|TRADE_RETCODE|MQL|J)_[A-Z0-9_]+\b',s)))
preamble='''#include <string>\n#include <vector>\n#include <cmath>\nusing namespace std; using ulong=unsigned long; using uint=unsigned int; using datetime=long;
using ENUM_ACCOUNT_MARGIN_MODE=int; using ENUM_ORDER_STATE=int; using ENUM_DEAL_ENTRY=int; using ENUM_DEAL_TYPE=int; using ENUM_POSITION_TYPE=int; using ENUM_SYMBOL_TRADE_MODE=int; using EClockState=int;
const int CS_CLOSED=0;
'''+''.join(f'#define {c} {i+1}\n' for i,c in enumerate(constants))+'''
string _Symbol; int _Digits; double _Point; const double EMPTY_VALUE=1e100; bool MathIsValidNumber(double);
struct MqlTick {double bid,ask; datetime time;}; bool SymbolInfoTick(string,MqlTick&);
struct F {bool live,trigged,adaptiveBasis,adaptivePaused; int dirn,votes; string branch,grade,lastEvent; long born,journalSeq; double waterMark,entry,sl,tp,lots,tpMoney;};
struct CDecision { F f; int tf; bool adaptiveOn,trailOn; void Persist(); void ComposeLine(); void ForceRetire(string); void CaptureAdaptiveBasis(long,double,double,double); };
class CTrade { public:
 template<class...T> void SetExpertMagicNumber(T...){} template<class...T> void SetDeviationInPoints(T...){} template<class...T> void SetTypeFilling(T...){}
 template<class...T> bool PositionClose(T...){return true;} template<class...T> bool OrderDelete(T...){return true;} template<class...T> bool OrderModify(T...){return true;} template<class...T> bool PositionModify(T...){return true;}
 template<class...T> bool Buy(T...){return true;} template<class...T> bool Sell(T...){return true;} template<class...T> bool BuyLimit(T...){return true;} template<class...T> bool SellLimit(T...){return true;}
 uint ResultRetcode(){return 0;} ulong ResultOrder(){return 0;} ulong ResultDeal(){return 0;} string ResultRetcodeDescription(){return "";}
};
string IntegerToString(long); string DoubleToString(double,int); long Decision_ServerHash();
long AccountInfoInteger(int); string AccountInfoString(int); long SymbolInfoInteger(string,int); bool SymbolInfoInteger(string,int,long&); double SymbolInfoDouble(string,int); long TerminalInfoInteger(int);
int StringLen(string); int StringFind(string,string); bool GlobalVariableCheck(string); datetime GlobalVariableSet(string,double); double GlobalVariableGet(string); bool GlobalVariableDel(string); void GlobalVariablesFlush(); ulong GetTickCount64();
bool HistoryDealSelect(ulong); string HistoryDealGetString(ulong,int); long HistoryDealGetInteger(ulong,int); double HistoryDealGetDouble(ulong,int); int HistoryDealsTotal(); ulong HistoryDealGetTicket(int); bool HistorySelectByPosition(ulong);
bool HistorySelect(datetime,datetime); datetime TimeCurrent();
long MQLInfoInteger(int); string TimeToString(datetime,int); int TIME_SECONDS=1;
bool HistoryOrderSelect(ulong); string HistoryOrderGetString(ulong,int); long HistoryOrderGetInteger(ulong,int); double HistoryOrderGetDouble(ulong,int);
int PositionsTotal(); ulong PositionGetTicket(int); bool PositionSelectByTicket(ulong); long PositionGetInteger(int); double PositionGetDouble(int); string PositionGetString(int);
int OrdersTotal(); ulong OrderGetTicket(int); bool OrderSelect(ulong); long OrderGetInteger(int); double OrderGetDouble(int); string OrderGetString(int);
double NormalizeDouble(double,int); double MathAbs(double); double MathMax(double,double); datetime iTime(string,int,int);
void Journal_Log(string,string,string); void Journal_New(vector<string>&,string,string,string); string Journal_ForecastId(string,long,long); void Journal_Emit(vector<string>&); void Journal_PositionDeals(string,long,long,long,bool=false); string Journal_Quote(double);
template<class...T> void Print(T...){}
'''
with tempfile.TemporaryDirectory() as tmp:
 p=Path(tmp)/'hands.cpp';p.write_text(preamble+s)
 subprocess.run(['g++','-std=c++17','-Wall','-Wextra','-Werror','-fsyntax-only',str(p)],check=True)
print('PASS: full Hands C++ scope/type shim (not MetaEditor)')
