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
#define DC_REACH    5       // ATR reach: bars of measured pace for a no-structure target (5.3)
#define DC_BREATH   2.0     // the story line must stand >= 2 measured bars away (exam: the 0-bar deaths)
#define DC_COVER    3.0     // the target must be >= 3x the round-trip spread cost (exam: must cover)
#define DC_CH_W     12      // chandelier lookback (evidence: 10-14 intraday)
#define DC_CH_K     2.2     // chandelier ATR multiple (evidence: 2.0-2.5)
#define DC_ER_W     12      // Kaufman efficiency ratio window
#define DC_ADX_LVL  25.0    // strength vote threshold
#define DC_ER_LVL   0.30    // cleanliness vote threshold
#define DC_TRLBUF   0.30    // the breath beyond the chandelier line (trail-follow; the SL-buffer philosophy)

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
   int      durBars;
   bool     trigged;      // ALT: the pending has been touched
   string   line;         // the MAIN FORECAST row
   string   lastEvent;    // the MAIN last-event row
   string   treeTxt;      // the tree in WORDS (amendment 1: no numbers on the PLAN)
   string   voteTxt, gateTxt;
  };

class CDecision
  {
public:
   ENUM_TIMEFRAMES tf;
   string   tfName;
   int      hADX, hRSI;
   bool     bypassRisk;   // user override: declare at min lot even when it risks > 1% (the ONLY gate it unhooks)
   bool     trailOn;      // v5.10: the forecast walks its own SL to the chandelier+breath (never widens risk)
   int      lastEyeDir;   // the eye's verdict at the last check (the WITHDRAWN door, v5.11)
   datetime lastWitBar;   // the witness's once-per-bar guard (v5.12: the door under measurement)
   SForecast f;
   datetime lastFireUsed;    // consumed-fire guard
   double   adx, pdi, mdi, rsi, er;   // latest instrument readings

   void Configure(ENUM_TIMEFRAMES a_tf, string a_name, bool a_bypass, bool a_trail)
     {
      tf = a_tf; tfName = a_name; bypassRisk = a_bypass; trailOn = a_trail;
      lastEyeDir = 0;
      lastWitBar = 0;
      ZeroF();
      lastFireUsed = 0;
      hADX = iADX(_Symbol, tf, 14);
      hRSI = iRSI(_Symbol, tf, 14, PRICE_CLOSE);
     }

   void ZeroF()
     {
      f.live = false; f.dirn = 0; f.branch = ""; f.grade = ""; f.votes = 0;
      f.entry = 0; f.sl = 0; f.tp = 0; f.lots = 0; f.riskDist = 0;
      f.oneRmoney = 0; f.tpMoney = 0; f.death = 0; f.born = 0; f.durBars = 0;
      f.trigged = false; f.line = ""; f.lastEvent = ""; f.treeTxt = "";
      f.voteTxt = ""; f.gateTxt = "";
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

   //----------------------------------------------------------------
   // THE UPDATE - per tick; declarations and lifecycle on closed bars
   //----------------------------------------------------------------
   void Update(CPerception &eye, CHunt &hunt, EClockState clk)
     {
      if(!eye.v.ready) { if(f.live) RunLive(eye); return; }
      if(clk == CS_CLOSED) return;

      ReadInstruments(eye);
      //--- declaration: a fire on the last closed bar, not yet consumed
      datetime fireBar = eye.r[1].time;
      if(!f.live && hunt.fireNow && hunt.fireT == fireBar && lastFireUsed != fireBar)
        {
         lastFireUsed = fireBar;
         if(TryDeclare(eye, hunt))
            Journal_Log("FORECAST", tfName + " declared: " + f.line + " [" +
                        f.branch + "/" + f.grade + " " + IntegerToString(f.votes) +
                        "/5]", f.voteTxt + " | " + f.gateTxt);
         else if(f.lastEvent != "")
            Journal_Log("REFUSED", tfName + ": " + f.lastEvent, "the gate refused its own fire");
         return;
        }

      //--- lifecycle: the eye never leaves the chart
      if(f.live) RunLive(eye);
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
      bool vRSI   = (bull ? rsi <= 35 : rsi >= 65);   // exhaustion at edges
      int votes = (vVol?1:0) + (vADX?1:0) + (vER?1:0) + (vEMA?1:0) + (vRSI?1:0);
      f.voteTxt = "vol " + (vVol?"PASS":"FAIL") + " adx " + (vADX?"PASS":"FAIL") +
                  " er " + (vER?"PASS":"FAIL") + " ema " + (vEMA?"PASS":"FAIL") +
                  " rsi " + (vRSI?"PASS":"FAIL");
      f.votes = votes;                        // the attempt's true count, even refused
      if(votes >= 2)                          // a grade exists only from 2 votes up
         f.grade = (votes >= 4 ? "A" : (votes == 3 ? "B" : "C"));
      if(votes < 2)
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

      //--- SL: the behind-calculation (death + buffer, no indicator)
      double sl = death - dirn*DC_SLBUF*atr;
      double risk = MathAbs(entry - sl);
      if(risk <= 0) { f.lastEvent = "refused: zero risk distance"; return(false); }

      //--- TP: first favorable STRUCTURE; when price has left all
      //    confirmed structure behind, the target is the ATR REACH -
      //    the measured pace turned into a reachable, falsifiable
      //    distance (5.3). Structure stays the boss: a found swing
      //    wins; the room gate is armed in BOTH cases - no laundering
      //    a cramped setup into a reach trade.
      double tp = 0;
      bool tpReach = false;
      if(dirn < 0)
        {
         for(int i=0; i<eye.nLo; i++)
            if(eye.swLoP[i] < entry) { tp = eye.swLoP[i]; break; }
        }
      else
        {
         for(int i=0; i<eye.nHi; i++)
            if(eye.swHiP[i] > entry) { tp = eye.swHiP[i]; break; }
        }
      //--- THE NEAR TP (v5.12, the user's law): "one tp panel show at
      //    forecast and it will be near achievable. no far tp no second
      //    tp nothing required." Structure stays boss for the DEATH line;
      //    the TARGET never rides farther than the honest pace line (the
      //    v5.06 reach: 5 ATR). A far structure target yields to the pace;
      //    a nearer structure keeps the wheel. The duration follows the
      //    target, so a near TP is the user's ~10b cycle by arithmetic.
      double reach = entry + dirn*DC_REACH*atr;   // the measured pace: 5 bars
      if(tp <= 0 || (dirn < 0 ? reach > tp : reach < tp))
        {
         tp = reach;
         tpReach = true;
        }
      if(MathAbs(entry - tp) < DC_MINROOM*risk)
        {
         f.lastEvent = "refused: no room to breathe (" +
                       DoubleToString(MathAbs(entry-tp)/risk, 1) + "R < 1R)";
         return(false);
        }
      //--- THE BREATH GATE (exam amendment, the user's finding): the story
      //    line must stand at least DC_BREATH measured bars away - an exit
      //    line inside the noise band is how the 0-bar deaths were born.
      //    (The strict half-of-duration form was tested and REJECTED: it
      //    would have refused the journal's only A 4/5 forecast.)
      double minLife = risk/atr;
      if(minLife < DC_BREATH)
        {
         f.lastEvent = "refused: no breath - the story line is only " +
                       DoubleToString(minLife, 1) + " bars away (needs " +
                       DoubleToString(DC_BREATH, 0) + ")";
         return(false);
        }
      //--- LOT: fixed-fractional + MIN-LOT GATE (the BTC lesson)
      double tSize = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
      double tVal  = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
      double vMin  = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
      double vMax  = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
      double vStep = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
      if(tSize <= 0 || tVal <= 0)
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
      //--- THE COVER GATE (exam amendment, the user's law): "should not
      //    place such trading which does not cover" - the target must pay
      //    for the round trip (spread is a cost the forecast declares)
      double spreadPx = (double)SymbolInfoInteger(_Symbol, SYMBOL_SPREAD)*_Point;
      double costMoney = (tSize > 0 ? spreadPx/tSize*tVal*lots : 0);
      if(tpM > 0 && tpM < DC_COVER*costMoney)
        {
         f.lastEvent = "refused: target does not cover costs (" +
                       DoubleToString(tpM, 2) + " < " + DoubleToString(DC_COVER, 0) +
                       "x spread " + DoubleToString(costMoney, 2) + ")";
         return(false);
        }

      //--- DURATION: the horizon arithmetic (pace measured, buffer doubled)
      int dur = 2*(int)MathCeil(MathAbs(tp-entry)/atr);   // reach = exactly 2x5; structure = measured
      if(dur < 3) dur = 3;

      //--- declare (votes + grade were stored when the jury voted)
      f.live = true; f.dirn = dirn;
      lastEyeDir = eye.v.dir;               // the WITHDRAWN door watches flips from here
      f.trigged = (f.branch == "BASE");   // BASE is live at the close; ALT waits
      f.entry = entry; f.sl = sl; f.tp = tp; f.lots = lots;
      f.riskDist = risk; f.oneRmoney = oneRm; f.tpMoney = tpM;
      f.death = death; f.born = hunt.fireT; f.durBars = dur;
      f.gateTxt = "room " + DoubleToString(MathAbs(entry-tp)/risk, 1) + "R" +
                  (tpReach ? " | target: ATR reach" : "") +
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

   string SR(double v)   // the honest R sign: "+0.87R", "-0.50R", "0.00R" - never "+-0.00R"
     {
      if(v > 0.005)  return("+" + DoubleToString(v, 2));
      if(v < -0.005) return(DoubleToString(v, 2));
      return("0.00");
     }

   //----------------------------------------------------------------
   // THE LIVE EYE - withdrawal, touches, exits, expiry, running state
   //----------------------------------------------------------------
   void RunLive(CPerception &eye)
     {
      if(eye.n < 20) return;   // data-hiccup guard: never touch a stale/empty
                               // rate array (the v2 out-of-range halt lesson)
      double atr = (eye.atr[1] > 0 ? eye.atr[1] : _Point);
      int age = iBarShift(_Symbol, tf, f.born);
      double c1 = eye.r[1].close;
      // THE HONEST R (the user's screenshot: panel -1.21R vs terminal +$18.17
      // on the same trade - the operands were inverted since v5.00; the
      // PRICE doors were never affected, only every displayed R number)
      double curR = (f.riskDist > 0 ? (c1 - f.entry)*f.dirn/f.riskDist : 0);

      //--- DEATH (close-cross of the falsifier): the tree is dead
      if((f.dirn < 0 && c1 > f.death) || (f.dirn > 0 && c1 < f.death))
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
                   " in " + IntegerToString(age) + " bars (forecast ~" +
                   IntegerToString(f.durBars) + ")");
         return;
        }

      //--- THE WITHDRAWN DOOR (v5.11, amendment 5's promise fulfilled:
      //    "revised while conditions change"): when the same-TF eye FLIPS
      //    against a live forecast DURING its life, the story is withdrawn
      //    and the trade follows (coupling law). A fade born against the
      //    eye is NOT murdered by its birth opposition - only a NEW flip
      //    to opposing fires; a flip to agreement is welcome news.
      if(eye.v.dir != lastEyeDir)
        {
         //--- THE WITNESS (v5.12): every flip while a trade is live is
         //    journaled with the three values the door compares - trade
         //    direction, eye direction, remembered direction. The field
         //    window Dec 1-4 never once exercised this door (the user's
         //    charts ran older binaries during the one opposing flip),
         //    so its first true field test ships instrumented. One line
         //    per bar - a stuck door cannot flood the journal.
         if(lastWitBar != eye.r[0].time)
           {
            lastWitBar = eye.r[0].time;
            Journal_Log("SYSTEM", tfName + " WITNESS: eye " +
                        (eye.v.dir > 0 ? "UP" : (eye.v.dir < 0 ? "DOWN" : "FLAT")) +
                        " vs " + (f.dirn > 0 ? "buy" : "sell") +
                        " (memory " + (lastEyeDir > 0 ? "UP" : (lastEyeDir < 0 ? "DOWN" : "FLAT")) + ")" +
                        (eye.v.dir != 0 ? " - " + eye.v.line : ""),
                        "the withdrawal door under measurement (v5.12)");
           }
         if(eye.v.dir != 0 && eye.v.dir != f.dirn)
           {
            Terminate("WITHDRAWN: the eye turned " + (eye.v.dir > 0 ? "UP" : "DOWN") +
                      " vs " + (f.dirn > 0 ? "buy" : "sell"));
            return;
           }
         lastEyeDir = eye.v.dir;         // neutral/agreeing: remember, live on
        }

      //--- the reactive exit: the chandelier trail only (exam amendment:
      //    the freshest micro-swing was INSIDE the noise band on fast TFs
      //    - it killed pullback entries at their birthplace and the four
      //    losses were pure spread). The structure door is DEATH above -
      //    the buffered story falsifier the contract was born with.
      double ch = Chandelier(eye, f.dirn);
      bool chOut = (f.dirn < 0 ? c1 > ch : c1 < ch);
      if(chOut)
        {
         Terminate("EXITED chandelier at " + DoubleToString(c1, _Digits) +
                   " (" + SR(curR) + "R)");
         return;
        }

      //--- TIME UP (v5.12, the user's law, his words): "bar duration meet
      //    trade close on closing of last bar ... 10/10 bar complete order
      //    closed. not go over o,p,q bar." The plan's own clock ends the
      //    contract at bar n - the counter the panel already shows in the
      //    running x/Nb line (bar 1 = the birth bar). This REVERSES the
      //    old no-time-prophecy law for live contracts, spoken by the
      //    same voice that set it (Dec 5). Touch doors above all outrank
      //    it: SL/TP/DEATH/withdrawal/chandelier fire first - TIME UP
      //    catches only the trade that survived every honest door.
      if(f.trigged && age >= f.durBars)
        {
         Terminate("TIME UP " + IntegerToString(f.durBars) + "/" +
                   IntegerToString(f.durBars) + "b - the cycle turns over");
         return;
        }

      //--- THE TRAIL WALK (v5.10, the user's design): when trail-follow is
      //    on, the forecast's own SL walks to the chandelier + breath -
      //    improving ONLY: never behind its best stop, never wider than
      //    the birth stop. The sync wire carries it to the broker the
      //    same tick; the exit door above stays as the terminal-off
      //    fallback. Trail OFF: stops are born fixed (v5.00 law).
      if(trailOn)
        {
         double cand = (f.dirn > 0 ? ch - DC_TRLBUF*atr : ch + DC_TRLBUF*atr);
         if((f.dirn > 0 && cand > f.sl) || (f.dirn < 0 && cand < f.sl))
            f.sl = cand;
        }

      //--- ALT trigger: the pending re-kiss (real-time price fact)
      if(f.branch == "ALT" && !f.trigged &&
         ((f.dirn < 0 && eye.r[0].low <= f.entry) || (f.dirn > 0 && eye.r[0].high >= f.entry)))
        {
         f.trigged = true;
         f.lastEvent = "TRIGGERED at pending - contract live";
         return;
        }

      //--- expiry: the UNTRIGGERED pending still dies by the clock (plan
      //    expiry, 5.4). The TRIGGERED contract now also ends by its own
      //    clock - TIME UP above (v5.12, the user's law; the old
      //    "never by time" is reversed by the same voice that set it).
      if(f.branch == "ALT" && !f.trigged && age >= DC_EXPIRY)
        { Terminate("EXPIRED untriggered (" + IntegerToString(DC_EXPIRY) + " bars)"); return; }

      //--- the running state (real time, every closed bar)
      f.lastEvent = "running " + IntegerToString(age) + "/" + IntegerToString(f.durBars) +
                    "b " + SR(curR) + "R";
     }

   // THE COUPLING DOOR (v5.09): when the broker fires the SL/TP of a live
   // forecast's own trade, the forecast retires through that same door -
   // no window in which a fresh fire could double the trade (the journal's
   // 12:18-12:20 hole, order 10016)
   void ForceRetire(const string ev)
     {
      if(f.live) Terminate(ev);
     }

   void Terminate(string ev)
     {
      f.live = false;
      f.lastEvent = ev;
      Journal_Log("EVENT", tfName + " " + ev, "forecast " + f.branch + "/" + f.grade +
                  " closed - the exam will grade it");
     }

   void ComposeLine()
     {
      string bl = (f.branch == "BASE" ? "B" : "A");   // the 5.5-FINAL row format
      string dw = (f.dirn > 0 ? "buy" : "sell");
      string tpPart = StringFormat("TP%.2f +$%.2f", f.tp, f.tpMoney);
      f.line = StringFormat("%s %s %.2f %.2f SL%.2f %s ~%db",
                            bl, dw, f.entry, f.lots, f.sl, tpPart, f.durBars);
     }
  };
#endif // DECISION_MQH
