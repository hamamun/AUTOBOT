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
#property version     "5.27"   // keep in sync with AB_VER (Modules/AutoVer.mqh)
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
#include "Modules/Decision.mqh"    // needs Hunt + Perception (both above) - Ch5
#include "Modules/Hands.mqh"       // needs Decision (the forecasts) + <Trade\Trade.mqh> - Ch5.7
#include "Modules/State.mqh"       // 5.8 THE MEMORY: needs Decision+Hands+Hunt (all above)

// One timeframe may be excluded from new automatic entries. Forecasts
// and management of existing positions/orders continue normally.
enum EBlockedTradeTF
  {
   BLOCK_TF_NONE = 0, // None
   BLOCK_TF_M5   = 1, // M5
   BLOCK_TF_M15  = 2, // M15
   BLOCK_TF_M30  = 3  // M30
  };

input bool InpSecondaryPanel = false;   // secondary panel (opportunity watch)
input bool InpResetState     = false;   // forget the saved forecast/trade memory on attach - leave it OFF again (DANGER: a running trade is still adopted from the broker)
input bool InpBypassRisk     = false;   // bypass money-risk gate: declare at min lot even if it risks > 1% (DANGER - user override)
input bool InpAutoTrade      = false;   // THE HANDS: place real orders on live declared forecasts only (DANGER - default off)
input EBlockedTradeTF InpAutoTradingNotAllowedTF = BLOCK_TF_NONE; // Autotrading not allowed TF
input int  InpVotesRequired  = 2;       // minimum supporting votes required to declare a forecast (1-5)
input long InpMagicBase      = 865001;  // magic number base (per TF: base, base+1, base+2)
input bool InpTrailStop      = true;    // TRAIL: walk the stop toward the target (v5.25)
input double InpTrailStepATR = 0.35;    // TRAIL: one step = this many ATR (arm at BE + spread)
input int  InpTrailMinVotes  = 2;       // TRAIL: advance only while the LIVE score is at least this (1-5)

SIdentity   g_id;
bool        g_wired   = false;    // true once Configure ran (a failed init must not erase memory)
bool        g_memRead = false;    // true once this session READ its memory (never save before that)
string      g_pcIdDay = "";      // identity fingerprint day guard (PC date)
CPerception g_eye[4];            // 0=M5 1=M15 2=M30 3=H4 tide - F2 law: each on its own nature
CHunt       g_hunt[3];           // the watchman on the 3 working TFs (advisor only)
CHands      g_hands[3];          // Ch5.7: one pair of hands per working TF (never thinks)
CDecision   g_dec[3];            // Ch5: one decision engine per working TF

//--------------------------------------------------------------------
// the F1 guard, AUTOBOT edition (abb.md Ch1.5)
//--------------------------------------------------------------------
// 5.8: the reason-based memory (g_lastDeinit / g_lastSym) is GONE. It
// only survived the one lifecycle path where MT5 keeps the EA in
// memory; every other path (terminal restart, remove/re-attach,
// recompile, template, account) is a full reload with fresh globals.
// Modules/State.mqh now owns the memory instead.

//--------------------------------------------------------------------
// 5.8 THE MEMORY (Modules/State.mqh): the bot's forecasts, tickets,
// retry budgets and cooldowns are written to
// Common\Files\AUTOBOT\state_<login>_<symbol>_<magic>.csv and read
// back in OnInit. MT5 reloads the EA on terminal start, remove/re-attach,
// recompile, profile/template switch and account change - and a full
// reload zeroes every program global. The old g_lastDeinit trick only
// covered the ONE path where MT5 keeps the EA in memory (chart symbol/
// period change, input change). A file covers them all.
//--------------------------------------------------------------------
string State_Fingerprint()
  {
   // the rules that give a contract its meaning. Deliberately ABSENT:
   // InpAutoTradingNotAllowedTF (gates new entries only) and
   // InpSecondaryPanel (display only) - changing those keeps the memory.
   return(StringFormat("auto %s|votes %d|bypass %s|magic %d",
                       (InpAutoTrade ? "1" : "0"), InpVotesRequired,
                       (InpBypassRisk ? "1" : "0"), (int)InpMagicBase));
  }

bool State_SaveAll(bool force)
  {
   // 5.8: never write a memory this session has not READ. If the account is
   // still unknown at init there is no file name to read - writing then would
   // wipe a good snapshot with zeros.
   if(!g_memRead) return(false);
   return(State_Save(g_dec[0], g_dec[1], g_dec[2],
                     g_hands[0], g_hands[1], g_hands[2],
                     g_hunt[0], g_hunt[1], g_hunt[2],
                     State_Fingerprint(), (int)InpMagicBase, force));
  }

// Read the memory exactly once per load. The account login must be known
// first: it is part of the file name, and a write before a read would erase
// a good snapshot. Returns true when a snapshot was applied.
bool MemoryLoad(string &why)
  {
   why = "";
   if(g_memRead) { why = "already read"; return(false); }
   if((long)AccountInfoInteger(ACCOUNT_LOGIN) <= 0)
     {
      why = "account not ready - memory deferred to the first heartbeat";
      return(false);                    // g_memRead stays false: saving stays blocked
     }
   if(InpResetState)
     {
      State_Erase((int)InpMagicBase);
      g_memRead = true;
      why = "state reset input is ON";
      return(false);
     }
   g_memRead = true;
   return(State_Load(g_dec[0], g_dec[1], g_dec[2],
                     g_hands[0], g_hands[1], g_hands[2],
                     g_hunt[0], g_hunt[1], g_hunt[2],
                     State_Fingerprint(), (int)InpMagicBase, why));
  }

// Broker truth for exposure the memory never saw: a live position or a
// resting order with our magic is ADOPTED, never swept away as an orphan.
void ReconcileExposure()
  {
   if(State_Recover(g_dec[0], g_dec[1], g_dec[2],
                    g_hands[0], g_hands[1], g_hands[2]) > 0)
     {
      Print("AUTOBOT: live broker exposure adopted (no saved forecast).");
      Journal_Log("RECOVER", "broker exposure adopted",
                  "the trade is now followed by the hands - nothing was closed");
     }
  }

bool TradingEntryAllowed(int slot)
  {
   return((int)InpAutoTradingNotAllowedTF != slot + 1);
  }

bool TFAllowed()
  {
   return(_Period == PERIOD_M5 || _Period == PERIOD_M15 || _Period == PERIOD_M30);
  }

//--------------------------------------------------------------------
// the TREND section (Ch3.3 contract): 3 verdict rows + tide + flow
//--------------------------------------------------------------------
void ComposeTrend(string &rows[], color &cols[], int &n)
  {
   // never write past the panel array - a full panel drops the rest, it
   // never crashes the EA (5.8b: the row budget is a hard limit)
   if(n + 7 > P_MAXROWS) return;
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
// the FORECAST section (Ch5.5-FINAL, user contract): 3 contract rows
// (ENTRY > LOT > SL > TP + $ > duration) + 3 last-event rows, live
//--------------------------------------------------------------------
void ComposeForecast(string &rows[], color &cols[], int &n)
  {
   // never write past the panel array - a full panel drops the rest, it
   // never crashes the EA (5.8b: the row budget is a hard limit)
   if(n + 7 > P_MAXROWS) return;
   rows[n] = "F O R E C A S T"; cols[n] = CLR_HEAD; n++;
   for(int i=0; i<3; i++)
     {
      if(g_dec[i].f.live && g_dec[i].f.line != "")
        {
         g_dec[i].ComposeLine();          // v5.20: P/L is live, so is the row
         rows[n] = g_dec[i].tfName + "  " + g_dec[i].f.line;
         cols[n] = CLR_TEXT;              // the words carry the colour, not the row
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
   if(!InpSecondaryPanel)
     {
      Panel_Wipe2();
      return;
     }
   string r2[P_MAXROWS]; color c2[P_MAXROWS];
   int n2 = Hunt_SecondaryRows(g_hunt[0], g_hunt[1], g_hunt[2], r2, c2);
   // the PLAN details (Ch5.5 amendment 1): HOW it decided - no numbers
   rows2hdr(r2, c2, n2);
   if(n2 > P_MAXROWS) n2 = P_MAXROWS;
   Panel_Paint2(r2, c2, n2);
  }

//--------------------------------------------------------------------
// the face decision + row composition (Ch1.5 contract + Ch3.3 section)
//--------------------------------------------------------------------
void UpdateFace()
  {
   string rows[P_MAXROWS]; color cols[P_MAXROWS]; int n = 0;

   // the HEADER is always the brand - every state (user contract Ch1.5)
   rows[n] = "AUTOBOT v" + AB_VER; cols[n] = CLR_TITLE; n++;

   if(!TFAllowed())     // PERSISTENCE LAW: warn, but keep the whole face -
     {                  // the eyes/hunt/forecast run on their OWN clocks
      rows[n] = "OUT OF RANGE - return to M5 / M15 / M30 (state kept)";
      cols[n] = CLR_ATT; n++;
     }
   if(g_clkState == CS_CLOSED)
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
void rows2hdr(string &rows[], color &cols[], int &n)
  {
   if(n >= P_MAXROWS - 9) return;
   rows[n] = "P L A N  (how decided)"; cols[n] = CLR_HEAD; n++;
   for(int i=0; i<3; i++)
     {
      string tree = (g_dec[i].f.live ?
         ("tree: " + g_dec[i].f.branch + " " +
          (g_dec[i].f.dirn > 0 ? "buy" : "sell") +
          " - " + g_dec[i].f.treeTxt) :
         "tree: none live");
      rows[n] = g_dec[i].tfName + "  " + tree; cols[n] = CLR_NEUT; n++;
      rows[n] = Panel_Pad(P_HEADW) + "votes: " + (g_dec[i].f.voteTxt == "" ? "-" :
                 g_dec[i].f.voteTxt + " -> " +
                 (g_dec[i].f.grade == "" ? "" : g_dec[i].f.grade + " ") +
                 IntegerToString(g_dec[i].f.votes) + "/5");
      cols[n] = CLR_DIM; n++;
      rows[n] = Panel_Pad(P_HEADW) + "gates: " + (g_dec[i].f.gateTxt == "" ? "-" : g_dec[i].f.gateTxt);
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
   // never write past the panel array - a full panel drops the rest, it
   // never crashes the EA (5.8b: the row budget is a hard limit)
   if(n + 7 > P_MAXROWS) return;
   rows[n] = "A U T O T R A D I N G"; cols[n] = CLR_HEAD; n++;
   for(int i=0; i<3; i++)
     {
      if(g_hands[i].line != "")
        {
         rows[n] = g_hands[i].line;
         cols[n] = CLR_TEXT;              // v5.20: buy/sell + money carry the colour
         n++;
        }
      else
        {
         rows[n] = g_dec[i].tfName + "  -";   // blank stays (the forecast pattern)
         cols[n] = CLR_DIM;
         n++;
        }
     }
   for(int i=0; i<3; i++)
     {
      // v5.24: one prefix only - the event already names itself "trade: ..."
      string ev = g_hands[i].lastEvent;
      if(StringFind(ev, "trade: ") == 0) ev = StringSubstr(ev, 7);
      rows[n] = g_dec[i].tfName + "  trade: " + (ev == "" ? "none yet" : ev);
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
   if(InpVotesRequired < 1 || InpVotesRequired > 5)
     {
      Print("AUTOBOT: InpVotesRequired must be from 1 to 5.");
      return(INIT_PARAMETERS_INCORRECT);
     }

   // v5.21: a clean face on every attach. Objects left behind by an older
   // build would otherwise keep THEIR colours (the palette is not stored
   // inside them), so the panel could look like the old version forever.
   Panel_Wipe();

   //-----------------------------------------------------------------
   // 1) WIRE. Configure() now runs on EVERY init and carries NO memory:
   //    a full reload must rebuild the indicator handles and re-read the
   //    rules, so it always starts from a clean slate. What survives is
   //    not in RAM - it is in the state file (step 2).
   //-----------------------------------------------------------------
   g_eye[0].Configure(PERIOD_M5,  "M5",  0);
   g_eye[1].Configure(PERIOD_M15, "M15", 1);
   g_eye[2].Configure(PERIOD_M30, "M30", 2);
   g_eye[3].Configure(PERIOD_H4,  "H4",  3);   // step 6: the bigger flow
   g_hunt[0].Configure(PERIOD_M5,  "M5",  0);  // the watchman: working TFs only
   g_hunt[1].Configure(PERIOD_M15, "M15", 1);
   g_hunt[2].Configure(PERIOD_M30, "M30", 2);
   g_dec[0].Configure(PERIOD_M5,  "M5",  InpBypassRisk, InpVotesRequired,
                      InpTrailStop, InpTrailStepATR, InpTrailMinVotes);
   g_dec[1].Configure(PERIOD_M15, "M15", InpBypassRisk, InpVotesRequired,
                      InpTrailStop, InpTrailStepATR, InpTrailMinVotes);
   g_dec[2].Configure(PERIOD_M30, "M30", InpBypassRisk, InpVotesRequired,
                      InpTrailStop, InpTrailStepATR, InpTrailMinVotes);
   g_hands[0].Configure(0, "M5",  InpMagicBase,      InpAutoTrade);
   g_hands[1].Configure(1, "M15", InpMagicBase + 1,  InpAutoTrade);
   g_hands[2].Configure(2, "M30", InpMagicBase + 2,  InpAutoTrade);
   g_wired = true;                  // from here on this program owns the memory file

   //-----------------------------------------------------------------
   // 2) REMEMBER (5.8). One memory file, one owner: it is applied only
   //    when it belongs to this market and these rules (format, symbol,
   //    login, input fingerprint, age). Everything else is a clean
   //    start - and the bot says which one happened, and why.
   //-----------------------------------------------------------------
   string why = "";
   bool   resumed = MemoryLoad(why);
   if(!g_memRead)
     {
      Print("AUTOBOT v", AB_VER, " memory: deferred - ", why);
      Journal_Log("SYSTEM", "memory deferred", why);
     }
   else
     {
      string tag = (resumed ? "memory restored" :
                    (InpResetState ? "state reset by input" : "clean start"));
      Print("AUTOBOT v", AB_VER, " memory: ", tag, " - ", why);
      Journal_Log("SYSTEM", tag,
                  why + " (fingerprint " + State_Fingerprint() + ")");
     }

   // The entry filter only gates NEW entries: it is today's rule, never
   // restored, and it never disables the hands - they must keep managing
   // and closing whatever is already open.
   for(int i=0; i<3; i++) g_hands[i].entriesAllowed = TradingEntryAllowed(i);

   if(!Identity_Build(g_id))
      Print("AUTOBOT: identity facts incomplete (tick size/value zero) - continuing honestly");

   Clock_Update();
   if(!resumed)                             // a birth record, not a resume record
      Journal_Log("CLOCK", "initial state: " + Clock_StateText(g_clkState),
                  "the market clock is watching");
   JournalIdentityDaily();

   //-----------------------------------------------------------------
   // 3) TRUTH. A live position or a resting order with our magic that
   //    the memory does not know is ADOPTED as a recovered forecast -
   //    never left unmanaged and never swept away as an orphan. This
   //    also runs on every heartbeat, so exposure that appears after
   //    OnInit (server sync lag) is caught too.
   //-----------------------------------------------------------------
   ReconcileExposure();

   EventSetTimer(1);
   Print("AUTOBOT v", AB_VER, " started on ", _Symbol, " [", g_id.typeName,
         "] chart ", EnumToString(_Period),
         " - eyes M5/M15/M30 + H4 tide, hunt ", (InpSecondaryPanel ? "ON" : "OFF"),
         (resumed ? " (memory restored)." :
          (InpAutoTrade ? " (HANDS ON - real orders on live forecasts)." :
                          " (advisor only, no orders).")));
   UpdateFace();
   return(INIT_SUCCEEDED);                  // stay attached, say why, self-restore
  }

void OnDeinit(const int reason)
  {
   // 5.8: write the memory FIRST - this is the last moment the bot is
   // alive. Every door lands here (terminal close, remove from chart,
   // recompile, chart close, input change, account, template), so the
   // memory is current whichever way the bot is taken away.
   // A failed OnInit never wrote a valid memory - never overwrite the
   // good one with zeros. And a memory that was never READ this session
   // is never written either: zeros would replace a good snapshot.
   bool saved = (g_wired && State_SaveAll(true));
   string note = (saved ? "memory saved." :
                  (g_memRead ? "memory not saved (nothing new)." :
                               "memory not written - it was never read this session."));
   EventKillTimer();
   Panel_Wipe();
   Print("AUTOBOT v", AB_VER, " stopped (reason ", reason, ") - ", note);
   Journal_Log("SYSTEM", "stopped: reason " + IntegerToString(reason),
               saved ? "forecasts and tickets saved - they resume on the next attach"
                     : note + " the existing file was left untouched");
  }

void OnTimer()                         // 1-second heartbeat: clock + hands + face
  {
   JournalIdentityDaily();
   Clock_Update();
   if(!g_memRead)                      // the account became known after init
     {
      string why = "";
      bool resumed = MemoryLoad(why);
      if(g_memRead)
        {
         Print("AUTOBOT v", AB_VER, resumed ? " memory: restored on the first heartbeat - " :
                                              " memory: clean start on the first heartbeat - ", why);
         Journal_Log("SYSTEM", resumed ? "memory restored (late)" : "clean start (late)", why);
        }
      else
        {
         UpdateFace();                 // still blind: show what we know, act on nothing
         return;                       // no reconcile, no hands, no save
        }
     }
   ReconcileExposure();                // adopt exposure that appeared after init
   // v5.24: the plan ages on the heartbeat too. A forecast whose n/n bars are
   // used up is retired HERE when the chart made no tick, so the hands below
   // close its order in the same second - all three timeframes, same law.
   g_dec[0].Tick();
   g_dec[1].Tick();
   g_dec[2].Tick();
   g_hands[0].Update(g_dec[0], g_clkState);
   g_hands[1].Update(g_dec[1], g_clkState);
   g_hands[2].Update(g_dec[2], g_clkState);
   State_SaveAll(false);               // dirty-checked: writes only when memory changed
   UpdateFace();
  }

void OnTick()                          // candle cadence: eyes + hunt + decision
  {
   Clock_Update();
   // 5.8: the memory may still be unread (the account was unknown at init).
   // Try once here too, and if the world is still unknown, read the market
   // but NEVER let a decision or a pair of hands touch an unowned position.
   if(!g_memRead) { string mw = ""; MemoryLoad(mw); }
   for(int i=0; i<4; i++) g_eye[i].Update();
   // the hunt reads each working TF with the full verdict context
   // (self, other two working eyes) - evidence law: snapshots journaled
   g_hunt[0].Update(g_eye[0], g_eye[1], g_eye[2], g_eye[3], g_clkState);
   g_hunt[1].Update(g_eye[1], g_eye[0], g_eye[2], g_eye[3], g_clkState);
   g_hunt[2].Update(g_eye[2], g_eye[0], g_eye[1], g_eye[3], g_clkState);
   // 5.8: never let the hands meet an unowned position with no forecast -
   // adopt it first, so the retirement sweep can only ever close what the
   // bot actually declared.
   if(!g_memRead) { UpdateFace(); return; }   // blind: never sweep, never open
   ReconcileExposure();
   // v5.27: the tide is one fact, read once - every decision gets the same
   // H4 verdict, so no timeframe can invent its own idea of the big flow
   for(int i=0; i<3; i++) g_dec[i].SetTide(g_eye[3].v.dir, g_eye[3].v.intact);
   // Ch5: the decision turns fires into validated forecasts (advisor only)
   g_dec[0].Update(g_eye[0], g_hunt[0], g_clkState, g_hands[0].CanDeclare(),
                   g_hands[0].BrokerTracksEntry(), g_hands[0].HasConfirmedPosition(g_dec[0].f.dirn));
   g_dec[1].Update(g_eye[1], g_hunt[1], g_clkState, g_hands[1].CanDeclare(),
                   g_hands[1].BrokerTracksEntry(), g_hands[1].HasConfirmedPosition(g_dec[1].f.dirn));
   g_dec[2].Update(g_eye[2], g_hunt[2], g_clkState, g_hands[2].CanDeclare(),
                   g_hands[2].BrokerTracksEntry(), g_hands[2].HasConfirmedPosition(g_dec[2].f.dirn));
   // Ch5.7: the hands act ONLY on the live declared forecasts above
   g_hands[0].Update(g_dec[0], g_clkState);
   g_hands[1].Update(g_dec[1], g_clkState);
   g_hands[2].Update(g_dec[2], g_clkState);
   UpdateFace();
  }
