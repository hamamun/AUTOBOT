//+------------------------------------------------------------------+
//| Modules/Hunt.mqh - THE WATCHMAN (Chapter 4: locations + triggers)|
//| ADVISOR ONLY: finds and speaks, NEVER places orders.             |
//|                                                                  |
//| THE COMBINATION LAW (abb.md 4.3):                                |
//|   OPPORTUNITY = (price AT a location) x (one of the 6 triggers)  |
//|               x (context clean: verdict agrees, spread sane,     |
//|               market open, not chop, zone not cooling)           |
//|                                                                  |
//| THE COOLDOWN LAW (abb.md 4.4): a fired zone stays silent for 20  |
//| closed bars on that TF. The v2 same-zone-faded-7-times killer is |
//| banned by construction.                                          |
//|                                                                  |
//| NO-PROMISE EXTENSION (abb.md 4.5): an opportunity is a CONDITION |
//| - no target, no quantity, no ETA ever leaves this module.        |
//|                                                                  |
//| CLOSED-BAR LAW: every trigger reads closed candles only (bars    |
//| 1..6 backward). The forming candle is watched, never judged.     |
//|                                                                  |
//| Needs: Perception.mqh (the map + verdicts; included by the       |
//| orchestrator BEFORE this file), Panel.mqh palette (CLR_*; Panel  |
//| included first), Journal.mqh (declared here, guarded).           |
//+------------------------------------------------------------------+
#ifndef HUNT_MQH
#define HUNT_MQH
#include "Journal.mqh"

#define HN_AT     0.5    // "AT a location" = within 0.5 x ATR
#define HN_SPREAD 0.10   // blown out: spread >= 0.10 x ATR (in price units)
// (HN_COOL is retired in v5.13 - FIX-1: the cooldown IS the forecast's
//  own n bars, noted by the decision at declaration, not a fixed number)

class CHunt
  {
public:
   ENUM_TIMEFRAMES tf;
   string   tfName;
   int      slot;
   string   sWatch;  color cw;    // state line (watching / skip / warming)
   string   sNeed;   color cn;    // the triggers that would fire here
   string   sEvent;  color ce;    // FIRED / cooldown line
   bool     hasFire;
   datetime fireT;
   double   fireLvl;
   string   lastKey;
   bool     fireNow;      // Ch5 consumer: a fire exists on the last closed bar
   string   fireTrig;     // the trigger name
   bool     fireBull;     // the trigger's side
   bool     coolOn;       // v5.13 FIX-1: the cooldown slot (the declared zone's own n)
   double   coolLvl;      // the silenced level
   datetime coolT;        // the fire bar (the clock starts here)
   int      coolBars;     // the forecast's own n

   void Configure(ENUM_TIMEFRAMES a_tf, string a_name, int a_slot)
     {
      tf = a_tf; tfName = a_name; slot = a_slot;
      sWatch = ""; sNeed = ""; sEvent = "";
      hasFire = false; fireT = 0; fireLvl = 0; lastKey = "";
      fireNow = false; fireTrig = ""; fireBull = false;
      coolOn = false; coolLvl = 0; coolT = 0; coolBars = 0;
     }

   //----------------------------------------------------------------
   // THE ZONE'S OWN CLOCK (v5.13 FIX-1, the user's law): the decision
   // notes the declared forecast - that zone goes silent for the
   // forecast's OWN n bars, from the fire bar. A REFUSED fire is never
   // noted, so it silences nothing. A swap overwrites the slot: each
   // fresh forecast carries its own zone and its own n.
   //----------------------------------------------------------------
   void NoteForecast(double lvl, int bars)
     {
      if(bars <= 0) return;
      coolOn = true; coolLvl = lvl; coolT = fireT; coolBars = bars;
     }

   //----------------------------------------------------------------
   // THE UPDATE - one TF, on each new closed bar
   //----------------------------------------------------------------
   bool Update(CPerception &eye, CPerception &o1, CPerception &o2, CPerception &tide, EClockState clk)
     {
      sWatch = ""; sNeed = ""; sEvent = "";
      fireNow = false; fireTrig = ""; fireBull = false;

      if(!eye.v.ready)
        { sWatch = "warming up..."; cw = CLR_DIM; return(false); }
      if(clk == CS_CLOSED)
        { sWatch = "paused - market closed"; cw = CLR_ATT; return(false); }

      double atr = (eye.atr[1] > 0 ? eye.atr[1] : _Point);
      double c1  = eye.r[1].close;

      //--- context: spread sanity (Identity facts + ATR ruler)
      long sp = SymbolInfoInteger(_Symbol, SYMBOL_SPREAD);
      double spPx = (double)sp * _Point;
      if(spPx >= HN_SPREAD * atr)
        {
         sWatch = "skip: spread blown out (" + IntegerToString((int)sp) + " pts)";
         cw = CLR_DN;
         return(false);
        }
      //--- context: chop veto (the eyes' jitter)
      if(eye.v.jitter >= 5)
        {
         sWatch = "skip: chop veto (jitter " + IntegerToString(eye.v.jitter) + "/10)";
         cw = CLR_DN;
         return(false);
        }

      //================= THE WHERE (the 5 locations) =================
      string Lnames[12]; double Lvls[12]; int Lside[12]; int nL = 0;
      // L1 + L2: trend locations (support in an up-trend, resist in a down-trend)
      if(eye.v.dir > 0 && eye.nHi >= 1 && eye.nLo >= 1)
        {
         Lnames[nL] = "HL line";  Lvls[nL] = eye.swLoP[0]; Lside[nL] =  1; nL++;
         double leg = eye.swHiP[0] - eye.swLoP[0];
         Lnames[nL] = "PB zone lo"; Lvls[nL] = eye.swHiP[0] - leg*0.618; Lside[nL] = 1; nL++;
         Lnames[nL] = "PB zone hi"; Lvls[nL] = eye.swHiP[0] - leg*0.382; Lside[nL] = 1; nL++;
        }
      if(eye.v.dir < 0 && eye.nHi >= 1 && eye.nLo >= 1)
        {
         Lnames[nL] = "LH line";  Lvls[nL] = eye.swHiP[0]; Lside[nL] = -1; nL++;
         double leg = eye.swHiP[0] - eye.swLoP[0];
         Lnames[nL] = "PB zone lo"; Lvls[nL] = eye.swLoP[0] + leg*0.382; Lside[nL] = -1; nL++;
         Lnames[nL] = "PB zone hi"; Lvls[nL] = eye.swLoP[0] + leg*0.618; Lside[nL] = -1; nL++;
        }
      // L3: range edges
      if(eye.v.dir == 0 && eye.v.ceilPx > 0 && eye.v.floorPx > 0)
        {
         Lnames[nL] = "ceiling"; Lvls[nL] = eye.v.ceilPx;  Lside[nL] = -1; nL++;
         Lnames[nL] = "floor";   Lvls[nL] = eye.v.floorPx; Lside[nL] =  1; nL++;
        }
      // L4: round numbers (00/50 grid from the price's natural magnitude)
      if(c1 > 0)
        {
         double grid = MathPow(10.0, MathFloor(MathLog(c1) / 2.302585092994046)) / 100.0;
         if(grid > 0)
           {
            double base = MathFloor(c1 / grid) * grid;
            double c00 = (MathAbs(c1-base) <= MathAbs(c1-(base+grid)) ? base : base+grid);
            double b50 = MathFloor(c1/grid)*grid + 0.5*grid;
            double c50 = (MathAbs(c1-b50) <= MathAbs(c1-(b50+grid)) ? b50 : b50+grid);
            if(MathAbs(c1-c00) <= HN_AT*atr)
              { Lnames[nL] = "round 00"; Lvls[nL] = c00; Lside[nL] = 0; nL++; }
            if(MathAbs(c1-c50) <= HN_AT*atr)
              { Lnames[nL] = "round 50"; Lvls[nL] = c50; Lside[nL] = 0; nL++; }
           }
        }
      // L5: yesterday's high/low (the daily anchors)
      double yH = iHigh(_Symbol, PERIOD_D1, 1);
      double yL = iLow(_Symbol,  PERIOD_D1, 1);
      if(yH > 0 && MathAbs(c1-yH) <= HN_AT*atr)
        { Lnames[nL] = "yesterday high"; Lvls[nL] = yH; Lside[nL] = -1; nL++; }
      if(yL > 0 && MathAbs(c1-yL) <= HN_AT*atr)
        { Lnames[nL] = "yesterday low";  Lvls[nL] = yL; Lside[nL] =  1; nL++; }

      //================= THE WHAT (the 6 triggers) ===================
      double o1p = eye.r[1].open,  h1 = eye.r[1].high, l1 = eye.r[1].low,  cl1 = eye.r[1].close;
      double o2p = eye.r[2].open,  h2 = eye.r[2].high, l2 = eye.r[2].low,  cl2 = eye.r[2].close;
      double h3 = eye.r[3].high, l3 = eye.r[3].low;
      double h4 = eye.r[4].high, l4 = eye.r[4].low;
      double rg1 = h1 - l1, bd1 = MathAbs(cl1 - o1p);
      double wU1 = h1 - MathMax(o1p, cl1), wL1 = MathMin(o1p, cl1) - l1;
      double bd2 = MathAbs(cl2 - o2p);

      bool hammer = (rg1 > 0 && bd1 <= rg1/3.0 && wL1 >= 2.0*bd1);   // T1 rejection below
      bool star   = (rg1 > 0 && bd1 <= rg1/3.0 && wU1 >= 2.0*bd1);   // T1 rejection above

      bool bullEng = (cl1 > o1p && cl2 < o2p && bd1 >= bd2 && o1p <= cl2 && cl1 >= o2p); // T2
      bool bearEng = (cl1 < o1p && cl2 > o2p && bd1 >= bd2 && o1p >= cl2 && cl1 <= o2p); // T2

      // T3: mother/inside pairs at +1/+2/+3 after the inside bar - the FULL
      // approved window ("within the next 3 closed bars"). Only the FIRST
      // crossing close fires (cl2 still inside the mother - no repeats).
      double h5 = eye.r[5].high, l5 = eye.r[5].low;
      bool inA  = (h2 <= h3 && l2 >= l3);                            // mother=3, inside=2
      bool inB  = (h3 <= h4 && l3 >= l4);                            // mother=4, inside=3
      bool inC  = (h4 <= h5 && l4 >= l5);                            // mother=5, inside=4
      bool bullInBr = (inA && cl1 > h3) ||
                      (inB && cl1 > h4 && cl2 <= h4 && cl2 >= l4) ||
                      (inC && cl1 > h5 && cl2 <= h5 && cl2 >= l5);
      bool bearInBr = (inA && cl1 < l3) ||
                      (inB && cl1 < l4 && cl2 >= l4 && cl2 <= h4) ||
                      (inC && cl1 < l5 && cl2 >= l5 && cl2 <= h5);

      double tv1 = (double)eye.r[1].tick_volume;
      bool volOK = (eye.volAvg > 0 && tv1 >= 1.2*eye.volAvg);
      bool decBull = (rg1 > 0 && bd1 >= 0.60*rg1 && wU1 <= 0.15*rg1 && wL1 <= 0.15*rg1 &&
                      cl1 > o1p && eye.v.dir > 0 && eye.v.health <= 1 && volOK);       // T4
      bool decBear = (rg1 > 0 && bd1 >= 0.60*rg1 && wU1 <= 0.15*rg1 && wL1 <= 0.15*rg1 &&
                      cl1 < o1p && eye.v.dir < 0 && eye.v.health <= 1 && volOK);       // T4

      // T5: structure break - only the CLOSE that crosses (no repeats)
      double brLvl = 0; string brName = ""; int brSide = 0;
      if(eye.v.dir > 0 && eye.nHi >= 1 && cl1 > eye.swHiP[0] && cl2 <= eye.swHiP[0])
        { brLvl = eye.swHiP[0]; brName = "HH";      brSide =  1; }
      if(eye.v.dir < 0 && eye.nLo >= 1 && cl1 < eye.swLoP[0] && cl2 >= eye.swLoP[0])
        { brLvl = eye.swLoP[0]; brName = "LL";      brSide = -1; }
      if(eye.v.dir == 0 && eye.v.ceilPx > 0 && eye.v.floorPx > 0)
        {
         if(cl1 > eye.v.ceilPx  && cl2 <= eye.v.ceilPx)
           { brLvl = eye.v.ceilPx;  brName = "ceiling"; brSide =  1; }
         if(cl1 < eye.v.floorPx && cl2 >= eye.v.floorPx)
           { brLvl = eye.v.floorPx; brName = "floor";   brSide = -1; }
        }

      bool twB = false, twT = false;                                  // T6: double test
      double a02 = 0.2 * atr;
      for(int i=1; i<=6; i++)
         for(int j=i+1; j<=6; j++)
           {
            double rgi = eye.r[i].high - eye.r[i].low;
            double rgj = eye.r[j].high - eye.r[j].low;
            if(rgi <= 0 || rgj <= 0) continue;
            double wLi = MathMin(eye.r[i].open, eye.r[i].close) - eye.r[i].low;
            double wLj = MathMin(eye.r[j].open, eye.r[j].close) - eye.r[j].low;
            double wUi = eye.r[i].high - MathMax(eye.r[i].open, eye.r[i].close);
            double wUj = eye.r[j].high - MathMax(eye.r[j].open, eye.r[j].close);
            if(MathAbs(eye.r[i].low - eye.r[j].low)  <= a02 && wLi >= 0.3*rgi && wLj >= 0.3*rgj)
               twB = true;
            if(MathAbs(eye.r[i].high - eye.r[j].high) <= a02 && wUi >= 0.3*rgi && wUj >= 0.3*rgj)
               twT = true;
           }

      //--- pick the trigger (priority: rejection > engulf > inside > decisive > tweezer)
      string trig = ""; bool bullSide = false, bearSide = false;
      if(trig == "" && hammer)    { trig = "hammer";                bullSide = true;  }
      if(trig == "" && star)      { trig = "star";                  bearSide = true;  }
      if(trig == "" && bullEng)   { trig = "bullish engulfing";     bullSide = true;  }
      if(trig == "" && bearEng)   { trig = "bearish engulfing";     bearSide = true;  }
      if(trig == "" && bullInBr)  { trig = "bullish inside-break";  bullSide = true;  }
      if(trig == "" && bearInBr)  { trig = "bearish inside-break";  bearSide = true;  }
      if(trig == "" && decBull)   { trig = "decisive bull candle";  bullSide = true;  }
      if(trig == "" && decBear)   { trig = "decisive bear candle";  bearSide = true;  }
      if(trig == "" && twB)       { trig = "bottom tweezer";        bullSide = true;  }
      if(trig == "" && twT)       { trig = "top tweezer";           bearSide = true;  }

      //--- locations AT price (stacking counter + watching display)
      int nAt = 0;
      string wname = ""; double wprice = 0;
      for(int i=0; i<nL; i++)
        {
         if(MathAbs(c1 - Lvls[i]) <= HN_AT*atr)
           {
            nAt++;
            if(wname == "") { wname = Lnames[i]; wprice = Lvls[i]; }
           }
        }

      //--- THE COMBINATION LAW: trigger side must match the location's side
      double lvl = 0; string lname = ""; bool matched = false;
      if(trig != "")
        {
         int want = (bullSide ? 1 : -1);
         for(int i=0; i<nL; i++)
           {
            bool sideOK = (Lside[i] == 0 || Lside[i] == want);
            if(sideOK && MathAbs(c1 - Lvls[i]) <= HN_AT*atr)
              { lvl = Lvls[i]; lname = Lnames[i]; matched = true; break; }
           }
        }
      // A higher-priority pattern can be valid on the candle but have no
      // compatible location. In that case test the other existing patterns
      // in their original order instead of silently discarding them.
      if(!matched)
        {
         for(int t=0;t<10 && !matched;t++)
           {
            string candidate=""; int want=0; bool active=false;
            if(t==0) { candidate="hammer"; want=1; active=hammer; }
            if(t==1) { candidate="star"; want=-1; active=star; }
            if(t==2) { candidate="bullish engulfing"; want=1; active=bullEng; }
            if(t==3) { candidate="bearish engulfing"; want=-1; active=bearEng; }
            if(t==4) { candidate="bullish inside-break"; want=1; active=bullInBr; }
            if(t==5) { candidate="bearish inside-break"; want=-1; active=bearInBr; }
            if(t==6) { candidate="decisive bull candle"; want=1; active=decBull; }
            if(t==7) { candidate="decisive bear candle"; want=-1; active=decBear; }
            if(t==8) { candidate="bottom tweezer"; want=1; active=twB; }
            if(t==9) { candidate="top tweezer"; want=-1; active=twT; }
            if(!active) continue;
            for(int i=0;i<nL;i++)
              {
               if((Lside[i]==0 || Lside[i]==want) && MathAbs(c1-Lvls[i])<=HN_AT*atr)
                 {
                  lvl=Lvls[i]; lname=Lnames[i]; matched=true; trig=candidate;
                  bullSide=(want>0); bearSide=(want<0); break;
                 }
              }
           }
        }
      //--- T5 fires at its own cross level (the break IS the location)
      if(!matched && brLvl > 0)
        {
         bool dirOK = (brSide > 0 ? (eye.v.dir >= 0) : (eye.v.dir <= 0));
         if(dirOK)
           {
            lvl = brLvl; lname = brName; matched = true;
            trig = (brSide > 0 ? "bullish break of " + brName : "bearish break of " + brName);
            bullSide = (brSide > 0); bearSide = !bullSide;
           }
        }

      //--- THE FLOW GATE (abb 4.3): momentum triggers (inside-break,
      //    decisive, structure break) need the H4 tide NOT against them;
      //    rejection triggers (pin, engulfing, tweezer) are the pullback
      //    play the FLOW line itself recommends against the tide - allowed.
      if(matched)
        {
         bool momentumTrig = (StringFind(trig, "inside-break") >= 0 ||
                              StringFind(trig, "decisive") >= 0 ||
                              StringFind(trig, "break of") >= 0);
         int tSide = (bullSide ? 1 : -1);
         if(momentumTrig && tide.v.ready && tide.v.dir != 0 && tide.v.dir != tSide)
           {
            matched = false;
            sWatch = "skip: against the H4 tide - pullbacks only (rejections still hunted)";
            cw = CLR_DN;
           }
        }
      //--- cooldown expiry (zone memory, per TF - v5.13: the slot holds
      //    the LIVE forecast's zone and its own n; expiry ends the silence)
      if(coolOn && iBarShift(_Symbol, tf, coolT) > coolBars)
         coolOn = false;

      if(matched)
        {
         //--- THE COOLDOWN LAW (v5.13 FIX-1): the declared zone stays
         //    silent for the forecast's OWN n bars (the fire bar itself
         //    keeps showing FIRED - found by the scenario simulation read)
         int shift = iBarShift(_Symbol, tf, coolT);
         if(coolOn && fireT != eye.r[1].time &&
            MathAbs(c1 - coolLvl) <= HN_AT*atr && shift <= coolBars)
           {
            sEvent = "cooldown: " + DoubleToString(coolLvl, _Digits) + " - " +
                     IntegerToString(coolBars - shift) + " bars left";
            ce = CLR_INFO;
           }
         else
           {
            hasFire = true; fireT = eye.r[1].time; fireLvl = lvl;
            string gr = (nAt >= 2 ? "A" : "B");   // stacked locations grade higher
            string key = tfName + "|" + trig + "|" + DoubleToString(lvl, _Digits) + "|" +
                         TimeToString(eye.r[1].time, TIME_DATE|TIME_MINUTES);
            // T5 wording: the break names its own level ("break of LL") -
            // do not repeat it as a location ("@ LL" would read doubled)
            bool   isBreak = (StringFind(trig, "break of") >= 0);
            string where   = (isBreak ? "" : " @ " + lname);
            if(key != lastKey)                     // journal once per event
              {
               lastKey = key;
               string snap = tfName + " " + eye.v.line + " | " + o1.tfName + " " + o1.v.line +
                             " | " + o2.tfName + " " + o2.v.line;
               Journal_Log("OPPORTUNITY",
                           tfName + ": " + trig +
                           (isBreak ? " " : " at " + lname + " ") +
                           DoubleToString(lvl, _Digits) + " [" + gr + "]",
                           snap);
              }
            fireNow = true; fireTrig = trig; fireBull = bullSide;
            //--- (v5.13) no "- N bars" tail: the silence is the forecast's
            //    OWN n, noted by the decision at declaration - unknown here
            sEvent = "FIRED: " + trig + where + " " +
                     DoubleToString(lvl, _Digits) + " [" + gr + "]";
            ce = (bullSide ? CLR_UP : CLR_DN);
           }
        }
      else if(wname != "" && sWatch == "")   // sWatch=="" guards the FLOW-gate
        {                                    // refusal from being clobbered
         //--- the WAIT: name the location, name the triggers needed
         string dirWord = (eye.v.dir > 0 ? "UP" : (eye.v.dir < 0 ? "DOWN" : "RANGE"));
         string inWord  = (eye.v.dir == 0 ? "edges" :
                           (eye.v.intact ? "intact" : "BROKEN"));
         sWatch = "watching: " + wname + " " + DoubleToString(wprice, _Digits) +
                  " (" + dirWord + ", " + inWord + ")";
         cw = CLR_NEUT;
         if(StringFind(wname, "line") >= 0 || StringFind(wname, "PB zone") >= 0)
            sNeed = "need: rejection / engulfing / inside-break / tweezer";
         else if(StringFind(wname, "ceiling") >= 0 || StringFind(wname, "floor") >= 0)
            sNeed = "need: pin / engulfing / tweezer at the edge";
         else
            sNeed = "need: rejection / break with the verdict";
         cn = CLR_DIM;
        }
      else if(sWatch == "")                  // same guard for the silent state
        {
         sWatch = "no location in play";
         cw = CLR_DIM;
        }
      return(true);
     }
  };

//----------------------------------------------------------------
// the secondary panel rows (header + 1-3 lines per working TF)
//----------------------------------------------------------------
void Hunt_Append(CHunt &h, string &rows[], color &cols[], int &n)
  {
   if(h.sWatch != "") { rows[n] = h.tfName + "  " + h.sWatch; cols[n] = h.cw; n++; }
   if(h.sNeed  != "") { rows[n] = "   " + h.sNeed;            cols[n] = h.cn; n++; }
   if(h.sEvent != "") { rows[n] = h.tfName + "  " + h.sEvent; cols[n] = h.ce; n++; }
  }

int Hunt_SecondaryRows(CHunt &h5, CHunt &h15, CHunt &h30, string &rows[], color &cols[])
  {
   int n = 0;
   rows[n] = "O P P O R T U N I T Y"; cols[n] = CLR_HEAD; n++;
   Hunt_Append(h5,  rows, cols, n);
   Hunt_Append(h15, rows, cols, n);
   Hunt_Append(h30, rows, cols, n);
   return(n);
  }
#endif // HUNT_MQH
