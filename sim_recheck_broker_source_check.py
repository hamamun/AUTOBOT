#!/usr/bin/env python3
"""Execute actual swap and retirement request blocks under controlled broker stubs."""
from pathlib import Path
import subprocess,tempfile
src=Path('Modules/Hands.mqh').read_text(); anchor=src.index('//--- THE BORN-GUARD')
start=src.index('            if(ticket > 0)',anchor);end=src.index('            if(swapped && pendTicket > 0)',start)
swap=src[start:end].replace('return;', 'return false;')
start=src.index('            if(ticket>0 && PositionSelectByTicket(ticket))',end)
end=src.index('            if(ticket == 0 && pendTicket == 0) bornAt = 0;',start)
retire=src[start:end].replace('return;', 'return false;')
stub=r'''
#include <string>
#include <cassert>
#include <iostream>
using namespace std;using ulong=unsigned long;using uint=unsigned int;
const int TERMINAL_CONNECTED=1,POSITION_SYMBOL=2,POSITION_MAGIC=3,POSITION_IDENTIFIER=4,ORDER_SYMBOL=5,ORDER_MAGIC=6,TRADE_RETCODE_DONE=7;
string _Symbol="X"; bool connected=true,posVisible=true,orderVisible=true,historyComplete=false;
string posSymbol="X",orderSymbol="X";long posMagic=77,posIdentifier=44,orderMagic=77;
bool TerminalInfoInteger(int){return connected;}bool PositionSelectByTicket(ulong){return posVisible;}bool OrderSelect(ulong){return orderVisible;}
string PositionGetString(int){return posSymbol;} long PositionGetInteger(int k){return k==POSITION_MAGIC?posMagic:posIdentifier;}
string OrderGetString(int){return orderSymbol;}long OrderGetInteger(int){return orderMagic;}
string IntegerToString(int i){return to_string(i);}void Journal_Log(string,string,string){}
struct Trade{int closes=0,cancels=0;bool disappear=false;bool PositionClose(ulong){closes++;if(disappear)posVisible=false;return true;}bool OrderDelete(ulong){cancels++;return true;}uint ResultRetcode(){return TRADE_RETCODE_DONE;}};
struct CDecision{};struct CHands{ulong ticket=500,pendTicket=600;long posId=44,magic=77;bool recoveryBlocked=false;string lastEvent,tfName="M5";Trade trade;
 void OnPositionGone(CDecision&){if(historyComplete)ticket=0;}
 bool Swap(CDecision &dec){bool swapped=true; SWAP return swapped;}
 bool Retire(){ RETIRE return true;}
};
'''.replace(' SWAP',swap).replace(' RETIRE',retire)
main=r'''
int main(){CDecision d;CHands h;h.trade.disappear=true;
 assert(!h.Swap(d) && h.ticket==500 && h.trade.closes==1); // accepted but history delayed
 assert(!h.Swap(d) && h.ticket==500 && h.trade.closes==1); // no duplicate close
 historyComplete=true;assert(h.Swap(d) && h.ticket==0 && h.trade.closes==1);
 posVisible=true;historyComplete=false;CHands active;assert(!active.Swap(d) && active.ticket==500);
 CHands swappedMismatch;posIdentifier=99;assert(!swappedMismatch.Swap(d) && swappedMismatch.recoveryBlocked && swappedMismatch.trade.closes==0);posIdentifier=44;
 CHands stop;assert(stop.Retire() && stop.trade.closes==1 && stop.trade.cancels==1);
 CHands mismatch;posIdentifier=99;assert(!mismatch.Retire() && mismatch.recoveryBlocked && mismatch.trade.closes==0 && mismatch.trade.cancels==0);
 posIdentifier=44;CHands orderMismatch;orderMagic=88;assert(!orderMismatch.Retire() && orderMismatch.trade.closes==1 && orderMismatch.trade.cancels==0 && orderMismatch.recoveryBlocked);
 cout<<"PASS: source swap waits for complete history; retirement only requests tracked identities\n";
}
'''
with tempfile.TemporaryDirectory() as d:
 p=Path(d)/'broker.cpp';p.write_text(stub+main);exe=Path(d)/'broker'
 subprocess.run(['g++','-std=c++17','-Wall','-Wextra','-Werror',str(p),'-o',str(exe)],check=True)
 subprocess.run([str(exe)],check=True)
