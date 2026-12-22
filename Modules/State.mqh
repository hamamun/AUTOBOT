//+------------------------------------------------------------------+
//| Modules/State.mqh - THE MEMORY (Chapter 5.8: persistence law)     |
//|                                                                   |
//| THE USER'S LAW (v5.15, bug report): a running forecast and its    |
//| trade must survive EVERY way the terminal can take the bot away:  |
//|   - the terminal closed and reopened                              |
//|   - the bot removed from the chart and re-attached                |
//|   - the chart timeframe (or the whole profile/template) changed   |
//|   - the bot recompiled, the account re-authenticated              |
//| The v5.05 memory (g_lastDeinit / g_lastSym) only covered ONE of    |
//| those paths: MT5 keeps the EA in memory on a chart symbol/period   |
//| change and on an input change, so globals survive there - and      |
//| ONLY there. Every other path is a FULL reload: program globals are |
//| allocated fresh and zeroed (MQL5 book, program lifecycle), so the  |
//| bot woke up with no forecast, no tickets - and worse, the hands'   |
//| retirement sweep then treated the LIVE position as an orphan and   |
//| closed it. That is the reported "unable to find out running        |
//| forecast and trade".                                               |
//|                                                                   |
//| THE FIX - one memory file, one owner:                              |
//|   Common\Files\AUTOBOT\state_<login>_<symbol>_<magic>.csv          |
//| Written on every change (1s dirty-check + OnDeinit, temp file +    |
//| FileMove so a crash never leaves half a line), read once in        |
//| OnInit. Configure() now ALWAYS runs (handles must be rebuilt on a  |
//| reload) and carries NO memory - the file is applied on top.        |
//|                                                                   |
//| LAWS OF THIS MODULE:                                              |
//|  1. A snapshot is applied only when it belongs to THIS market and  |
//|     THESE rules: same format, same symbol, same login, same input  |
//|     fingerprint (auto-trade, votes, risk bypass, magic base), and  |
//|     not older than ST_MAXAGE (7 PC days - a weekend plus holiday). |
//|  2. An input change of the entry-exclusion TF or the secondary     |
//|     panel is NOT a fingerprint change: those never erase memory.   |
//|  3. A snapshot that can NEVER be read again (empty, or a format    |
//|     this version cannot parse) is ERASED. One that simply does not |
//|     apply - another market, another account, changed inputs, older |
//|     than 7 days - is REFUSED and left on disk: a wrong theory, or  |
//|     a PC clock that jumped, must never cost a good memory. The bot |
//|     always says which of the two happened, and why, in the journal.|
//|  4. Broker truth outranks the file: an our-magic position or       |
//|     pending order that the snapshot does not know is ADOPTED as a  |
//|     "recovered" forecast (broker stops guard it, duration unknown) |
//|     - never closed as an orphan. The hands must never destroy what |
//|     the bot cannot prove it owns.                                  |
//|  5. The recovery runs on every heartbeat while connected, so a     |
//|     position that appears AFTER OnInit (sync lag) is caught too.   |
//|  6. Memory is per account + symbol + magic base: one bot instance  |
//|     per symbol/magic is the supported layout.                     |
//|                                                                   |
//| Needs: Decision.mqh, Hands.mqh, Hunt.mqh, Journal.mqh - the        |
//| orchestrator includes all of them BEFORE this file.                |
//+------------------------------------------------------------------+
#ifndef STATE_MQH
#define STATE_MQH
#include "AutoVer.mqh"
#include "Journal.mqh"

#define ST_DIR    "AUTOBOT"
#define ST_FMT    1                       // file format generation (not the EA version)
#define ST_MAXAGE (7*24*60*60)            // PC seconds: older than this = not resumed

string g_stateSig = "";                   // last snapshot actually written (dirty check)

//----------------------------------------------------------------
// the file name: one memory per account + symbol + magic base
//----------------------------------------------------------------
string State_Sanitize(string s)
  {
   string out = "";
   for(int i=0; i<StringLen(s); i++)
     {
      ushort c = StringGetCharacter(s, i);
      bool ok = ((c>='A' && c<='Z') || (c>='a' && c<='z') ||
                 (c>='0' && c<='9') || c=='_' || c=='-' || c=='.');
      out += CharToString((uchar)(ok ? c : '_'));
     }
   return(out);
  }

string State_File(int magicBase)
  {
   return(ST_DIR + "\\state_" +
          IntegerToString((long)AccountInfoInteger(ACCOUNT_LOGIN)) + "_" +
          State_Sanitize(_Symbol) + "_" + IntegerToString((long)magicBase) + ".csv");
  }

//----------------------------------------------------------------
// writing
//----------------------------------------------------------------
void State_PutS(string &out, string k, string v)
  {
   string s = v;
   StringReplace(s, "\r", " ");
   StringReplace(s, "\n", " ");
   out += k + "=" + s + "\n";
  }
void State_PutI(string &out, string k, long v)  { State_PutS(out, k, IntegerToString(v)); }
void State_PutD(string &out, string k, double v){ State_PutS(out, k, DoubleToString(v, 8)); }
void State_PutB(string &out, string k, bool v)  { State_PutS(out, k, (v ? "1" : "0")); }

void State_BuildDec(string &s, string p, CDecision &d)
  {
   State_PutB(s, p + ".live",     d.f.live);
   State_PutI(s, p + ".dirn",     d.f.dirn);
   State_PutS(s, p + ".branch",   d.f.branch);
   State_PutS(s, p + ".grade",    d.f.grade);
   State_PutI(s, p + ".votes",    d.f.votes);
   State_PutD(s, p + ".entry",    d.f.entry);
   State_PutD(s, p + ".sl",       d.f.sl);
   State_PutD(s, p + ".tp",       d.f.tp);
   State_PutD(s, p + ".lots",     d.f.lots);
   State_PutD(s, p + ".risk",     d.f.riskDist);
   State_PutD(s, p + ".oner",     d.f.oneRmoney);
   State_PutD(s, p + ".tpm",      d.f.tpMoney);
   State_PutD(s, p + ".death",    d.f.death);
   State_PutI(s, p + ".born",     (long)d.f.born);
   State_PutI(s, p + ".open",     (long)d.f.openT);
   State_PutI(s, p + ".dur",      d.f.durBars);
   State_PutB(s, p + ".trig",     d.f.trigged);
   State_PutB(s, p + ".quote",    d.f.quoteTriggered);
   State_PutB(s, p + ".rec",      d.f.recovered);
   State_PutS(s, p + ".line",     Panel_Clean(d.f.line));   // 5.20: no colour markers on disk
   State_PutS(s, p + ".event",    d.f.lastEvent);
   State_PutS(s, p + ".tree",     d.f.treeTxt);
   State_PutS(s, p + ".vote",     d.f.voteTxt);
   State_PutS(s, p + ".gate",     d.f.gateTxt);
   //--- v5.25 the trail survives a restart (otherwise the stop would snap
   //    back to the plan and the profit already locked would be lost)
   State_PutD(s, p + ".trail",    d.f.trailSl);
   State_PutI(s, p + ".tvotes",   d.f.trailVotes);
   State_PutS(s, p + ".tgrade",   d.f.trailGrade);
   State_PutI(s, p + ".tbar",     (long)d.f.trailBar);
   State_PutI(s, p + ".lastfire", (long)d.lastFireUsed);
   State_PutI(s, p + ".revbar",   (long)d.reversalBar);
   State_PutI(s, p + ".trend",    d.lastTrend);
  }

void State_BuildHands(string &s, string p, CHands &h)
  {
   State_PutI(s, p + ".ticket", (long)h.ticket);
   State_PutI(s, p + ".pend",   (long)h.pendTicket);
   State_PutI(s, p + ".posid",  h.posId);
   State_PutI(s, p + ".tries",  h.tries);
   State_PutI(s, p + ".lasttry", (long)h.lastTryBar);
   State_PutB(s, p + ".prev",   h.prevLive);
   State_PutB(s, p + ".unconf", h.placementUnconfirmed);
   State_PutS(s, p + ".event",  h.lastEvent);
  }

void State_BuildHunt(string &s, string p, CHunt &t)
  {
   State_PutB(s, p + ".fire",   t.hasFire);
   State_PutI(s, p + ".firet",  (long)t.fireT);
   State_PutD(s, p + ".firelvl", t.fireLvl);
  }

string State_Build(CDecision &d5, CDecision &d15, CDecision &d30,
                   CHands &h5, CHands &h15, CHands &h30,
                   CHunt &t5, CHunt &t15, CHunt &t30,
                   string fp, int magicBase)
  {
   string s = "";
   State_PutI(s, "fmt",    ST_FMT);
   State_PutS(s, "ver",    AB_VER);
   State_PutI(s, "pc",     (long)TimeLocal());
   State_PutI(s, "sv",     (long)TimeCurrent());
   State_PutI(s, "login",  (long)AccountInfoInteger(ACCOUNT_LOGIN));
   State_PutS(s, "symbol", _Symbol);
   State_PutS(s, "fp",     fp);
   State_PutI(s, "magic",  (long)magicBase);
   State_BuildDec(s, "f0", d5);
   State_BuildDec(s, "f1", d15);
   State_BuildDec(s, "f2", d30);
   State_BuildHands(s, "h0", h5);
   State_BuildHands(s, "h1", h15);
   State_BuildHands(s, "h2", h30);
   State_BuildHunt(s, "t0", t5);
   State_BuildHunt(s, "t1", t15);
   State_BuildHunt(s, "t2", t30);
   return(s);
  }

//--- the dirty-check signature: everything EXCEPT the volatile timestamps
//--- (pc/sv move every second - comparing the raw text would write the file
//--- on every heartbeat and hide the real changes)
string State_Sig(string txt)
  {
   string out = "";
   int start = 0, len = StringLen(txt);
   while(start < len)
     {
      int nl = StringFind(txt, "\n", start);
      if(nl < 0) nl = len;
      string ln = StringSubstr(txt, start, nl - start);
      if(StringFind(ln, "pc=") != 0 && StringFind(ln, "sv=") != 0)
         out += ln + "\n";
      start = nl + 1;
     }
   return(out);
  }

//--- write the whole memory atomically (temp + move). force = ignore the
//--- dirty check (OnDeinit always writes).
bool State_Save(CDecision &d5, CDecision &d15, CDecision &d30,
                CHands &h5, CHands &h15, CHands &h30,
                CHunt &t5, CHunt &t15, CHunt &t30,
                string fp, int magicBase, bool force)
  {
   // never write a memory we could not find again (login unknown at boot)
   if((long)AccountInfoInteger(ACCOUNT_LOGIN) <= 0) return(false);
   string txt = State_Build(d5, d15, d30, h5, h15, h30, t5, t15, t30, fp, magicBase);
   string sig = State_Sig(txt);
   if(!force && sig == g_stateSig) return(false);   // nothing but the clock moved
   string fn  = State_File(magicBase);
   string tmp = fn + ".tmp";
   FolderCreate(ST_DIR, FILE_COMMON);
   int fh = FileOpen(tmp, FILE_WRITE|FILE_TXT|FILE_ANSI|FILE_COMMON|FILE_SHARE_READ);
   if(fh == INVALID_HANDLE)
     {
      Print("AUTOBOT: state write failed (", tmp, ") err ", GetLastError());
      return(false);
     }
   FileWriteString(fh, txt);
   FileClose(fh);
   if(!FileMove(tmp, FILE_COMMON, fn, FILE_COMMON|FILE_REWRITE))
     {
      Print("AUTOBOT: state replace failed (", fn, ") err ", GetLastError());
      FileDelete(tmp, FILE_COMMON);
      return(false);
     }
   g_stateSig = sig;
   return(true);
  }

void State_Erase(int magicBase)
  {
   string fn = State_File(magicBase);
   if(FileIsExist(fn, FILE_COMMON)) FileDelete(fn, FILE_COMMON);
   g_stateSig = "";
  }

//----------------------------------------------------------------
// reading helpers (the file is a flat key=value list)
//----------------------------------------------------------------
int State_Find(string &keys[], string k)
  {
   for(int i=0; i<ArraySize(keys); i++)
      if(keys[i] == k) return(i);
   return(-1);
  }

string State_S(string &keys[], string &vals[], string k, string dflt)
  {
   int i = State_Find(keys, k);
   return(i < 0 ? dflt : vals[i]);
  }
long State_I(string &keys[], string &vals[], string k, long dflt)
  {
   string v = State_S(keys, vals, k, "");
   return(v == "" ? dflt : StringToInteger(v));
  }
double State_D(string &keys[], string &vals[], string k, double dflt)
  {
   string v = State_S(keys, vals, k, "");
   return(v == "" ? dflt : StringToDouble(v));
  }
bool State_B(string &keys[], string &vals[], string k, bool dflt)
  {
   string v = State_S(keys, vals, k, "");
   return(v == "" ? dflt : (v != "0"));
  }

void State_ApplyDec(CDecision &d, string p, string &keys[], string &vals[])
  {
   d.f.live           = State_B(keys, vals, p + ".live",  false);
   d.f.dirn           = (int)State_I(keys, vals, p + ".dirn", 0);
   d.f.branch         = State_S(keys, vals, p + ".branch", "");
   d.f.grade          = State_S(keys, vals, p + ".grade", "");
   d.f.votes          = (int)State_I(keys, vals, p + ".votes", 0);
   d.f.entry          = State_D(keys, vals, p + ".entry", 0);
   d.f.sl             = State_D(keys, vals, p + ".sl", 0);
   d.f.tp             = State_D(keys, vals, p + ".tp", 0);
   d.f.lots           = State_D(keys, vals, p + ".lots", 0);
   d.f.riskDist       = State_D(keys, vals, p + ".risk", 0);
   d.f.oneRmoney      = State_D(keys, vals, p + ".oner", 0);
   d.f.tpMoney        = State_D(keys, vals, p + ".tpm", 0);
   d.f.death          = State_D(keys, vals, p + ".death", 0);
   d.f.born           = (datetime)State_I(keys, vals, p + ".born", 0);
   d.f.openT          = (datetime)State_I(keys, vals, p + ".open", 0);
   d.f.durBars        = (int)State_I(keys, vals, p + ".dur", 0);
   d.f.trigged        = State_B(keys, vals, p + ".trig", false);
   d.f.quoteTriggered = State_B(keys, vals, p + ".quote", false);
   d.f.recovered      = State_B(keys, vals, p + ".rec", false);
   d.f.line           = State_S(keys, vals, p + ".line", "");
   d.f.lastEvent      = State_S(keys, vals, p + ".event", "");
   d.f.treeTxt        = State_S(keys, vals, p + ".tree", "");
   d.f.voteTxt        = State_S(keys, vals, p + ".vote", "");
   d.f.gateTxt        = State_S(keys, vals, p + ".gate", "");
   d.f.trailSl        = State_D(keys, vals, p + ".trail", 0);
   d.f.trailVotes     = (int)State_I(keys, vals, p + ".tvotes", 0);
   d.f.trailGrade     = State_S(keys, vals, p + ".tgrade", "");
   d.f.trailBar       = (datetime)State_I(keys, vals, p + ".tbar", 0);
   d.lastFireUsed     = (datetime)State_I(keys, vals, p + ".lastfire", 0);
   d.reversalBar      = (datetime)State_I(keys, vals, p + ".revbar", 0);
   d.lastTrend        = (int)State_I(keys, vals, p + ".trend", 0);
  }

void State_ApplyHands(CHands &h, string p, string &keys[], string &vals[])
  {
   h.ticket               = (ulong)State_I(keys, vals, p + ".ticket", 0);
   h.pendTicket           = (ulong)State_I(keys, vals, p + ".pend", 0);
   h.posId                = State_I(keys, vals, p + ".posid", 0);
   h.tries                = (int)State_I(keys, vals, p + ".tries", 0);
   h.lastTryBar           = (datetime)State_I(keys, vals, p + ".lasttry", 0);
   h.prevLive             = State_B(keys, vals, p + ".prev", false);
   h.placementUnconfirmed = State_B(keys, vals, p + ".unconf", false);
   h.lastEvent            = State_S(keys, vals, p + ".event", "");
  }

void State_ApplyHunt(CHunt &t, string p, string &keys[], string &vals[])
  {
   t.hasFire = State_B(keys, vals, p + ".fire", false);
   t.fireT   = (datetime)State_I(keys, vals, p + ".firet", 0);
   t.fireLvl = State_D(keys, vals, p + ".firelvl", 0);
  }

//----------------------------------------------------------------
// THE LOAD - apply the memory when it belongs to this chart + rules
//----------------------------------------------------------------
bool State_Load(CDecision &d5, CDecision &d15, CDecision &d30,
                CHands &h5, CHands &h15, CHands &h30,
                CHunt &t5, CHunt &t15, CHunt &t30,
                string fp, int magicBase, string &why)
  {
   string fn = State_File(magicBase);
   why = "";
   if(!FileIsExist(fn, FILE_COMMON))
     {
      why = "no saved state for " + _Symbol + " / magic " + IntegerToString(magicBase);
      return(false);
     }
   int fh = FileOpen(fn, FILE_READ|FILE_TXT|FILE_ANSI|FILE_COMMON|FILE_SHARE_READ|FILE_SHARE_WRITE);
   if(fh == INVALID_HANDLE)
     {
      why = "state unreadable (err " + IntegerToString(GetLastError()) + ")";
      return(false);
     }
   string keys[];
   string vals[];
   ArrayResize(keys, 0);
   ArrayResize(vals, 0);
   while(!FileIsEnding(fh))
     {
      string ln = FileReadString(fh);
      int eq = StringFind(ln, "=");
      if(eq <= 0) continue;                       // blank / malformed line
      int n = ArraySize(keys);
      ArrayResize(keys, n + 1);
      ArrayResize(vals, n + 1);
      keys[n] = StringSubstr(ln, 0, eq);
      vals[n] = StringSubstr(ln, eq + 1);
      StringReplace(keys[n], "\r", "");
      StringReplace(vals[n], "\r", "");
     }
   FileClose(fh);
   if(ArraySize(keys) == 0)
     {
      why = "state file empty";
      State_Erase(magicBase);
      return(false);
     }

   //--- 1. is this memory ABOUT this market and THESE rules?
   long fmt = State_I(keys, vals, "fmt", 0);
   if(fmt != ST_FMT)
     {
      why = "state format " + IntegerToString(fmt) + " is not readable by v" + AB_VER;
      State_Erase(magicBase);
      return(false);
     }
   string sym = State_S(keys, vals, "symbol", "");
   if(sym != _Symbol)
     {
      why = "state belongs to " + (sym == "" ? "another chart" : sym);
      return(false);                              // never erase another market's memory
     }
   long login = State_I(keys, vals, "login", 0);
   if(login != (long)AccountInfoInteger(ACCOUNT_LOGIN))
     {
      why = "state belongs to login " + IntegerToString(login);
      return(false);
     }
   string savedFp = State_S(keys, vals, "fp", "");
   if(savedFp != fp)
     {
      why = "inputs changed since the snapshot (" + savedFp + " -> " + fp + ")";
      return(false);                              // refuse - but never destroy: a save overwrites
     }
   long pc  = State_I(keys, vals, "pc", 0);
   long age = (long)TimeLocal() - pc;
   if(pc <= 0 || age > ST_MAXAGE)
     {
      why = "snapshot stale (" + IntegerToString((int)(age/3600)) + "h old)";
      return(false);                              // a bad PC clock must not cost a good memory
     }

   //--- 2. apply it (this is the bot's memory, exactly as it was left)
   State_ApplyDec(d5,   "f0", keys, vals);
   State_ApplyDec(d15,  "f1", keys, vals);
   State_ApplyDec(d30,  "f2", keys, vals);
   State_ApplyHands(h5,  "h0", keys, vals);
   State_ApplyHands(h15, "h1", keys, vals);
   State_ApplyHands(h30, "h2", keys, vals);
   State_ApplyHunt(t5,  "t0", keys, vals);
   State_ApplyHunt(t15, "t1", keys, vals);
   State_ApplyHunt(t30, "t2", keys, vals);

   //--- 3. say what came back
   string what = "";
   if(d5.f.live)  what += " M5:"  + (d5.f.recovered ? "recovered " : "")  + (d5.f.dirn > 0 ? "buy" : "sell");
   if(d15.f.live) what += " M15:" + (d15.f.recovered ? "recovered " : "") + (d15.f.dirn > 0 ? "buy" : "sell");
   if(d30.f.live) what += " M30:" + (d30.f.recovered ? "recovered " : "") + (d30.f.dirn > 0 ? "buy" : "sell");
   if(h5.ticket  > 0) what += " M5 trade #"  + IntegerToString((long)h5.ticket);
   if(h15.ticket > 0) what += " M15 trade #" + IntegerToString((long)h15.ticket);
   if(h30.ticket > 0) what += " M30 trade #" + IntegerToString((long)h30.ticket);
   if(h5.pendTicket  > 0) what += " M5 pending #"  + IntegerToString((long)h5.pendTicket);
   if(h15.pendTicket > 0) what += " M15 pending #" + IntegerToString((long)h15.pendTicket);
   if(h30.pendTicket > 0) what += " M30 pending #" + IntegerToString((long)h30.pendTicket);
   why = (what == "" ? "state restored - nothing was in flight" :
                       "state restored:" + what);
   return(true);
  }

//----------------------------------------------------------------
// THE RECOVERY - broker truth for exposure the memory never saw
// (a trade survives even when the snapshot is gone; the hands must
//  never sweep away something they cannot prove they own)
//----------------------------------------------------------------
int State_RecoverSlot(CDecision &dec, CHands &h)
  {
   if(dec.f.live || h.ticket != 0 || h.pendTicket != 0) return(0);

   //--- a filled position is the stronger truth: adopt it
   for(int i=PositionsTotal()-1; i>=0; i--)
     {
      ulong t = PositionGetTicket(i);
      if(t == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if(PositionGetInteger(POSITION_MAGIC) != h.magic) continue;
      long   ptype = PositionGetInteger(POSITION_TYPE);
      int    dirn  = (ptype == POSITION_TYPE_BUY ? 1 : -1);
      double entry = PositionGetDouble(POSITION_PRICE_OPEN);
      double sl    = PositionGetDouble(POSITION_SL);
      double tp    = PositionGetDouble(POSITION_TP);
      double lots  = PositionGetDouble(POSITION_VOLUME);
      datetime born = (datetime)PositionGetInteger(POSITION_TIME);
      dec.AdoptRecovered(dirn, entry, sl, tp, lots, born, false,
                         h.tfName + " position #" + IntegerToString((long)t));
      h.ticket   = t;
      h.posId    = (long)PositionGetInteger(POSITION_IDENTIFIER);
      h.prevLive = true;
      h.lastEvent = "recovered: live position #" + IntegerToString((long)t) +
                    " (no saved forecast) - broker stops guard it";
      Journal_Log("RECOVER",
                  h.tfName + " position #" + IntegerToString((long)t) + " adopted " +
                  DoubleToString(lots, 2) + " @ " + DoubleToString(entry, _Digits) +
                  " SL" + DoubleToString(sl, _Digits) + " TP" + DoubleToString(tp, _Digits) +
                  (sl <= 0 ? " - WARNING: no broker stop" : ""),
                  "broker truth: the trade existed without a saved forecast - the hands follow it now");
      return(1);
     }

   //--- a resting order is the second truth: adopt it as its pending forecast
   for(int i=OrdersTotal()-1; i>=0; i--)
     {
      ulong t = OrderGetTicket(i);
      if(t == 0) continue;
      if(OrderGetString(ORDER_SYMBOL) != _Symbol) continue;
      if(OrderGetInteger(ORDER_MAGIC) != h.magic) continue;
      long   otype = OrderGetInteger(ORDER_TYPE);
      bool   buy   = (otype == ORDER_TYPE_BUY_LIMIT || otype == ORDER_TYPE_BUY_STOP ||
                      otype == ORDER_TYPE_BUY_STOP_LIMIT);
      int    dirn  = (buy ? 1 : -1);
      double entry = OrderGetDouble(ORDER_PRICE_OPEN);
      double sl    = OrderGetDouble(ORDER_SL);
      double tp    = OrderGetDouble(ORDER_TP);
      double lots  = OrderGetDouble(ORDER_VOLUME_CURRENT);
      datetime born = (datetime)OrderGetInteger(ORDER_TIME_SETUP);
      dec.AdoptRecovered(dirn, entry, sl, tp, lots, born, true,
                         h.tfName + " pending #" + IntegerToString((long)t));
      h.pendTicket = t;
      h.prevLive   = true;
      h.lastEvent  = "recovered: pending order #" + IntegerToString((long)t) +
                     " (no saved forecast) - the hands follow it";
      Journal_Log("RECOVER",
                  h.tfName + " pending #" + IntegerToString((long)t) + " adopted " +
                  DoubleToString(lots, 2) + " @ " + DoubleToString(entry, _Digits),
                  "broker truth: the order rested without a saved forecast - the hands follow it now");
      return(1);
     }
   return(0);
  }

//--- adopt every unowned exposure of this chart (0 = nothing to do)
int State_Recover(CDecision &d5, CDecision &d15, CDecision &d30,
                  CHands &h5, CHands &h15, CHands &h30)
  {
   if(!TerminalInfoInteger(TERMINAL_CONNECTED)) return(0);   // never guess offline
   int n = 0;
   n += State_RecoverSlot(d5,  h5);
   n += State_RecoverSlot(d15, h15);
   n += State_RecoverSlot(d30, h30);
   return(n);
  }

#endif // STATE_MQH
