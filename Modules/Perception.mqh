//+------------------------------------------------------------------+
//| Modules/Perception.mqh - THE EYES (Chapter 3: trend reading)     |
//| The expert's 6-step eye, in numbers - all from broker price data.|
//|                                                                  |
//| THE NO-PROMISE LAW (abb.md 3.2): the verdict QUALIFIES setups,   |
//| it never PROMISES prices. No target, no bar count, no journey    |
//| ever leaves this module. Direction + confidence + age + health   |
//| + the intact flag - opinions, not predictions.                   |
//|                                                                  |
//| Clock Law: this module owns NO clock. It reads candle STAMPS     |
//| (r[i].time) as data; all wall-clock meaning stays in             |
//| MarketClock.mqh. Bar counting here is candle counting, not time. |
//| Needs: Journal.mqh (verdict flips are journaled - declared).     |
//+------------------------------------------------------------------+
#ifndef PERCEPTION_MQH
#define PERCEPTION_MQH
#include "Journal.mqh"

#define PC_BARS_WANT 420
#define PC_BARS_MIN  260
#define PC_SWING_MAX 10                  // pivots kept per side, newest first

struct SVerdict
  {
   int    dir;            // +1 up / -1 down / 0 range
   int    conf;           // 2 strong / 1 moderate / 0 weak
   int    age;            // 0 young / 1 mature / 2 old
   int    ageBars;
   int    health;         // 0 shallow / 1 normal / 2 deep
   bool   intact;         // the line in the sand holds
   double floorPx;        // range edges (range state only)
   double ceilPx;
   int    touches;
   double bodyFrac;       // step 4: conviction = mean body/range, last 10 CLOSED bars
   int    jitter;         // step 4: both-sided-wick indecision bars (of 10)
   bool   ready;
   string line;           // the human verdict sentence
  };

class CPerception
  {
public:
   ENUM_TIMEFRAMES tf;
   string   tfName;
   int      slot;
   datetime lastBar;
   int      hE20, hE50, hATR;
   SVerdict v;

   MqlRates r[];
   double   e20[], e50[], atr[];
   int      n;
   double   volAvg;

   double   swHiP[PC_SWING_MAX];  int swHiB[PC_SWING_MAX];  int nHi;
   double   swLoP[PC_SWING_MAX];  int swLoB[PC_SWING_MAX];  int nLo;

   int      lastJournaledDir;     // evidence law: journal direction flips
   int      lastDir;              // the PREVIOUS bar's staircase direction (age tracking)
   bool     handlesCreated;       // Configure may run again on a chart change: release first

   void Configure(ENUM_TIMEFRAMES a_tf, string a_name, int a_slot)
     {
      tf = a_tf; tfName = a_name; slot = a_slot;
      lastBar = 0; n = 0; nHi = 0; nLo = 0; volAvg = 0;
      Zero();
      lastJournaledDir = 99;
      lastDir = 0;
      // 5.8: Configure now runs on EVERY init (a full reload must rebuild the
      // handles), so an earlier copy is released instead of leaked.
      if(handlesCreated)
        {
         if(hE20 != INVALID_HANDLE) IndicatorRelease(hE20);
         if(hE50 != INVALID_HANDLE) IndicatorRelease(hE50);
         if(hATR != INVALID_HANDLE) IndicatorRelease(hATR);
        }
      hE20 = iMA(_Symbol, tf, 20, 0, MODE_EMA, PRICE_CLOSE);
      hE50 = iMA(_Symbol, tf, 50, 0, MODE_EMA, PRICE_CLOSE);
      hATR = iATR(_Symbol, tf, 14);
      handlesCreated = true;
     }

   void Zero()
     {
      v.dir = 0; v.conf = 0; v.age = 0; v.ageBars = 0; v.health = 1;
      v.intact = true; v.floorPx = 0; v.ceilPx = 0; v.touches = 0;
      v.bodyFrac = 0; v.jitter = 0;
      v.ready = false; v.line = "";
     }

   double Body(int i)  { return(MathAbs(r[i].close - r[i].open)); }
   double Rng(int i)   { return(r[i].high - r[i].low); }

   //----------------------------------------------------------------
   // STEP 2 (carried, v2-proven): ATR-adaptive swing pivots,
   // alternation-enforced, newest first
   //----------------------------------------------------------------
   void DetectSwings()
     {
      nHi = 0; nLo = 0;
      double sig = 0.25;                       // pivot significance, x ATR
      int pT[];  double pP[];  int pB[];
      ArrayResize(pT,0); ArrayResize(pP,0); ArrayResize(pB,0);
      int np = 0;
      // CLOSED BARS ONLY: the scan starts at i=3, so the two confirming
      // bars behind every pivot (i-1, i-2) are always closed candles -
      // the forming candle is watched, never judged (user law).
      for(int i=3; i<=n-3; i++)
        {
         double a = (atr[i] > 0 ? atr[i] : _Point);
         bool ph = r[i].high > r[i-1].high && r[i].high > r[i-2].high &&
                   r[i].high > r[i+1].high && r[i].high > r[i+2].high &&
                   (r[i].high - MathMax(r[i-1].high, r[i-2].high)) >= sig*a &&
                   (r[i].high - MathMax(r[i+1].high, r[i+2].high)) >= sig*a;
         bool pl = r[i].low < r[i-1].low && r[i].low < r[i-2].low &&
                   r[i].low < r[i+1].low && r[i].low < r[i+2].low &&
                   (MathMin(r[i-1].low, r[i-2].low) - r[i].low) >= sig*a &&
                   (MathMin(r[i+1].low, r[i+2].low) - r[i].low) >= sig*a;
         if(!ph && !pl) continue;
         ArrayResize(pT, np+1); ArrayResize(pP, np+1); ArrayResize(pB, np+1);
         pT[np] = (ph ? 1 : -1);
         pP[np] = (ph ? r[i].high : r[i].low);
         pB[np] = i;
         np++;
        }
      // alternation, oldest -> newest (collected newest-first)
      double seqP[]; int seqT[]; int seqB[];
      ArrayResize(seqP,0); ArrayResize(seqT,0); ArrayResize(seqB,0);
      int cnt = 0, lastType = 0;
      for(int k=np-1; k>=0; k--)
        {
         int t = pT[k];
         if(lastType == 0 || t != lastType)
           {
            ArrayResize(seqP,cnt+1); ArrayResize(seqT,cnt+1); ArrayResize(seqB,cnt+1);
            seqP[cnt]=pP[k]; seqT[cnt]=t; seqB[cnt]=pB[k];
            lastType = t; cnt++;
           }
         else
           {
            if(t > 0 && pP[k] > seqP[cnt-1]) { seqP[cnt-1]=pP[k]; seqB[cnt-1]=pB[k]; }
            if(t < 0 && pP[k] < seqP[cnt-1]) { seqP[cnt-1]=pP[k]; seqB[cnt-1]=pB[k]; }
           }
        }
      // store newest first, capped
      for(int k=cnt-1; k>=0; k--)
        {
         if(seqT[k] > 0 && nHi < PC_SWING_MAX)
           { swHiP[nHi]=seqP[k]; swHiB[nHi]=seqB[k]; nHi++; }
         if(seqT[k] < 0 && nLo < PC_SWING_MAX)
           { swLoP[nLo]=seqP[k]; swLoB[nLo]=seqB[k]; nLo++; }
        }
     }

   //----------------------------------------------------------------
   // THE VERDICT (steps 2-6 + qualifiers + intact + range edges)
   //----------------------------------------------------------------
   void Compute()
     {
      if(n < PC_BARS_MIN || nHi < 2 || nLo < 2) { v.ready = false; return; }
      double c1 = r[1].close;

      //--- step 2: the staircase
      int sdir = 0;
      if(swHiP[0] > swHiP[1] && swLoP[0] > swLoP[1]) sdir =  1;
      if(swHiP[0] < swHiP[1] && swLoP[0] < swLoP[1]) sdir = -1;

      //--- step 5: the anchor (confirm only - never a signal)
      int edir = 0;
      if(e20[1] > e50[1] && c1 > e50[1]) edir =  1;
      if(e20[1] < e50[1] && c1 < e50[1]) edir = -1;

      //--- step 4: candle character over the last 10 CLOSED bars
      //    decisive bodies = conviction; both-sided wicks = indecision/chop
      int    jitter = 0;
      double bodySum = 0, rngSum = 0;
      for(int i=1; i<=10 && i<n-1; i++)
        {
         double rg = Rng(i);
         bodySum += Body(i); rngSum += rg;
         double upW = r[i].high - MathMax(r[i].open, r[i].close);
         double dnW = MathMin(r[i].open, r[i].close) - r[i].low;
         if(rg > 0 && upW >= 0.30*rg && dnW >= 0.30*rg) jitter++;
        }
      v.bodyFrac = (rngSum > 0 ? bodySum/rngSum : 0);
      v.jitter   = jitter;
      bool charOK   = (jitter <= 2 && v.bodyFrac >= 0.40);  // the candles believe it
      bool chopVeto = (jitter >= 5);                        // indecision mess

      //--- direction + confidence (Ch3 law: structure the boss)
      //    strong   = staircase + anchor + decisive candles ALL agree
      //    moderate = staircase + one supporter
      //    weak     = the staircase alone (or no staircase)
      v.dir = sdir;
      if(sdir == 0)
         v.conf = 0;
      else
        {
         int votes = 1;                        // the staircase is the base vote
         if(edir == sdir) votes++;             // the anchor agrees
         if(charOK)       votes++;             // the candles believe it
         if(chopVeto && votes > 1) votes = 1;  // chop caps the read (jitter mess)
         v.conf = (votes >= 3 ? 2 : (votes == 2 ? 1 : 0));
        }

      //--- age (bars since the staircase last flipped direction)
      //    (lastDir holds the PREVIOUS bar's staircase - compare, then store)
      if(sdir != 0)
        {
         if(sdir != lastDir) v.ageBars = 1;
         else                v.ageBars++;
         if(v.ageBars <= 30)      v.age = 0;
         else if(v.ageBars <= 80) v.age = 1;
         else                     v.age = 2;
        }
      else { v.ageBars = 0; v.age = 0; }
      lastDir = sdir;

      //--- the intact flag (step 3: the line in the sand)
      if(sdir > 0)      v.intact = (c1 > swLoP[0]);
      else if(sdir < 0) v.intact = (c1 < swHiP[0]);
      else              v.intact = true;             // range: edges decide, not stairs

      //--- health: pullback depth into the last leg (fib rhythm)
      v.health = 1;
      if(sdir > 0 && swHiP[0] > swLoP[0])
        {
         double depth = (swHiP[0] - c1) / (swHiP[0] - swLoP[0]);
         if(depth < 0.382)      v.health = 0;
         else if(depth < 0.618) v.health = 1;
         else                   v.health = 2;
        }
      if(sdir < 0 && swHiP[0] > swLoP[0])
        {
         double depth = (c1 - swLoP[0]) / (swHiP[0] - swLoP[0]);
         if(depth < 0.382)      v.health = 0;
         else if(depth < 0.618) v.health = 1;
         else                   v.health = 2;
        }

      //--- range edges (the two lines the human eye draws)
      if(sdir == 0 && nHi >= 1 && nLo >= 1)
        {
         double hi = swHiP[0], lo = swLoP[0];
         for(int i=0; i<nHi; i++) if(swHiP[i] > hi) hi = swHiP[i];
         for(int i=0; i<nLo; i++) if(swLoP[i] < lo) lo = swLoP[i];
         v.ceilPx = hi; v.floorPx = lo;
         double a = (atr[1] > 0 ? atr[1] : _Point);
         int t = 0;
         for(int i=0; i<nHi; i++) if(MathAbs(swHiP[i] - hi) <= 0.6*a) t++;
         for(int i=0; i<nLo; i++) if(MathAbs(swLoP[i] - lo) <= 0.6*a) t++;
         v.touches = t;
        }
      else { v.ceilPx = 0; v.floorPx = 0; v.touches = 0; }

      ComposeLine();
      v.ready = true;
     }

   void ComposeLine()
     {
      string cw = (v.conf == 2 ? "strong" : (v.conf == 1 ? "moderate" : "weak"));
      string aw = (v.age  == 0 ? "young"  : (v.age  == 1 ? "mature"  : "old"));
      string hw = (v.health == 0 ? "pullback shallow" :
                   (v.health == 1 ? "pullback normal" : "pullback deep"));
      if(v.dir > 0)
         v.line = "UP " + cw + " - " + aw + " - " +
                  (v.intact ? "intact" : "BROKEN") + " - " + hw;
      else if(v.dir < 0)
         v.line = "DOWN " + cw + " - " + aw + " - " +
                  (v.intact ? "intact" : "BROKEN") + " - " + hw;
      else
         v.line = "RANGE floor " + DoubleToString(v.floorPx, _Digits) +
                  " ceiling " + DoubleToString(v.ceilPx, _Digits) +
                  " - " + IntegerToString(v.touches) + " touches";
     }
   // (self-review note: the age-continuation helper was removed - the
   //  lastDir member + inline compare is the honest v2 pattern; a helper
   //  comparing against the NEW value lied)

   //----------------------------------------------------------------
   // per-new-closed-bar update (candle cadence - the eyes blink on closes)
   //----------------------------------------------------------------
   bool Update()
     {
      datetime t0 = iTime(_Symbol, tf, 0);
      if(t0 == 0) return(false);
      bool newBar = (t0 != lastBar);
      if(!newBar && v.ready) return(false);
      lastBar = t0;

      int available = Bars(_Symbol, tf);
      if(available < PC_BARS_MIN) { v.ready = false; return(false); }
      int want = MathMin(PC_BARS_WANT, available - 2);
      ArraySetAsSeries(r, true);
      ArraySetAsSeries(e20, true);
      ArraySetAsSeries(e50, true);
      ArraySetAsSeries(atr, true);
      n = CopyRates(_Symbol, tf, 0, want, r);
      if(n < PC_BARS_MIN) { v.ready = false; return(false); }
      if(CopyBuffer(hE20, 0, 0, n, e20) < n) { v.ready = false; return(false); }
      if(CopyBuffer(hE50, 0, 0, n, e50) < n) { v.ready = false; return(false); }
      if(CopyBuffer(hATR, 0, 0, n, atr) < n) { v.ready = false; return(false); }

      double sum = 0; int c = 0;
      for(int i=1; i<=20 && i<n-1; i++) { sum += (double)r[i].tick_volume; c++; }
      if(c > 0) volAvg = sum / c;

      DetectSwings();
      Compute();
      // (age tracking lives inside Compute: lastDir compare + store.
      //  v3.16: stale 'agePrevDir = v.dir;' removed here - it referenced
      //  the deleted helper variable and failed F7 with an undeclared
      //  identifier. Found by the identifier-resolution audit.)

      //--- evidence law: the staircase flip is journaled (the exam reads it)
      if(v.ready && v.dir != 0 && lastJournaledDir != v.dir)
        {
         Journal_Log("TREND", tfName + " verdict: " + v.line,
                     "staircase flipped - the eyes changed their mind");
         lastJournaledDir = v.dir;
        }
      return(true);
     }

  };

//----------------------------------------------------------------
// step 6 AS TAUGHT: the bigger flow - the H4 tide
// (user re-affirmed: the expert zooms to H4/D1 and does not swim
//  against the larger tide. The earlier narrowing to the three
//  working TFs was the agent's error. H4 = the intraday tide;
//  a D1 tide can join in a later chapter if wanted.)
//----------------------------------------------------------------
string Perception_TideText(CPerception &h4)
  {
   if(!h4.v.ready)
      return("TIDE: H4 warming up...");
   if(h4.v.dir > 0)
      return("TIDE: H4 ^ up-flow" + (h4.v.intact ? " - intact" : " - BROKEN"));
   if(h4.v.dir < 0)
      return("TIDE: H4 v down-flow" + (h4.v.intact ? " - intact" : " - BROKEN"));
   return("TIDE: H4 flat - work the edges");
  }

string Perception_FlowText(CPerception &m5, CPerception &m15,
                           CPerception &m30, CPerception &h4)
  {
   if(!m5.v.ready || !m15.v.ready || !m30.v.ready || !h4.v.ready)
      return("FLOW: warming up - the eyes need history");
   int d5 = m5.v.dir, d15 = m15.v.dir, d30 = m30.v.dir, tide = h4.v.dir;
   string a5  = (d5  > 0 ? "^" : (d5  < 0 ? "v" : "-"));
   string a15 = (d15 > 0 ? "^" : (d15 < 0 ? "v" : "-"));
   // working TFs and the tide all agree: the expert rides
   if(d5 != 0 && d5 == d15 && d15 == d30 && d5 == tide)
      return("FLOW: all four aligned " + a5 + " - ride the tide");
   // the small stairs run against the big tide: pullbacks only
   if(d5 != 0 && d5 == d15 && tide == -d5)
      return("FLOW: H4 tide " + (tide > 0 ? "^" : "v") + " against | M15/M5 " + a5 +
             " with-tide - trade pullbacks only");
   // a real move inside a directionless tide: edges and patience
   if(d5 != 0 && d5 == d15 && tide == 0)
      return("FLOW: " + a5 + " M5/M15 inside a flat H4 tide - edges and patience");
   // the two fast eyes disagree: dust - "flat" is not "against"
   // (v4.03 wording fix from the user's live screenshot: a RANGE eye
   //  was printed with a floating "-" arrow and the word "against")
   if(d5 != d15)
     {
      if(d15 == 0)
         return("FLOW: M15 flat while M5 " + a5 +
                " - wait for the dust to settle");
      if(d5  == 0)
         return("FLOW: M5 flat while M15 " + a15 +
                " - wait for the dust to settle");
      return("FLOW: M15 " + a15 + " against M5 " + a5 +
             " - wait for the dust to settle");
     }
   return("FLOW: mixed - edges and patience");
  }

#endif // PERCEPTION_MQH
