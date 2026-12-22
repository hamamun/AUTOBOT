"""Exercise actual CHands cleanup/update methods using a stub C++ broker.
Not an MT5 compilation or broker integration test.
"""
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]

class HandsBodyTest(unittest.TestCase):
    @unittest.skipUnless(shutil.which('g++'), 'requires g++')
    def test_cleanup_and_blocking(self):
        source = (ROOT / 'Modules/Hands.mqh').read_text()
        start = source.index('   bool HasExposure()')
        end = source.index('   // OPEN - only a live forecast', start)
        methods = source[start:source.rfind('   //----------------------------------------------------------------', start, end)]
        start_gone = source.index('   bool HasClosingDeal(long pid)')
        end_gone = source.index('   void JournalClosed(', start_gone)
        gone = source[start_gone:source.rfind('   //----------------------------------------------------------------', start_gone, end_gone)]
        cpp = r'''
#include <string>
#include <cassert>
using std::string;
using ulong = unsigned long; using uint = unsigned int;
enum EClockState { CS_OPEN, CS_CLOSED };
const int POSITION_SYMBOL=1, POSITION_MAGIC=2, POSITION_IDENTIFIER=3, ORDER_SYMBOL=4, ORDER_MAGIC=5, ORDER_STATE=6;
const int ORDER_STATE_FILLED=7, ORDER_STATE_PARTIAL=8, TERMINAL_CONNECTED=9, TRADE_RETCODE_DONE=10009;
const int ORDER_STATE_CANCELED=10, ORDER_STATE_EXPIRED=11, ORDER_STATE_REJECTED=12, ORDER_POSITION_ID=13, POSITION_TYPE=19;
const int POSITION_TYPE_BUY=0, POSITION_TYPE_SELL=1;
const int DEAL_ENTRY=14, DEAL_ENTRY_OUT=15, DEAL_ENTRY_OUT_BY=16, DEAL_ENTRY_IN=17, DEAL_VOLUME=18;
string _Symbol="X";
bool connected=true, pos=false, order=false, close_ok=true, cancel_ok=true, fill_on_cancel=false;
bool history_known=false, close_deal=false; long history_state=ORDER_STATE_CANCELED;
long pmagic=5, omagic=5; ulong selected=0; int rc=0;
int PositionsTotal(){return pos?1:0;} int OrdersTotal(){return order?1:0;}
ulong PositionGetTicket(int){selected=101;return pos?101:0;}
ulong OrderGetTicket(int){selected=202;return order?202:0;}
string PositionGetString(int){return "X";} long PositionGetInteger(int k){return k==POSITION_MAGIC?pmagic:(k==POSITION_TYPE?POSITION_TYPE_BUY:101);}
string OrderGetString(int){return "X";} long OrderGetInteger(int){return omagic;}
bool OrderSelect(ulong t){return order && t==202;} bool PositionSelectByTicket(ulong t){return pos && t==101;}
bool HistoryOrderSelect(ulong){return history_known;}
long HistoryOrderGetInteger(ulong,int k){return k==ORDER_STATE?history_state:101;}
bool HistorySelectByPosition(ulong){return history_known;} int HistoryDealsTotal(){return close_deal?2:1;}
ulong HistoryDealGetTicket(int i){return 300+i;} long HistoryDealGetInteger(ulong t,int){return t==300?DEAL_ENTRY_IN:DEAL_ENTRY_OUT;}
double HistoryDealGetDouble(ulong,int){return 1.0;}
bool TerminalInfoInteger(int){return connected;} string IntegerToString(int n){return std::to_string(n);}
void Journal_Log(string,string,string) {}
struct F { bool live=false, trigged=false, quoteTriggered=false; string branch="BASE"; }; struct CDecision { F f; int retired=0; void RetireOnTradeClosed(string){if(f.live){f.live=false;retired++;}} };
struct CTrade {
 bool OrderDelete(ulong){ if(fill_on_cancel){order=false;pos=true;rc=1;return false;} rc=cancel_ok?TRADE_RETCODE_DONE:1; if(cancel_ok) order=false; return cancel_ok; }
 bool PositionClose(ulong){rc=close_ok?TRADE_RETCODE_DONE:1; if(close_ok) pos=false; return close_ok;}
 uint ResultRetcode(){return rc;}
};
class CHands {
public:
 long magic=5,posId=101; string line,lastEvent,tfName="M5"; ulong ticket=0,pendTicket=0;
 bool placementUnconfirmed=false,prevLive=false,enabled=true,hedgeOK=true,entriesAllowed=true; int tries=0, closeTries=0, cancelTries=0, opens=0, syncs=0;
 CTrade trade;
 void AdoptPosition(CDecision&,string){ if(pos) {ticket=101;posId=101;} }
 void OpenFor(CDecision&) {opens++;} void SyncStops(CDecision&) {syncs++;} void Compose(CDecision&) {}
 void JournalClosed(long,string) {}
''' + gone + methods + r'''
};
int main(){
 // Exclusion stops only new entries; the forecast stays live.
 CHands excluded; CDecision active; active.f.live=true; excluded.entriesAllowed=false;
 excluded.Update(active,CS_OPEN);assert(active.f.live && excluded.opens==0);
 excluded.entriesAllowed=true;excluded.Update(active,CS_OPEN);assert(excluded.opens==1);
 // A hypothetical ALT already triggered while excluded must not cause
 // a surprise market order when the user re-enables that timeframe.
 CHands resumed; CDecision hypothetical; hypothetical.f.live=true;
 hypothetical.f.branch="ALT";hypothetical.f.trigged=true;hypothetical.f.quoteTriggered=true;
 resumed.Update(hypothetical,CS_OPEN);assert(resumed.opens==0 && hypothetical.f.live);
 // The master off switch still prevents order placement even if allowed.
 CHands disabled; disabled.enabled=false;disabled.Update(active,CS_OPEN);assert(disabled.opens==0);
 // Existing exposure is still managed even if this timeframe is excluded.
 CHands managed;managed.entriesAllowed=false;managed.ticket=101;pos=true;
 managed.Update(active,CS_OPEN);assert(managed.syncs==1 && managed.opens==0);
 active.f.live=false;history_known=true;close_deal=true;managed.Update(active,CS_OPEN);assert(!pos);
 // Broker tracking applies for automatic entries; excluded/advisor mode
 // without existing exposure uses quote simulation instead.
 CHands cm; assert(cm.BrokerTracksEntry()); cm.entriesAllowed=false;
 assert(!cm.BrokerTracksEntry()); pos=true; assert(cm.BrokerTracksEntry());
 assert(cm.HasConfirmedPosition(1) && !cm.HasConfirmedPosition(-1));
 pmagic=6;assert(!cm.HasConfirmedPosition(1));pmagic=5;
 connected=false;assert(!cm.HasConfirmedPosition(1));connected=true;pos=false;
 CHands h; CDecision d;
 pos=true;h.ticket=101; close_ok=false; h.Update(d,CS_OPEN); assert(pos && h.ticket==101 && !h.CanDeclare());
 close_ok=true;history_known=true;close_deal=true;h.Update(d,CS_OPEN); assert(!pos && h.ticket==0 && h.CanDeclare());
 order=true;h.pendTicket=202;cancel_ok=false;h.Update(d,CS_OPEN); assert(order && !h.CanDeclare());
 // v5.24: the retirement sweep runs FIRST, so the same update that cancels the
 // order also reconciles it from history - no phantom ticket survives it.
 cancel_ok=true;h.Update(d,CS_OPEN); assert(!order && h.pendTicket==0 && h.CanDeclare());
 h.Update(d,CS_OPEN); assert(h.CanDeclare());
 // Order fills as cancellation fails. Resulting position must not survive.
 order=true; h.pendTicket=202;fill_on_cancel=true;close_ok=true;h.Update(d,CS_OPEN);
 // v5.24: the sweep reads the history at once - the broker says CANCELED, and
 // the fill it hid was closed by the position scan in the same update, so the
 // account is flat and verified. An UNKNOWN record still fails closed.
 assert(!order && !pos && h.CanDeclare());
 // Manual broker close retires forecast; unavailable history must not reopen.
 CHands m; CDecision md; md.f.live=true; m.ticket=101; m.posId=101; pos=false;
 history_known=false;close_deal=false;m.Update(md,CS_OPEN);assert(md.f.live && m.ticket==101 && !m.CanDeclare());
 history_known=true;close_deal=true;m.Update(md,CS_OPEN);assert(!md.f.live && md.retired==1 && m.ticket==0);
 // An unfilled canceled limit retires its own forecast.
 CHands p; CDecision pd;pd.f.live=true;p.pendTicket=202;order=false;pos=false;
 history_known=true;history_state=ORDER_STATE_CANCELED;p.Update(pd,CS_OPEN);assert(!pd.f.live && pd.retired==1 && p.pendTicket==0);
 connected=false;assert(!h.CanDeclare());
 // Exposure with a different magic is never touched.
 connected=true;fill_on_cancel=false;pos=true;pmagic=6;CHands other;other.Update(d,CS_OPEN);assert(pos && other.CanDeclare());
 // v5.24: a retired forecast closes its trade BEFORE every guard. Advisor
 // mode, a netting account, a dropped connection and a closed market may stop
 // a new entry; none of them may keep a dead plan's trade alive.
 pmagic=5;pos=false;order=false;
 CDecision dead; dead.f.live=false;
 CHands adv; pos=true; adv.ticket=101; adv.enabled=false; close_ok=true;
 history_known=true; close_deal=true; adv.Update(dead,CS_OPEN); assert(!pos && adv.ticket==0);
 CHands net; pos=true; net.ticket=101; net.hedgeOK=false;
 net.Update(dead,CS_OPEN); assert(!pos && net.ticket==0);
 CHands off; pos=true; off.ticket=101; connected=false;
 off.Update(dead,CS_OPEN); assert(!pos && off.ticket==0);
 CHands shut; pos=true; shut.ticket=101; connected=true;
 shut.Update(dead,CS_CLOSED); assert(!pos && shut.ticket==0);
 // An order that vanished without a broker record still fails closed.
 order=true;pos=false;CHands uk;CDecision ud;uk.pendTicket=202;
 cancel_ok=false;fill_on_cancel=true;close_ok=false;history_known=false;
 uk.Update(ud,CS_OPEN); assert(!order && pos && !uk.CanDeclare());
}
'''
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / 'check.cpp'
            path.write_text(cpp)
            subprocess.run(['g++', '-std=c++17', '-Wall', '-Wextra', '-Werror', str(path), '-o', str(Path(tmp) / 'check')], check=True)
            subprocess.run([str(Path(tmp) / 'check')], check=True)

if __name__ == '__main__':
    unittest.main()
