//+------------------------------------------------------------------+
//|                                                   AUTOBOT.mq5    |
//|         AUTOBOT v3 - the rebuild. Charter: abb.md.               |
//|         Chapter 1: market identity + market clock.               |
//+------------------------------------------------------------------+
//| LAW (abb.md): the user learns -> asks -> agent advises ->        |
//| user approves -> agent builds. This build = Ch1 + Ch2 only.      |
//| Orchestrator rule (Ch2.2): event handlers + wiring ONLY -        |
//| no strategy logic lives here. Modules own their domains.         |
//| Clock Law (Ch1.4): only MarketClock.mqh derives time meaning.    |
//+------------------------------------------------------------------+
#property copyright   "AUTOBOT"
#property link        "https://github.com/hamamun/AUTOBOT"
#property version     "3.00"   // keep in sync with AB_VER (Modules/AutoVer.mqh)
#property description "AUTOBOT v3 - the rebuild. Chapter 1: market identity + market clock."
#property description "Identity from the broker's own symbol facts; clock from the broker's"
#property description "session timetable crossed with the SERVER clock (sv) - never guessed."

//--------------------------------------------------------------------
// Ch2 wiring rule 3: fixed include order, dependencies declared
//--------------------------------------------------------------------
#include "Modules/AutoVer.mqh"     // AB_VER - single version source (no deps)
#include "Modules/Journal.mqh"     // evidence engine (no deps)
#include "Modules/Identity.mqh"    // needs Journal (declared inside)
#include "Modules/MarketClock.mqh" // needs Journal (declared inside)
#include "Modules/Panel.mqh"       // needs AutoVer (declared inside)

SIdentity g_id;                    // the identity card (read once, re-verified daily)
string    g_pcIdDay = "";          // identity fingerprint day guard (PC date)

//--------------------------------------------------------------------
// event routing only - the F1 guard, AUTOBOT edition (abb.md Ch1.5):
// M5 / M15 / M30 are the working timeframes; anything else says so
// and stays attached (self-restores on return - v2-proven pattern)
//--------------------------------------------------------------------
bool TFAllowed()
  {
   return(_Period == PERIOD_M5 || _Period == PERIOD_M15 || _Period == PERIOD_M30);
  }

//--------------------------------------------------------------------
// the face decision (which of the three panel faces) + row composition
//--------------------------------------------------------------------
void UpdateFace()
  {
   string rows[4]; color cols[4]; int n = 0;

   // the HEADER is always the brand - every state (user contract Ch1.5)
   rows[n] = "AUTOBOT v" + AB_VER; cols[n] = CLR_TITLE; n++;

   if(!TFAllowed())
     {
      rows[n] = "OUT OF RANGE - return to M5 / M15 / M30"; cols[n] = CLR_ATT; n++;
     }
   else if(g_clkState == CS_CLOSED)
     {
      rows[n] = "market is closed - will open on " + Clock_NextOpenText();
      cols[n] = CLR_ATT; n++;
     }
   else
     {
      long   sp = SymbolInfoInteger(_Symbol, SYMBOL_SPREAD);   // live spread (not a time fact)
      string st = Clock_StateText(g_clkState);
      rows[n] = _Symbol + " · " + g_id.typeName + " · " + st +
                " · spread " + IntegerToString((int)sp) +
                " pts · sv " + Clock_SvClockText();
      cols[n] = CLR_NEUT; n++;
      if(g_clkNote != "")
        { rows[n] = g_clkNote; cols[n] = CLR_DIM; n++; }
     }
   Panel_Paint(rows, cols, n);
  }

//--------------------------------------------------------------------
// identity fingerprint - journaled once per PC day (clock-law named)
//--------------------------------------------------------------------
void JournalIdentityDaily()
  {
   string pcToday = TimeToString(TimeLocal(), TIME_DATE);
   if(pcToday == g_pcIdDay) return;
   g_pcIdDay = pcToday;
   Journal_Log("IDENTITY", g_id.oneLine, "config fingerprint - once per PC day");
  }

int OnInit()
  {
   if(!TFAllowed())
     {
      EventSetTimer(1);
      UpdateFace();
      return(INIT_SUCCEEDED);          // stay attached, say why, self-restore
     }

   if(!Identity_Build(g_id))
      Print("AUTOBOT: identity facts incomplete (tick size/value zero) - continuing honestly");

   Clock_Update();                     // first read primes the state (no fake transition row)
   Journal_Log("CLOCK",
               "initial state: " + Clock_StateText(g_clkState) +
               " (timetable " + (g_tt247 ? "24/7" : "broker sessions") + ")",
               "Chapter 1 - the market clock is watching");
   JournalIdentityDaily();

   EventSetTimer(1);
   Print("AUTOBOT v", AB_VER, " started on ", _Symbol, " [", g_id.typeName,
         "] chart ", EnumToString(_Period), ".");
   UpdateFace();
   return(INIT_SUCCEEDED);
  }

void OnDeinit(const int reason)
  {
   EventKillTimer();
   Panel_Wipe();
   Print("AUTOBOT v", AB_VER, " stopped (reason ", reason, ").");
  }

void OnTimer()                         // 1-second heartbeat: clock + face
  {
   JournalIdentityDaily();             // PC-day rollover guard
   Clock_Update();                     // transition journaling lives INSIDE the clock
   UpdateFace();
  }

void OnTick()
  {
   Clock_Update();
   UpdateFace();
  }
