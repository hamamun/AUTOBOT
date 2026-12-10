//+------------------------------------------------------------------+
//|                                                   AUTOBOT.mq5    |
//|         AUTOBOT v4 - the rebuild. Charter: abb.md.               |
//|         Ch1: identity + clock. Ch3: the eyes. Ch4: THE HUNT.     |
//+------------------------------------------------------------------+
//| LAW (abb.md): the user learns -> asks -> agent advises ->        |
//| user approves -> agent builds. This build = Ch1+Ch2+Ch3+Ch4.     |
//| Orchestrator rule (Ch2.2): event handlers + wiring ONLY -        |
//| no strategy logic lives here.                                    |
//| Clock Law (Ch1.4): only MarketClock.mqh derives time meaning.    |
//| No-Promise Law (Ch3.2 + Ch4.5): verdicts and opportunities       |
//| qualify - they never promise.                                    |
//| Advisor-Only Law (Ch4.5): the hunt NEVER places orders.          |
//+------------------------------------------------------------------+
#property copyright   "AUTOBOT"
#property link        "https://github.com/hamamun/AUTOBOT"
#property version     "5.17"   // keep in sync with AB_VER (Modules/AutoVer.mqh)
#property description "AUTOBOT v5 - identity + clock + eyes + hunt + THE DECISION (forecast + optional hands)."
#property description "Four eyes: M5/M15/M30 + the H4 tide. Hunt: 6 triggers x 5 locations."
#property description "Orders ONLY on live declared forecasts (InpAutoTrade, default OFF). Hedging accounts only."

//--------------------------------------------------------------------
// Ch2 wiring rule 3: fixed include order, dependencies declared
// (Hunt last: it reads Perception types and the Panel palette)
//--------------------------------------------------------------------
#include "Modules/AutoVer.mqh"
#include "Modules/Journal.mqh"
#include "Modules/Identity.mqh"    // needs Journal (declared inside)
#include "Modules/MarketClock.mqh" // needs Journal (declared inside)
#include "Modules/Perception.mqh"  // needs Journal (declared inside)
#include "Modules/Panel.mqh"       // needs AutoVer (declared inside)
#include "Modules/Hunt.mqh"        // needs Perception + Panel palette (both above)
#include "Modules/Reversal.mqh"    // closed-bar candle evidence and MACD-V
#include "Modules/Decision.mqh"    // needs Hunt + Perception (both above) - Ch5
#include "Modules/Hands.mqh"       // needs Decision (the forecasts) + <Trade\Trade.mqh> - Ch5.7
#include "Modules/TradeHistory.mqh" // read-only secondary-panel history

enum ENUM_BLOCK_TF
  {
   BLOCK_NONE = 0,  // None
   BLOCK_M5   = 1,  // M5
   BLOCK_M15  = 2,  // M15
   BLOCK_M30  = 3   // M30
  };

enum ENUM_BLOCK_SCORE
  {
   BLOCK_SCORE_1 = 1, // 1/5 and below
   BLOCK_SCORE_2 = 2, // 2/5 and below
   BLOCK_SCORE_3 = 3, // 3/5 and below
   BLOCK_SCORE_4 = 4, // 4/5 and below
   BLOCK_SCORE_5 = 5  // 5/5 and below
  };

input ENUM_BLOCK_TF InpBlockTF = BLOCK_NONE;       // Do not allow trade: timeframe
input ENUM_BLOCK_SCORE InpBlockScore = BLOCK_SCORE_1; // Do not allow trade: score and below

input bool InpSecondaryPanel = false;   // Show Secondary Panel
input bool InpBypassRisk     = false;   // Bypass Risk Enable:
input bool InpAutoTrade      = false;   // Auto Trading Enable:
input bool InpTrailFollow    = false;   // TrailStop Enable:
input bool InpHealthMonitor  = true;    // TP slide with forecast health:
input bool InpReversalUpgrade = true;   // Candle reversal reader and MACD-V support
input bool InpAdaptiveTrail = true;      // Health-based profit trail (requires TrailStop)
input double InpTrailMinR = 0.25;       // Weak-health activation, R
input double InpTrailMaxR = 0.50;       // Strong-health activation, R
input double InpTrailCostPoints = 0;    // Estimated non-spread costs in price points
input long InpMagicBase      = 865001;  // Base Magic No.

SIdentity   g_id;
string      g_pcIdDay = "";      // identity fingerprint day guard (PC date)
CPerception g_eye[4];            // 0=M5 1=M15 2=M30 3=H4 tide - F2 law: each on its own nature
CHunt       g_hunt[3];           // the watchman on the 3 working TFs (advisor only)
CReversal   g_reversal[3];       // candle-led reversal and separate momentum vote
datetime    g_reversalJournalBar[3];
string      g_reversalJournalSig[3];
CHands      g_hands[3];          // Ch5.7: one pair of hands per working TF (never thinks)
CDecision   g_dec[3];            // Ch5: one decision engine per working TF

//--------------------------------------------------------------------
// the F1 guard, AUTOBOT edition (abb.md Ch1.5)
//--------------------------------------------------------------------
int    g_lastDeinit = -1;     // the previous OnDeinit reason (persistence law)
string g_lastSym    = "";    // and the symbol it happened on

bool TFAllowed()
  {
   return(_Period == PERIOD_M5 || _Period == PERIOD_M15 || _Period == PERIOD_M30);
  }

//--------------------------------------------------------------------
// the TREND section (Ch3.3 contract): 3 verdict rows + tide + flow
//--------------------------------------------------------------------
void ComposeTrend(string &rows[], color &cols[], int &n)
  {
   rows[n] = "T R E N D";            cols[n] = CLR_HEAD; n++;
   for(int i=0; i<3; i++)
     {
      string ar = (g_eye[i].v.dir > 0 ? "^" : (g_eye[i].v.dir < 0 ? "v" : "-"));
      if(!g_eye[i].v.ready)
        { rows[n] = g_eye[i].tfName + " warming up..."; cols[n] = CLR_DIM; n++; }
      else
        {
         rows[n] = g_eye[i].tfName + " " + ar + " " + g_eye[i].v.line;
         cols[n] = CLR_DIM;    // P-4: the trend rows lose the jade/coral paint
         n++;
        }
     }
   rows[n] = Perception_TideText(g_eye[3]);          // step 6: the big tide
   cols[n] = CLR_DIM; n++;    // P-4: TIDE + FLOW join the all-dim law
   rows[n] = Perception_FlowText(g_eye[0], g_eye[1], g_eye[2], g_eye[3]);
   cols[n] = CLR_DIM; n++;
  }

//--------------------------------------------------------------------
// the FORECAST section (Ch5.5-FINAL, user contract): 3 contract rows
// (ENTRY > LOT > SL > TP + $ > duration) + 3 last-event rows, live
//--------------------------------------------------------------------
void ComposeForecast(string &rows[], color &cols[], int &n)
  {
   rows[n] = "F O R E C A S T"; cols[n] = CLR_HEAD; n++;
   for(int i=0; i<3; i++)
     {
      if(g_dec[i].f.live && g_dec[i].f.line != "")
        {
         SegMoneyRow(n, rows, cols,                                    // P-2 join: ONE space
                     g_dec[i].tfName + " " + g_dec[i].f.line,
                     " P:", " D:", false);                             // (the user's template)
         n++;
        }
      else
        {
         rows[n] = g_dec[i].tfName + "  -";   // the line stays, blank (amendment 4)
         cols[n] = CLR_DIM;
         n++;
        }
     }
   for(int i=0; i<3; i++)
     {
      rows[n] = g_dec[i].tfName + "  last: " +
                (g_dec[i].f.lastEvent == "" ? "none yet" : g_dec[i].f.lastEvent);
      cols[n] = CLR_DIM;
      n++;
     }
  }

//--------------------------------------------------------------------
// the SECONDARY panel (Ch4.6 contract, user-specified): the hunt's
// working progress lives here, right of the main panel, only when
// the input "secondary panel" is true (default false).
//--------------------------------------------------------------------
void UpdateSecondary()
  {
   Panel_ResetSegs();   // secondary composes from an empty store - never the main's colored segments
   if(!InpSecondaryPanel)
     {
      Panel_Wipe2();
      return;
     }
   string r2[P_MAXROWS]; color c2[P_MAXROWS];
   int n2 = Hunt_SecondaryRows(g_hunt[0], g_hunt[1], g_hunt[2], r2, c2);
   // the PLAN details (Ch5.5 amendment 1): HOW it decided - no numbers
   rows2hdr(r2, c2, n2);
   if(n2 <= P_MAXROWS-5)
     {
      History_Refresh();
      r2[n2] = "---"; c2[n2] = CLR_DIM; n2++;
      r2[n2] = "S/trades: linked new records and available history"; c2[n2] = CLR_DIM; n2++;
      r2[n2] = "T R A D I N G  H I S T O R Y"; c2[n2] = CLR_HEAD; n2++;
      r2[n2] = History_Row("Today",g_signalToday,g_signalOK,g_histToday,g_tradeOK && g_todayOK); c2[n2] = CLR_DIM; n2++;
      r2[n2] = History_Row("All",g_signalAll,g_signalOK,g_histAll,g_tradeOK); c2[n2] = CLR_DIM; n2++;
     }
   if(n2 > P_MAXROWS) n2 = P_MAXROWS;
   //--- P-4 (the user's color law): every NON-header row on the
   //    secondary panel is dim - the hunt's own palette retires to dim
   for(int i = 0; i < n2; i++)
      if(c2[i] != CLR_HEAD) c2[i] = CLR_DIM;
   Panel_Paint2(r2, c2, n2);
  }

//--------------------------------------------------------------------
// the face decision + row composition (Ch1.5 contract + Ch3.3 section)
//--------------------------------------------------------------------
void UpdateFace()
  {
   string rows[P_MAXROWS]; color cols[P_MAXROWS]; int n = 0;
   Panel_ResetSegs();   // P-4: fresh segment registration every frame

   // the HEADER is always the brand - every state (user contract Ch1.5)
   rows[n] = "AUTOBOT v" + AB_VER; cols[n] = CLR_TITLE; n++;

   //--- FIX-5 (v5.13, the user's law): outside M5/M15/M30 the face is
   //    the Ch1.5 contract restored byte-exact - TWO lines only. The
   //    state keeps living underneath (the v5.05 persistence law is
   //    untouched: the engines run on their OWN clocks) and the full
   //    face returns when the chart comes back.
   if(!TFAllowed())
     {
      rows[n] = "OUT OF RANGE - return to M5 / M15 / M30";
      cols[n] = CLR_DIM; n++;    // P-4: warnings go dim (the user's word; text byte-exact, FIX-5 kept)
      Panel_Paint(rows, cols, n);
      return;                    // no clock, no trend, no forecast, no secondary
     }

   if(g_clkState == CS_CLOSED)
     {
      rows[n] = "market is closed - will open on " + Clock_NextOpenText();
      cols[n] = CLR_DIM; n++;    // P-4: warnings go dim (the user's word)
     }
   else
     {
      long sp = SymbolInfoInteger(_Symbol, SYMBOL_SPREAD);
      rows[n] = _Symbol + " | " + g_id.typeName + " | " + Clock_StateText(g_clkState) +
                " | spread " + IntegerToString((int)sp) +
                " pts | sv " + Clock_SvClockText();
      cols[n] = CLR_DIM; n++;    // P-4: the status row joins the all-dim law
      if(g_clkNote != "")
        { rows[n] = g_clkNote; cols[n] = CLR_DIM; n++; }
      rows[n] = "---"; cols[n] = CLR_DIM; n++;
      ComposeTrend(rows, cols, n);
      rows[n] = "---"; cols[n] = CLR_DIM; n++;
      ComposeForecast(rows, cols, n);
      rows[n] = "---"; cols[n] = CLR_DIM; n++;
      ComposeAuto(rows, cols, n);
     }
   Panel_Paint(rows, cols, n);
   UpdateSecondary();
  }

//--------------------------------------------------------------------
// the PLAN detail rows (Ch5.5 amendment 1): tree, votes, gates -
// the reasoning only, never the contract numbers
//--------------------------------------------------------------------
// P-4 SEGMENT PAINTER HELPER (panelfix.md): the direction word and the
// money are painted as side-by-side labels INSIDE the dim row (one MT5
// label = one color). Parses OUR OWN fixed row format - deterministic:
// "[" "]" the word, moneyMark the money, endMark what ends the money.
// A row without the word (blank/degenerate) stays a plain dim row.
// signByResult: false = the money is always green (the forecast's P:
// never goes negative - the user's law); true = green/red by the sign
// after the $ (the real trade's P/L swims both ways - the user's word).
//--------------------------------------------------------------------
void SegMoneyRow(int n, string &r[], color &c[], string row, string moneyMark,
                 string endMark, bool signByResult)
  {
   r[n] = row;                               // the full text (width/fallback)
   c[n] = CLR_DIM;                           // P-4: the row base is dim
   int b = StringFind(row, "[");
   int e = (b >= 0 ? StringFind(row, "]", b) : -1);
   if(b < 0 || e < 0 || e < b) return;       // no direction word -> plain
   int m = StringFind(row, moneyMark);
   int z = (m >= 0 ? StringFind(row, endMark, m + 1) : -1);
   if(m >= 0 && z < 0) z = StringLen(row);   // degenerate: money runs to end
   color wc = (StringFind(row, "SELL") >= 0 ? CLR_DN : CLR_UP);
   color mc = CLR_UP;
   if(signByResult && m >= 0)
     {
      int dollar = StringFind(row, "$", m);
      mc = (dollar >= 0 && dollar + 1 < StringLen(row) &&
            StringGetCharacter(row, dollar + 1) == '-' ? CLR_DN : CLR_UP);
     }
   Panel_Seg(n, StringSubstr(row, 0, b), CLR_DIM);                  // "M5 B " / "M5 -A "
   Panel_Seg(n, StringSubstr(row, b, e - b + 1), wc);               // "[SELL]" / "[BUY]"
   if(m >= 0 && z > m)
     {
      Panel_Seg(n, StringSubstr(row, e + 1, m - e - 1), CLR_DIM);   // " E:.. SL:.. TP:.. "
      Panel_Seg(n, StringSubstr(row, m, z - m), mc);                // the money
      Panel_Seg(n, StringSubstr(row, z), CLR_DIM);                  // " (-..) BID:.." / " D:.."
     }
   else
      Panel_Seg(n, StringSubstr(row, e + 1), CLR_DIM);              // the pending rest
  }

//--------------------------------------------------------------------
void rows2hdr(string &rows[], color &cols[], int &n)
  {
   if(n >= P_MAXROWS - 9) return;
   rows[n] = "P L A N  (how decided)"; cols[n] = CLR_HEAD; n++;
   for(int i=0; i<3; i++)
     {
      // v5.15 (the user's question, "what is that ALT buy"): the PLAN speaks
      // plain words. The branch is still named (the exam grades BASE vs ALT)
      // but it can never travel alone - the words that follow say what it
      // MEANS, and the fake "buy"/"sell" word soup is gone.
      string tree = (g_dec[i].f.live ?
         ("plan: " + g_dec[i].f.branch + " " +
          (g_dec[i].f.dirn > 0 ? "buy" : "sell") + " - " +
          g_dec[i].f.treeTxt + " | " +
          Decision_BranchWords(g_dec[i].f.branch) +
          (g_dec[i].f.branch == "ALT" && !g_dec[i].f.trigged ? " (waiting)" : "")) :
         "plan: none live");
      rows[n] = g_dec[i].tfName + "  " + tree; cols[n] = CLR_DIM; n++;   // P-4: the tree rows join the all-dim law
      rows[n] = "   votes: " + (g_dec[i].f.voteTxt == "" ? "-" :
                 g_dec[i].f.voteTxt + " -> " +
                 (g_dec[i].f.grade == "" ? "" : g_dec[i].f.grade + " ") +
                 IntegerToString(g_dec[i].f.votes) + "/5");
      cols[n] = CLR_DIM; n++;
      rows[n] = "   gates: " + (g_dec[i].f.gateTxt == "" ? "-" : g_dec[i].f.gateTxt);
      cols[n] = CLR_DIM; n++;
     }
  }

//--------------------------------------------------------------------
// the AUTOTRADING section (Ch5.7, the user's contract): 3 real-trade
// rows (filled price, real lots, broker SL/TP, floating $, one live
// price at the end - ask for buys, bid for sells) + 3 event rows
// declaring what happened with the last trade. Blank when not trading,
// like forecast. The hands act ONLY on live declared forecasts.
//--------------------------------------------------------------------
void ComposeAuto(string &rows[], color &cols[], int &n)
  {
   rows[n] = "A U T O T R A D I N G"; cols[n] = CLR_HEAD; n++;
   //--- P-5 (panelfix.md, the user's word): the input-status row, the
   //    3 switches in the user's fixed order, ONE row for all 3 TFs,
   //    all dim incl. the on/off words; the states are read LIVE at
   //    every paint (nothing stored, nothing hardcoded)
   rows[n] = "TrailStop: " + (InpTrailFollow ? "on" : "off") +
             " | Auto Trading: " + (InpAutoTrade ? "on" : "off") +
             " | Health Trail: " + (InpHealthMonitor ? "on" : "off");
   cols[n] = CLR_DIM; n++;
   //--- v5.15 (the user's law): the TERMINAL LINK line. The hands trade
   //    only through the MT5 terminal's own trading section - the same
   //    live tick and the same Algo-Trading switch the user sees in the
   //    Trade tab. This row proves the link at every paint: the terminal
   //    state, the quote's freshness, and the connection. When it is
   //    broken the words say which part - never a silent blank.
   rows[n] = g_hands[0].TerminalLinkText(); cols[n] = CLR_DIM; n++;
   for(int i=0; i<3; i++)
     {
      if(g_hands[i].line != "")
        {
         SegMoneyRow(n, rows, cols, g_hands[i].line,              // P-3: word + signed P/L
                     " P/L:", " (", true);
         n++;
        }
      else
        {
         // v5.15: a live forecast with no order and no trade yet is a
         // WAITING state, not an empty line - the user must be able to
         // read WHY there is no ticket (ALT pending not reached / the
         // door that is holding it). Truly nothing -> the blank stays.
         string why = "";
         if(g_dec[i].f.live && !g_dec[i].f.trigged && g_dec[i].f.branch == "ALT")
            why = "waiting: the pullback has not reached E:" +
                  DoubleToString(g_dec[i].f.entry, _Digits);
         else if(g_dec[i].f.live && InpAutoTrade && !g_hands[i].hedgeOK)
            why = "- (netting account - hedging required)";
         else if(g_dec[i].f.live && !InpAutoTrade)
            why = "- (forecast live, auto trading off)";
         else if(g_dec[i].f.live && g_hands[i].recoveryBlocked)
            why = "- (identity under review - the forecast still runs)";
         else if(g_dec[i].f.live && g_hands[i].lastEvent != "" &&
                 StringFind(g_hands[i].lastEvent, "terminal link:") == 0)
            why = "- (terminal link down - the forecast still runs)";
         else if(g_dec[i].f.live && StringFind(g_hands[i].lastEvent, "gave up") >= 0)
            why = "- (no trade: the hands gave up on this forecast)";
         else if(g_dec[i].f.live && StringFind(g_hands[i].lastEvent, "phantom") >= 0)
            why = "- (stale identity dropped - the next fire may trade)";
         else if(g_dec[i].f.live && g_hands[i].ticket > 0 &&
                 StringFind(g_hands[i].lastEvent, "vanished") >= 0)
            why = "- (tracked ticket vanished - reading its history)";
         rows[n] = g_dec[i].tfName + "  " + (why == "" ? "-" : why);
         cols[n] = CLR_DIM;
         n++;
        }
     }
   for(int i=0; i<3; i++)
     {
      string ev = (g_hands[i].lastEvent == "" ? "none yet" : g_hands[i].lastEvent);
      if(StringFind(ev, "trade: ") == 0) ev = StringSubstr(ev, 7);   // the prefix is added here, once
      rows[n] = g_dec[i].tfName + "  trade: " + ev;
      cols[n] = CLR_DIM;
      n++;
     }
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
   // CLEAN SLATE (the user's law): remove any AB1_/AB2_ panel objects an
   // earlier run left behind - a terminal kill or crash skips OnDeinit, and
   // stale panels otherwise stay on the chart even with no EA attached.
   Panel_Wipe();
   if(InpBlockScore < 1 || InpBlockScore > 5) return(INIT_PARAMETERS_INCORRECT);
   if(!MathIsValidNumber(InpTrailMinR) || !MathIsValidNumber(InpTrailMaxR) ||
      !MathIsValidNumber(InpTrailCostPoints) || InpTrailMinR<=0 ||
      InpTrailMaxR<InpTrailMinR || InpTrailCostPoints<0 ||
      InpTrailMinR==EMPTY_VALUE || InpTrailMaxR==EMPTY_VALUE || InpTrailCostPoints==EMPTY_VALUE)
      return(INIT_PARAMETERS_INCORRECT);
   if(AccountInfoString(ACCOUNT_SERVER) == "" || AccountInfoInteger(ACCOUNT_LOGIN) <= 0)
     { Print("AUTOBOT: account identity unavailable; initialization refused"); return(INIT_FAILED); }
   g_journalSettings="build=structured-journal-v1;auto="+(InpAutoTrade ? "1":"0")+";trail="+(InpTrailFollow ? "1":"0")+
      ";health="+(InpHealthMonitor ? "1":"0")+";secondary="+(InpSecondaryPanel ? "1":"0")+";bypass="+(InpBypassRisk ? "1":"0")+
      ";block_tf="+IntegerToString((int)InpBlockTF)+";block_score="+IntegerToString((int)InpBlockScore)+
      ";magic="+IntegerToString(InpMagicBase)+";reversal="+(InpReversalUpgrade ? "1":"0")+
      ";adaptive="+(InpAdaptiveTrail ? "1":"0")+";trail_min_r="+DoubleToString(InpTrailMinR,3)+
      ";trail_max_r="+DoubleToString(InpTrailMaxR,3)+";trail_cost_points="+DoubleToString(InpTrailCostPoints,1);

   // PERSISTENCE LAW (the user's rule): a chart timeframe switch must not
   // erase the bot's memory. MT5 keeps the EA loaded on chart changes -
   // globals survive - so on REASON_CHARTCHANGE with the SAME symbol we
   // skip every Configure wipe and resume with eyes, hunts and the live
   // FORECAST intact. A symbol switch or a fresh attach starts clean
   // (a forecast belongs to one market; an input change needs re-read).
   bool restore = (g_lastDeinit == REASON_CHARTCHANGE && g_lastSym == _Symbol);
   g_lastDeinit = -1;                       // consume once
   if(!restore)
     {
      // EXAM INTEGRITY (the user's finding): a clean start must say what
      // it dismissed - the journal's only A 4/5 forecast vanished silently
      string dismissed = "";
      for(int i=0; i<3; i++)
         if(g_dec[i].f.live)
            dismissed += (dismissed == "" ? "" : ", ") + g_dec[i].tfName + " " +
                         g_dec[i].f.branch + " @" + DoubleToString(g_dec[i].f.entry, _Digits);
      if(dismissed != "")
         Journal_Log("SYSTEM", "clean start dismissed: " + dismissed,
                     "the law resets state - the journal remembers what existed");
      g_eye[0].Configure(PERIOD_M5,  "M5",  0);
      g_eye[1].Configure(PERIOD_M15, "M15", 1);
      g_eye[2].Configure(PERIOD_M30, "M30", 2);
      g_eye[3].Configure(PERIOD_H4,  "H4",  3);   // step 6: the bigger flow
      g_hunt[0].Configure(PERIOD_M5,  "M5",  0);  // the watchman: working TFs only
      g_hunt[1].Configure(PERIOD_M15, "M15", 1);
      g_hunt[2].Configure(PERIOD_M30, "M30", 2);
      g_dec[0].Configure(PERIOD_M5,  "M5",  InpBypassRisk, InpTrailFollow, InpHealthMonitor);
      g_dec[1].Configure(PERIOD_M15, "M15", InpBypassRisk, InpTrailFollow, InpHealthMonitor);
      g_dec[2].Configure(PERIOD_M30, "M30", InpBypassRisk, InpTrailFollow, InpHealthMonitor);
      for(int i=0;i<3;i++)
        { g_dec[i].adaptiveOn=InpAdaptiveTrail; g_dec[i].adaptiveMinR=InpTrailMinR;
          g_dec[i].adaptiveMaxR=InpTrailMaxR; g_dec[i].adaptiveCostPoints=InpTrailCostPoints; }
      for(int i=0; i<3; i++)
         if(StringLen(g_dec[i].GVK("health")) > 63)
           { Print("AUTOBOT: forecast memory key too long; initialization refused"); return(INIT_FAILED); }
      g_hands[0].Configure(0, "M5",  InpMagicBase,      InpAutoTrade);
      g_hands[1].Configure(1, "M15", InpMagicBase + 1,  InpAutoTrade);
      g_hands[2].Configure(2, "M30", InpMagicBase + 2,  InpAutoTrade);
      //--- FIX-4 (v5.13, the user's law): a running order keeps its
      //    forecast alive across terminal close / MT5 reopen / PC
      //    restart. The restore reads the memory FIRST, then finds the
      //    order: still running -> re-adopt (never re-open, never
      //    swept); closed while offline -> the honest close from the
      //    deal history; memory without an order -> dismissed (nothing
      //    to save). TF-switch survival is untouched (the path above).
      for(int i=0; i<3; i++)
        {
         if(!g_dec[i].RestoreFromGV())
           {
            // A tracked order without its saved forecast may be a crash
            // between persistence steps, not proof it is safe to sweep.
            if(g_hands[i].RestoreTracked(g_dec[i]))
               g_hands[i].recoveryBlocked = true;
            string legacyLive = "AB_" + _Symbol + "_" + g_dec[i].tfName + "_lv";
            if(GlobalVariableCheck(legacyLive) && GlobalVariableGet(legacyLive) > 0.5)
               g_hands[i].recoveryBlocked = true;
            // Orphaned same-magic broker objects without a saved story are
            // ambiguous; do not sweep them during startup.
            for(int j=0; j<PositionsTotal(); j++)
              {
               ulong t = PositionGetTicket(j);
               if(t > 0 && PositionGetString(POSITION_SYMBOL) == _Symbol &&
                  PositionGetInteger(POSITION_MAGIC) == InpMagicBase+i)
                  g_hands[i].recoveryBlocked = true;
              }
            for(int j=0; j<OrdersTotal(); j++)
              {
               ulong t = OrderGetTicket(j);
               if(t > 0 && OrderGetString(ORDER_SYMBOL) == _Symbol &&
                  OrderGetInteger(ORDER_MAGIC) == InpMagicBase+i)
                  g_hands[i].recoveryBlocked = true;
              }
            continue;
           }
         if(g_hands[i].RestoreTracked(g_dec[i]))
           {
            Journal_Log("SYSTEM", g_dec[i].tfName + " forecast restored; broker identities require reconciliation",
                        "exact saved tickets, not an arbitrary matching magic");
           }
         else if(InpAutoTrade)
           {
            // Nothing was tracked for this forecast: it never traded, or
            // its trade closed and cleaned up normally - a CLEAN restore.
            // Same-magic broker objects without a story stay ambiguous and
            // hold for manual review, EXCEPT an order carrying this EA's
            // own comment for this timeframe, placed at or after this
            // forecast's birth: that is an exact link (same law as the
            // deal wire) - re-adopt it, never re-place it, never sweep it.
            bool ambiguous = false;
            ulong adopt = 0;
            for(int j=0; j<PositionsTotal(); j++)
              {
               ulong t = PositionGetTicket(j);
               if(t > 0 && PositionGetString(POSITION_SYMBOL) == _Symbol &&
                  PositionGetInteger(POSITION_MAGIC) == InpMagicBase+i)
                  ambiguous = true;
              }
            for(int j=0; j<OrdersTotal(); j++)
              {
               ulong t = OrderGetTicket(j);
               if(t == 0 || OrderGetString(ORDER_SYMBOL) != _Symbol ||
                  OrderGetInteger(ORDER_MAGIC) != InpMagicBase+i) continue;
               bool exact = g_dec[i].f.live &&
                            StringFind(OrderGetString(ORDER_COMMENT),
                                       "AUTOBOT " + g_dec[i].tfName + " ") == 0 &&
                            (datetime)OrderGetInteger(ORDER_TIME_SETUP) >=
                            (datetime)g_dec[i].f.born;
               if(exact && adopt == 0) adopt = t;
               else ambiguous = true;
              }
            if(ambiguous)
              {
               g_hands[i].recoveryBlocked = true;
               g_hands[i].lastEvent = "trade: restored identity unknown - manual review required";
               Journal_Log("SYSTEM", g_dec[i].tfName + " restored identity unknown",
                           "forecast and broker state held for manual review");
              }
            else if(adopt > 0)
              {
               g_hands[i].pendTicket = adopt;
               g_hands[i].bornAt = (datetime)g_dec[i].f.born;
               g_hands[i].PersistTicket();
               Journal_Log("SYSTEM", g_dec[i].tfName + " orphan pending re-adopted: " +
                           IntegerToString((long)adopt),
                           "own comment and birth-time match this forecast exactly");
              }
            else
               Journal_Log("SYSTEM", g_dec[i].tfName +
                           " forecast restored; no broker identities to reconcile",
                           "clean restore - no tracked or same-magic broker objects");
           }
         else
           {
            g_dec[i].ZeroF();
            g_dec[i].DiscardGV();
           }
        }
      int orphanTickets = 0;
      for(int j=0; j<PositionsTotal(); j++)
        {
         ulong t = PositionGetTicket(j);
         if(t == 0) continue;
         if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
         long m = PositionGetInteger(POSITION_MAGIC);
         if(m < InpMagicBase || m > InpMagicBase+2) continue;
         int ti = (int)(m - InpMagicBase);
         if(g_dec[ti].f.live) continue;   // FIX-4: adopted = not an orphan
         orphanTickets++;
        }
      if(orphanTickets > 0)
         Journal_Log("SYSTEM", "hands: " + IntegerToString(orphanTickets) +
                     " open ticket(s) without restored forecast - manual review required",
                     "startup does not guess ownership or close ambiguous positions");
     }
   else
     {
      Print("AUTOBOT v", AB_VER, " chart switch - state restored (forecast kept, hands keep their tickets).");
      Journal_Log("SYSTEM", "chart TF switch - state restored, forecast kept",
                  "the persistence law: the eye never leaves the chart");
     }

   for(int i=0; i<3; i++)
     {
      g_reversal[i].Configure(g_eye[i].tf);
      g_reversalJournalBar[i]=0; g_reversalJournalSig[i]="";
     }

   // Configure each slot after restore, before any new order can be sent.
   // A filter change marks cancellation work durably, even across restart.
   for(int i=0; i<3; i++)
      if(!g_hands[i].ConfigureFilters((int)InpBlockTF, (int)InpBlockScore, g_dec[i]))
         return(INIT_FAILED);

   if(!Identity_Build(g_id))
      Print("AUTOBOT: identity facts incomplete (tick size/value zero) - continuing honestly");

   Clock_Update();
   if(!restore)                             // a birth record, not a switch record
      Journal_Log("CLOCK", "initial state: " + Clock_StateText(g_clkState),
                  "the market clock is watching");
   JournalIdentityDaily();

   if(!TFAllowed())
     {
      EventSetTimer(1);
      UpdateFace();
      return(INIT_SUCCEEDED);          // stay attached, say why, self-restore
     }

   EventSetTimer(1);
   Print("AUTOBOT v", AB_VER, " started on ", _Symbol, " [", g_id.typeName,
         "] chart ", EnumToString(_Period),
         " - eyes M5/M15/M30 + H4 tide, hunt ", (InpSecondaryPanel ? "ON" : "OFF"),
         (restore ? " (restored)." :
          (InpAutoTrade ? " (HANDS ON - real orders on live forecasts)." :
                          " (advisor only, no orders).")));
   UpdateFace();
   return(INIT_SUCCEEDED);
  }

void OnDeinit(const int reason)
  {
   // CLEAN THE CHART FIRST (the user's law): the visual removal must not
   // depend on the persistence/journal steps below ever completing - a
   // flush or release that stalls used to leave the panel painted on the
   // chart after the EA was gone.
   Panel_Wipe();
   if(reason == REASON_PARAMETERS)
     {
      // MT5 reinitializes on input changes: snapshot live forecasts and
      // tickets before the new filter settings decide pending cancellation.
      for(int i=0; i<3; i++)
        { g_dec[i].Persist(); g_hands[i].PersistTicket(); }
      GlobalVariablesFlush();
     }
   for(int i=0;i<3;i++)
     {
      if(g_reversal[i].hMACD!=INVALID_HANDLE) IndicatorRelease(g_reversal[i].hMACD);
      if(g_reversal[i].hATR!=INVALID_HANDLE) IndicatorRelease(g_reversal[i].hATR);
      g_reversal[i].hMACD=INVALID_HANDLE; g_reversal[i].hATR=INVALID_HANDLE;
     }
   g_lastDeinit = reason;               // a chart switch comes back through OnInit
   g_lastSym    = _Symbol;              // a symbol switch must NOT restore (new market)
   EventKillTimer();
   Journal_Flush();
   if(ArraySize(g_journalQueue)>0) Print("AUTOBOT: unsaved structured journal records at stop: ",ArraySize(g_journalQueue));
   Print("AUTOBOT v", AB_VER, " stopped (reason ", reason, ").");
  }

void OnTimer()                         // 1-second heartbeat: clock + hands + face
  {
   JournalIdentityDaily();
   Journal_Flush();
   Clock_Update();
   g_hands[0].Update(g_dec[0], g_clkState);
   g_hands[1].Update(g_dec[1], g_clkState);
   g_hands[2].Update(g_dec[2], g_clkState);
   //--- FIX-4 (v5.13): the restart memory, refreshed every heartbeat -
   //    a running order keeps its forecast alive across restarts
   for(int i=0; i<3; i++)
     {
      g_dec[i].Persist();
      g_hands[i].PersistTicket();
     }
   UpdateFace();
  }

void OnTick()                          // candle cadence: eyes + hunt + decision
  {
   // v5.17 (audit C-1): the hands run twice per tick by design (reconcile
   // BEFORE the decision reads the new bar, then act after it). Each send
   // is therefore one-per-generation, not one-per-call.
   g_tickGen++;
   if(g_tickGen == 0) g_tickGen = 1;      // never let the sentinel collide
   Clock_Update();
   // Reconcile broker state before the forecast can interpret a new bar.
   // Advisor-only touches are simulated from this observed tick, before a
   // closed-bar calculation can move a stop or target on the same event.
   for(int i=0; i<3; i++) g_hands[i].Update(g_dec[i], g_clkState);
   if(!InpAutoTrade)
     {
      MqlTick tick;
      if(SymbolInfoTick(_Symbol, tick))
         for(int i=0; i<3; i++)
            if(g_hands[i].PaperReady()) g_dec[i].ObservePaperTick(tick);
     }
   for(int i=0; i<4; i++) g_eye[i].Update();
   // the hunt reads each working TF with the full verdict context
   // (self, other two working eyes) - evidence law: snapshots journaled
   g_hunt[0].Update(g_eye[0], g_eye[1], g_eye[2], g_eye[3], g_clkState);
   g_hunt[1].Update(g_eye[1], g_eye[0], g_eye[2], g_eye[3], g_clkState);
   g_hunt[2].Update(g_eye[2], g_eye[0], g_eye[1], g_eye[3], g_clkState);
   for(int i=0;i<3;i++)
     {
      g_dec[i].reversalState=0; g_dec[i].reversalDir=0; g_dec[i].reversalActive=false;
      g_dec[i].reversalBar=0; g_dec[i].reversalRejection=0;
      if(!InpReversalUpgrade || g_clkState==CS_CLOSED) continue;
      g_reversal[i].Update(g_eye[i]);
      if(!g_eye[i].v.ready || g_reversal[i].v.bar<=0) continue;
      g_dec[i].reversalActive=(g_reversal[i].v.dataReady && g_reversal[i].v.actionable);
      g_dec[i].reversalState=(g_dec[i].reversalActive ? g_reversal[i].v.state : 0);
      g_dec[i].reversalDir=g_reversal[i].v.dir;
      g_dec[i].reversalBar=g_reversal[i].v.bar;
      g_dec[i].reversalRejection=g_reversal[i].v.rejectionBar;
      Reversal_Offer(g_reversal[i].v,g_eye[i],g_eye[3],g_hunt[i],g_clkState);
      // Indicator buffers may become ready after the first tick of a bar.
      // Record the changed evidence too, not just the initial unavailable
      // reading, so an acted-on vote remains auditable.
      string revSig=IntegerToString(g_reversal[i].v.state)+":"+
                    IntegerToString(g_reversal[i].v.dir)+":"+
                    IntegerToString(g_reversal[i].v.momentum)+":"+
                    (g_reversal[i].v.dataReady ? "1":"0")+":"+
                    (g_reversal[i].v.momentumReady ? "1":"0")+":"+
                    (g_reversal[i].v.actionable ? "1":"0");
      if(g_reversalJournalBar[i]!=g_reversal[i].v.bar || g_reversalJournalSig[i]!=revSig)
        {
         g_reversalJournalBar[i]=g_reversal[i].v.bar; g_reversalJournalSig[i]=revSig;
         string jr[];
         string fid=(g_dec[i].f.live ? Journal_ForecastId(g_dec[i].tfName,g_dec[i].f.born,g_dec[i].f.journalSeq) : "");
         Journal_New(jr,"REVERSAL_DATA",g_dec[i].tfName,fid);
         jr[J_BAR_TIME]=TimeToString(g_reversal[i].v.bar,TIME_DATE|TIME_SECONDS);
         jr[J_DIRECTION]=(g_reversal[i].v.dir>0 ? "BUY" : (g_reversal[i].v.dir<0 ? "SELL" : ""));
         jr[J_CLOSE]=DoubleToString(g_eye[i].r[1].close,_Digits);
         jr[J_HIGH]=DoubleToString(g_eye[i].r[1].high,_Digits);
         jr[J_LOW]=DoubleToString(g_eye[i].r[1].low,_Digits);
         jr[J_ATR]=DoubleToString(g_eye[i].atr[1],_Digits);
         jr[J_PHASE]=(!g_reversal[i].v.dataReady ? "data unavailable" :
                      (g_reversal[i].v.state==3 ? "confirmed" :
                       (g_reversal[i].v.state==2 ? "developing" :
                        (g_reversal[i].v.state==1 ? "warning" :
                         (g_reversal[i].v.state==-1 ? "invalidated" :
                          (g_reversal[i].v.state==-2 ? "possible pullback" : "none"))))));
         jr[J_EXTRA]="open="+DoubleToString(g_eye[i].r[1].open,_Digits)+
                     ";macdv_vote="+(g_reversal[i].v.momentumReady ?
                      (g_reversal[i].v.momentum>0 ? "BUY" : (g_reversal[i].v.momentum<0 ? "SELL" : "neutral")) : "unavailable")+
                     ";macdv="+(g_reversal[i].v.momentumReady ? DoubleToString(g_reversal[i].v.macdv,4) : "unavailable")+
                     ";signal="+(g_reversal[i].v.momentumReady ? DoubleToString(g_reversal[i].v.signal,4) : "unavailable")+
                     ";m5="+(g_eye[0].v.ready ? IntegerToString(g_eye[0].v.dir) : "unavailable")+
                     ";m15="+(g_eye[1].v.ready ? IntegerToString(g_eye[1].v.dir) : "unavailable")+
                     ";m30="+(g_eye[2].v.ready ? IntegerToString(g_eye[2].v.dir) : "unavailable")+
                     ";h4="+(g_eye[3].v.ready ? IntegerToString(g_eye[3].v.dir) : "unavailable")+
                     ";actionable="+(g_reversal[i].v.actionable ? "1" : "0")+
                     ";"+g_reversal[i].v.detail;
         Journal_Emit(jr);
        }
     }
   // Supply only the fill of the position coupled to this forecast.
   for(int i=0; i<3; i++) g_dec[i].lockEntry = g_hands[i].LockEntry(g_dec[i]);
   MqlTick watermarkTick;
   if(SymbolInfoTick(_Symbol,watermarkTick))
      for(int i=0;i<3;i++)
         if(g_dec[i].lockEntry>0 && (g_hands[i].PaperReady() || g_hands[i].ticket>0))
            g_dec[i].ObserveWatermark(watermarkTick,iTime(_Symbol,g_dec[i].tf,0));
   // v5.16 (the user's frozen-forecast report): THE FORECAST IS NEVER GATED
   // by broker identity. It is an opinion on the chart - its doors (DEATH,
   // WITHDRAWN, chandelier, TIME UP, half-life EXPIRY) must run on their own
   // clock, or an unresolved ticket freezes a live forecast forever with no
   // trade behind it (exactly what the user saw). Only the ADAPTIVE STOP is
   // gated: it may not move a real position's stop while that position's
   // identity is still being reconciled. The hands below keep their own gate
   // for the money they actually send.
   for(int i=0; i<3; i++)
     {
      // Read the money-side gate ONCE (it may send reconciliation requests -
      // never twice per tick). It gates the adaptive stop only.
      bool idOK = (g_clkState != CS_CLOSED) && g_hands[i].IdentityResolved(g_dec[i]);
      // Seed the paper basis before any closed-bar stop walk. Real positions
      // capture their basis when first matched by the hands.
      if(idOK)
        {
         long prePid=0; double preEntry=0, preLots=0;
         g_hands[i].AdaptivePosition(g_dec[i],prePid,preEntry,preLots);
        }
      // v5.16: NEW stories wait for identity; the RUNNING one never does.
      g_dec[i].allowNew = idOK;
      g_dec[i].Update(g_eye[i], g_hunt[i], g_clkState);   // ALWAYS: its own clock
      // Existing exit/withdrawal decisions take priority. The trail only
      // acts on a still-live, matched position after those checks.
      if(!idOK) continue;
      long pid=0; double entry=0, lots=0;
      if(g_hands[i].AdaptivePosition(g_dec[i],pid,entry,lots))
        {
         MqlTick q;
         if(SymbolInfoTick(_Symbol,q)) g_dec[i].AdaptiveTrail(g_eye[i],q,pid,entry,lots);
        }
     }
   // Ch5.7: the hands act ONLY on the live declared forecasts above
   g_hands[0].Update(g_dec[0], g_clkState);
   g_hands[1].Update(g_dec[1], g_clkState);
   g_hands[2].Update(g_dec[2], g_clkState);
   UpdateFace();
  }
