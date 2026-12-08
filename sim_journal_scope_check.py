#!/usr/bin/env python3
"""C++ scope/type sanity for journal/history with stubbed MQL APIs.
Not a MetaEditor compile: MQL APIs/constants and array syntax are simulated.
"""
from pathlib import Path
import re, subprocess, tempfile
j=Path('Modules/Journal.mqh').read_text();h=Path('Modules/TradeHistory.mqh').read_text()
j=re.sub(r'^#include.*$', '',j,flags=re.M)
source=j+'\n'+h
source=source.replace('J_DIR +', 'string(J_DIR) +')
# Array references and simple local/global dynamic-array declarations
source=re.sub(r'\b(string|uchar|long|SHistoryPosition)\s*&\s*(\w+)\[\]',r'vector<\1> &\2',source)
source=re.sub(r'\b(string|uchar|long|SHistoryPosition)\s+((?:\w+\[\]\s*,\s*)*\w+\[\])\s*;',lambda m:' '.join('vector<'+m[1]+'> '+x.strip()[:-2]+';' for x in m[2].split(',')),source)
source=re.sub(r'\b(datetime)\b','datetime_',source)
consts=sorted(set(re.findall(r'\b(?:FILE|ACCOUNT|TERMINAL|DEAL|POSITION|TRADE_RETCODE|TIME|CHAR|CP|INVALID)_[A-Z0-9_]+\b',source)))
stubs='''#include <string>\n#include <vector>\n#include <cstdint>\nusing namespace std; using datetime_=long; using uchar=unsigned char; using ushort=unsigned short; using ulong=unsigned long; using uint=unsigned int;
#define AB_VER "5.13"
'''+''.join('#define '+c+' 1\n' for c in consts)+'''
enum ENUM_DEAL_TYPE { X }; enum ENUM_DEAL_ENTRY { Y };
int StringLen(string); ushort StringGetCharacter(string,int); string ShortToString(ushort); void StringReplace(string&,string,string); int StringToCharArray(string,vector<uchar>&,int,int,int); string IntegerToString(long); string DoubleToString(double,int); string TimeToString(datetime_,int); string EnumToString(ENUM_DEAL_ENTRY); string StringSubstr(string,int,int); long StringToInteger(string); int StringFind(string,string);
string TerminalInfoString(int); string AccountInfoString(int); long AccountInfoInteger(int); int FolderCreate(string,int); int FileOpen(string,int,...); bool FileSeek(int,long,int); int FileReadInteger(int,int); string FileReadString(int); bool FileIsEnding(int); ulong FileSize(int); uint FileWriteString(int,string); void FileFlush(int); void FileClose(int); int GetLastError(); void ResetLastError();
bool GlobalVariableCheck(string); datetime_ GlobalVariableSet(string,double); double GlobalVariableGet(string); bool GlobalVariableSetOnCondition(string,double,double); void GlobalVariablesFlush();
template<class T> int ArrayResize(vector<T>&v,int n,int=0){v.resize(n);return n;} template<class T> int ArraySize(vector<T>&v){return v.size();} template<class T> bool ArraySort(vector<T>&){return true;} template<class T> int ArrayBsearch(vector<T>&,T){return 0;} template<class...T> void Print(T...){}
string _Symbol; int _Digits; double _Point;
datetime_ TimeLocal(); datetime_ TimeCurrent(); double NormalizeDouble(double,int); bool HistorySelect(datetime_,datetime_); bool HistorySelectByPosition(ulong); int HistoryDealsTotal(); ulong HistoryDealGetTicket(int); long HistoryDealGetInteger(ulong,int); double HistoryDealGetDouble(ulong,int); string HistoryDealGetString(ulong,int); int PositionsTotal(); ulong PositionGetTicket(int); long PositionGetInteger(int); bool Clock_PcHistoryWindow(datetime_&,datetime_&,string&); ulong Clock_MonotonicMs();
'''
with tempfile.TemporaryDirectory() as tmp:
    cpp=Path(tmp)/'source.cpp'
    cpp.write_text(stubs+source)
    subprocess.run(['g++','-std=c++17','-Wall','-Wextra','-Werror','-fsyntax-only',str(cpp)],check=True)
print('PASS: journal/history C++ scope and stub-type check (not MQL compilation)')
