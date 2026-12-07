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
#property version     "5.19"   // keep in sync with AB_VER (Modules/AutoVer.mqh)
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

input bool InpSecondaryPanel = false;   // Show Secondary Panel
input bool InpBypassRisk     = false;   // Bypass Risk Enable:
input bool InpAutoTrade      = false;   // Auto Trading Enable:
input bool InpTrailFollow    = false;   // TrailStop Enable:
input bool InpHealthMonitor  = true;    // TP slide with forecast health:
input long InpMagicBase      = 865001;  // Base Magic No.
input double InpPanelScale   = 1.0;     // Panel Scale:

SIdentity   g_id;
string      g_pcIdDay = "";      // identity fingerprint day guard (PC date)
CPerception g_eye[4];            // 0=M5 1=M15 2=M30 3=H4 tide - F2 law: each on its own nature
CHunt       g_hunt[3];           // the watchman on the 3 working TFs (advisor only)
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
         //--- P-16 (the user's word): the contract row is TWO rows - the
         //    first ends at SL, the second carries TP to the rest (the
         //    standard panel covers both). The split is mechanical on our
         //    own fixed format; the colored word rides row 1, the colored
         //    money row 2 (the same P-4 law, two paints). Decision is
         //    byte-untouched - the display splits its fixed line.
         string disp = TfAlign(g_dec[i].tfName + " " + g_dec[i].f.line);
         int tp = StringFind(disp, " TP:");
         if(tp > 0)
           {
            SegMoneyRow(n, rows, cols, StringSubstr(disp, 0, tp), " P:", " D:", false);
            SegTailRow(n + 1, rows, cols, "    " + StringSubstr(disp, tp + 1), " P:", " D:", false);
            n += 2;
           }
         else
           {
            SegMoneyRow(n, rows, cols, disp, " P:", " D:", false);   // degenerate: one row
            n++;
           }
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
   Panel_ResetSegs();   // P-9: the segment store is per-frame AND per-panel -
                        // the main face's registered segments must never leak
                        // into this panel's paint (ghost contract text over
                        // the FIRED/PLAN rows whenever a forecast is live)
   string r2[P_MAXROWS]; color c2[P_MAXROWS];
   int n2 = Hunt_SecondaryRows(g_hunt[0], g_hunt[1], g_hunt[2], r2, c2);
   // the PLAN details (Ch5.5 amendment 1): HOW it decided - no numbers
   rows2hdr(r2, c2, n2);
   if(n2 > P_MAXROWS) n2 = P_MAXROWS;
   AlignRows(r2, n2);   // P-11: the TF column on the secondary too (the user's ruling)
   Panel_Paint2(r2, c2, n2);   // P-4 is enforced INSIDE the painter now (P-9)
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
   AlignRows(rows, n);   // P-11: the TF column - every label-led row aligned
   Panel_Paint(rows, cols, n);
   UpdateSecondary();
  }

//--------------------------------------------------------------------
// P-11 THE TF COLUMN (panelfix.md, the user's order): every TF-led row
// reads as a TABLE - the label column is 3 chars (the longest TF name)
// + 1 space, so the text after the label starts at the SAME position
// in every row of a section (M5 was one character left of M15/M30).
// DISPLAY JOIN ONLY - the row formats (P-2's 67 chars, the hands rows)
// are untouched; Decision/Hands/Hunt stay byte-exact. Guards: the
// pipe-formatted fact rows ("XAUUSDm | metals...") are never TF rows;
// already-aligned rows pass through unchanged (idempotent); the
// sub-rows (votes:/gates:) align their text under the tree text.
//--------------------------------------------------------------------
string TfAlign(string r)
  {
   if(StringFind(r, " | ") >= 0) return(r);         // the pipe-formatted facts
   if(StringLen(r) < 4) return(r);
   string h3 = StringSubstr(r, 0, 3);
   if(h3 == "   ")                                  // the sub-row indent: the text
      return(StringGetCharacter(r, 3) == ' '        // aligns under the tree text
             ? r : "    " + StringSubstr(r, 3));    // (index 4, the TF column rule)
   if(h3 == "M5 ")
      return(StringGetCharacter(r, 3) == ' ' ? r : "M5  " + StringSubstr(r, 3));
   if(h3 == "M15" || h3 == "M30")
     {
      if(StringGetCharacter(r, 3) != ' ') return(r);           // not a join
      int k = 4;                                               // collapse ANY run of
      while(k < StringLen(r) &&                                // spaces after the label
            StringGetCharacter(r, k) == ' ') k++;              // down to exactly one
      return(h3 + " " + StringSubstr(r, k));                   // (text lands at index 4)
     }
   return(r);
  }

void AlignRows(string &rows[], int n)
  {
   for(int i = 0; i < n; i++) rows[i] = TfAlign(rows[i]);
  }

//--------------------------------------------------------------------
// P-16 THE TAIL-ROW SEGMENTER: row 2 of the split contract rows (the
// user's word: row 1 ends at SL, row 2 carries TP to the rest). The
// money is colored by the same P-4 law, the rest stays dim. No
// [word] on this row - the direction rode row 1.
//--------------------------------------------------------------------
void SegTailRow(int n, string &r[], color &c[], string row, string moneyMark,
                string endMark, bool signByResult)
  {
   r[n] = row;                              // the full text (width/fallback)
   c[n] = CLR_DIM;                          // P-4: the row base is dim
   int m = StringFind(row, moneyMark);
   if(m < 0) return;                        // no money on this row -> plain dim
   color mc = CLR_UP;
   if(signByResult)
     {
      int dollar = StringFind(row, "$", m);
      mc = (dollar >= 0 && dollar + 1 < StringLen(row) &&
            StringGetCharacter(row, dollar + 1) == '-' ? CLR_DN : CLR_UP);
     }
   int z = StringLen(row);                  // the money runs to the end by default
   int em = StringFind(row, endMark, m + 1);
   if(em > m) z = em;                       // the end mark starts the dim tail
   int paren = StringFind(row, " (", m + 1);
   if(paren > m && paren < z) z = paren;    // the TP-distance pair stays dim (trade rows)
   Panel_Seg(n, StringSubstr(row, 0, m), CLR_DIM);
   Panel_Seg(n, StringSubstr(row, m, z - m), mc);
   if(z < StringLen(row)) Panel_Seg(n, StringSubstr(row, z), CLR_DIM);
  }

//--------------------------------------------------------------------
// P-16 amendment THE EVENT WRAP (the user's word: the autotrading
// events get TWO rows of space, like the contract rows above them).
// A wording longer than the row-1 budget wraps at the word boundary
// nearest its middle; a short one leaves row 2 blank - the space is
// still allocated (the layout stays stable). Display-only: Hands
// keeps byte-owning the wordings. Row 2 is indented under the TF
// column (the P-11 law); both rows are plain dim.
//--------------------------------------------------------------------
#define P_EVT1 50                                    // the event row-1 budget:
                                                     // the wrap never sits past it
void EventTwoRows(int n, string &r[], color &c[], string row)
  {
   int len = StringLen(row);
   int cut = -1;                          // -1: everything sits on row 1
   if(len > P_EVT1)
     {
      int mid = (len + 1) / 2;            // the word boundary nearest the middle
      int hi  = (mid < P_EVT1 ? mid : P_EVT1);       // never past the row-1 budget
      for(int p = hi; p > 0; p--)
         if(StringGetCharacter(row, p) == ' ') { cut = p; break; }
      if(cut < 0)                         // pathological: no space in the first
         for(int p = mid; p < len; p++)   // half - wrap at the first space after it
            if(StringGetCharacter(row, p) == ' ') { cut = p; break; }
     }
   if(cut < 0)
     {
      r[n] = row;       c[n] = CLR_DIM;      // row 1: the whole row
      r[n + 1] = "";    c[n + 1] = CLR_DIM;  // row 2: the space, blank
      return;
     }
   r[n] = StringSubstr(row, 0, cut);                c[n] = CLR_DIM;
   r[n + 1] = "    " + StringSubstr(row, cut + 1);  c[n + 1] = CLR_DIM;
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
      string tree = (g_dec[i].f.live ?
         ("tree: " + g_dec[i].f.branch + " " +
          (g_dec[i].f.dirn > 0 ? "buy" : "sell") +
          " - " + g_dec[i].f.treeTxt) :
         "tree: none live");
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
   rows[n] = "TrailStop: " + (InpTrailFollow ? "on" : "off") +   // P-12: the label word
             " | Auto Trading: " + (InpAutoTrade ? "on" : "off") +  // only - the SAME input
             " | Health Trail: " + (InpHealthMonitor ? "on" : "off"); // (InpTrailFollow), no function
   cols[n] = CLR_DIM; n++;
   for(int i=0; i<3; i++)
     {
      if(g_hands[i].line != "")
        {
         //--- P-16: the trade row is TWO rows like the forecast (the
         //    user's word: "autotrading same as forecast") - SL ends
         //    row 1; TP to the rest on row 2. Hands stays byte-untouched.
         string disp = TfAlign(g_hands[i].line);
         int tp = StringFind(disp, " TP:");
         if(tp > 0)
           {
            SegMoneyRow(n, rows, cols, StringSubstr(disp, 0, tp), " P/L:", " (", true);
            SegTailRow(n + 1, rows, cols, "    " + StringSubstr(disp, tp + 1), " P/L:", " (", true);
            n += 2;
           }
         else
           {
            SegMoneyRow(n, rows, cols, disp, " P/L:", " (", true);   // degenerate: one row
            n++;
           }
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
      //--- P-16 amendment (the user's word): every trade event allocates
      //    TWO rows of space, like the contract rows above it. A long
      //    wording wraps at the word boundary nearest its middle (never
      //    past the row-1 budget); a short one leaves row 2 blank - the
      //    space is allocated regardless (the layout stays stable). The
      //    wording itself stays Hands' property - display-only here.
      EventTwoRows(n, rows, cols,
                   g_dec[i].tfName + "  trade: " +
                   (g_hands[i].lastEvent == "" ? "none yet" : g_hands[i].lastEvent));
      n += 2;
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
         if(!g_dec[i].RestoreFromGV()) continue;
         ulong posT = 0, pendT = 0;
         for(int j=0; j<PositionsTotal(); j++)
           {
            ulong t = PositionGetTicket(j);
            if(t == 0) continue;
            if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
            if(PositionGetInteger(POSITION_MAGIC) != InpMagicBase + i) continue;
            posT = t;
           }
         for(int j=0; j<OrdersTotal(); j++)
           {
            ulong t = OrderGetTicket(j);
            if(t == 0) continue;
            if(OrderGetString(ORDER_SYMBOL) != _Symbol) continue;
            if(OrderGetInteger(ORDER_MAGIC) != InpMagicBase + i) continue;
            pendT = t;
           }
         if(posT > 0)
           {
            g_hands[i].RestoreAdoptPosition(posT, g_dec[i]);
            Journal_Log("SYSTEM", g_dec[i].tfName + " forecast restored with order",
                        "the persistence amendment: the order keeps its forecast");
           }
         else if(pendT > 0)
           {
            g_hands[i].RestoreAdoptPending(pendT, g_dec[i]);
            Journal_Log("SYSTEM", g_dec[i].tfName + " forecast restored with pending",
                        "the persistence amendment: the order keeps its forecast");
           }
         else if(g_dec[i].RestoreClosedOffline())
           {
            // the honest close is already journaled inside - the truth
            // is never lost; the forecast retired through the coupling door
           }
         else
           {
            bool stale = (g_dec[i].f.durBars > 0 &&
                          iBarShift(_Symbol, g_dec[i].tf, g_dec[i].f.born) >= g_dec[i].f.durBars);
            Journal_Log("SYSTEM", g_dec[i].tfName + (stale ?
                        " restored forecast is stale (age past its own n) - dismissed" :
                        " restored forecast had no order - dismissed"),
                        "the persistence amendment: no order, nothing to save (the user's law)");
            g_dec[i].ZeroF();     // live=false FIRST - a dismissed forecast opens nothing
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
                     " open ticket(s) at reset - the sweep will close them (no live forecast)",
                     "trades without forecasts cannot live - the coupling law");
     }
   else
     {
      Print("AUTOBOT v", AB_VER, " chart switch - state restored (forecast kept, hands keep their tickets).");
      Journal_Log("SYSTEM", "chart TF switch - state restored, forecast kept",
                  "the persistence law: the eye never leaves the chart");
     }

   if(!Identity_Build(g_id))
      Print("AUTOBOT: identity facts incomplete (tick size/value zero) - continuing honestly");

   Panel_SetScale(InpPanelScale);   // P-15: the user's scale override (the certain cure on
                                    // machines whose DPI numbers lie)
   Journal_Log("SYSTEM", Panel_Report(),
               "the panel self-report (P-15): dpi / scale / factor / raw / charw / widths - the screenshot self-proves its numbers");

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
   g_lastDeinit = reason;               // a chart switch comes back through OnInit
   g_lastSym    = _Symbol;              // a symbol switch must NOT restore (new market)
   EventKillTimer();
   Panel_Wipe();
   Print("AUTOBOT v", AB_VER, " stopped (reason ", reason, ").");
  }

void OnTimer()                         // 1-second heartbeat: clock + hands + face
  {
   JournalIdentityDaily();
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
   Clock_Update();
   for(int i=0; i<4; i++) g_eye[i].Update();
   // the hunt reads each working TF with the full verdict context
   // (self, other two working eyes) - evidence law: snapshots journaled
   g_hunt[0].Update(g_eye[0], g_eye[1], g_eye[2], g_eye[3], g_clkState);
   g_hunt[1].Update(g_eye[1], g_eye[0], g_eye[2], g_eye[3], g_clkState);
   g_hunt[2].Update(g_eye[2], g_eye[0], g_eye[1], g_eye[3], g_clkState);
   // Ch5: the decision turns fires into validated forecasts (advisor only)
   g_dec[0].Update(g_eye[0], g_hunt[0], g_clkState);
   g_dec[1].Update(g_eye[1], g_hunt[1], g_clkState);
   g_dec[2].Update(g_eye[2], g_hunt[2], g_clkState);
   // Ch5.7: the hands act ONLY on the live declared forecasts above
   g_hands[0].Update(g_dec[0], g_clkState);
   g_hands[1].Update(g_dec[1], g_clkState);
   g_hands[2].Update(g_dec[2], g_clkState);
   UpdateFace();
  }
