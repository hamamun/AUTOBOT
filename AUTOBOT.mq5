//+------------------------------------------------------------------+
//|                                                   AUTOBOT.mq5    |
//|         AUTOBOT v3 - the rebuild. Charter: abb.md.               |
//|         Ch1: identity + clock. Ch3: the eyes (trend reading).    |
//+------------------------------------------------------------------+
//| LAW (abb.md): the user learns -> asks -> agent advises ->        |
//| user approves -> agent builds. This build = Ch1 + Ch2 + Ch3.     |
//| Orchestrator rule (Ch2.2): event handlers + wiring ONLY -        |
//| no strategy logic lives here.                                    |
//| Clock Law (Ch1.4): only MarketClock.mqh derives time meaning.    |
//| No-Promise Law (Ch3.2): the trend verdict qualifies, never       |
//| promises. No target, no bar count ever leaves the eyes.          |
//+------------------------------------------------------------------+
#property copyright   "AUTOBOT"
#property link        "https://github.com/hamamun/AUTOBOT"
#property version     "3.14"   // keep in sync with AB_VER (Modules/AutoVer.mqh)
#property description "AUTOBOT v3 - identity + market clock + the eyes (trend reading)."
#property description "Four eyes: M5/M15/M30 on their own nature + the H4 tide (step 6)."
#property description "The verdict: direction + confidence + age + intact + health. No promises."

//--------------------------------------------------------------------
// Ch2 wiring rule 3: fixed include order, dependencies declared
//--------------------------------------------------------------------
#include "Modules/AutoVer.mqh"
#include "Modules/Journal.mqh"
#include "Modules/Identity.mqh"    // needs Journal (declared inside)
#include "Modules/MarketClock.mqh" // needs Journal (declared inside)
#include "Modules/Perception.mqh"  // needs Journal (declared inside)
#include "Modules/Panel.mqh"       // needs AutoVer (declared inside)

SIdentity   g_id;
string      g_pcIdDay = "";      // identity fingerprint day guard (PC date)
CPerception g_eye[4];            // 0=M5 1=M15 2=M30 3=H4 tide - F2 law: each on its own nature

//--------------------------------------------------------------------
// the F1 guard, AUTOBOT edition (abb.md Ch1.5)
//--------------------------------------------------------------------
bool TFAllowed()
  {
   return(_Period == PERIOD_M5 || _Period == PERIOD_M15 || _Period == PERIOD_M30);
  }

//--------------------------------------------------------------------
// the TREND section (Ch3.3 contract): 3 verdict rows + the flow line
//--------------------------------------------------------------------
void ComposeTrend(string &rows[], color &cols[], int &n)
  {
   rows[n] = "T R E N D";            cols[n] = CLR_HEAD; n++;
   for(int i=0; i<3; i++)
     {
      string ar = (g_eye[i].v.dir > 0 ? "^" : (g_eye[i].v.dir < 0 ? "v" : "-"));
      color  c  = (g_eye[i].v.dir > 0 ? CLR_UP :
                   (g_eye[i].v.dir < 0 ? CLR_DN : CLR_DIM));
      if(!g_eye[i].v.ready)
        { rows[n] = g_eye[i].tfName + " warming up..."; cols[n] = CLR_DIM; n++; }
      else
        {
         rows[n] = g_eye[i].tfName + " " + ar + " " + g_eye[i].v.line;
         cols[n] = c;
         n++;
        }
     }
   rows[n] = Perception_TideText(g_eye[3]);          // step 6: the big tide
   cols[n] = CLR_INFO; n++;
   rows[n] = Perception_FlowText(g_eye[0], g_eye[1], g_eye[2], g_eye[3]);
   cols[n] = CLR_INFO; n++;
  }

//--------------------------------------------------------------------
// the face decision + row composition (Ch1.5 contract + Ch3.3 section)
//--------------------------------------------------------------------
void UpdateFace()
  {
   string rows[P_MAXROWS]; color cols[P_MAXROWS]; int n = 0;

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
      long sp = SymbolInfoInteger(_Symbol, SYMBOL_SPREAD);
      rows[n] = _Symbol + " | " + g_id.typeName + " | " + Clock_StateText(g_clkState) +
                " | spread " + IntegerToString((int)sp) +
                " pts | sv " + Clock_SvClockText();
      cols[n] = CLR_NEUT; n++;
      if(g_clkNote != "")
        { rows[n] = g_clkNote; cols[n] = CLR_DIM; n++; }
      rows[n] = "---"; cols[n] = CLR_DIM; n++;
      ComposeTrend(rows, cols, n);
     }
   Panel_Paint(rows, cols, n);
  }

//--------------------------------------------------------------------
// identity fingerprint - journaled once per PC day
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
   g_eye[0].Configure(PERIOD_M5,  "M5",  0);
   g_eye[1].Configure(PERIOD_M15, "M15", 1);
   g_eye[2].Configure(PERIOD_M30, "M30", 2);
   g_eye[3].Configure(PERIOD_H4,  "H4",  3);   // step 6: the bigger flow

   if(!TFAllowed())
     {
      EventSetTimer(1);
      UpdateFace();
      return(INIT_SUCCEEDED);          // stay attached, say why, self-restore
     }

   if(!Identity_Build(g_id))
      Print("AUTOBOT: identity facts incomplete (tick size/value zero) - continuing honestly");

   Clock_Update();
   Journal_Log("CLOCK", "initial state: " + Clock_StateText(g_clkState),
               "Chapter 1 - the market clock is watching");
   JournalIdentityDaily();

   EventSetTimer(1);
   Print("AUTOBOT v", AB_VER, " started on ", _Symbol, " [", g_id.typeName,
         "] chart ", EnumToString(_Period), " - eyes on M5/M15/M30 + H4 tide.");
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
   JournalIdentityDaily();
   Clock_Update();
   UpdateFace();
  }

void OnTick()                          // candle cadence for the eyes (F2 law)
  {
   Clock_Update();
   for(int i=0; i<4; i++) g_eye[i].Update();
   UpdateFace();
  }
