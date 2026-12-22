"""Compile the ACTUAL Modules/State.mqh text with C++ stubs and exercise it.

Not an MT5 compilation test. It is the strongest mechanical check available
outside MetaEditor: the real module source (every function, every call, every
field access) must compile, and the memory must round-trip through an
in-memory file system, honour the restore rules and adopt broker exposure.

Why this exists (abb.md Ch0 lessons): a checker that only greps can green-light
a typo; the compiler cannot. MQL5 syntax that C++ shares is kept verbatim -
only these documented differences are adapted:
  * `string &arr[]` / `string arr[]`  -> std::vector<std::string>
  * ArrayResize/ArraySize            -> vector resize/size
  * a ?: between a const char* and a std::string -> wrapped in std::string
"""
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]

SHIMS = r'''
#include <string>
#include <vector>
#include <map>
#include <cstdio>
#include <cstdarg>
#include <cstdlib>
#include <cassert>
#include <algorithm>

using std::string;
using StrArr = std::vector<string>;
using datetime = long long;
using ULong = unsigned long long;
using uint = unsigned int;
using ushort = unsigned short;
using uchar = unsigned char;

// ---- MQL5 language bits used by State.mqh ------------------------------
const int INVALID_HANDLE = -1;
const int ACCOUNT_LOGIN = 1;
const int TERMINAL_CONNECTED = 2;
int  StringLen(string s) { return (int)s.size(); }
ushort StringGetCharacter(string s, int i) { return i < (int)s.size() ? (ushort)(unsigned char)s[i] : 0; }
string CharToString(uchar c) { return string(1, (char)c); }
bool StringReplace(string &s, string find, string repl)
{
   if(find.empty()) return false;
   size_t p = 0; bool any = false;
   while((p = s.find(find, p)) != string::npos) { s.replace(p, find.size(), repl); p += repl.size(); any = true; }
   return any;
}
int StringFind(string s, string sub, int start = 0)
{
   size_t p = s.find(sub, (size_t)start);
   return p == string::npos ? -1 : (int)p;
}
string StringSubstr(string s, int start, int count = -1)
{
   if(start < 0 || start > (int)s.size()) return "";
   if(count < 0) return s.substr((size_t)start);
   return s.substr((size_t)start, (size_t)count);
}
string StringFormat(const char *fmt, ...)
{
   char buf[4096];
   va_list ap; va_start(ap, fmt);
   std::vsnprintf(buf, sizeof(buf), fmt, ap);
   va_end(ap);
   return string(buf);
}
string IntegerToString(long v) { return std::to_string(v); }
string DoubleToString(double v, int d)
{
   char buf[64]; std::snprintf(buf, sizeof(buf), "%.*f", d, v);
   return string(buf);
}
long   StringToInteger(string s) { return s.empty() ? 0 : std::atoll(s.c_str()); }
double StringToDouble(string s)  { return s.empty() ? 0.0 : std::atof(s.c_str()); }
double MathAbs(double v) { return v < 0 ? -v : v; }

long long fakeNow = 1700000000;      // TimeLocal
long long fakeSv  = 1700003600;      // TimeCurrent
long long fakeLogin = 12345678;
string _Symbol = "XAUUSDm";
int    _Digits = 2;
datetime TimeLocal()   { return fakeNow; }
datetime TimeCurrent() { return fakeSv; }

// ---- file system (in memory, one "Common\Files" namespace) -------------
enum { FILE_READ=1, FILE_WRITE=2, FILE_TXT=4, FILE_ANSI=8, FILE_COMMON=16,
       FILE_SHARE_READ=32, FILE_SHARE_WRITE=64, FILE_REWRITE=128 };
std::map<string,string> g_fs;
std::map<int,std::pair<string,size_t>> g_open;
int g_nextHandle = 1;
int g_lastError = 0;
int GetLastError() { return g_lastError; }
bool FolderCreate(string, int) { return true; }
bool FileIsExist(string name, int) { return g_fs.count(name) != 0; }
int FileOpen(string name, int flags, short = '\t', uint = 0)
{
   if(flags & FILE_WRITE)
     {
      g_fs[name] = "";
      int h = g_nextHandle++;
      g_open[h] = {name, 0};
      return h;
     }
   if(!g_fs.count(name)) { g_lastError = 5004; return INVALID_HANDLE; }
   int h = g_nextHandle++;
   g_open[h] = {name, 0};
   return h;
}
void FileClose(int h) { g_open.erase(h); }
void FileWriteString(int h, string s)
{
   auto it = g_open.find(h); if(it == g_open.end()) return;
   string &f = g_fs[it->second.first];
   size_t pos = it->second.second;
   if(pos > f.size()) pos = f.size();
   f = f.substr(0, pos) + s + f.substr(pos);
   it->second.second = pos + s.size();
}
bool FileIsEnding(int h)
{
   auto it = g_open.find(h); if(it == g_open.end()) return true;
   return it->second.second >= g_fs[it->second.first].size();
}
string FileReadString(int h)
{
   auto it = g_open.find(h); if(it == g_open.end()) return "";
   const string &f = g_fs[it->second.first];
   size_t p = it->second.second;
   size_t nl = f.find('\n', p);
   if(nl == string::npos)
     {
      string out = f.substr(p);
      it->second.second = f.size();
      return out;
     }
   string out = f.substr(p, nl - p);
   it->second.second = nl + 1;
   return out;
}
bool FileDelete(string name, int) { g_fs.erase(name); return true; }
bool FileMove(string src, int, string dst, int flags)
{
   if(!g_fs.count(src)) { g_lastError = 5004; return false; }
   if(g_fs.count(dst) && !(flags & FILE_REWRITE)) { g_lastError = 5005; return false; }
   g_fs[dst] = g_fs[src];
   g_fs.erase(src);
   return true;
}

// ---- broker / terminal stubs -------------------------------------------
long long AccountInfoInteger(int) { return fakeLogin; }
bool TerminalInfoInteger(int) { return true; }
const int POSITION_SYMBOL=1, POSITION_MAGIC=2, POSITION_IDENTIFIER=3, POSITION_TYPE=4,
          POSITION_PRICE_OPEN=5, POSITION_SL=6, POSITION_TP=7, POSITION_VOLUME=8,
          POSITION_TIME=9;
const int ORDER_SYMBOL=20, ORDER_MAGIC=21, ORDER_TYPE=22, ORDER_PRICE_OPEN=23,
          ORDER_SL=24, ORDER_TP=25, ORDER_VOLUME_CURRENT=26, ORDER_TIME_SETUP=27;
const int POSITION_TYPE_BUY=0, POSITION_TYPE_SELL=1;
const int ORDER_TYPE_BUY_LIMIT=2, ORDER_TYPE_SELL_LIMIT=3, ORDER_TYPE_BUY_STOP=4,
          ORDER_TYPE_BUY_STOP_LIMIT=6;
struct BrokerPos { string sym; long long magic; long long id; long long type;
                   double open, sl, tp, vol; long long time; };
struct BrokerOrd { string sym; long long magic; long long type;
                   double open, sl, tp, vol; long long time; };
std::vector<BrokerPos> g_pos;
std::vector<BrokerOrd> g_ord;
int g_selPos = -1, g_selOrd = -1;
int PositionsTotal() { return (int)g_pos.size(); }
ULong PositionGetTicket(int i) { g_selPos = i; return 1000 + (ULong)i; }
string PositionGetString(int k) { return k == POSITION_SYMBOL ? g_pos[g_selPos].sym : ""; }
long long PositionGetInteger(int k)
{
   const BrokerPos &p = g_pos[g_selPos];
   if(k == POSITION_MAGIC) return p.magic;
   if(k == POSITION_IDENTIFIER) return p.id;
   if(k == POSITION_TYPE) return p.type;
   if(k == POSITION_TIME) return p.time;
   return 0;
}
double PositionGetDouble(int k)
{
   const BrokerPos &p = g_pos[g_selPos];
   if(k == POSITION_PRICE_OPEN) return p.open;
   if(k == POSITION_SL) return p.sl;
   if(k == POSITION_TP) return p.tp;
   if(k == POSITION_VOLUME) return p.vol;
   return 0.0;
}
int OrdersTotal() { return (int)g_ord.size(); }
ULong OrderGetTicket(int i) { g_selOrd = i; return 2000 + (ULong)i; }
string OrderGetString(int k) { return k == ORDER_SYMBOL ? g_ord[g_selOrd].sym : ""; }
long long OrderGetInteger(int k)
{
   const BrokerOrd &o = g_ord[g_selOrd];
   if(k == ORDER_MAGIC) return o.magic;
   if(k == ORDER_TYPE) return o.type;
   if(k == ORDER_TIME_SETUP) return o.time;
   return 0;
}
double OrderGetDouble(int k)
{
   const BrokerOrd &o = g_ord[g_selOrd];
   if(k == ORDER_PRICE_OPEN) return o.open;
   if(k == ORDER_SL) return o.sl;
   if(k == ORDER_TP) return o.tp;
   if(k == ORDER_VOLUME_CURRENT) return o.vol;
   return 0.0;
}
void Print() {}
void Print(const string &) {}
template <class... T> void Print(const string &, const T&...) {}
void Journal_Log(string, string, string) {}
string Panel_Clean(string s) { return s; }   // v5.20: markers stripped for the file

#define AB_VER "5.15"

// ---- the types State.mqh touches (field names identical to the MQL) ----
// MQL5 zero-initializes every member of a class/struct instance; C++ does not.
// The stubs carry =0/false/"" so the harness has MQL semantics, not C++ ones.
struct SForecast
  {
   bool live=false; int dirn=0; string branch="", grade=""; int votes=0;
   double entry=0, sl=0, tp=0, lots=0, riskDist=0, oneRmoney=0, tpMoney=0, death=0;
   datetime born=0, openT=0; int durBars=0; bool trigged=false, quoteTriggered=false, recovered=false;
   string line="", lastEvent="", treeTxt="", voteTxt="", gateTxt="";
   double trailSl=0; int trailVotes=0; string trailGrade=""; datetime trailBar=0;   // v5.25
  };
struct CDecision
  {
   SForecast f;
   datetime lastFireUsed=0, reversalBar=0; int lastTrend=0;
   string tfName="";
   void AdoptRecovered(int dirn, double entry, double sl, double tp, double lots,
                       datetime born, bool pending, string)
     {
      f.live = true; f.recovered = true; f.dirn = dirn;
      f.entry = entry; f.sl = sl; f.tp = tp; f.lots = lots; f.born = born;
      f.branch = pending ? "ALT" : "BASE";
      f.trigged = !pending; f.durBars = 0;
      // mirror of Decision.mqh AdoptRecovered (locked by sim_decision_check S27):
      // the broker stop IS the falsifier; with no stop, a sentinel price cannot cross
      f.riskDist = (sl > 0 ? std::abs(entry - sl) : 0);
      f.death    = (sl > 0 ? sl : (f.dirn > 0 ? 0.0 : 1e15));
     }
  };
struct CHands
  {
   long magic=0; string tfName=""; string lastEvent="";
   ULong ticket=0, pendTicket=0; long posId=0; int tries=0; datetime lastTryBar=0;
   bool prevLive=false, placementUnconfirmed=false;
  };
struct CHunt { bool hasFire=false; datetime fireT=0; double fireLvl=0; };
'''


class StateModuleTest(unittest.TestCase):
    @unittest.skipUnless(shutil.which('g++'), 'requires g++')
    def test_memory_round_trip_and_recovery(self):
        src = (ROOT / 'Modules/State.mqh').read_text()
        body = src[src.index('#ifndef STATE_MQH'):src.index('#endif // STATE_MQH')]
        # include guards/includes are provided by the harness
        body = "\n".join(l for l in body.split("\n")
                         if not l.startswith('#include') and
                         not l.startswith('#ifndef') and not l.startswith('#define STATE_MQH'))
        # documented MQL -> C++ adaptations (syntax only, no logic change)
        body = body.replace('string &keys[]', 'StrArr &keys').replace('string &vals[]', 'StrArr &vals')
        body = body.replace('string keys[];', 'StrArr keys;').replace('string vals[];', 'StrArr vals;')
        body = body.replace('ArrayResize(keys, 0);', 'keys.resize(0);')
        body = body.replace('ArrayResize(vals, 0);', 'vals.resize(0);')
        body = body.replace('ArrayResize(keys, n + 1);', 'keys.resize(n + 1);')
        body = body.replace('ArrayResize(vals, n + 1);', 'vals.resize(n + 1);')
        body = body.replace('ArraySize(keys)', '(int)keys.size()')
        body = body.replace('ulong ', 'ULong ')
        body = body.replace('(ulong)', '(ULong)')
        body = body.replace('return(ST_DIR + ', 'return(string(ST_DIR) + ')
        for pfx in ('" M5:"', '" M15:"', '" M30:"'):
            body = body.replace('what += %s  +' % pfx, 'what += string(%s)  +' % pfx)
            body = body.replace('what += %s +' % pfx, 'what += string(%s) +' % pfx)
        # MQL joins a const char* and a std::string in ?: - C++ needs the type said out loud
        body = body.replace('(sym == "" ? "another chart" : sym)',
                            '(sym == "" ? string("another chart") : sym)')
        body = body.replace('why = (what == "" ? "state restored - nothing was in flight" :\n'
                            '                       "state restored:" + what);',
                            'why = (what == "" ? string("state restored - nothing was in flight") :\n'
                            '                       string("state restored:") + what);')
        assert '? "another chart"' not in body, "adaptation missed"

        cpp = SHIMS + "\n" + body + r'''
//------------------------------------------------------------------------
// field-for-field round trip. tfName is NOT memory: Configure() sets it on
// every load, so it is deliberately excluded from these dumps.
static string DumpDec(const CDecision &d)
{
   const SForecast &f = d.f;
   string s;
   s += std::to_string((int)f.live) + "|" + std::to_string(f.dirn) + "|" + f.branch + "|" +
        f.grade + "|" + std::to_string(f.votes);
   s += "|" + std::to_string(f.entry) + "|" + std::to_string(f.sl) + "|" + std::to_string(f.tp) +
        "|" + std::to_string(f.lots) + "|" + std::to_string(f.riskDist) + "|" +
        std::to_string(f.oneRmoney) + "|" + std::to_string(f.tpMoney) + "|" + std::to_string(f.death);
   s += "|" + std::to_string((long long)f.born) + "|" + std::to_string(f.durBars) + "|" +
        std::to_string((int)f.trigged) + "|" + std::to_string((int)f.quoteTriggered) + "|" +
        std::to_string((int)f.recovered);
   s += "|" + f.line + "|" + f.lastEvent + "|" + f.treeTxt + "|" + f.voteTxt + "|" + f.gateTxt;
   s += "|" + std::to_string((long long)d.lastFireUsed) + "|" + std::to_string((long long)d.reversalBar) +
        "|" + std::to_string(d.lastTrend);
   return s;
}
static string DumpHands(const CHands &h)
{
   return std::to_string(h.ticket) + "|" + std::to_string(h.pendTicket) + "|" +
          std::to_string(h.posId) + "|" + std::to_string(h.tries) + "|" +
          std::to_string((long long)h.lastTryBar) + "|" + std::to_string((int)h.prevLive) + "|" +
          std::to_string((int)h.placementUnconfirmed) + "|" + h.lastEvent;
}
static string DumpHunt(const CHunt &t)
{
   return std::to_string((int)t.hasFire) + "|" + std::to_string((long long)t.fireT) + "|" +
          std::to_string(t.fireLvl);
}
static void Same(const string &got, const string &want, const char *what)
{
   if(got == want) return;
   // stderr: an abort must not swallow the reason in a stdout buffer
   std::fprintf(stderr, "ROUND-TRIP MISMATCH in %s\n  saved: %s\n  loaded: %s\n",
                what, want.c_str(), got.c_str());
   std::fflush(stderr);
   std::abort();
}

//========================================================================
int main()
{
   CDecision d5, d15, d30; CHands h5, h15, h30; CHunt t5, t15, t30;
   h5.magic = 865001; h15.magic = 865002; h30.magic = 865003;
   h5.tfName = "M5"; h15.tfName = "M15"; h30.tfName = "M30";
   string fp = "auto 1|votes 2|bypass 0|magic 865001";

   // ---- a full memory: live forecast on M5, a trade, a pending on M15
   d5.f.live = true; d5.f.dirn = -1; d5.f.branch = "BASE"; d5.f.grade = "B";
   d5.f.votes = 3; d5.f.entry = 3654.0; d5.f.sl = 3658.6; d5.f.tp = 3644.0;
   d5.f.lots = 0.21; d5.f.riskDist = 4.6; d5.f.oneRmoney = 96.6; d5.f.tpMoney = 210.0;
   d5.f.death = 3658.0; d5.f.born = 1700000100; d5.f.durBars = 10;
   d5.f.trigged = true; d5.f.recovered = false;
   d5.f.line = "B sell 3654.00 0.21 SL3658.60 TP3644.00 +$210.00 ~10b";
   d5.f.lastEvent = "running 3/10b +0.40R";
   d5.f.treeTxt = "death: above the bar high";
   d5.f.voteTxt = "vol PASS adx FAIL er PASS ema PASS rsi FAIL";
   d5.f.gateTxt = "room 2.2R | target: ATR reach | lot: 1% risk ok";
   d5.lastFireUsed = 1700000100; d5.reversalBar = 0; d5.lastTrend = -1;
   // v5.25: the trailed stop is part of the memory - a restart must keep it
   d5.f.trailSl = 3652.0; d5.f.trailVotes = 4; d5.f.trailGrade = "A";
   d5.f.trailBar = 1700000300;
   h5.ticket = 5544332211ULL; h5.posId = 998877; h5.tries = 1;
   h5.lastTryBar = 1700000100; h5.prevLive = true;
   h5.lastEvent = "trade: opened 0.21 @ 3654.00";
   d15.f.live = true; d15.f.dirn = 1; d15.f.branch = "ALT"; d15.f.trigged = false;
   d15.f.entry = 3651.2; d15.f.sl = 3646.0; d15.f.tp = 3662.0; d15.f.lots = 0.12;
   d15.f.durBars = 8; d15.f.born = 1700000100;
   d15.f.recovered = true; d15.f.quoteTriggered = true;   // adopted in a past session
   d15.f.line = "A buy 3651.20 0.12 SL3646.00 TP3662.00 +$64.80 ~8b";
   h15.pendTicket = 123456789ULL; h15.prevLive = true;
   t5.hasFire = true; t5.fireT = 1700000100; t5.fireLvl = 3658.0;

   // ---- save (force) then wipe and load
   assert(State_Save(d5,d15,d30,h5,h15,h30,t5,t15,t30, fp, 865001, true));
   // the whole memory, field for field - not only the lines sampled below
   string memD5 = DumpDec(d5), memD15 = DumpDec(d15), memD30 = DumpDec(d30);
   string memH5 = DumpHands(h5), memH15 = DumpHands(h15), memH30 = DumpHands(h30);
   string memT5 = DumpHunt(t5), memT15 = DumpHunt(t15), memT30 = DumpHunt(t30);
   assert(g_fs.count(State_File(865001)));
   d5 = CDecision(); d15 = CDecision(); d30 = CDecision();
   h5 = CHands(); h15 = CHands(); h30 = CHands();
   t5 = CHunt(); t15 = CHunt(); t30 = CHunt();
   string why;
   assert(State_Load(d5,d15,d30,h5,h15,h30,t5,t15,t30, fp, 865001, why));
   assert(d5.f.live && d5.f.dirn == -1 && d5.f.grade == "B" && d5.f.votes == 3);
   assert(d5.f.line == "B sell 3654.00 0.21 SL3658.60 TP3644.00 +$210.00 ~10b");
   assert(d5.f.entry == 3654.0 && d5.f.sl == 3658.6 && d5.f.lots == 0.21);
   assert(d5.f.born == 1700000100 && d5.f.durBars == 10 && d5.f.trigged);
   assert(d5.f.trailSl == 3652.0 && d5.f.trailVotes == 4 && d5.f.trailGrade == "A");
   assert(d5.f.trailBar == 1700000300);
   assert(d5.lastFireUsed == 1700000100 && d5.lastTrend == -1);
   assert(h5.ticket == 5544332211ULL && h5.posId == 998877 && h5.tries == 1);
   assert(h5.lastTryBar == 1700000100 && h5.prevLive);
   assert(h15.pendTicket == 123456789ULL && d15.f.live && d15.f.branch == "ALT");
   assert(!d15.f.trigged);
   assert(t5.hasFire && t5.fireT == 1700000100 && t5.fireLvl == 3658.0);
   assert(!d30.f.live && h30.ticket == 0);
   assert(why.find("M5 trade #5544332211") != string::npos);
   Same(DumpDec(d5),   memD5,  "M5 decision");
   Same(DumpDec(d15),  memD15, "M15 decision");
   Same(DumpDec(d30),  memD30, "M30 decision");
   Same(DumpHands(h5), memH5,  "M5 hands");
   Same(DumpHands(h15),memH15, "M15 hands");
   Same(DumpHands(h30),memH30, "M30 hands");
   Same(DumpHunt(t5),  memT5,  "M5 hunt");
   Same(DumpHunt(t15), memT15, "M15 hunt");
   Same(DumpHunt(t30), memT30, "M30 hunt");
   std::printf("load ok (every persisted field returned): %s\n", why.c_str());

   // ---- the dirty check: unchanged -> no write; a change -> write
   assert(!State_Save(d5,d15,d30,h5,h15,h30,t5,t15,t30, fp, 865001, false));
   fakeNow += 60;                                  // the clock alone never writes
   assert(!State_Save(d5,d15,d30,h5,h15,h30,t5,t15,t30, fp, 865001, false));
   d5.f.lastEvent = "running 4/10b +0.60R";
   assert(State_Save(d5,d15,d30,h5,h15,h30,t5,t15,t30, fp, 865001, false));

   // ---- a changed rule is not resumed, but the file is NOT destroyed:
   //      a wrong theory (or a reverted input) must never cost a real memory
   string why2;
   string mine0 = State_File(865001);
   assert(!State_Load(d5,d15,d30,h5,h15,h30,t5,t15,t30,
                      "auto 0|votes 2|bypass 0|magic 865001", 865001, why2));
   assert(why2.find("inputs changed") != string::npos);
   assert(g_fs.count(mine0));

   // ---- a stale snapshot is refused for the same reason: refuse, never destroy
   assert(State_Save(d5,d15,d30,h5,h15,h30,t5,t15,t30, fp, 865001, true));
   fakeNow += 8LL*24*3600;
   assert(!State_Load(d5,d15,d30,h5,h15,h30,t5,t15,t30, fp, 865001, why2));
   assert(why2.find("stale") != string::npos);
   assert(g_fs.count(State_File(865001)));

   // ---- a foreign login's file is never touched: the login is IN THE NAME,
   //      so another account cannot even address this memory, let alone erase it
   string mine = State_File(865001);
   assert(g_fs.count(mine));                         // our file, right now
   fakeLogin = 999;
   assert(State_File(865001) != mine);               // a different file name
   assert(!State_Load(d5,d15,d30,h5,h15,h30,t5,t15,t30, fp, 865001, why2));
   assert(g_fs.count(mine));                         // still there for its owner
   assert(g_fs[mine].size() > 0);                    // untouched, not blanked
   fakeLogin = 12345678;

   // ---- BROKER TRUTH: exposure the memory never saw is adopted
   g_fs.clear();
   CDecision r5, r15, r30; CHands q5, q15, q30;
   q5.magic = 865001; q15.magic = 865002; q30.magic = 865003;
   q5.tfName = "M5"; q15.tfName = "M15"; q30.tfName = "M30";
   g_pos.push_back({"XAUUSDm", 865001, 777, POSITION_TYPE_BUY, 3655.0, 3650.0, 3665.0, 0.05, 1700000000});
   assert(State_Recover(r5,r15,r30,q5,q15,q30) == 1);
   assert(r5.f.live && r5.f.recovered && r5.f.dirn == 1);
   assert(r5.f.entry == 3655.0 && r5.f.sl == 3650.0 && r5.f.tp == 3665.0);
   assert(r5.f.durBars == 0);                        // never invent a duration
   assert(r5.f.death == 3650.0);                     // the broker stop is the falsifier
   assert(q5.ticket == 1000 && q5.posId == 777 && q5.prevLive);
   assert(State_Recover(r5,r15,r30,q5,q15,q30) == 0); // never adopted twice
   g_pos.clear();

   // ---- a resting order is adopted as its pending forecast
   g_ord.push_back({"XAUUSDm", 865002, ORDER_TYPE_BUY_LIMIT, 3651.2, 3646.0, 3662.0, 0.12, 1700000000});
   assert(State_Recover(r5,r15,r30,q5,q15,q30) == 1);
   assert(r15.f.live && r15.f.recovered && r15.f.branch == "ALT" && !r15.f.trigged);
   assert(q15.pendTicket == 2000);
   g_ord.clear();

   // ---- a foreign symbol / magic is never touched
   g_pos.push_back({"EURUSD", 865001, 1, POSITION_TYPE_BUY, 1, 1, 1, 1, 1});
   g_pos.push_back({"XAUUSDm", 999999, 2, POSITION_TYPE_BUY, 1, 1, 1, 1, 1});
   CDecision s5, s15, s30; CHands p5, p15, p30;
   p5.magic = 865001; p15.magic = 865002; p30.magic = 865003;
   assert(State_Recover(s5,s15,s30,p5,p15,p30) == 0);
   g_pos.clear();
   return 0;
}
'''
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / 'state.cpp'
            path.write_text(cpp)
            exe = Path(tmp) / 'state'
            cc = subprocess.run(['g++', '-std=c++17', '-Wall', '-Wextra', '-Werror',
                                 str(path), '-o', str(exe)], capture_output=True, text=True)
            self.assertEqual(cc.returncode, 0,
                             "the real State.mqh did not compile as C++:\n" + cc.stderr)
            out = subprocess.run([str(exe)], capture_output=True, text=True)
            # the binary's own words on failure - an abort alone would hide which
            # assertion (and which field) disagreed
            self.assertEqual(out.returncode, 0,
                             "the memory test aborted:\n" + out.stdout + out.stderr)
            self.assertIn("load ok", out.stdout)

if __name__ == '__main__':
    unittest.main()
