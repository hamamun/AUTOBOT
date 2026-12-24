//+------------------------------------------------------------------+
//| Modules/Decision.mqh - THE DECISION (Chapter 5)                  |
//| Turns a FIRED opportunity into a validated, contracted FORECAST  |
//| - or refuses it. THE FORECAST IS THE CORE OF THE PROJECT         |
//| (abb.md 5.5 law 7): the future hands chapter may place orders    |
//| ONLY on a live declared forecast. Nothing else. Advisor-only:    |
//| this module NEVER places orders itself.                          |
//|                                                                  |
//| THE SCENARIO TREE LAW (5.1, the user's model): three branches,   |
//| each falsifiable by construction - BASE (the trigger's story),   |
//| ALT (the improving pullback / pending re-kiss), DEATH (the       |
//| falsifier). A branch with no death condition may not exist.      |
//|                                                                  |
//| THE VALIDATION ARSENAL (5.2-EXPANDED, evidence-adopted):         |
//|   house: verdicts + tide (gates), tick volume (conviction),      |
//|          EMA anchor (confirm), jitter/chop (upstream veto),      |
//|          ATR pace (horizon + buffers)                            |
//|   adopted: ADX(14) strength vote, Kaufman ER(12) cleanliness     |
//|          vote, RSI(14) exhaustion vote (edges only), Chandelier  |
//|          trail 12/2.2 as the reactive-exit second anchor.        |
//| Every instrument VOTES or MEASURES; none decides. Structure      |
//| (the swing map) remains the boss: death lines, targets, room.    |
//|                                                                  |
//| CLOSED-BAR LAW: verdicts, declarations, deaths and exits read    |
//| CLOSED bars. Touch events (TP/SL reached) are price FACTS read   |
//| from the forming bar's extremes in real time - watched, not      |
//| judged (the user's amendment 5: the eye never leaves the chart). |
//|                                                                  |
//| Needs: Perception.mqh (map + verdicts), Hunt.mqh (the fires),    |
//| Journal.mqh (declared here, guarded) - orchestrator includes     |
//| all of these BEFORE this file.                                   |
//+------------------------------------------------------------------+
#ifndef DECISION_MQH
#define DECISION_MQH
#include "Journal.mqh"

#define DC_EXPIRY   10      // plan expiry bars (pending not triggered)
#define DC_SLBUF    0.30    // SL buffer x ATR (behind-calculation, no indicator)
#define DC_RISK     1.0     // risk % of equity per forecast
#define DC_MINROOM  1.0     // room-to-first-structure >= 1R, else refuse
#define DC_MINSTOP  0.35    // v5.26 B: usable stop floor x ATR (never inside the noise)
#define DC_MINSPRD  3.0     // v5.26 B: usable stop floor x live spread (the broker's width)
#define DC_MINDEATH 0.5     // v5.27: the falsifier must sit at least this many ATR from the entry
#define DC_REACH    5       // ATR reach: bars of measured pace for a no-structure target (5.3)
#define DC_CH_W     12      // chandelier lookback (evidence: 10-14 intraday)
#define DC_CH_K     2.2     // chandelier ATR multiple (evidence: 2.0-2.5)
#define DC_ER_W     12      // Kaufman efficiency ratio window
#define DC_ADX_LVL  25.0    // strength vote threshold
#define DC_ER_LVL   0.30    // cleanliness vote threshold

struct SForecast
  {
   bool     live;
   int      dirn;         // +1 buy / -1 sell
   string   branch;       // BASE / ALT
   string   grade;        // A / B / C
   int      votes;
   double   entry, sl, tp, lots, riskDist, oneRmoney, tpMoney;
   double   death;        // the story-death line (the falsifier)
   datetime born;
   datetime openT;        // v5.26 C: the broker's fill time (0 = not filled yet)
   int      durBars;
   bool     trigged;      // ALT: entry has been confirmed
   bool     quoteTriggered; // ALT confirmed hypothetically in advisor mode
   bool     recovered;    // 5.8: adopted from the broker - no story, no duration
   string   line;         // the MAIN FORECAST row
   string   lastEvent;    // the MAIN last-event row
   string   treeTxt;      // the tree in WORDS (amendment 1: no numbers on the PLAN)
   string   voteTxt, gateTxt;
   //--- v5.25 TRAIL: the stop that walks toward the target
   double   trailSl;      // the trailed stop (0 = not armed yet)
   int      trailVotes;   // the LIVE re-score at the last closed bar
   string   trailGrade;   // its grade (A/B/C)
   datetime trailBar;     // the last closed bar the trail judged
  };

class CDecision
  {
public:
   ENUM_TIMEFRAMES tf;
   string   tfName;
   int      hADX, hRSI, hBands, hCCI;
   bool     reversalHandlesCreated;
   double   rsiBuyLevel, rsiSellLevel;
   bool     bypassRisk;   // user override: declare at min lot even when it risks > 1% (the ONLY gate it unhooks)
   int      votesRequired; // minimum passing instrument votes (1..5)
   //--- v5.27 THE TIDE: the H4 verdict as the orchestrator reads it. One
   //    number, refreshed every tick; the decision never guesses the tide.
   int      tideDir;      // +1 up / -1 down / 0 unknown or flat
   bool     tideIntact;   // the H4 staircase is whole
   SForecast f;
   datetime lastFireUsed;    // consumed-fire guard
   datetime reversalBar;     // current bar when reversal was detected
   int lastTrend;            // last observed trend while forecast is live
   string lastRefusal;       // v5.18: the same refusal logs once (the zone
                             // cooldown used to be the only throttle on the
                             // REFUSED rows; with it gone, an identical
                             // refusal repeated every bar would spam the exam)
   double   adx, pdi, mdi, rsi, er;   // latest instrument readings
   //--- v5.25 TRAIL parameters (from the inputs; the law is the same for all TFs)
   bool     trailOn;         // the user's switch
   double   trailStepATR;    // step size as a multiple of ATR (0.35)
   int      trailMinVotes;   // the live score must reach this to advance the stop

   void Configure(ENUM_TIMEFRAMES a_tf, string a_name, bool a_bypass, int a_votesRequired,
                  bool a_trail, double a_trailStep, int a_trailMinVotes)
     {
      tf = a_tf; tfName = a_name; bypassRisk = a_bypass;
      votesRequired = a_votesRequired;
      trailOn = a_trail;
      // never let a typo disarm the rails: the step must be positive and the
      // vote floor must be a real 1..5 score
      trailStepATR  = (a_trailStep > 0 ? a_trailStep : 0.35);
      trailMinVotes = (a_trailMinVotes < 1 ? 1 : (a_trailMinVotes > 5 ? 5 : a_trailMinVotes));
      string marketType = Identity_Classify(_Symbol);
      bool selective = (marketType == "crypto" || marketType == "metals" || marketType == "energy");
      rsiBuyLevel = (selective ? 30.0 : 35.0);
      rsiSellLevel = (selective ? 70.0 : 65.0);
      Print("AUTOBOT ", tfName, " RSI profile ", marketType, " ", rsiBuyLevel, "/", rsiSellLevel);
      if(reversalHandlesCreated)
        {
         if(hBands != INVALID_HANDLE) IndicatorRelease(hBands);
         if(hCCI != INVALID_HANDLE) IndicatorRelease(hCCI);
        }
      hBands = iBands(_Symbol, tf, 20, 0, 2.0, PRICE_CLOSE);
      hCCI = iCCI(_Symbol, tf, 14, PRICE_TYPICAL);
      reversalHandlesCreated = true;
      ZeroF();
      lastFireUsed = 0; reversalBar = 0; lastTrend = 0; lastRefusal = "";
      tideDir = 0; tideIntact = false;          // v5.27: set by the orchestrator every tick
      hADX = iADX(_Symbol, tf, 14);
      hRSI = iRSI(_Symbol, tf, 14, PRICE_CLOSE);
     }

   void SetTide(int dir, bool intact)
     {
      tideDir    = (dir > 0 ? 1 : (dir < 0 ? -1 : 0));
      tideIntact = intact;
     }

   void ZeroF()
     {
      f.live = false; f.dirn = 0; f.branch = ""; f.grade = ""; f.votes = 0;
      f.entry = 0; f.sl = 0; f.tp = 0; f.lots = 0; f.riskDist = 0;
      f.oneRmoney = 0; f.tpMoney = 0; f.death = 0; f.born = 0; f.durBars = 0;
      f.openT = 0;
      f.trigged = false; f.quoteTriggered = false; f.recovered = false;
      f.line = ""; f.lastEvent = ""; f.treeTxt = "";
      f.voteTxt = ""; f.gateTxt = "";
      f.trailSl = 0; f.trailVotes = 0; f.trailGrade = ""; f.trailBar = 0;
     }

   //----------------------------------------------------------------
   // 5.8 PERSISTENCE: adopt a live broker trade the memory never saw.
   // Broker truth, not a forecast: the contract is what the position
   // already carries (entry/lots/broker SL/TP), the story is unknown
   // (no duration, no invented branch), and the broker stops guard it.
   // The hands follow it exactly like any live forecast.
   //----------------------------------------------------------------
   void AdoptRecovered(int dirn, double entry, double sl, double tp, double lots,
                       datetime born, bool pending, string what)
     {
      ZeroF();
      f.live      = true;
      f.recovered = true;
      f.dirn      = (dirn < 0 ? -1 : 1);
      f.branch    = (pending ? "ALT" : "BASE");
      f.entry     = entry;
      f.sl        = sl;
      f.tp        = tp;
      f.lots      = lots;
      f.born      = born;
      f.trigged   = !pending;
      f.durBars   = 0;                       // duration unknown - never invent one
      f.riskDist  = (sl > 0 ? MathAbs(entry - sl) : 0);
      // the falsifier is the broker stop; when there is none, a sentinel
      // that price can never cross (0 for a buy, a huge number for a sell)
      f.death     = (sl > 0 ? sl : (f.dirn > 0 ? 0.0 : 1e15));
      double tSize = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
      double tVal  = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
      f.oneRmoney = ((tSize > 0 && tVal > 0 && f.riskDist > 0) ?
                     f.riskDist / tSize * tVal * lots : 0.0);
      f.tpMoney   = ((tSize > 0 && tVal > 0 && tp > 0) ?
                     MathAbs(tp - entry) / tSize * tVal * lots : 0.0);
      f.treeTxt   = "recovered from the broker - no story, broker stops guard it";
      f.voteTxt   = "";
      f.gateTxt   = "recovered: " + what;
      ComposeLine();
      f.lastEvent = "RECOVERED " + what + " - no saved forecast";
      Journal_Log("RECOVER", tfName + " " + what + " declared live from broker truth",
                  "no saved forecast existed - the trade is managed, never abandoned");
     }

   //----------------------------------------------------------------
   // instrument readings (closed bars)
   //----------------------------------------------------------------
   void ReadInstruments(CPerception &eye)
     {
      double b0[], b1[], b2[];
      ArraySetAsSeries(b0, true); ArraySetAsSeries(b1, true); ArraySetAsSeries(b2, true);
      adx = 0; pdi = 0; mdi = 0; rsi = 50; er = 0;
      if(CopyBuffer(hADX, 0, 0, 3, b0) >= 3) adx = b0[1];
      if(CopyBuffer(hADX, 1, 0, 3, b1) >= 3) pdi = b1[1];
      if(CopyBuffer(hADX, 2, 0, 3, b2) >= 3) mdi = b2[1];
      double rb[];
      ArraySetAsSeries(rb, true);
      if(CopyBuffer(hRSI, 0, 0, 3, rb) >= 3) rsi = rb[1];
      double net = MathAbs(eye.r[1].close - eye.r[DC_ER_W+1].close);
      double path = 0;
      for(int i=1; i<=DC_ER_W; i++)
         path += MathAbs(eye.r[i].close - eye.r[i+1].close);
      er = (path > 0 ? net/path : 0);
     }

   //----------------------------------------------------------------
   // the chandelier line (reactive-exit second anchor)
   //----------------------------------------------------------------
   double Chandelier(CPerception &eye, int dirn)
     {
      // the trail stands on the 12 bars BEFORE the judging close (bars
      // 2..13) - seeding with bar 1 itself would make "close beyond the
      // trail" impossible (the bar's extreme contains its own close)
      double ext = (dirn > 0 ? eye.r[2].low : eye.r[2].high);
      for(int i=3; i<=DC_CH_W+1 && i<eye.n-1; i++)
        {
         if(dirn > 0 && eye.r[i].low  < ext) ext = eye.r[i].low;
         if(dirn < 0 && eye.r[i].high > ext) ext = eye.r[i].high;
        }
      double atr = (eye.atr[1] > 0 ? eye.atr[1] : _Point);
      return(dirn > 0 ? ext - DC_CH_K*atr : ext + DC_CH_K*atr);
     }

   // A fully closed-bar, additive range reversal. The score is a rule,
   // not a probability. All three core conditions are mandatory.
   bool SidewaysReversal(CPerception &eye, int &score, string &details)
     {
      score = 0; details = "";
      if(!f.live || !eye.v.ready || eye.v.dir != 0 || eye.n < 3 ||
         eye.r[1].time <= f.born || (f.dirn != 1 && f.dirn != -1) ||
         hADX == INVALID_HANDLE || hBands == INVALID_HANDLE || hCCI == INVALID_HANDLE)
         return(false);
      double av[1], cci[2], upper[2], lower[2];
      // CopyBuffer stores the oldest copied value first, regardless of series flags.
      if(CopyBuffer(hADX, 0, 1, 1, av) != 1 ||
         CopyBuffer(hCCI, 0, 1, 2, cci) != 2 ||
         CopyBuffer(hBands, 1, 1, 2, upper) != 2 ||
         CopyBuffer(hBands, 2, 1, 2, lower) != 2) return(false);
      if(!MathIsValidNumber(av[0]) || av[0] == EMPTY_VALUE || av[0] < 0 ||
         !MathIsValidNumber(cci[0]) || !MathIsValidNumber(cci[1]) ||
         !MathIsValidNumber(upper[0]) || !MathIsValidNumber(upper[1]) ||
         !MathIsValidNumber(lower[0]) || !MathIsValidNumber(lower[1]) ||
         cci[0] == EMPTY_VALUE || cci[1] == EMPTY_VALUE ||
         upper[0] == EMPTY_VALUE || upper[1] == EMPTY_VALUE ||
         lower[0] == EMPTY_VALUE || lower[1] == EMPTY_VALUE) return(false);
      double ceiling = (tf == PERIOD_M5 ? 20.0 : (tf == PERIOD_M15 ? 22.0 : 25.0));
      if(av[0] >= ceiling) return(false);
      bool touched = (f.dirn > 0 ? (eye.r[1].high >= upper[1] || eye.r[2].high >= upper[0]) :
                                   (eye.r[1].low <= lower[1] || eye.r[2].low <= lower[0]));
      bool inside = (f.dirn > 0 ? eye.r[1].close < upper[1] : eye.r[1].close > lower[1]);
      bool crossed = (f.dirn > 0 ? (cci[0] >= 100 && cci[1] < 100) :
                                   (cci[0] <= -100 && cci[1] > -100));
      if(!touched || !inside || !crossed) return(false);
      bool candle = (f.dirn > 0 ? eye.r[1].close < eye.r[1].open :
                                  eye.r[1].close > eye.r[1].open);
      score = (av[0] < 20 ? 20 : 10) + 25 + 35 + (candle ? 20 : 0);
      details = "ADX=" + DoubleToString(av[0], 2) + " CCI=" +
                DoubleToString(cci[0], 2) + "->" + DoubleToString(cci[1], 2) +
                " bands=" + DoubleToString(lower[1], _Digits) + "/" +
                DoubleToString(upper[1], _Digits) + " candle=" + (candle ? "yes" : "no") +
                " score=" + IntegerToString(score);
      return(score >= 80);
     }

   //----------------------------------------------------------------
   // THE UPDATE - per tick; declarations and lifecycle on closed bars
   //----------------------------------------------------------------
   void Update(CPerception &eye, CHunt &hunt, EClockState clk, bool canDeclare,
               bool brokerTracksEntry, bool brokerFilled)
     {
      if(!eye.v.ready) { if(f.live) RunLive(eye, brokerTracksEntry, brokerFilled); return; }
      if(clk == CS_CLOSED) return;

      ReadInstruments(eye);

      datetime fireBar = eye.r[1].time;
      datetime currentBar = iTime(_Symbol, tf, 0);
      double c1 = eye.r[1].close;          // v5.27: the closed bar, for the structure test
      // A qualified opposite forecast necessarily starts with an opposite
      // opportunity; the opportunity itself is sufficient to retire.
      if(f.live)
        {
         // 5.8: a RECOVERED trade (adopted from the broker, no saved forecast)
         // has no story, so there is nothing to reverse: it is never retired by
         // an opposite opportunity or a trend flip invented at the instant of
         // adoption. Only broker truth (SL/TP/manual) or the user ends it.
         bool oppositeFire = (!f.recovered && hunt.fireNow && hunt.fireT == fireBar &&
                              (hunt.fireBull ? 1 : -1) == -f.dirn);
         bool trendFlip = (!f.recovered && eye.v.dir != 0 && eye.v.dir == -f.dirn &&
                           eye.v.dir != lastTrend);
         lastTrend = eye.v.dir;
         // Keep existing stop/target/exit precedence, but still block this
         // candle when a reversal happens at the same time as another exit.
         RunLive(eye, brokerTracksEntry, brokerFilled);
         // v5.26 C: the open-bar law covers the reversals as well - the candle
         // that filled the trade is not allowed to retire it either way.
         bool openBar = (f.openT > 0 && iBarShift(_Symbol, tf, f.openT) == 0);

         //--- v5.27 THE REVERSAL LAW - a candle pattern is not a reversal.
         //    The log: 52 reversal cuts in 48 hours, and 32 of them closed a
         //    trade whose own H4 tide was still with it. A pattern on one
         //    timeframe was overruling the structure and the tide the bot had
         //    already printed. A real reversal is now a FACT, one of:
         //      (a) the trade's own falsifier closed-through (the DEATH line,
         //          judged in RunLive), or
         //      (b) the trade's structure broke AND the tide or the trade's
         //          own trend has turned against it.
         //    The opposite fire is still CONSUMED (lastFireUsed) so the same
         //    candle can never be re-declared, and the bar is still blocked -
         //    but it can no longer close a position on its own.
         if(oppositeFire) lastFireUsed = fireBar;
         bool structBroke = ((f.dirn > 0 && eye.nLo >= 1 && c1 < eye.swLoP[0]) ||
                             (f.dirn < 0 && eye.nHi >= 1 && c1 > eye.swHiP[0]));
         bool tideAgainst = (tideDir != 0 && tideDir == -f.dirn);
         // the same protection the structure door obeys: a winner whose stop
         // is already at breakeven+spread is not judged by a swing line
         bool protectedWin = WinnerProtected(c1);
         bool realReversal = (!f.recovered && !openBar && !protectedWin &&
                              structBroke && (tideAgainst || trendFlip));
         if(realReversal)
           {
            reversalBar = currentBar;
            string why = "REVERSED: structure broke with the trend flipped";
            if(tideAgainst)
              {
               why = "REVERSED: structure broke with the H4 tide against it";
               if(!tideIntact) why += " (tide broken)";
              }
            if(f.live) Terminate(why);
            f.line = "";
            return;
           }
         if(!f.live) return;
         int rangeScore = 0; string rangeDetails = "";
         if(!f.recovered && !openBar && SidewaysReversal(eye, rangeScore, rangeDetails))
           {
            // v5.27: a range score is a PATTERN too - it is journaled for the
            // exam, but it may not close a trade unless the structure broke.
            Journal_Log("REVERSAL", tfName + " sideways score " +
                        IntegerToString(rangeScore) + " (not a closer on its own)",
                        rangeDetails);
            if(structBroke)
              {
               Terminate("REVERSED: sideways score " + IntegerToString(rangeScore) +
                         " with the structure broken");
               f.line = "";
               return;
              }
           }
        }

      // Signals observed while cleanup is blocked must not be opened later
      // in the same bar after their original decision time has passed.
      if(!f.live && !canDeclare && hunt.fireNow && hunt.fireT == fireBar)
         lastFireUsed = fireBar;

      // Never declare on the bar where a reversal was detected or until
      // the previous broker exposure has been reconciled.
      if(!f.live && canDeclare && currentBar != 0 && currentBar != reversalBar &&
         hunt.fireNow && hunt.fireT == fireBar && lastFireUsed != fireBar)
        {
         lastFireUsed = fireBar;
         if(TryDeclare(eye, hunt))
           {
            lastTrend = eye.v.dir;
            lastRefusal = "";              // a real forecast: the next refusal is news
            Journal_Log("FORECAST", tfName + " declared: " + Panel_Clean(f.line) + " [" +
                        f.branch + "/" + f.grade + " " + IntegerToString(f.votes) +
                        "/5]", f.voteTxt + " | " + f.gateTxt);
           }
         else if(f.lastEvent != "")
           {
            // v5.18: with no zone cooldown a zone may fire every bar, so an
            // identical refusal would repeat every bar. One row per episode
            // per distinct reason: the hunt's episode key + the reason.
            string sig = hunt.lastKey + "|" + f.lastEvent;
            if(sig != lastRefusal)
              {
               lastRefusal = sig;
               Journal_Log("REFUSED", tfName + ": " + f.lastEvent, "the gate refused its own fire");
              }
           }
         return;
        }

     }

   //----------------------------------------------------------------
   // v5.27 THE REACHABLE TARGET - the nearest swing, not the first one
   //   The 48-hour log: the planned target had a median of 3.12R and was
   //   reached 2 times in 167 declarations, while the bot's own structure
   //   exits happened at +0.09R. One reason is plain arithmetic and it is
   //   fixed here: the swing arrays are stored NEWEST first, so "the first
   //   swing beyond the entry" could be a distant, older line while a
   //   nearer obstacle stood between price and it. A target price has to
   //   break through to reach is not a target, it is a hope.
   //   The law: the target is the NEAREST confirmed swing beyond the
   //   entry. If none is beyond the entry the caller falls back to the
   //   measured-pace reach (5.3), and the room gate still demands 1R of
   //   distance in both cases - a cramped setup is never laundered into a
   //   reach trade. Returns 0 when there is no such swing.
   //----------------------------------------------------------------
   double TargetSwing(CPerception &eye, int dirn, double entry)
     {
      double best = 0;
      if(dirn > 0)
        {
         for(int i=0; i<eye.nHi; i++)
            if(eye.swHiP[i] > entry && (best == 0 || eye.swHiP[i] < best))
               best = eye.swHiP[i];
        }
      else if(dirn < 0)
        {
         for(int i=0; i<eye.nLo; i++)
            if(eye.swLoP[i] < entry && (best == 0 || eye.swLoP[i] > best))
               best = eye.swLoP[i];
        }
      return(best);
     }

   //----------------------------------------------------------------
   // THE CONTRACT - gates first, then the tree, then the numbers
   //----------------------------------------------------------------
   bool TryDeclare(CPerception &eye, CHunt &hunt)
     {
      f.lastEvent = ""; f.voteTxt = ""; f.gateTxt = ""; f.votes = 0; f.grade = "";
      double atr = (eye.atr[1] > 0 ? eye.atr[1] : _Point);
      double c1 = eye.r[1].close;
      bool bull = hunt.fireBull;
      int dirn = (bull ? 1 : -1);

      //--- votes (5 instruments, each for/against the fire's story)
      bool vVol   = (eye.volAvg > 0 && (double)eye.r[1].tick_volume >= 1.2*eye.volAvg);
      bool vADX   = (adx > DC_ADX_LVL && (bull ? pdi > mdi : mdi > pdi));
      bool vER    = (er >= DC_ER_LVL);
      bool vEMA   = (eye.v.dir == dirn);
      bool vRSI   = (bull ? rsi <= rsiBuyLevel : rsi >= rsiSellLevel);   // exhaustion at edges
      int votes = (vVol?1:0) + (vADX?1:0) + (vER?1:0) + (vEMA?1:0) + (vRSI?1:0);
      f.voteTxt = "vol " + (vVol?"PASS":"FAIL") + " adx " + (vADX?"PASS":"FAIL") +
                  " er " + (vER?"PASS":"FAIL") + " ema " + (vEMA?"PASS":"FAIL") +
                  " rsi " + (vRSI?"PASS":"FAIL");
      f.votes = votes;                        // the attempt's true count, even refused
      if(votes >= votesRequired)              // grade scale reflects the total evidence
         f.grade = (votes >= 4 ? "A" : (votes == 3 ? "B" : "C"));
      if(votes < votesRequired)
        {
         f.lastEvent = "refused: instruments against (" + IntegerToString(votes) + "/5)";
         return(false);
        }

      //--- the tree: branch selection (RSI exhaustion + rejection trigger -> ALT)
      bool rejection = (StringFind(hunt.fireTrig, "hammer") >= 0 ||
                        StringFind(hunt.fireTrig, "star") >= 0 ||
                        StringFind(hunt.fireTrig, "tweezer") >= 0);
      f.branch = ((rejection || StringFind(hunt.fireTrig, "engulfing") >= 0) && vRSI ? "ALT" : "BASE");

      //--- DEATH: the story falsifier (structure the boss)
      double death = (dirn > 0 ? MathMin(eye.r[1].low, eye.swLoP[0])
                               : MathMax(eye.r[1].high, eye.swHiP[0]));
      f.treeTxt = (dirn > 0 ?
         "death: below the " + (eye.swLoP[0] < eye.r[1].low ? "swing low" : "bar low") :
         "death: above the " + (eye.swHiP[0] > eye.r[1].high ? "swing high" : "bar high"));
      if(f.branch == "ALT") f.treeTxt += " | waits for the re-kiss";

      //--- the house chop veto (5.2: chop kills every MOMENTUM branch;
      //    an ALT pullback is left to the ER/RSI votes)
      if(f.branch == "BASE" && eye.v.jitter >= 5)
        {
         f.lastEvent = "refused: chop veto (" + IntegerToString(eye.v.jitter) +
                       "/10 indecision bars) kills momentum";
         return(false);
        }

      //--- ENTRY: working branch on close, ALT at the pending re-kiss
      double entry = (f.branch == "ALT" ? hunt.fireLvl : c1);

      //--- v5.27 THE FALSIFIER'S ROOM: the death line is the thing that ends
      //    the story, and it is much closer than the stop (0.30 ATR beyond
      //    it). When the line sits inside the noise the trade is judged
      //    before it can work - so it needs at least DC_MINDEATH x ATR of
      //    room from the entry, or there is no trade to declare.
      double deathRoom = MathAbs(entry - death);
      if(deathRoom < DC_MINDEATH*atr)
        {
         f.lastEvent = "refused: the falsifier sits inside the noise (" +
                       DoubleToString(deathRoom/atr, 2) + " ATR < " +
                       DoubleToString(DC_MINDEATH, 2) + ")";
         return(false);
        }

      //--- SL: the behind-calculation (death + buffer, no indicator)
      double sl = death - dirn*DC_SLBUF*atr;

      //--- v5.26 B - THE USABLE STOP LAW.
      //    The death line can sit AT the entry (a tight pattern, or the
      //    swing that made the signal), and then the 0.30-ATR buffer alone
      //    leaves a stop about one spread wide. The log proves the cost:
      //    USOIL stops of 5 and 25 points on an $81 price were walked
      //    through for -3.0R and -2.6R, and the same class of stop was
      //    rejected outright [Invalid stops]. A stop that lives inside the
      //    spread is not protection, it is a donation.
      //    The floor is the BIGGER of 0.35 ATR and 3x the live spread, and
      //    never inside the broker's own minimum distance. A stop already
      //    wider than the floor is left exactly as the structure put it.
      double spreadPx  = (double)SymbolInfoInteger(_Symbol, SYMBOL_SPREAD) * _Point;
      double brokerMin = (double)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL) * _Point;
      double floorPx   = MathMax(DC_MINSTOP*atr, DC_MINSPRD*spreadPx);
      floorPx          = MathMax(floorPx, brokerMin + _Point);
      bool stopWide = false;
      if(MathAbs(entry - sl) < floorPx)
        {
         sl = entry - dirn*floorPx;          // widen only outward - never toward price
         stopWide = true;
        }
      double risk = MathAbs(entry - sl);
      if(risk <= 0) { f.lastEvent = "refused: zero risk distance"; return(false); }

      //--- TP: the NEAREST favorable STRUCTURE (v5.27, TargetSwing); when
      //    price has left all confirmed structure behind, the target is
      //    the ATR REACH - the measured pace turned into a reachable,
      //    falsifiable distance (5.3). Structure stays the boss: a found
      //    swing wins, and nothing price must break through sits between
      //    the entry and the target by construction. The room gate is
      //    armed in BOTH cases - no laundering a cramped setup into a
      //    reach trade.
      bool tpReach = false;
      double tp = TargetSwing(eye, dirn, entry);
      if(tp <= 0)
        {
         tp = entry + dirn*DC_REACH*atr;      // the measured pace: 5 bars
         tpReach = true;
        }
      if(MathAbs(entry - tp) < DC_MINROOM*risk)
        {
         f.lastEvent = "refused: no room to breathe (" +
                       DoubleToString(MathAbs(entry-tp)/risk, 1) + "R < 1R)";
         return(false);
        }
      //--- LOT: fixed-fractional + MIN-LOT GATE (the BTC lesson)
      double tSize = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
      double tVal  = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
      double vMin  = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
      double vMax  = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
      double vStep = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
      // vStep/vMin too: a zero step would divide the lot by zero (inf, then a
      // clamped nonsense size) - an invalid symbol spec is not a tradeable one
      if(tSize <= 0 || tVal <= 0 || vStep <= 0 || vMin <= 0)
        { f.lastEvent = "refused: tick facts unavailable"; return(false); }
      double lossPerLot = risk / tSize * tVal;
      double riskMoney = AccountInfoDouble(ACCOUNT_EQUITY) * DC_RISK / 100.0;
      double lots = MathFloor(riskMoney / lossPerLot / vStep) * vStep;
      bool minForced = false;
      bool riskBy = false;    // the user's override fired
      double byPct = 0;       // what the min lot really risks, in % of equity
      if(lots < vMin)
        {
         if(vMin * lossPerLot > riskMoney && !bypassRisk)
           {
            f.lastEvent = "refused: min lot " + DoubleToString(vMin, 2) +
                          " forces risk above " + DoubleToString(DC_RISK, 1) + "%";
            return(false);
           }
         if(vMin * lossPerLot > riskMoney)   // bypass ON: declare anyway - marked loud
           {
            riskBy = true;
            byPct = vMin * lossPerLot / AccountInfoDouble(ACCOUNT_EQUITY) * 100.0;
           }
         lots = vMin; minForced = true;
        }
      if(lots > vMax) lots = vMax;
      double oneRm = lossPerLot * lots;
      double tpM = (tp > 0 ? MathAbs(tp - entry)/tSize*tVal*lots : 0);

      //--- DURATION: the horizon arithmetic (pace measured, buffer doubled)
      int dur = 2*(int)MathCeil(MathAbs(tp-entry)/atr);   // reach = exactly 2x5; structure = measured
      if(dur < 3) dur = 3;

      //--- declare (votes + grade were stored when the jury voted)
      f.live = true; f.dirn = dirn;
      f.openT = 0;                        // v5.26 C: a fresh plan has no fill yet
      f.trigged = (f.branch == "BASE");   // BASE is live at the close; ALT waits
      f.quoteTriggered = false;
      f.entry = entry; f.sl = sl; f.tp = tp; f.lots = lots;
      f.riskDist = risk; f.oneRmoney = oneRm; f.tpMoney = tpM;
      f.death = death; f.born = hunt.fireT; f.durBars = dur;
      f.gateTxt = "room " + DoubleToString(MathAbs(entry-tp)/risk, 1) + "R" +
                  (tpReach ? " | target: ATR reach" : "") +
                  (stopWide ? " | stop: usable floor" : "") +
                  " | lot: " + (riskBy ? "BYPASSED min " + DoubleToString(lots, 2) +
                                 " = " + DoubleToString(byPct, 1) + "% eq (user)" :
                                 (minForced ? "broker minimum (1% holds)" : "1% risk ok"));
      int svLeft = Clock_SecondsLeft();                  // 5.3(b): the horizon
      if(svLeft > 0 && dur*PeriodSeconds(tf) > svLeft)   // vs the session, words only
         f.gateTxt += " | horizon past today's close";
      ComposeLine();
      f.lastEvent = "declared " + f.grade + " " + IntegerToString(f.votes) + "/5 - " +
                    (riskBy ? "BYPASSED " + DoubleToString(byPct, 1) + "% eq" : f.gateTxt);
      return(true);
     }

   //----------------------------------------------------------------
   // THE LIVE EYE - withdrawal, touches, exits, expiry, running state
   //----------------------------------------------------------------
   //----------------------------------------------------------------
   // THE DURATION LAW (v5.24) - one implementation, two clocks.
   // A plan is measured in CLOSED candles of its own timeframe. The tick
   // path (RunLive) and the 1-second heartbeat (Tick) both call this, so a
   // quiet chart, a closed market or a sparse tick flow can never leave a
   // forecast running past its own plan - the row and the law can never
   // disagree. All three timeframes use it: it reads only this instance's
   // own tf, born and durBars.
   //----------------------------------------------------------------
   bool ExpireByDuration()
     {
      if(!f.live || f.recovered || f.durBars <= 0) return(false);
      // v5.26 C - the open-bar law lives HERE, not at the call sites: the
      // Tick() heartbeat calls this every second and would otherwise retire
      // a trade on the very candle that filled it. One law, one owner.
      if(f.openT > 0 && iBarShift(_Symbol, tf, f.openT) == 0) return(false);
      int age = iBarShift(_Symbol, tf, f.born);
      int completed = (age > 0 ? age - 1 : 0);
      //--- v5.27 THE HONEST CLOCK: a trade that is working is not retired by
      //    the calendar. The plan's duration is counted from the target, and
      //    the log shows that clock firing 4 times in 167 declarations - it
      //    was never the thing that ended a trade. "Working" is measured by
      //    the same stored fact the winner's law uses - the trail has armed
      //    (profit >= one full step) - so this function still reads NO market
      //    data of its own, exactly as the row-composition law requires.
      int budget = (TrailArmed() ? f.durBars*2 : f.durBars);
      if(age <= 0 || completed < budget) return(false);
      // the budget actually used is printed, so an extended clock never
      // reads as a contradiction ("30/15")
      Terminate("EXPIRED duration (" + IntegerToString(completed) + "/" +
                IntegerToString(budget) + " completed bars)");
      f.line = "";
      return(true);
     }

   //--- the heartbeat: age the plan and retire it, nothing else. The hands
   //    run right after this and close the trade the same second.
   void Tick()
     {
      ExpireByDuration();
     }

   //================================================================
   // v5.25 THE TRAIL - the stop walks toward the target, one step per
   // closed bar, and only while the bot still believes its own story.
   // The law (the user's design, verbatim):
   //   * asleep until the trade is in profit;
   //   * at breakeven + 0.35 ATR of profit the stop goes to breakeven
   //     + spread (a buy: entry + spread, a sell: entry - spread), so
   //     the trade cannot turn into a loss after costs;
   //   * at each bar close: if the score is still strong AND the profit
   //     is another step ahead, the stop moves up one step (0.35 ATR);
   //   * it never moves backward and always keeps one step of air
   //     between the stop and the last closed price.
   //================================================================

   // The SAME five votes the declaration used, read live - this is the
   // per-bar refresh of the score (before v5.25 the score was a photograph
   // of the declaration moment: only TryDeclare ever wrote it).
   int RescoreLive(CPerception &eye)
     {
      bool bull = (f.dirn > 0);
      bool vVol = (eye.volAvg > 0 && (double)eye.r[1].tick_volume >= 1.2*eye.volAvg);
      bool vADX = (adx > DC_ADX_LVL && (bull ? pdi > mdi : mdi > pdi));
      bool vER  = (er >= DC_ER_LVL);
      bool vEMA = (eye.v.dir == f.dirn);
      bool vRSI = (bull ? rsi <= rsiBuyLevel : rsi >= rsiSellLevel);
      return((vVol?1:0) + (vADX?1:0) + (vER?1:0) + (vEMA?1:0) + (vRSI?1:0));
     }

   // Is the story still standing? The same two lines the exit law uses -
   // no invented score, just the price facts the bot already trusts.
   bool LinesIntact(CPerception &eye)
     {
      if(f.dirn == 0) return(false);
      double c1 = eye.r[1].close;
      double ch = Chandelier(eye, f.dirn);
      bool chOut = (f.dirn < 0 ? c1 > ch : c1 < ch);
      bool stOut = (f.dirn < 0 ? (eye.nHi >= 1 && c1 > eye.swHiP[0])
                               : (eye.nLo >= 1 && c1 < eye.swLoP[0]));
      return(!(chOut || stOut));
     }

   // The stop the hands must keep at the broker: the trail when it is
   // tighter than the plan, the plan stop otherwise.
   bool TrailArmed()
     {
      return(f.trailSl > 0 &&
             ((f.dirn > 0 && f.trailSl > f.sl) || (f.dirn < 0 && (f.sl <= 0 || f.trailSl < f.sl))));
     }
   double SLForBroker()
     {
      return(TrailArmed() ? f.trailSl : f.sl);
     }
   //--- v5.27 THE WINNER'S LAW, one definition for both judgement doors.
   //    A trade is PROTECTED once the trail is armed (the stop is at
   //    breakeven + spread, so it cannot become a loss) AND the price is still
   //    on the winning side of the entry. While it is protected, the structure
   //    and reversal doors may not close it - they were taking +0.09R on
   //    average while the stops took a full 1R. The falsifier (DEATH), the
   //    broker stop, the target and the clock still work.
   bool WinnerProtected(double c1)
     {
      return(TrailArmed() && (c1 - f.entry)*f.dirn > 0);
     }

   // One judgement per CLOSED bar of this timeframe's own clock.
   void Trail(CPerception &eye)
     {
      // turning the switch off FREEZES the stop where it stands - it never
      // walks it back down (lowering a stop raises risk; the user's switch
      // stops the climb, it does not undo the protection already earned)
      if(!trailOn || f.recovered || !f.trigged) return;   // nothing to protect
      if(f.dirn == 0 || f.entry <= 0 || f.tp <= 0) return;
      datetime closedBar = iTime(_Symbol, tf, 1);
      if(closedBar == 0 || closedBar == f.trailBar) return;
      f.trailBar = closedBar;                       // this bar is judged once

      //--- the score refreshes HERE, at every bar close
      f.trailVotes = RescoreLive(eye);
      f.trailGrade = (f.trailVotes >= 4 ? "A" : (f.trailVotes == 3 ? "B" : "C"));

      double atr = (eye.atr[1] > 0 ? eye.atr[1] : _Point);
      double step = trailStepATR * atr;
      if(step <= 0) return;
      double c1 = eye.r[1].close;
      double spread   = (double)SymbolInfoInteger(_Symbol, SYMBOL_SPREAD) * _Point;
      double stopsMin = (double)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL) * _Point;
      if(stopsMin <= 0) stopsMin = _Point;
      double air = MathMax(step, stopsMin + _Point);   // never inside the broker's distance

      //--- rule 0: the stop only advances while the story is strong
      if(f.trailVotes < trailMinVotes) return;      // weak score: freeze where it is
      if(!LinesIntact(eye)) return;                 // broken lines: freeze (the exit law closes)

      //--- rule 1: arm at breakeven + spread once profit reaches one step
      if(f.trailSl <= 0)
        {
         if((c1 - f.entry)*f.dirn < step) return;
         double be = f.entry + f.dirn * spread;
         if(f.sl > 0 && (be - f.sl)*f.dirn <= 0) return;   // never worse than the plan stop
         if((f.tp - be)*f.dirn <= _Point) return;    // and never touching the target
         if((c1 - be)*f.dirn < stopsMin + _Point) return;  // inside the broker's distance
         f.trailSl = be;
         return;
        }

      //--- rule 2: each further step needs another `step` of progress
      int guard = 0;
      while(guard++ < 500)
        {
         double next = f.trailSl + f.dirn * step;
         if((c1 - next)*f.dirn < air) break;         // keep one step of air
         if(f.sl > 0 && (next - f.sl)*f.dirn <= 0) break;  // never behind the plan stop
         // the stop never reaches the target: an SL equal to the TP is a
         // zero-distance pair the broker rejects (invalid stops)
         if(f.dirn > 0 && next > f.tp - _Point) break;
         if(f.dirn < 0 && next < f.tp + _Point) break;
         f.trailSl = next;
        }
     }

   void RunLive(CPerception &eye, bool brokerTracksEntry, bool brokerFilled)
     {
      if(eye.n < 20) return;   // data-hiccup guard: never touch a stale/empty
                               // rate array (the v2 out-of-range halt lesson)
      // 5.8: a RECOVERED trade has no story, no falsifier and no invented
      // duration - the broker's own SL/TP guard it, and the hands end it when
      // the broker reports the closure. The bot never invents an exit for it.
      if(f.recovered)
        {
         f.lastEvent = "recovered trade - broker stops guard it (no story to judge)";
         return;
        }
      int age = iBarShift(_Symbol, tf, f.born);
      // born is the signal candle, already closed when declared. It is not
      // one of the candles completed after the forecast became active.
      int completed = (age > 0 ? age - 1 : 0);
      double c1 = eye.r[1].close;
      //--- v5.26 A: R is measured FROM the entry TOWARD the price, in the
      //    direction of the trade. It was inverted, so the log printed
      //    "+0.42R" on a trade that lost $1.02 and hid every early cut.
      double curR = (f.riskDist > 0 ? (c1 - f.entry)*f.dirn/f.riskDist : 0);
      // a hair below zero printed as "+-0.00R" in the live journal (24 Dec,
      // 05:00:31): round before the sign is chosen, so the row never shows
      // two signs on one number
      if(MathAbs(curR) < 0.005) curR = 0;

      //--- v5.26 C - THE OPEN-BAR LAW: the candle that filled the trade
      //    cannot also judge it. While the trade's own open bar is still
      //    forming, no death exit, no structure/chandelier exit and no
      //    duration expiry: the trade gets its one candle to breathe.
      //    The broker's SL and TP are FACTS, not judgements, and stay on
      //    (they are checked below exactly as before).
      bool openBar = (f.openT > 0 && iBarShift(_Symbol, tf, f.openT) == 0);

      //--- DEATH (close-cross of the falsifier): the tree is dead
      if(!openBar && ((f.dirn < 0 && c1 > f.death) || (f.dirn > 0 && c1 < f.death)))
        { Terminate("DEAD: story line crossed at " + DoubleToString(c1, _Digits)); return; }

      //--- touch events: price FACTS on the forming bar (real time).
      //    SL checked FIRST: if a missed-tick gap ever spans both lines,
      //    the honest claim is the loss (No-Promise Law - the exam never
      //    counts a profit it did not see happen first)
      if((f.dirn < 0 && eye.r[0].high >= f.sl) || (f.dirn > 0 && eye.r[0].low <= f.sl))
        { Terminate("STOPPED -1R (-$" + DoubleToString(f.oneRmoney, 2) + ")"); return; }
      if(f.tp > 0 && ((f.dirn < 0 && eye.r[0].low <= f.tp) || (f.dirn > 0 && eye.r[0].high >= f.tp)))
        {
         Terminate("TP REACHED +$" + DoubleToString(f.tpMoney, 2) +
                   " in " + IntegerToString(completed) + " bars (forecast ~" +
                   IntegerToString(f.durBars) + ")");
         return;
        }

      //--- reactive exits: structure line OR chandelier, whichever first
      double ch = Chandelier(eye, f.dirn);
      bool chOut  = (f.dirn < 0 ? c1 > ch : c1 < ch);
      bool stOut  = (f.dirn < 0 ? (eye.nHi >= 1 && c1 > eye.swHiP[0])
                                : (eye.nLo >= 1 && c1 < eye.swLoP[0]));
      //--- v5.27 THE WINNER'S LAW. Once the trail is armed the stop sits at
      //    breakeven + spread, so the trade cannot lose any more - and from
      //    that moment a structure close only steals the profit: the log's 49
      //    structure exits averaged +0.09R while the stops took a full 1R.
      //    The trail owns the exit from here, and the target finally gets its
      //    chance. Before arming, the structure exit stays exactly as it was.
      bool protectedWin = WinnerProtected(c1);
      if(!openBar && !protectedWin && (chOut || stOut))
        {
         Terminate("EXITED " + (chOut ? "chandelier" : "structure") +
                   " at " + DoubleToString(c1, _Digits) +
                   " (" + (curR >= 0 ? "+" : "") + DoubleToString(curR, 2) + "R)");
         return;
        }

      // Retire at the close of the estimated number of active candles (the
      // ONE implementation, shared with the heartbeat - v5.24; it carries the
      // v5.26 C open-bar guard itself, so both callers obey the same law).
      if(ExpireByDuration()) return;

      //--- THE TRAIL (v5.25): the score is read again at every bar close and
      //    the stop walks up one step while that score stays strong.
      Trail(eye);

      // An actual automatic entry is triggered only when MT5 shows the
      // matching filled position. In advisor mode, use the executable side
      // of the current quote (ask for buy limits, bid for sell limits).
      if(f.branch == "ALT" && !f.trigged)
        {
         bool entryConfirmed = false;
         if(brokerTracksEntry)
            entryConfirmed = brokerFilled;
         else
           {
            MqlTick tick;
            if(SymbolInfoTick(_Symbol, tick))
               entryConfirmed = (f.dirn > 0 ? (tick.ask > 0 && tick.ask <= f.entry) :
                                              (tick.bid > 0 && tick.bid >= f.entry));
           }
         if(entryConfirmed)
           {
            f.trigged = true;
            f.quoteTriggered = !brokerTracksEntry;
            f.lastEvent = (brokerTracksEntry ? "TRIGGERED - broker fill confirmed" :
                                             "TRIGGERED - entry quote reached (advisor)");
            return;
           }
        }

      //--- The existing 10-bar expiry for an unfilled ALT also remains.
      //    It may occur before the estimated-duration expiry.
      if(f.branch == "ALT" && !f.trigged && completed >= DC_EXPIRY)
        { Terminate("EXPIRED untriggered (" + IntegerToString(DC_EXPIRY) + " bars)"); return; }

      //--- the running state (real time, every closed bar)
      f.lastEvent = "running " + IntegerToString(completed) + "/" + IntegerToString(f.durBars) +
                    "b " + (curR >= 0 ? "+" : "") + DoubleToString(curR, 2) + "R";
     }

   // A confirmed broker-side closure ends the same forecast as well.
   // Hold new declarations until a later candle, just like a reversal.
   void RetireOnTradeClosed(string reason)
     {
      if(!f.live) return;
      reversalBar = iTime(_Symbol, tf, 0);
      Terminate("TRADE CLOSED: " + reason);
      f.line = "";
     }

   void Terminate(string ev)
     {
      // A retired forecast must not be replaced during this same candle.
      reversalBar = iTime(_Symbol, tf, 0);
      f.live = false;
      f.openT = 0;                 // v5.26 C: this plan no longer has a fill of its own
      f.lastEvent = ev;
      Journal_Log("EVENT", tfName + " " + ev, "forecast " + f.branch + "/" + f.grade +
                  " closed - the exam will grade it");
     }

   void ComposeLine()
     {
      // v5.23 THE CONTRACT ROW (the user's order, exact):
      // A/B/C | Buy/sell [Open/Limit] | E: x | L: x | SL: x | TP: x | Profit: $x | ~nBar
      // Profit = what the TP is worth for this lot (tp - entry, never negative).
      // The markers colour only the two words the user named; Panel_Clean()
      // turns this back into plain text for the journal and the memory file.
      bool   buy  = (f.dirn > 0);
      string gr   = (f.recovered ? "R" : (f.grade == "" ? "-" : f.grade));
      // [Open] = the entry is in the market (a recovered position ALWAYS is);
      // [Limit] = the entry is still a level waiting to be reached (an ALT
      // before it triggers). f.trigged already means "the entry was reached".
      string kind = ((f.recovered || f.trigged) ? "Open" : "Limit");
      // v5.23 (the user's order): the FORECAST carries the money the plan
      // TARGETS at its TP - a fact of the contract, never a floating number,
      // and it can never be negative. The live money lives on the trade row.
      double prof = (f.tpMoney > 0 ? f.tpMoney :
                     (f.riskDist > 0 ? MathAbs(f.tp - f.entry) / f.riskDist * f.oneRmoney : 0));
      string mk = gr + " | " +
                  (buy ? Panel_MkUp() + "Buy" + Panel_MkEnd()
                       : Panel_MkDn() + "Sell" + Panel_MkEnd()) +
                  " [" + kind + "] | E: " + DoubleToString(f.entry, _Digits) +
                  " | L: " + DoubleToString(f.lots, 2) +
                  " | SL: " + DoubleToString(f.sl, _Digits) +
                  " | TP: " + DoubleToString(f.tp, _Digits) +
                  " | Profit: " + Panel_MkUp() + "$" + DoubleToString(prof, 2) + Panel_MkEnd();
      if(f.durBars > 0)
         mk += " | ~" + IntegerToString(f.durBars) + "Bar";
      f.line = mk;
     }
  };
#endif // DECISION_MQH
