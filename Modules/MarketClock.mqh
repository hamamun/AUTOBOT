//+------------------------------------------------------------------+
//| Modules/MarketClock.mqh - THE single owner of time semantics     |
//| (abb.md Ch1.4 CLOCK DISCIPLINE - the five rules live here)       |
//|                                                                  |
//| Rule 1 - WRITTEN DEFINITION (this is it):                        |
//|   The clock answers: is the BROKER's trade gate open for this    |
//|   symbol right now? Source of truth: the broker's per-weekday    |
//|   session timetable (SymbolInfoSessionTrade) crossed with the    |
//|   SERVER clock (TimeCurrent). It ticks on every call; the        |
//|   timetable is RE-READ on every call (no stale cache - v2's      |
//|   awake-clock sin is banned). PC time is used for next-open      |
//|   display and the user-requested local calendar history.         |
//| Rule 2 - ONE OWNER: every time variable/method of the whole EA   |
//|   lives here. The panel and the orchestrator only READ.          |
//| Rule 3 - TIMEZONE IN THE NAME: sv* = server, pc* = PC.           |
//| Rule 4 - CLOCKS ARE JOURNALED: every state transition is logged  |
//|   (inside this module, through Journal).                         |
//| Rule 5 - EXAM FIRST: the future Exam module must prove clock     |
//|   honesty (restart-age honesty, timetable vs reality) BEFORE     |
//|   any strategy grading.                                          |
//+------------------------------------------------------------------+
// needs: Journal.mqh (transitions are journaled here - declared, guarded)
#ifndef MARKETCLOCK_MQH
#define MARKETCLOCK_MQH
#include "Journal.mqh"


enum EClockState { CS_OPEN=0, CS_CLOSED=1, CS_UNKNOWN=2 };

#define CLK_MAX_SESS 8                     // broker windows per weekday (generous)

struct SDaySess
  {
   int  count;
   long from[CLK_MAX_SESS];              // seconds-of-day, SERVER time
   long to[CLK_MAX_SESS];
  };

SDaySess    g_tt[7];                     // Mon..Sun per ENUM_DAY_OF_WEEK index
bool        g_tt247 = false;             // no sessions quoted -> 24/7 instrument
EClockState g_clkState = CS_UNKNOWN;
bool        g_clkPrimed = false;         // first read sets state without a fake row
datetime    g_svNextOpen = 0;
string      g_clkNote = "";
string      g_clkSvClock = "--:--:--";   // live server clock text (display reads)

// User-requested PC calendar window for history only; this never changes
// the broker session clock. TimeTradeServer is an estimate based on the
// computer clock. On a daylight-saving change within the day, a single
// current offset may not reconstruct the earlier boundary exactly.
bool Clock_PcHistoryWindow(datetime &svFrom, datetime &svUntil, string &pcDate)
  {
   datetime pcNow = TimeLocal();
   datetime svNow = TimeTradeServer();
   pcDate = TimeToString(pcNow, TIME_DATE);
   if(pcNow <= 0 || svNow <= 0 || !TerminalInfoInteger(TERMINAL_CONNECTED)) return(false);
   datetime pcMidnight = StringToTime(pcDate + " 00:00:00");
   long offset = (long)pcNow - (long)svNow;
   svFrom = (datetime)((long)pcMidnight - offset);
   svUntil = (datetime)((long)svFrom + 86400);
   return(true);
  }

ulong Clock_MonotonicMs() { return(GetTickCount64()); }

string Clock_StateText(EClockState st)
  {
   if(st == CS_OPEN)   return("OPEN");
   if(st == CS_CLOSED) return("CLOSED");
   return("UNKNOWN");
  }

string Clock_SvClockText()               // the live server clock, read-only
  {
   return(g_clkSvClock);
  }

//--- re-read the broker's timetable (fresh every update - no staleness)
void Clock_BuildTimetable()
  {
   bool anyFound = false;
   for(int d=0; d<7; d++)
     {
      g_tt[d].count = 0;
      for(int i=0; i<CLK_MAX_SESS; i++)
        {
         datetime sFrom = 0, sTo = 0;         // built-in wants datetime& - CONFIRMED by
         if(!SymbolInfoSessionTrade(_Symbol, (ENUM_DAY_OF_WEEK)d, (uint)i, sFrom, sTo))
            break;                            //  the compiler's own quoted signature in
         anyFound = true;                     //  the user's F7 report. v3.18: my v3.17
         long f = (long)sFrom % 86400;        //  'MqlDateTime fix' was a misdiagnosis -
         long t = (long)sTo   % 86400;        //  it CREATED the conversion error. Reverted.
         if(f == 0 && t == 0)
            t = 86400;                   // a full-day session quoted as 00:00-00:00
         g_tt[d].from[g_tt[d].count] = f;
         g_tt[d].to[g_tt[d].count]   = t;
         g_tt[d].count++;
        }
     }
   g_tt247 = !anyFound;
  }

//--- does 'secs' (seconds-of-day) fall inside 'day's sessions?
bool Clock_InSession(int day, long svSecs)
  {
   for(int i=0; i<g_tt[day].count; i++)
     {
      long f = g_tt[day].from[i], t = g_tt[day].to[i];
      if(t == f) continue;                         // degenerate zero window - skip
      if(t > f)
        {
         if(svSecs >= f && svSecs < t) return(true);
        }
      else
        {
         if(svSecs >= f) return(true);             // overnight: today's late part
        }
     }
   int yd = (day + 6) % 7;                         // yesterday's overnight tail
   for(int i=0; i<g_tt[yd].count; i++)
     {
      long f = g_tt[yd].from[i], t = g_tt[yd].to[i];
      if(t <= f && t > 0 && svSecs < t) return(true);
     }
   return(false);
  }

//--- 5.3(b): seconds left in today's session (server clock). 0 = unknown
//--- or unconstrained (24/7) - the Decision's horizon note reads this.
int Clock_SecondsLeft()
  {
   if(g_tt247) return(0);                          // no closing time exists
   datetime svNow = TimeCurrent();                 // the same clock as Update
   long     svSecs = (long)svNow % 86400;
   MqlDateTime dt;
   TimeToStruct(svNow, dt);
   int      day = dt.day_of_week;
   for(int i=0; i<g_tt[day].count; i++)
     {
      long f = g_tt[day].from[i], t = g_tt[day].to[i];
      if(t == f) continue;
      if(t > f)
        {
         if(svSecs >= f && svSecs < t) return((int)(t - svSecs));
        }
      else
        {
         if(svSecs >= f) return((int)(86400 - svSecs + t));   // overnight: tail past midnight
        }
     }
   int yd = (day + 6) % 7;
   for(int i=0; i<g_tt[yd].count; i++)
     {
      long f = g_tt[yd].from[i], t = g_tt[yd].to[i];
      if(t <= f && t > 0 && svSecs < t) return((int)(t - svSecs));
     }
   return(0);                                      // not in session - no note
  }

//--- THE tick. Returns true when the state CHANGED (already journaled).
bool Clock_Update()
  {
   Clock_BuildTimetable();                         // fresh read - never stale

   datetime svNow = TimeCurrent();                 // SERVER clock - the only clock
   long     svSecs = (long)svNow % 86400;
   MqlDateTime dt;
   TimeToStruct(svNow, dt);
   int      day = dt.day_of_week;

   g_clkSvClock  = TimeToString(svNow, TIME_SECONDS);
   g_clkNote     = "";
   g_svNextOpen  = 0;

   EClockState st;
   if(g_tt247)
     {
      st = CS_OPEN;
      g_clkNote = "24/7 market";
     }
   else if(Clock_InSession(day, svSecs))
     {
      st = CS_OPEN;
     }
   else
     {
      // next open: earliest session start after svNow, scanning 8 days ahead
      datetime best     = 0;
      datetime dayStart = (datetime)((long)svNow - svSecs);
      for(int d=0; d<=7 && best==0; d++)
        {
         int dd = (day + d) % 7;
         for(int i=0; i<g_tt[dd].count; i++)
           {
            long f = g_tt[dd].from[i];
            // NOTE: overnight windows (to <= from) ARE scanned here by their
            // 'from' - the reopen moment of a session spanning midnight is
            // exactly its start (e.g. gold's 22:00 reopen after the daily
            // break). Skipping them was a reviewed-and-fixed bug.
            datetime cand = (datetime)((long)dayStart + (long)d*86400 + f);
            if(cand > svNow) { best = cand; break; }
           }
        }
      if(best > 0)
        {
         st = CS_CLOSED;
         g_svNextOpen = best;
         g_clkNote   = "will open on " + TimeToString(best, TIME_DATE|TIME_MINUTES) + " sv";
        }
      else
        {
         st = CS_UNKNOWN;                          // sessions quoted but unreadable - say so
         g_clkNote = "broker schedule unavailable";
        }
     }

   //--- Rule 4: transitions journaled HERE (the owner), not by callers
   bool changed = false;
   if(!g_clkPrimed)
     {
      g_clkState  = st;                            // first read: prime, no fake row
      g_clkPrimed = true;
     }
   else if(st != g_clkState)
     {
      Journal_Log("CLOCK",
                  Clock_StateText(g_clkState) + " -> " + Clock_StateText(st) +
                  " (sv " + TimeToString(svNow, TIME_DATE|TIME_SECONDS) + ")",
                  (g_clkNote == "" ? "session timetable" : g_clkNote));
      g_clkState = st;
      changed = true;
     }
   return(changed);
  }

//--- the closed-face countdown: server stamp + PC approximation (marked)
string Clock_NextOpenText()
  {
   if(g_clkState != CS_CLOSED || g_svNextOpen == 0) return("");
   long pcOffset  = (long)TimeLocal() - (long)TimeCurrent();   // sv->pc shift, approx
   datetime pcApprox = (datetime)((long)g_svNextOpen + pcOffset);
   return(TimeToString(g_svNextOpen, TIME_DATE|TIME_MINUTES) +
          " (~ " + TimeToString(pcApprox, TIME_MINUTES) + " PC)");
  }

#endif // MARKETCLOCK_MQH
