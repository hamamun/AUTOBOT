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
//| CLOSED bars. Simulated touches use newly observed live quotes;  |
//| real trade executions are reconciled with broker state.           |
//| judged (the user's amendment 5: the eye never leaves the chart). |
//|                                                                  |
//| Needs: Perception.mqh (map + verdicts), Hunt.mqh (the fires),    |
//| Journal.mqh (declared here, guarded) - orchestrator includes     |
//| all of these BEFORE this file.                                   |
//+------------------------------------------------------------------+
#ifndef DECISION_MQH
#define DECISION_MQH
#include "Journal.mqh"
#include "Reversal.mqh" // closed-bar integrity helper; Hunt/Perception are included first

#define DC_EXPIRY   10      // plan expiry bars (pending not triggered)
#define DC_SLBUF    0.30    // SL buffer x ATR (behind-calculation, no indicator)
#define DC_RISK     1.0     // risk % of equity per forecast
#define DC_MINROOM  1.0     // room-to-first-structure >= 1R, else refuse
#define DC_REACH    3.0     // initial target cap in ATR; subject to room/cost gates
#define DC_BREATH   2.0     // the story line must stand >= 2 measured bars away (exam: the 0-bar deaths)
#define DC_COVER    3.0     // the target must be >= 3x the round-trip spread cost (exam: must cover)
#define DC_CH_W     12      // chandelier lookback (evidence: 10-14 intraday)
#define DC_CH_K     2.2     // chandelier ATR multiple (evidence: 2.0-2.5)
#define DC_ER_W     12      // Kaufman efficiency ratio window
#define DC_ADX_LVL  25.0    // strength vote threshold
#define DC_ER_LVL   0.30    // cleanliness vote threshold
#define DC_TRLBUF   0.30    // the breath beyond the chandelier line (trail-follow; the SL-buffer philosophy)
#define DC_MINAGE   3       // the swap door: ages 1-2 are protected; first swap at bar 3's close
#define DC_RAT_AT   0.5     // scaled runner arms at a closed +0.5R
#define DC_RAT_K    1.0     // the ratchet wall: 1.0 x ATR behind the best price seen
#define DC_WH_RAIL  0.3     // the health slider's floor: 0.3 x ATR beyond the water mark

// THE PLAN IN PLAIN WORDS (v5.15 - the user's question: "what is ALT?").
// The internal branch codes BASE/ALT are the strategic vocabulary; the
// FACE never prints them. The panel asks this function what the plan
// actually does, so a forecast row can never read like a code word.
//   BASE = act NOW on the trigger's own close (market execution)
//   ALT  = the improving-pullback branch: a limit order that waits for
//          price to come back to the entry level (the re-kiss)
string Decision_BranchWords(string branch)
  {
   if(branch == "ALT")  return("enter on a pullback - limit waits");
   if(branch == "BASE") return("enter now at close - market order");
   return("");
  }

// Stable server fingerprint for terminal-global persistence isolation.
long Decision_ServerHash()
  {
   string server = AccountInfoString(ACCOUNT_SERVER);
   long hash = 2166136261;
   for(int i=0; i<StringLen(server); i++)
      hash = ((hash ^ (long)StringGetCharacter(server, i)) * 16777619) % 4294967296;
   return(hash);
  }

struct SForecast
  {
   bool     live;
   int      dirn;         // +1 buy / -1 sell
   string   branch;       // BASE / ALT
   string   grade;        // A / B / C
   int      votes;
   double   entry, sl, tp, lots, riskDist, oneRmoney, tpMoney;
   double   death;        // the story-death line (the falsifier)
   double   breakoutLevel; // declared T5 level, zero for other triggers
   datetime born;
   long     journalSeq;    // durable ID; 0 means no reliable journal link
   int      durBars;
   bool     trigged;      // ALT: the pending has been touched
   double   birthTp;      // v5.13: the target the forecast declared (the slider's ceiling)
   double   waterMark;    // best observed favorable quote, committed at a bar boundary
   double   markCandidate; // favorable quote observed within the current bar
   datetime markBar;       // forming-bar timestamp of the candidate
   bool     markSeeded;    // initialized from the matched fill/paper entry
   int      birthConf;    // v5.13: the eye's confidence at birth (the exam's baseline)
   int      birthHealth;  // v5.13: the pullback depth at birth
   bool     ratchetOn;    // legacy closed-bar ratchet
   bool     adaptiveBasis, adaptiveArmed, adaptivePaused;
   long     adaptivePid;   // matching broker position identity; zero for paper
   double   adaptiveEntry, adaptiveRisk, adaptiveLots;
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
   datetime historyBar, historyBorn; // last structured bar snapshot in this run
   long historySeq;
   datetime rejectedBar, rejectedBorn; // one off-side observation per bar
   long rejectedSeq;
   datetime tpRejectedBar, tpRejectedBorn; long tpRejectedSeq; string tpRejectedWhy;
   datetime lastWitBar;   // the witness's once-per-bar guard (v5.12: the door under measurement)
   double   lockEntry;    // matched broker fill, or forecast entry in advisor mode; 0 = unavailable
   bool     healthOn;     // v5.13: the health slider input (false = the TP stays the birth target)
   bool     allowNew;     // v5.16: broker identity resolved? gates NEW stories only,
                          // never the lifecycle of the one already running
   bool     adaptiveOn;
   double   adaptiveMinR, adaptiveMaxR, adaptiveCostPoints;
   SForecast f;
   datetime lastFireUsed;    // consumed-fire guard
   int      reversalState, reversalDir;
   bool     reversalActive; // enabled with a fresh post-start closed bar
   datetime reversalBar, reversalRejection, breakoutJournalBar;
   double   adx, pdi, mdi, rsi, er;   // latest instrument readings
   bool     adxReady, rsiReady;       // invalid readings cannot cast a vote

   void Configure(ENUM_TIMEFRAMES a_tf, string a_name, bool a_bypass, bool a_trail, bool a_health)
     {
      tf = a_tf; tfName = a_name; bypassRisk = a_bypass; trailOn = a_trail;
      healthOn = a_health;
      adaptiveOn=false; adaptiveMinR=0.25; adaptiveMaxR=0.50; adaptiveCostPoints=0;
      allowNew = true;
      lockEntry = 0;
      lastEyeDir = 0;
      lastWitBar = 0;
      historyBar = 0; historyBorn = 0; historySeq = 0;
      rejectedBar = 0; rejectedBorn = 0; rejectedSeq = 0;
      tpRejectedBar=0; tpRejectedBorn=0; tpRejectedSeq=0; tpRejectedWhy="";
      ZeroF();
      lastFireUsed = 0;
      reversalState=0; reversalDir=0; reversalActive=false; reversalBar=0; reversalRejection=0; breakoutJournalBar=0;
      hADX = iADX(_Symbol, tf, 14);
      hRSI = iRSI(_Symbol, tf, 14, PRICE_CLOSE);
     }

   void ZeroF()
     {
      f.live = false; f.dirn = 0; f.branch = ""; f.grade = ""; f.votes = 0;
      f.entry = 0; f.sl = 0; f.tp = 0; f.lots = 0; f.riskDist = 0;
      f.oneRmoney = 0; f.tpMoney = 0; f.death = 0; f.breakoutLevel = 0; f.born = 0; f.durBars = 0;
      f.trigged = false; f.line = ""; f.lastEvent = ""; f.treeTxt = "";
      f.voteTxt = ""; f.gateTxt = "";
      f.birthTp = 0; f.waterMark = 0; f.markCandidate=0; f.markBar=0; f.markSeeded=false; f.ratchetOn = false; f.journalSeq = 0;
      f.birthConf = 2; f.birthHealth = 1;
      f.adaptiveBasis=false; f.adaptiveArmed=false; f.adaptivePaused=false;
      f.adaptivePid=0; f.adaptiveEntry=0; f.adaptiveRisk=0; f.adaptiveLots=0;
     }

   // Reject an incomplete/corrupt closed-bar history before calculating
   // votes, breakouts or exit lines. Broker-side SL/TP remain in place.
   bool ValidDecisionBars(CPerception &eye)
     {
      if(eye.n<=DC_ER_W+1 || ArraySize(eye.r)<=DC_ER_W+1 || ArraySize(eye.atr)<2 ||
         !MathIsValidNumber(eye.atr[1]) || eye.atr[1]<=0 || eye.atr[1]==EMPTY_VALUE) return(false);
      for(int i=1;i<=DC_ER_W+1;i++)
         if(!Reversal_ValidCandle(eye.r[i])) return(false);
      return(true);
     }

   //----------------------------------------------------------------
   // instrument readings (closed bars)
   //----------------------------------------------------------------
   void ReadInstruments(CPerception &eye)
     {
      double b0[], b1[], b2[];
      ArraySetAsSeries(b0, true); ArraySetAsSeries(b1, true); ArraySetAsSeries(b2, true);
      adx = 0; pdi = 0; mdi = 0; rsi = 50; er = 0;
      bool a0=(CopyBuffer(hADX, 0, 0, 3, b0) >= 3);
      bool a1=(CopyBuffer(hADX, 1, 0, 3, b1) >= 3);
      bool a2=(CopyBuffer(hADX, 2, 0, 3, b2) >= 3);
      if(a0) adx = b0[1];
      if(a1) pdi = b1[1];
      if(a2) mdi = b2[1];
      adxReady=(a0 && a1 && a2 && MathIsValidNumber(adx) && MathIsValidNumber(pdi) &&
                MathIsValidNumber(mdi) && adx!=EMPTY_VALUE && pdi!=EMPTY_VALUE && mdi!=EMPTY_VALUE &&
                adx>=0 && adx<=100 && pdi>=0 && pdi<=100 && mdi>=0 && mdi<=100);
      double rb[];
      ArraySetAsSeries(rb, true);
      bool rr=(CopyBuffer(hRSI, 0, 0, 3, rb) >= 3);
      if(rr) rsi = rb[1];
      rsiReady=(rr && MathIsValidNumber(rsi) && rsi!=EMPTY_VALUE && rsi>=0 && rsi<=100);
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
      // CopyRates can succeed before one of the indicator buffers does.
      // Never run a restored forecast on an incomplete or stale snapshot;
      // the hands continue to reconcile broker orders independently.
      if(!eye.v.ready || eye.n < 20 || ArraySize(eye.r) < 20 ||
         ArraySize(eye.atr) < 2) return;
      if(!ValidDecisionBars(eye)) return;
      if(clk == CS_CLOSED) return;

      ReadInstruments(eye);
      datetime fireBar = eye.r[1].time;   // the last closed bar (both gates consume it)
      // Withdraw an invalidated story independently of whether a new order
      // is permitted. A rejection at/before birth cannot close its own story.
      // Consume this bar: broker reconciliation/closure must finish before
      // a later opportunity can open a separate opposite forecast.
      if(f.live && reversalState==3 && reversalBar==fireBar &&
         reversalDir==-f.dirn && reversalRejection>f.born)
        {
         lastFireUsed=fireBar;
         Terminate("WITHDRAWN: candle reversal confirmed against forecast");
         return;
        }
      // A T5 breakout is a separate story from a reversal. A close back
      // inside warns; two consecutive post-birth closes back inside, the
      // latest with an opposing body, invalidate that breakout forecast.
      // This never manufactures an opposite forecast or bypasses broker
      // reconciliation. Legacy forecasts without a stored level are left
      // to their existing exits.
      if(reversalActive && f.live && f.breakoutLevel>0 && eye.r[1].time>f.born)
        {
         bool back1=(f.dirn>0 ? eye.r[1].close<f.breakoutLevel : eye.r[1].close>f.breakoutLevel);
         bool back2=(eye.r[2].time>f.born &&
                     (f.dirn>0 ? eye.r[2].close<f.breakoutLevel : eye.r[2].close>f.breakoutLevel));
         bool against=(f.dirn>0 ? eye.r[1].close<eye.r[1].open : eye.r[1].close>eye.r[1].open);
         if(back1 && breakoutJournalBar!=fireBar)
           {
            breakoutJournalBar=fireBar;
            string br[]; Journal_New(br,"BREAKOUT_REVIEW",tfName,Journal_ForecastId(tfName,f.born,f.journalSeq));
            br[J_BAR_TIME]=TimeToString(fireBar,TIME_DATE|TIME_SECONDS);
            br[J_CLOSE]=DoubleToString(eye.r[1].close,_Digits);
            br[J_PHASE]=(back2 && against ? "failed" : "warning");
            br[J_EXTRA]="level="+DoubleToString(f.breakoutLevel,_Digits)+
                        ";previous_inside="+(back2 ? "1":"0")+";opposing_body="+(against ? "1":"0");
            Journal_Emit(br);
           }
         if(back1 && back2 && against)
           {
            lastFireUsed=fireBar;
            Terminate("WITHDRAWN: breakout failed on two closed bars");
            return;
           }
        }
      //--- THE SWAP DOOR (v5.13, the user's law): a REAL reversal - the
      //    FULL pipeline declaring the opposite side - retires the old
      //    story and its order (the hands' born-guard swaps the ticket)
      //    and the fresh contract opens at this same bar close. Ages 1-2
      //    are protected; a REFUSED reversal was never real - the old
      //    story is untouched (the atomic order: declare first, retire
      //    only on success).
      if(f.live && allowNew && hunt.fireNow && hunt.fireT == fireBar && lastFireUsed != fireBar
         && hunt.fireBull != (f.dirn > 0)
         && iBarShift(_Symbol, tf, f.born) >= DC_MINAGE)
        {
         string oldId = f.branch + "/" + f.grade + " @" + DoubleToString(f.entry, _Digits);
         string oldEv = f.lastEvent, oldVote = f.voteTxt, oldGate = f.gateTxt,
                oldTree = f.treeTxt, oldBranch = f.branch;
         int    oldVotes = f.votes; string oldGrade = f.grade;
         lastFireUsed = fireBar;
         if(TryDeclare(eye, hunt))
           {
            Journal_Log("EVENT", tfName + " REVERSED: " + oldId + " retires - the fresh " +
                        f.branch + "/" + f.grade + " takes the story",
                        "the swap door: a real reversal at age >= " + IntegerToString(DC_MINAGE) +
                        " - the born-guard swaps the order");
            Journal_Log("FORECAST", tfName + " declared: " + f.line + " [" +
                        f.branch + "/" + f.grade + " " + IntegerToString(f.votes) +
                        "/5]", f.voteTxt + " | " + f.gateTxt);
            Persist();
           }
         else
           {
            // the reversal was refused - the live contract keeps its true
            // face (branch too: TryDeclare assigns it before the gates run)
            f.lastEvent = oldEv; f.voteTxt = oldVote; f.gateTxt = oldGate;
            f.treeTxt = oldTree; f.votes = oldVotes; f.grade = oldGrade;
            f.branch = oldBranch;
           }
         return;
        }

      //--- declaration: a fire on the last closed bar, not yet consumed
      if(!f.live && allowNew && hunt.fireNow && hunt.fireT == fireBar && lastFireUsed != fireBar)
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
   // A favorable zone is no longer treated as an untouched obstacle when a
   // later closed candle has already closed through it by the tolerance.
   bool TargetZoneIntact(CPerception &eye, int dirn, double level, int newest, double tolerance)
     {
      if(newest<1 || newest>=eye.n || level<=0 || !MathIsValidNumber(level) || level==EMPTY_VALUE ||
         !Reversal_ValidCandle(eye.r[newest])) return(false);
      for(int k=1;k<newest;k++)
        {
         if(!Reversal_ValidCandle(eye.r[k])) return(false);
         if((dirn>0 && eye.r[k].close>level+tolerance) ||
            (dirn<0 && eye.r[k].close<level-tolerance)) return(false);
        }
      return(true);
     }

   // One conservative target from the nearest confirmed swing or repeated
   // wick rejection, capped by reach. Candle/chart prices and executable
   // prices differ on BID vs LAST charts; current spread is only an estimate.
   bool SelectBirthTarget(CPerception &eye, int dirn, double entry, double atr,
                          double &tp, bool &reachUsed, string &kind, double &zone, string &reason)
     {
      tp=0; zone=0; kind=""; reason=""; reachUsed=false;
      if((dirn!=1 && dirn!=-1) || !MathIsValidNumber(entry) || entry<=0 ||
         !MathIsValidNumber(atr) || atr<=0 || entry==EMPTY_VALUE || atr==EMPTY_VALUE ||
         eye.n<20 || ArraySize(eye.r)<eye.n)
        { reason="invalid candle or entry data"; return(false); }
      double tick=SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_SIZE);
      MqlTick q; long chartMode=0;
      if(!MathIsValidNumber(tick) || tick<=0 || tick==EMPTY_VALUE ||
         !SymbolInfoTick(_Symbol,q) || !MathIsValidNumber(q.bid) || !MathIsValidNumber(q.ask) ||
         q.bid<=0 || q.ask<=0 || q.bid>q.ask || q.bid==EMPTY_VALUE || q.ask==EMPTY_VALUE ||
         !SymbolInfoInteger(_Symbol,SYMBOL_CHART_MODE,chartMode))
        { reason="tick size, quote or chart basis unavailable"; return(false); }
      double shift=0;
      if(chartMode==SYMBOL_CHART_MODE_BID) shift=(dirn>0 ? 0 : q.ask-q.bid);
      else if(chartMode==SYMBOL_CHART_MODE_LAST && MathIsValidNumber(q.last) &&
              q.last>0 && q.last!=EMPTY_VALUE)
         shift=(dirn>0 ? q.bid-q.last : q.ask-q.last);
      else { reason="unsupported or unavailable chart price basis"; return(false); }
      int limit=(int)MathMin(60,eye.n-1);
      for(int i=1;i<=limit;i++)
         if(!Reversal_ValidCandle(eye.r[i]))
           { reason="invalid target lookback candle"; return(false); }
      double tolerance=MathMax(2.0*tick,0.10*atr);
      int count=(dirn>0 ? eye.nHi : eye.nLo);
      if(count<0 || count>PC_SWING_MAX) { reason="invalid swing map"; return(false); }
      for(int i=0;i<count;i++)
        {
         double level=(dirn>0 ? eye.swHiP[i] : eye.swLoP[i]);
         int bar=(dirn>0 ? eye.swHiB[i] : eye.swLoB[i]);
         if(!MathIsValidNumber(level) || level<=0 || level==EMPTY_VALUE || bar<3 || bar>=eye.n)
           { reason="invalid swing data"; return(false); }
         // Compare the zone to entry on the same executable-price basis;
         // LAST and SELL BID charts can have a nonzero conversion shift.
         if((level+shift-entry)*dirn<=0) continue;
         for(int k=1;k<=bar;k++)
            if(!Reversal_ValidCandle(eye.r[k]))
              { reason="invalid candle before target swing"; return(false); }
         if(!TargetZoneIntact(eye,dirn,level,bar,tolerance)) continue;
         if(zone<=0 || (level-zone)*dirn<0) { zone=level; kind="swing"; }
        }
      // Two distinct closed rejection candles separated by at least one bar;
      // wick >=30% of each range and levels within 0.1 ATR or two ticks.
      for(int i=1;i<=limit;i++)
        {
         double range=eye.r[i].high-eye.r[i].low;
         double wick=(dirn>0 ? eye.r[i].high-MathMax(eye.r[i].open,eye.r[i].close)
                             : MathMin(eye.r[i].open,eye.r[i].close)-eye.r[i].low);
         if(range<=0 || wick<0.30*range) continue;
         double a=(dirn>0 ? eye.r[i].high : eye.r[i].low);
         for(int j=i+2;j<=limit;j++)
           {
            double range2=eye.r[j].high-eye.r[j].low;
            double wick2=(dirn>0 ? eye.r[j].high-MathMax(eye.r[j].open,eye.r[j].close)
                                : MathMin(eye.r[j].open,eye.r[j].close)-eye.r[j].low);
            double b=(dirn>0 ? eye.r[j].high : eye.r[j].low);
            if(range2<=0 || wick2<0.30*range2 || MathAbs(a-b)>tolerance) continue;
            double level=(dirn>0 ? MathMin(a,b) : MathMax(a,b));
            // Both touches must belong to an unbroken zone. A close
            // through it between the touches invalidates the older touch.
            if((level+shift-entry)*dirn<=0 || !TargetZoneIntact(eye,dirn,level,j,tolerance)) continue;
            if(zone<=0 || (level-zone)*dirn<0) { zone=level; kind="wick cluster"; }
           }
        }
      double reach=entry+dirn*DC_REACH*atr;
      if(!MathIsValidNumber(reach) || reach<=0) { reason="invalid ATR reach"; return(false); }
      double target=reach; reachUsed=true;
      if(zone>0)
        {
         double before=zone+shift-dirn*tick;
         if(!MathIsValidNumber(before) || before<=0 || (before-entry)*dirn<=0)
           { reason="nearest zone leaves no executable room"; return(false); }
         if((before-entry)*dirn < (reach-entry)*dirn)
           { target=before; reachUsed=false; }
        }
      // Round toward entry so the target never extends beyond the cap/zone.
      double units=(dirn>0 ? MathFloor(target/tick+1e-9) : MathCeil(target/tick-1e-9));
      tp=NormalizeDouble(units*tick,_Digits);
      if(!MathIsValidNumber(tp) || tp<=0 || (tp-entry)*dirn<=0)
        { reason="target rounding leaves no favorable room"; return(false); }
      if(reachUsed) kind="ATR reach";
      return(true);
     }

   // Preserve the existing score and back-and-forth slider, but only return
   // a tick-aligned TP satisfying the birth ceiling, watermark floor and
   // current broker-distance constraint simultaneously. Never invent a fill.
   bool ConstrainHealthTarget(int dirn, double birth, double floorPx, double score,
                              double &want, string &reason)
     {
      want=0; reason=""; double tick=SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_SIZE);
      MqlTick q;
      if((dirn!=1 && dirn!=-1) || !MathIsValidNumber(birth) || !MathIsValidNumber(floorPx) ||
         !MathIsValidNumber(score) || birth<=0 || floorPx<=0 || birth==EMPTY_VALUE || floorPx==EMPTY_VALUE ||
         score<0 || score>100 || _Point<=0 ||
         !MathIsValidNumber(tick) || tick<=0 || tick==EMPTY_VALUE || !SymbolInfoTick(_Symbol,q) ||
         !MathIsValidNumber(q.bid) || !MathIsValidNumber(q.ask) || q.bid<=0 || q.ask<=0 ||
         q.bid>q.ask || q.bid==EMPTY_VALUE || q.ask==EMPTY_VALUE)
        { reason="invalid target data or quote"; return(false); }
      long stops=0, freeze=0;
      if(!SymbolInfoInteger(_Symbol,SYMBOL_TRADE_STOPS_LEVEL,stops) ||
         !SymbolInfoInteger(_Symbol,SYMBOL_TRADE_FREEZE_LEVEL,freeze) || stops<0 || freeze<0)
        { reason="broker distance unavailable"; return(false); }
      double distance=MathMax((double)stops,(double)freeze)*_Point+tick;
      double low=(dirn>0 ? floorPx : birth);
      double high=(dirn>0 ? birth : floorPx);
      double first=MathCeil(low/tick-1e-9), last=MathFloor(high/tick+1e-9);
      if(!MathIsValidNumber(first) || !MathIsValidNumber(last) || first>last)
        { reason="watermark floor conflicts with birth target"; return(false); }
      double raw=floorPx+(birth-floorPx)*score/100.0;
      double rounded=MathFloor(raw/tick+0.5);
      rounded=MathMin(MathMax(rounded,first),last);
      want=NormalizeDouble(rounded*tick,_Digits);
      if(!MathIsValidNumber(want) || want<=0) { reason="invalid rounded target"; return(false); }
      // Do not push TP away merely to chase current price. Keep the last
      // accepted target until the requested target is safely placeable.
      if((dirn>0 && want<=q.bid+distance) || (dirn<0 && want>=q.ask-distance))
        { reason="proposed target too close to current price"; want=0; return(false); }
      return(true);
     }

   bool TryDeclare(CPerception &eye, CHunt &hunt)
     {
      f.lastEvent = ""; f.voteTxt = ""; f.gateTxt = ""; f.votes = 0; f.grade = "";
      double atr = (eye.atr[1] > 0 ? eye.atr[1] : _Point);
      double c1 = eye.r[1].close;
      bool bull = hunt.fireBull;
      int dirn = (bull ? 1 : -1);

      //--- votes (5 instruments, each for/against the fire's story)
      bool vVol   = (eye.volAvg > 0 && (double)eye.r[1].tick_volume >= 1.2*eye.volAvg);
      bool vADX   = (adxReady && adx > DC_ADX_LVL && (bull ? pdi > mdi : mdi > pdi));
      bool vER    = (er >= DC_ER_LVL);
      bool vEMA   = (eye.v.dir == dirn);
      bool vRSI   = (rsiReady && (bull ? rsi <= 35 : rsi >= 65));   // exhaustion at edges
      int votes = (vVol?1:0) + (vADX?1:0) + (vER?1:0) + (vEMA?1:0) + (vRSI?1:0);
      f.voteTxt = "vol " + (vVol?"PASS":"FAIL") + " adx " +
                  (adxReady ? (vADX?"PASS":"FAIL") : "UNAVAILABLE") +
                  " er " + (vER?"PASS":"FAIL") + " ema " + (vEMA?"PASS":"FAIL") +
                  " rsi " + (rsiReady ? (vRSI?"PASS":"FAIL") : "UNAVAILABLE");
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
                        StringFind(hunt.fireTrig, "tweezer") >= 0 ||
                        StringFind(hunt.fireTrig, "reversal rejection") >= 0);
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

      // One conservative, tick-aligned target: nearest intact candle zone
      // or a 3 ATR cap. A near obstacle is never skipped to meet 1R.
      double tp=0, targetZone=0;
      bool tpReach=false;
      string targetKind="", targetReason="";
      if(!SelectBirthTarget(eye,dirn,entry,atr,tp,tpReach,targetKind,targetZone,targetReason))
        { f.lastEvent="refused: target unavailable - "+targetReason; return(false); }
      if((tp-entry)*dirn < DC_MINROOM*risk)
        {
         f.lastEvent = "refused: no room to breathe (" +
                       DoubleToString((tp-entry)*dirn/risk, 1) + "R < 1R)";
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
      if(!MathIsValidNumber(tSize) || !MathIsValidNumber(tVal) ||
         !MathIsValidNumber(vMin) || !MathIsValidNumber(vMax) || !MathIsValidNumber(vStep) ||
         tSize<=0 || tVal<=0 || vMin<=0 || vMax<vMin || vStep<=0 ||
         tSize==EMPTY_VALUE || tVal==EMPTY_VALUE || vMin==EMPTY_VALUE ||
         vMax==EMPTY_VALUE || vStep==EMPTY_VALUE)
        { f.lastEvent = "refused: tick or volume facts unavailable"; return(false); }
      double equity=AccountInfoDouble(ACCOUNT_EQUITY);
      double lossPerLot = risk / tSize * tVal;
      double riskMoney = equity * DC_RISK / 100.0;
      if(!MathIsValidNumber(equity) || equity<=0 || equity==EMPTY_VALUE ||
         !MathIsValidNumber(lossPerLot) || lossPerLot<=0 || !MathIsValidNumber(riskMoney) || riskMoney<=0)
        { f.lastEvent="refused: account or risk facts unavailable"; return(false); }
      double lots = MathFloor(riskMoney / lossPerLot / vStep) * vStep;
      if(!MathIsValidNumber(lots)) { f.lastEvent="refused: invalid lot calculation"; return(false); }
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
            byPct = vMin * lossPerLot / equity * 100.0;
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
      int dur = 2*(int)MathCeil(MathAbs(tp-entry)/atr - 1e-9); // target and cooldown remain coupled
      if(dur < 3) dur = 3;

      //--- declare (votes + grade were stored when the jury voted)
      f.live = true; f.dirn = dirn;
      lastEyeDir = eye.v.dir;               // the WITHDRAWN door watches flips from here
      f.trigged = (f.branch == "BASE");   // BASE is live at the close; ALT waits
      f.entry = entry; f.sl = sl; f.tp = tp; f.lots = lots;
      f.riskDist = risk; f.oneRmoney = oneRm; f.tpMoney = tpM;
      f.death = death; f.born = hunt.fireT; f.durBars = dur;
      f.breakoutLevel = (StringFind(hunt.fireTrig,"break of")>=0 ? hunt.fireLvl : 0);
      breakoutJournalBar=0;
      f.gateTxt = "room " + DoubleToString(MathAbs(entry-tp)/risk, 1) + "R" +
                  " | target: " + targetKind +
                  (targetZone>0 ? " zone " + DoubleToString(targetZone,_Digits) : "") +
                  " | lot: " + (riskBy ? "BYPASSED min " + DoubleToString(lots, 2) +
                                 " = " + DoubleToString(byPct, 1) + "% eq (user)" :
                                 (minForced ? "broker minimum (1% holds)" : "1% risk ok"));
      int svLeft = Clock_SecondsLeft();                  // 5.3(b): the horizon
      if(svLeft > 0 && dur*PeriodSeconds(tf) > svLeft)   // vs the session, words only
         f.gateTxt += " | horizon past today's close";
      ComposeLine();
      f.lastEvent = "declared " + f.grade + " " + IntegerToString(f.votes) + "/5 - " +
                    (riskBy ? "BYPASSED " + DoubleToString(byPct, 1) + "% eq" : f.gateTxt);
      //--- the birth record (v5.13): the slider's ceiling and baselines,
      //    the water mark's seed - and the zone's own clock (FIX-1: the
      //    cooldown IS the forecast's n bars, from the fire bar)
      f.birthTp = tp;
      f.birthConf = eye.v.conf;
      f.birthHealth = eye.v.health;
      f.waterMark = entry;  // never seed with the pre-entry signal candle
      f.markCandidate=0; f.markBar=0; f.markSeeded=false;
      f.ratchetOn = false;
      f.adaptiveBasis=false; f.adaptiveArmed=false; f.adaptivePaused=false;
      f.adaptivePid=0; f.adaptiveEntry=0; f.adaptiveRisk=0; f.adaptiveLots=0;
      hunt.NoteForecast(hunt.fireLvl, dur);
      f.journalSeq=Journal_NextForecastSeq(tfName);
      JournalForecastData();
      return(true);
     }

   // Structured records are observational only; they never select trades.
   void JournalForecastData()
     {
      string r[]; string id=Journal_ForecastId(tfName,f.born,f.journalSeq);
      Journal_New(r,"FORECAST_DATA",tfName,id);
      r[J_EVENT_KEY]="FORECAST:"+id; r[J_SETTINGS]=g_journalSettings;
      r[J_DIRECTION]=(f.dirn>0 ? "BUY" : "SELL"); r[J_BRANCH]=f.branch;
      r[J_VOTES]=IntegerToString(f.votes); r[J_ENTRY]=DoubleToString(f.entry,_Digits);
      r[J_LOTS]=DoubleToString(f.lots,8); r[J_BIRTH_SL]=DoubleToString(f.sl,_Digits);
      r[J_BIRTH_TP]=DoubleToString(f.birthTp,_Digits); r[J_RISK]=DoubleToString(f.riskDist,_Digits);
      r[J_DURATION]=IntegerToString(f.durBars); r[J_EXTRA]=f.voteTxt+" | "+f.gateTxt+
         ";ema_label=trend-verdict-match;adx="+(adxReady ? DoubleToString(adx,2) : "unavailable")+
         ";pdi="+(adxReady ? DoubleToString(pdi,2) : "unavailable")+
         ";mdi="+(adxReady ? DoubleToString(mdi,2) : "unavailable")+
         ";rsi="+(rsiReady ? DoubleToString(rsi,2) : "unavailable")+
         ";er="+DoubleToString(er,4);
      r[J_HEALTH_ON]=(healthOn ? "1":"0"); r[J_TRAIL_ON]=(trailOn ? "1":"0");
      Journal_Emit(r);
     }

   void JournalBarData(CPerception &eye, int age, double atr, double c1)
     {
      if(f.born==historyBorn && f.journalSeq==historySeq && eye.r[1].time==historyBar) return;
      historyBorn=f.born; historySeq=f.journalSeq; historyBar=eye.r[1].time;
      string id=Journal_ForecastId(tfName,f.born,f.journalSeq);
      string r[]; Journal_New(r,"BAR_SNAPSHOT",tfName,id);
      r[J_EVENT_KEY]="BAR:"+id+":"+IntegerToString((long)eye.r[1].time);
      r[J_BAR_TIME]=TimeToString(eye.r[1].time,TIME_DATE|TIME_SECONDS);
      r[J_CLOSE]=DoubleToString(c1,_Digits); r[J_HIGH]=DoubleToString(eye.r[1].high,_Digits);
      r[J_LOW]=DoubleToString(eye.r[1].low,_Digits); r[J_ATR]=DoubleToString(atr,_Digits);
      r[J_WATER]=DoubleToString(f.waterMark,_Digits); r[J_OLD_SL]=DoubleToString(f.sl,_Digits);
      r[J_OLD_TP]=DoubleToString(f.tp,_Digits); r[J_BIRTH_TP]=DoubleToString(f.birthTp,_Digits);
      r[J_BID]=Journal_Quote(SymbolInfoDouble(_Symbol,SYMBOL_BID));
      r[J_ASK]=Journal_Quote(SymbolInfoDouble(_Symbol,SYMBOL_ASK));
      double ch=Chandelier(eye,f.dirn);
      r[J_CHANDELIER]=DoubleToString(ch,_Digits);
      r[J_STOP_CANDIDATE]=DoubleToString(f.dirn>0 ? ch-DC_TRLBUF*atr : ch+DC_TRLBUF*atr,_Digits);
      if(!adaptiveOn && f.ratchetOn && f.waterMark>0)
         r[J_RATCHET]=DoubleToString(f.dirn>0 ? f.waterMark-DC_RAT_K*atr : f.waterMark+DC_RAT_K*atr,_Digits);
      r[J_AGE]=IntegerToString(age); r[J_DURATION]=IntegerToString(f.durBars);
      r[J_HEALTH_ON]=(healthOn ? "1":"0"); r[J_TRAIL_ON]=(trailOn ? "1":"0");
      r[J_TRIGGERED]=(f.trigged ? "1":"0");
      r[J_PHASE]="bar observation before exit checks; calculated TP may not be applied";
      if(eye.atr[1]<=0) r[J_EXTRA]="ATR unavailable; calculation uses one point fallback";
      if(healthOn && f.trigged && f.birthTp>0 && f.waterMark>0)
        {
         // v5.17 (B-1): a negative age here produced an age component
         // ABOVE 100 and a score outside its own range. Clamp at zero:
         // the raw -1 is honestly journaled elsewhere (J_AGE).
         int ageL=(age<0 ? 0 : (age<f.durBars ? age:f.durBars));
         double conf=(eye.v.conf==2 ? 100.0 : (eye.v.conf==1 ? 50.0:0.0));
         double health=(eye.v.health==0 ? 100.0 : (eye.v.health==1 ? 50.0:0.0));
         double intact=(eye.v.intact ? 100.0:0.0);
         double agePart=100.0*(1.0-(double)ageL/(double)MathMax(f.durBars,1));
         double score=(conf+health+intact+agePart)/4.0;
         double floorPx=f.waterMark+f.dirn*DC_WH_RAIL*atr;
         double want=0; string reason="";
         r[J_CONF_PART]=DoubleToString(conf,2); r[J_HEALTH_PART]=DoubleToString(health,2);
         r[J_INTACT_PART]=DoubleToString(intact,2); r[J_AGE_PART]=DoubleToString(agePart,2);
         r[J_HEALTH_SCORE]=DoubleToString(score,2); r[J_TP_FLOOR]=DoubleToString(floorPx,_Digits);
         bool healthValid=(eye.v.conf>=0 && eye.v.conf<=2 && eye.v.health>=0 && eye.v.health<=2);
         if(age>=0 && healthValid && ConstrainHealthTarget(f.dirn,f.birthTp,floorPx,score,want,reason))
            r[J_WANT_TP]=DoubleToString(want,_Digits);
         else r[J_EXTRA]="TP proposal unavailable: "+(age<0 ? "forecast age unavailable" :
                                                     (!healthValid ? "invalid health data" : reason));
        }
      Journal_Emit(r);
     }

   string SR(double v)   // the honest R sign: "+0.87R", "-0.50R", "0.00R" - never "+-0.00R"
     {
      if(v > 0.005)  return("+" + DoubleToString(v, 2));
      if(v < -0.005) return(DoubleToString(v, 2));
      return("0.00");
     }

   // Accumulate only executable quotes observed after the position/paper
   // entry was known. Commit the preceding bar's observations on a later
   // bar, preserving the closed-bar health/trail cadence. An offline gap
   // remains unobserved; no candle extreme is invented to fill it.
   void ObserveWatermark(const MqlTick &tick, datetime bar)
     {
      if(!f.live || !f.trigged || bar<=0 || tick.bid<=0 || tick.ask<=0 ||
         tick.bid>tick.ask || !MathIsValidNumber(tick.bid) || !MathIsValidNumber(tick.ask) ||
         tick.bid==EMPTY_VALUE || tick.ask==EMPTY_VALUE) return;
      if(!f.markSeeded)
        {
         if(lockEntry<=0 || !MathIsValidNumber(lockEntry) || lockEntry==EMPTY_VALUE) return;
         f.waterMark=lockEntry; f.markSeeded=true;
        }
      if(f.markBar>0 && bar<f.markBar) return;
      if(f.markBar>0 && bar>f.markBar && f.markCandidate>0)
        {
         if(f.dirn>0 && f.markCandidate>f.waterMark) f.waterMark=f.markCandidate;
         if(f.dirn<0 && (f.waterMark<=0 || f.markCandidate<f.waterMark)) f.waterMark=f.markCandidate;
         f.markCandidate=0;
        }
      f.markBar=bar;
      double px=(f.dirn>0 ? tick.bid : tick.ask);
      if(f.markCandidate<=0 || (f.dirn>0 && px>f.markCandidate) ||
         (f.dirn<0 && px<f.markCandidate)) f.markCandidate=px;
     }

   // Capture the real entry and stop when a position is first matched, not
   // after a stop walk. A missing/corrupt basis cannot manufacture an R.
   void CaptureAdaptiveBasis(long pid, double entry, double stop, double lots)
     {
      if(!adaptiveOn || !trailOn || !f.live || f.adaptiveBasis || f.adaptivePaused) return;
      if(pid<0 || pid>9007199254740991 || !MathIsValidNumber(entry) ||
         !MathIsValidNumber(stop) || !MathIsValidNumber(lots) ||
         entry<=0 || stop<=0 || lots<=0 || entry==EMPTY_VALUE || stop==EMPTY_VALUE ||
         !MathIsValidNumber(entry-stop) || (f.dirn!=1 && f.dirn!=-1) ||
         (f.dirn>0 ? stop>=entry : stop<=entry))
        {
         f.adaptivePaused=true;
         Journal_Log("SYSTEM",tfName+" adaptive trail paused: initial risk unavailable",
                     "manual review; no original risk was inferred");
         Persist(); return;
        }
      f.adaptiveBasis=true; f.adaptivePid=pid; f.adaptiveEntry=entry;
      f.adaptiveRisk=MathAbs(entry-stop); f.adaptiveLots=lots;
      Journal_Log("SYSTEM",tfName+" adaptive trail basis recorded",
                  "entry="+DoubleToString(entry,_Digits)+"; initial stop="+
                  DoubleToString(stop,_Digits)+"; risk="+DoubleToString(f.adaptiveRisk,_Digits));
      Persist();
     }

   // Closed-candle directional health selects an R trigger and ATR room.
   // Quotes are price facts only. The existing chandelier and every exit
   // are evaluated first by Update; this may only improve the forecast stop.
   void AdaptiveTrail(CPerception &eye, const MqlTick &tick, long pid, double entry, double lots)
     {
      if(!adaptiveOn || !trailOn || !f.live || !f.trigged || !f.adaptiveBasis ||
         f.adaptivePaused || !f.markSeeded || !eye.v.ready || !ValidDecisionBars(eye)) return;
      if(pid!=f.adaptivePid || !MathIsValidNumber(entry) || !MathIsValidNumber(lots) ||
         entry<=0 || lots<=0 || MathAbs(entry-f.adaptiveEntry)>_Point/2 ||
         MathAbs(lots-f.adaptiveLots)>1e-8)
        {
         f.adaptivePaused=true;
         Journal_Log("SYSTEM",tfName+" adaptive trail paused: position changed",
                     "entry, position or volume differs from original basis; manual review");
         Persist(); return;
        }
      if(tick.bid<=0 || tick.ask<=0 || tick.bid>tick.ask ||
         !MathIsValidNumber(tick.bid) || !MathIsValidNumber(tick.ask) ||
         tick.bid==EMPTY_VALUE || tick.ask==EMPTY_VALUE) return;
      double ts=SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_SIZE);
      if(!MathIsValidNumber(ts) || ts<=0 || ts==EMPTY_VALUE || f.adaptiveRisk<=0) return;
      double atr=eye.atr[1];
      if(eye.v.conf<0 || eye.v.conf>2 || eye.v.health<0 || eye.v.health>2 ||
         eye.v.dir<-1 || eye.v.dir>1) return;
      // Only an aligned trend can receive the benefit of a strong rating.
      // Age is intentionally not a component of this protection score.
      double h=0;
      if(eye.v.dir==f.dirn && eye.v.conf>=0 && eye.v.conf<=2 &&
         eye.v.health>=0 && eye.v.health<=2)
        {
         double conf=(double)eye.v.conf/2.0;
         double pull=(double)(2-eye.v.health)/2.0;
         h=(conf+pull+(eye.v.intact ? 1.0 : 0.0))/3.0;
        }
      double trigger=adaptiveMinR+(adaptiveMaxR-adaptiveMinR)*h;
      double room=atr*(0.6+0.4*h);
      if(!MathIsValidNumber(trigger) || !MathIsValidNumber(room) || room<=0 ||
         !MathIsValidNumber(f.adaptiveRisk) || f.adaptiveRisk<=0) return;
      double px=(f.dirn>0 ? tick.bid : tick.ask);
      double progress=(px-f.adaptiveEntry)*f.dirn/f.adaptiveRisk;
      if(!f.adaptiveArmed && progress<trigger) return;
      double best=px;
      if(f.waterMark>0 && MathIsValidNumber(f.waterMark) && f.waterMark!=EMPTY_VALUE)
         best=(f.dirn>0 ? MathMax(best,f.waterMark) : MathMin(best,f.waterMark));
      if(f.markCandidate>0 && MathIsValidNumber(f.markCandidate) && f.markCandidate!=EMPTY_VALUE)
         best=(f.dirn>0 ? MathMax(best,f.markCandidate) : MathMin(best,f.markCandidate));
      double cost=adaptiveCostPoints*_Point; // user estimate; spread already reflected in exit quote
      double lock=f.adaptiveEntry+f.dirn*cost;
      if(!MathIsValidNumber(cost) || !MathIsValidNumber(lock) || !MathIsValidNumber(best)) return;
      lock=(f.dirn>0 ? MathCeil(lock/ts)*ts : MathFloor(lock/ts)*ts);
      double wall=best-f.dirn*room;
      if(!MathIsValidNumber(wall) || !MathIsValidNumber(lock)) return;
      wall=(f.dirn>0 ? MathFloor(wall/ts)*ts : MathCeil(wall/ts)*ts);
      double want=(f.dirn>0 ? MathMax(lock,wall) : MathMin(lock,wall));
      want=NormalizeDouble(want,_Digits);
      long stopLevel=SymbolInfoInteger(_Symbol,SYMBOL_TRADE_STOPS_LEVEL);
      long freezeLevel=SymbolInfoInteger(_Symbol,SYMBOL_TRADE_FREEZE_LEVEL);
      if(stopLevel<0 || freezeLevel<0) return;
      double rail=MathMax((double)stopLevel,(double)freezeLevel)*_Point+ts;
      // A retracement can make the peak-based wall off-side while the
      // separate entry lock remains valid. Try that lock independently.
      if((f.dirn>0 && want>=px-rail) || (f.dirn<0 && want<=px+rail))
         want=NormalizeDouble(lock,_Digits);
      if((f.dirn>0 && want>=px-rail) || (f.dirn<0 && want<=px+rail)) return;
      if(!f.adaptiveArmed)
        {
         f.adaptiveArmed=true;
         Journal_Log("SYSTEM",tfName+" adaptive trail armed at "+SR(progress)+"R",
                     "threshold="+DoubleToString(trigger,3)+"R; health="+DoubleToString(h,3)+
                     "; ATR room="+DoubleToString(room,_Digits)+"; stop is a proposal until broker confirmation");
         Persist();
        }
      bool better=(f.dirn>0 ? want>f.sl : want<f.sl);
      // Limit repeated requests from tiny quote changes, except the first
      // move to entry/cost coverage, which should not wait for a step.
      bool needsLock=(f.dirn>0 ? f.sl<lock : f.sl>lock);
      if(!better || (!needsLock && MathAbs(want-f.sl)<MathMax(ts,0.05*atr))) return;
      string jr[]; Journal_New(jr,"SL_PROPOSAL",tfName,Journal_ForecastId(tfName,f.born,f.journalSeq));
      jr[J_OLD_SL]=DoubleToString(f.sl,_Digits); jr[J_WANT_SL]=DoubleToString(want,_Digits);
      jr[J_STOP_CANDIDATE]=DoubleToString(wall,_Digits); jr[J_ATR]=DoubleToString(atr,_Digits);
      jr[J_WATER]=DoubleToString(best,_Digits); jr[J_BID]=Journal_Quote(tick.bid); jr[J_ASK]=Journal_Quote(tick.ask);
      jr[J_PHASE]="adaptive forecast proposal; broker not yet confirmed";
      jr[J_EXTRA]="health="+DoubleToString(h,3)+";trigger_R="+DoubleToString(trigger,3)+
                  ";progress_R="+DoubleToString(progress,3)+";risk="+DoubleToString(f.adaptiveRisk,_Digits)+
                  ";cost_points="+DoubleToString(adaptiveCostPoints,1);
      Journal_Emit(jr);
      f.sl=want; ComposeLine(); Persist();
     }

   // Advisor-only touch observations use the executable quote *now*, never
   // a candle extreme that could predate the forecast or a moved stop.
   // Call before closed-bar changes, so this quote cannot touch a level
   // that will be installed later in this same event.
   void ObservePaperTick(const MqlTick &tick)
     {
      if(!f.live || tick.bid<=0 || tick.ask<=0 || tick.bid>tick.ask ||
         !MathIsValidNumber(tick.bid) || !MathIsValidNumber(tick.ask) ||
         tick.bid==EMPTY_VALUE || tick.ask==EMPTY_VALUE) return;
      // v5.17 (audit B-6): "a price" must mean ONE thing in this build. The
      // hands refuse a quote older than HD_QUOTE_MAX_AGE; the advisor path
      // accepted any sane bid/ask, so a frozen feed could still fire a
      // simulated stop against a ten-minute-old tick - terminating a
      // forecast on evidence the money path would have rejected outright.
      datetime pNow = TimeCurrent();
      if(tick.time > 0 && pNow > 0)
        {
         long pAge = (long)pNow - (long)tick.time;
         if(pAge > 60 || pAge < -60) return;   // stale, or a server/terminal skew
        }
      if(f.branch == "ALT" && !f.trigged)
        {
         if((f.dirn > 0 && tick.ask <= f.entry) ||
            (f.dirn < 0 && tick.bid >= f.entry))
           {
            f.trigged = true; f.waterMark = f.entry;
            f.lastEvent = "SIMULATED trigger at pending - quote observed";
            Journal_Log("EVENT", tfName + " " + f.lastEvent,
                        "advisor-only observation; not a broker fill");
            Persist();
           }
         return; // do not invent an entry and exit ordering within one tick
        }
      if(!f.trigged) return;
      double px = (f.dirn > 0 ? tick.bid : tick.ask);
      if(f.sl > 0 && (f.dirn > 0 ? px <= f.sl : px >= f.sl))
        {
         double wallR = (f.riskDist > 0 ? (f.sl-f.entry)*f.dirn/f.riskDist : -1.0);
         Terminate("SIMULATED stop observed at " + DoubleToString(px, _Digits) +
                   " (wall " + SR(wallR) + "R)");
         return;
        }
      if(f.tp > 0 && (f.dirn > 0 ? px >= f.tp : px <= f.tp))
         Terminate("SIMULATED target observed at " + DoubleToString(px, _Digits));
     }

   //----------------------------------------------------------------
   // THE LIVE EYE - withdrawal, touches, exits, expiry, running state
   //----------------------------------------------------------------
   void RunLive(CPerception &eye)
     {
      if(!eye.v.ready || eye.n < 20 || ArraySize(eye.r) < 20 ||
         ArraySize(eye.atr) < 2) return;
      if(!ValidDecisionBars(eye)) return;
      double atr = (eye.atr[1] > 0 ? eye.atr[1] : _Point);
      int age = iBarShift(_Symbol, tf, f.born);
      // v5.17 (audit B-1): iBarShift returns -1 when the birth predates the
      // loaded history (M5 holds PC_BARS_WANT=420 bars, ~1.5 days). A -1
      // silently disabled BOTH clocks - TIME UP (`-1 >= n` is never true)
      // and the half-life EXPIRY (`-2 >= n` never) - and made the health
      // slider's age component exceed 100. A forecast restored across a
      // weekend therefore ran forever with two of its five doors dead.
      // A birth older than the map is not "young": it has outlived every
      // horizon this EA can declare. The doors read `ageClock`; the journal
      // keeps the honest -1 so the record never invents a bar count.
      bool ageOut  = (age < 0);
      int  ageClock = (ageOut ? eye.n : age);   // past every plan's horizon
      double c1 = eye.r[1].close;
      // THE HONEST R (the user's screenshot: panel -1.21R vs terminal +$18.17
      // on the same trade - the operands were inverted since v5.00; the
      // PRICE doors were never affected, only every displayed R number)
      double curR = (f.riskDist > 0 ? (c1 - f.entry)*f.dirn/f.riskDist : 0);

      // The mark is committed from actually observed in-trade quotes at
      // bar boundaries by ObserveWatermark; candle highs/lows can include
      // prices before an entry or a pending fill and must not seed it.

      JournalBarData(eye,age,atr,c1);

      //--- DEATH (close-cross of the falsifier): the tree is dead
      if((f.dirn < 0 && c1 > f.death) || (f.dirn > 0 && c1 < f.death))
        { Terminate("DEAD: story line crossed at " + DoubleToString(c1, _Digits)); return; }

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
      if(f.trigged && ageClock >= f.durBars)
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
         //--- SCALED RUNNER: arm on a closed +0.5R, then stay armed
         //    through pullbacks and restarts. The watermark is the best
         //    favorable extreme of closed bars, not the best close.
         if(!adaptiveOn && f.trigged && !f.ratchetOn && curR >= DC_RAT_AT && f.waterMark > 0)
           {
            f.ratchetOn = true;
            Journal_Log("SYSTEM", tfName + " RATCHET armed at " + SR(curR) +
                        "R - the wall follows the best price (1.0 x ATR room)",
                        "the profit ratchet (v5.13): much closer, locks much more");
           }
         if(!adaptiveOn && f.trigged && f.ratchetOn && f.waterMark > 0)
           {
            double candR = (f.dirn > 0 ? f.waterMark - DC_RAT_K*atr
                                       : f.waterMark + DC_RAT_K*atr);
            if(f.dirn > 0 && candR > cand) cand = candR;
            if(f.dirn < 0 && candR < cand) cand = candR;
           }
         //--- THE OFF-SIDE RAIL (v5.14, the user's law): a candidate wall
         //    that would sit off the trade's side of price (or closer than
         //    the broker's minimum stop distance) is REFUSED - never
         //    adopted, never shown on the forecast row, never handed to the
         //    wire. The resting broker wall is the truth; the touch door
         //    exits at the wall that actually exists. Never-behind is not
         //    violated by refusing: the old wall stands.
         MqlTick railQuote;
         bool quoteOK=(SymbolInfoTick(_Symbol,railQuote) && railQuote.bid>0 && railQuote.ask>0 &&
                       railQuote.bid<=railQuote.ask && MathIsValidNumber(railQuote.bid) &&
                       MathIsValidNumber(railQuote.ask) && railQuote.bid!=EMPTY_VALUE && railQuote.ask!=EMPTY_VALUE);
         double pxSide = (quoteOK ? (f.dirn > 0 ? railQuote.bid : railQuote.ask) : 0);
         long   minD   = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL);
         if(minD < 0) minD = 0;
         double rail   = (double)minD * _Point;
         bool offSide  = (pxSide <= 0 || (f.dirn > 0 ? (cand >= pxSide - rail)
                                                      : (cand <= pxSide + rail)));
         if(offSide && ((f.dirn>0 && cand>f.sl) || (f.dirn<0 && cand<f.sl)) &&
            (rejectedBorn!=f.born || rejectedSeq!=f.journalSeq || rejectedBar!=eye.r[1].time))
           {
            rejectedBorn=f.born; rejectedSeq=f.journalSeq; rejectedBar=eye.r[1].time;
            string no[]; Journal_New(no,"SL_REFUSED",tfName,Journal_ForecastId(tfName,f.born,f.journalSeq));
            no[J_OLD_SL]=DoubleToString(f.sl,_Digits); no[J_STOP_CANDIDATE]=DoubleToString(cand,_Digits);
            no[J_BID]=Journal_Quote(SymbolInfoDouble(_Symbol,SYMBOL_BID));
            no[J_ASK]=Journal_Quote(SymbolInfoDouble(_Symbol,SYMBOL_ASK));
            no[J_EXTRA]="off-side or inside broker minimum distance";
            no[J_BAR_TIME]=TimeToString(eye.r[1].time,TIME_DATE|TIME_SECONDS);
            Journal_Emit(no);
           }
         double best = f.sl;
         if(!offSide && ((f.dirn > 0 && cand > best) || (f.dirn < 0 && cand < best)))
            best = cand;
         // A guard can be off-side after a fast pullback while entry is
         // still valid. Check the lock separately; never loosen the wall.
         if(!adaptiveOn && f.trigged && f.ratchetOn && lockEntry > 0)
           {
            bool lockOffSide = (pxSide <= 0 || (f.dirn > 0 ? lockEntry >= pxSide - rail
                                                            : lockEntry <= pxSide + rail));
            if(!lockOffSide && ((f.dirn > 0 && lockEntry > best) ||
                                (f.dirn < 0 && lockEntry < best)))
               best = lockEntry;
           }
         if(best != f.sl)
           {
            string jr[]; Journal_New(jr,"SL_PROPOSAL",tfName,Journal_ForecastId(tfName,f.born,f.journalSeq));
            jr[J_OLD_SL]=DoubleToString(f.sl,_Digits); jr[J_WANT_SL]=DoubleToString(best,_Digits);
            jr[J_STOP_CANDIDATE]=DoubleToString(cand,_Digits); jr[J_ATR]=DoubleToString(atr,_Digits);
            if(eye.atr[1]<=0) jr[J_EXTRA]="ATR unavailable; calculation uses one point fallback";
            jr[J_WATER]=DoubleToString(f.waterMark,_Digits); jr[J_BID]=Journal_Quote(SymbolInfoDouble(_Symbol,SYMBOL_BID));
            jr[J_ASK]=Journal_Quote(SymbolInfoDouble(_Symbol,SYMBOL_ASK));
            jr[J_PHASE]="forecast adopted; broker not yet confirmed"; Journal_Emit(jr);
            f.sl = best;
            ComposeLine();   // THE LINES: the forecast row shows the CURRENT wall
           }
        }

      //--- THE HEALTH SLIDER (v5.13, the user's law): the living target.
      //    The TP fluctuates WITH the forecast's health - gradually, back
      //    and forth between just-above-the-best-price and the birth
      //    target - exactly how a human trader walks it. NO activation
      //    point: tied to the forecast, every closed bar, birth to death.
      //    The doors stay untouched: the slider never closes anything.
      //    An UNTRIGGERED pending stays untouched too (the spec's honest
      //    edge: moving a paper target cannot create a fill - and the
      //    half-life, not the slider, ends it).
      if(healthOn && f.trigged && f.birthTp > 0 && f.waterMark > 0)
        {
         int ageL = (ageClock < f.durBars ? ageClock : f.durBars);
         double confT   = (eye.v.conf == 2 ? 100.0 : (eye.v.conf == 1 ? 50.0 : 0.0));
         double healthT = (eye.v.health == 0 ? 100.0 : (eye.v.health == 1 ? 50.0 : 0.0));
         double intactT = (eye.v.intact ? 100.0 : 0.0);
         double ageT    = 100.0 * (1.0 - (double)ageL / (double)MathMax(f.durBars, 1));
         double score   = (confT + healthT + intactT + ageT) / 4.0;
         double floorPx = f.waterMark + f.dirn * DC_WH_RAIL * atr;
         double want=0; string tpReason="";
         bool feasible=false;
         // v5.17 (B-1): ageClock is never negative - a birth past the loaded
         // map is aged out, not unknown - so the old "age unavailable" branch
         // is gone. The slider now runs on a real age component instead of
         // being silently skipped forever.
         if(eye.v.conf<0 || eye.v.conf>2 || eye.v.health<0 || eye.v.health>2)
            tpReason="invalid health data";
         else feasible=ConstrainHealthTarget(f.dirn,f.birthTp,floorPx,score,want,tpReason);
         if(!feasible && (tpRejectedBorn!=f.born || tpRejectedSeq!=f.journalSeq ||
                         tpRejectedBar!=eye.r[1].time || tpRejectedWhy!=tpReason))
           {
            tpRejectedBorn=f.born; tpRejectedSeq=f.journalSeq;
            tpRejectedBar=eye.r[1].time; tpRejectedWhy=tpReason;
            string no[]; Journal_New(no,"TP_REFUSED",tfName,Journal_ForecastId(tfName,f.born,f.journalSeq));
            no[J_OLD_TP]=DoubleToString(f.tp,_Digits); no[J_BIRTH_TP]=DoubleToString(f.birthTp,_Digits);
            no[J_TP_FLOOR]=DoubleToString(floorPx,_Digits); no[J_HEALTH_SCORE]=DoubleToString(score,2);
            no[J_BAR_TIME]=TimeToString(eye.r[1].time,TIME_DATE|TIME_SECONDS);
            no[J_EXTRA]=tpReason; no[J_PHASE]="forecast TP unchanged; broker target not verified here";
            Journal_Emit(no);
           }
         if(feasible && MathAbs(want - f.tp) > _Point/2)
           {
            string was = DoubleToString(f.tp, _Digits);
            string jr[]; Journal_New(jr,"HEALTH_TP",tfName,Journal_ForecastId(tfName,f.born,f.journalSeq));
            jr[J_HEALTH_SCORE]=DoubleToString(score,2); jr[J_CONF_PART]=DoubleToString(confT,2);
            jr[J_HEALTH_PART]=DoubleToString(healthT,2); jr[J_INTACT_PART]=DoubleToString(intactT,2);
            jr[J_AGE_PART]=DoubleToString(ageT,2); jr[J_ATR]=DoubleToString(atr,_Digits);
            jr[J_WATER]=DoubleToString(f.waterMark,_Digits); jr[J_TP_FLOOR]=DoubleToString(floorPx,_Digits);
            jr[J_BIRTH_TP]=DoubleToString(f.birthTp,_Digits); jr[J_OLD_TP]=was;
            jr[J_WANT_TP]=DoubleToString(want,_Digits); jr[J_PHASE]="forecast proposal";
            if(eye.atr[1]<=0) jr[J_EXTRA]="ATR unavailable; calculation uses one point fallback";
            jr[J_HEALTH_ON]="1"; jr[J_BAR_TIME]=TimeToString(eye.r[1].time,TIME_DATE|TIME_SECONDS);
            jr[J_BID]=Journal_Quote(SymbolInfoDouble(_Symbol,SYMBOL_BID));
            jr[J_ASK]=Journal_Quote(SymbolInfoDouble(_Symbol,SYMBOL_ASK));
            Journal_Emit(jr);
            f.tp = want;
            double tSize = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
            double tVal  = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
            if(tSize > 0 && tVal > 0)   // honesty: the panel +$ must match the target
               f.tpMoney = MathAbs(f.tp - f.entry)/tSize*tVal*f.lots;
            ComposeLine();
            Journal_Log("SYSTEM", tfName + " target eased: score " +
                        IntegerToString((int)(score + 0.5)) + " - TP " +
                        DoubleToString(f.tp, _Digits) + " (was " + was + ")",
                        "the health slider (v5.13): the order sticks with its forecast");
           }
        }

      //--- expiry: the UNTRIGGERED pending still dies by the clock (plan
      //    expiry, 5.4). The TRIGGERED contract now also ends by its own
      //    clock - TIME UP above (v5.12, the user's law; the old
      //    "never by time" is reversed by the same voice that set it).
      //--- THE HALF-LIFE (v5.13, the user's law): an untriggered pending
      //    dies at HALF its own plan - the fixed 10 is retired; the life
      //    belongs to the forecast's own n, synced with TIME UP's clock.
      if(f.branch == "ALT" && !f.trigged && ageClock*2 >= f.durBars)
        { Terminate("EXPIRED half-life (" + IntegerToString(ageClock) + "/" +
                    IntegerToString(f.durBars) + "b untriggered)"); return; }

      //--- the running state (real time, every closed bar)
      f.lastEvent = "running " + IntegerToString(ageClock) + "/" + IntegerToString(f.durBars) +
                    "b " + SR(curR) + "R  S/c: " + IntegerToString(f.votes) + "/5";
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
      Persist();   // FIX-4: a dead forecast's restart memory is deleted the same second
     }

   //----------------------------------------------------------------
   // THE RESTART MEMORY (v5.13 FIX-4, the user's law): a running order
   // keeps its forecast alive across terminal close / MT5 reopen / PC
   // restart. Terminal GlobalVariables, namespaced per symbol+TF. A
   // dead forecast deletes its memory the same second; the restore
   // rules (re-adopt, offline-death history read, dismissal) live in
   // AUTOBOT's OnInit - this class only owns the truth of its fields.
   //----------------------------------------------------------------
   string GVK(string k)
     {
      return("AD_" + IntegerToString(AccountInfoInteger(ACCOUNT_LOGIN)) + "_" +
             IntegerToString(Decision_ServerHash()) + "_" + _Symbol + "_" + tfName + "_" + k);
     }

   void Persist()
     {
      if(!f.live) { DiscardGV(); return; }
      GlobalVariableSet(GVK("lv"), 1);
      GlobalVariableSet(GVK("dirn"), f.dirn);
      GlobalVariableSet(GVK("br"), (f.branch == "ALT" ? 1 : 0));
      GlobalVariableSet(GVK("votes"), f.votes);
      GlobalVariableSet(GVK("gr"), (f.grade == "A" ? 4 : (f.grade == "B" ? 3 : 2)));
      GlobalVariableSet(GVK("entry"), f.entry);
      GlobalVariableSet(GVK("sl"), f.sl);
      GlobalVariableSet(GVK("tp"), f.tp);
      GlobalVariableSet(GVK("btp"), f.birthTp);
      GlobalVariableSet(GVK("wm"), f.waterMark);
      GlobalVariableSet(GVK("wmc"), f.markCandidate);
      GlobalVariableSet(GVK("wmb"), (double)f.markBar);
      GlobalVariableSet(GVK("wms"), (f.markSeeded ? 1 : 0));
      GlobalVariableSet(GVK("lots"), f.lots);
      GlobalVariableSet(GVK("risk"), f.riskDist);
      GlobalVariableSet(GVK("oneR"), f.oneRmoney);
      GlobalVariableSet(GVK("tpM"), f.tpMoney);
      GlobalVariableSet(GVK("death"), f.death);
      GlobalVariableSet(GVK("brlvl"), f.breakoutLevel);
      GlobalVariableSet(GVK("born"), (double)f.born);
      GlobalVariableSet(GVK("jseq"), (double)f.journalSeq);
      GlobalVariableSet(GVK("dur"), f.durBars);
      GlobalVariableSet(GVK("trg"), (f.trigged ? 1 : 0));
      GlobalVariableSet(GVK("conf"), f.birthConf);
      GlobalVariableSet(GVK("health"), f.birthHealth);
      GlobalVariableSet(GVK("rat"), (f.ratchetOn ? 1 : 0));
      GlobalVariableSet(GVK("ab"), (f.adaptiveBasis ? 1 : 0));
      GlobalVariableSet(GVK("aa"), (f.adaptiveArmed ? 1 : 0));
      GlobalVariableSet(GVK("ap"), (f.adaptivePaused ? 1 : 0));
      GlobalVariableSet(GVK("ai"), (double)f.adaptivePid);
      GlobalVariableSet(GVK("ae"), f.adaptiveEntry);
      GlobalVariableSet(GVK("ar"), f.adaptiveRisk);
      GlobalVariableSet(GVK("al"), f.adaptiveLots);
      GlobalVariableSet(GVK("led"), lastEyeDir);
     }

   void DiscardGV()
     {
      GlobalVariableDel(GVK("lv"));   GlobalVariableDel(GVK("dirn"));
      GlobalVariableDel(GVK("br"));   GlobalVariableDel(GVK("votes"));
      GlobalVariableDel(GVK("gr"));   GlobalVariableDel(GVK("entry"));
      GlobalVariableDel(GVK("sl"));   GlobalVariableDel(GVK("tp"));
      GlobalVariableDel(GVK("btp"));  GlobalVariableDel(GVK("wm"));
      GlobalVariableDel(GVK("wmc"));  GlobalVariableDel(GVK("wmb")); GlobalVariableDel(GVK("wms"));
      GlobalVariableDel(GVK("lots")); GlobalVariableDel(GVK("risk"));
      GlobalVariableDel(GVK("oneR")); GlobalVariableDel(GVK("tpM"));
      GlobalVariableDel(GVK("death"));GlobalVariableDel(GVK("brlvl")); GlobalVariableDel(GVK("born"));
      GlobalVariableDel(GVK("jseq"));
      GlobalVariableDel(GVK("dur"));  GlobalVariableDel(GVK("trg"));
      GlobalVariableDel(GVK("conf")); GlobalVariableDel(GVK("health"));
      GlobalVariableDel(GVK("rat"));  GlobalVariableDel(GVK("led"));
      GlobalVariableDel(GVK("ab")); GlobalVariableDel(GVK("aa")); GlobalVariableDel(GVK("ap"));
      GlobalVariableDel(GVK("ai")); GlobalVariableDel(GVK("ae")); GlobalVariableDel(GVK("ar")); GlobalVariableDel(GVK("al"));
     }

   bool RestoreFromGV()
     {
      if(!GlobalVariableCheck(GVK("lv"))) return(false);
      if(GlobalVariableGet(GVK("lv")) < 0.5) { DiscardGV(); return(false); }
      f.dirn     = (int)GlobalVariableGet(GVK("dirn"));
      f.branch   = (GlobalVariableGet(GVK("br")) > 0.5 ? "ALT" : "BASE");
      f.votes    = (int)GlobalVariableGet(GVK("votes"));
      int g      = (int)GlobalVariableGet(GVK("gr"));
      f.grade    = (g >= 4 ? "A" : (g >= 3 ? "B" : "C"));
      f.entry    = GlobalVariableGet(GVK("entry"));
      f.sl       = GlobalVariableGet(GVK("sl"));
      f.tp       = GlobalVariableGet(GVK("tp"));
      f.birthTp  = GlobalVariableGet(GVK("btp"));
      f.waterMark= GlobalVariableGet(GVK("wm"));
      f.markCandidate=(GlobalVariableCheck(GVK("wmc")) ? GlobalVariableGet(GVK("wmc")) : 0);
      f.markBar=(GlobalVariableCheck(GVK("wmb")) ? (datetime)GlobalVariableGet(GVK("wmb")) : 0);
      // Legacy live forecasts retain their existing mark for manual review.
      f.markSeeded=(GlobalVariableCheck(GVK("wms")) ? GlobalVariableGet(GVK("wms"))>0.5 : true);
      if(!MathIsValidNumber(f.markCandidate) || f.markCandidate<=0 || f.markBar<=0)
        { f.markCandidate=0; f.markBar=0; }
      f.lots     = GlobalVariableGet(GVK("lots"));
      f.riskDist = GlobalVariableGet(GVK("risk"));
      f.oneRmoney= GlobalVariableGet(GVK("oneR"));
      f.tpMoney  = GlobalVariableGet(GVK("tpM"));
      f.death    = GlobalVariableGet(GVK("death"));
      f.breakoutLevel = (GlobalVariableCheck(GVK("brlvl")) ? GlobalVariableGet(GVK("brlvl")) : 0);
      f.born     = (datetime)GlobalVariableGet(GVK("born"));
      f.journalSeq = (GlobalVariableCheck(GVK("jseq")) ? (long)GlobalVariableGet(GVK("jseq")) : 0);
      f.durBars  = (int)GlobalVariableGet(GVK("dur"));
      f.trigged  = (GlobalVariableGet(GVK("trg")) > 0.5);
      f.birthConf= (int)GlobalVariableGet(GVK("conf"));
      f.birthHealth = (int)GlobalVariableGet(GVK("health"));
      f.ratchetOn= (GlobalVariableGet(GVK("rat")) > 0.5);   // armed stays armed - no second row
      f.adaptiveBasis=(GlobalVariableCheck(GVK("ab")) && GlobalVariableGet(GVK("ab"))>0.5);
      f.adaptiveArmed=(GlobalVariableCheck(GVK("aa")) && GlobalVariableGet(GVK("aa"))>0.5);
      f.adaptivePaused=(GlobalVariableCheck(GVK("ap")) && GlobalVariableGet(GVK("ap"))>0.5);
      f.adaptivePid=(long)(GlobalVariableCheck(GVK("ai")) ? GlobalVariableGet(GVK("ai")) : 0);
      f.adaptiveEntry=(GlobalVariableCheck(GVK("ae")) ? GlobalVariableGet(GVK("ae")) : 0);
      f.adaptiveRisk=(GlobalVariableCheck(GVK("ar")) ? GlobalVariableGet(GVK("ar")) : 0);
      f.adaptiveLots=(GlobalVariableCheck(GVK("al")) ? GlobalVariableGet(GVK("al")) : 0);
      if(f.adaptiveBasis && (!MathIsValidNumber(f.adaptiveEntry) || f.adaptiveEntry<=0 ||
         !MathIsValidNumber(f.adaptiveRisk) || f.adaptiveRisk<=0 ||
         !MathIsValidNumber(f.adaptiveLots) || f.adaptiveLots<=0)) f.adaptivePaused=true;
      lastEyeDir = (int)GlobalVariableGet(GVK("led"));
      //--- NO staleness kill here (v5.13 spec alignment): the restore
      //    rules retire an offline-stale story through the NORMAL doors
      //    on the first closed bar (TIME UP / DEAD / WITHDRAWN / the
      //    EXITED fallback - all with their true names), so a running
      //    order closes through the coupling, never the sweep. A stale
      //    memory with NO order is dismissed in AUTOBOT's restore flow.
      f.live = true;
      f.lastEvent = "restored - the doors judge on the first closed bar";
      ComposeLine();
      return(true);
     }

   void ComposeLine()
     {
      //--- the P-2 row (panelfix.md, the user's format): the branch join
      //    stays "-A" (the user's ruling); every label-figure pair uses
      //    ":" (the user's law: a dash reads like the negative sign);
      //    the branch letter is DYNAMIC - whatever the forecast declared;
      //    the numbers keep today's 2-decimal compose - SHOWING ONLY
      string bl = (f.branch == "BASE" ? "B" : "A");   // the 5.5-FINAL row format -> P-2
      string dw = (f.dirn > 0 ? "[BUY]" : "[SELL]");
      f.line = StringFormat("-%s %s E:%.2f L:%.2f SL:%.2f TP:%.2f P:$%.2f D:~%dB",
                            bl, dw, f.entry, f.lots, f.sl, f.tp, f.tpMoney, f.durBars);
     }
  };
#endif // DECISION_MQH
