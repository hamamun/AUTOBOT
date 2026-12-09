// Candle-led reversal evidence. All indices refer to closed bars; bar 0 is
// never used. This module observes and classifies; it never submits orders.
#ifndef REVERSAL_MQH
#define REVERSAL_MQH

#define RV_HISTORY 120
#define RV_LOOKBACK 5
#define RV_NEAR 0.50

struct SReversal
  {
   int state;              // -2 possible pullback, -1 invalidated, 0 none, 1 warning, 2 developing, 3 confirmed
   int dir;                // proposed direction, not a trade instruction
   int momentum;           // +1 BUY, -1 SELL, 0 equal or unavailable
   bool momentumReady;
   bool dataReady;         // candle/ATR snapshot passed integrity checks
   bool actionable;        // false on first snapshot or after readiness loss
   double macdv, signal, level, structure;
   datetime bar, rejectionBar;
   string detail;
  };

// Reject incomplete or impossible OHLC data before it can create a
// reversal or withdraw a forecast. Do not turn missing data into a signal.
bool Reversal_ValidCandle(const MqlRates &bar)
  {
   if(bar.time<=0 || !MathIsValidNumber(bar.open) || !MathIsValidNumber(bar.high) ||
      !MathIsValidNumber(bar.low) || !MathIsValidNumber(bar.close) ||
      bar.open<=0 || bar.high<=0 || bar.low<=0 || bar.close<=0 ||
      bar.open==EMPTY_VALUE || bar.high==EMPTY_VALUE ||
      bar.low==EMPTY_VALUE || bar.close==EMPTY_VALUE) return(false);
   return(bar.high>=bar.low && bar.high>=bar.open && bar.high>=bar.close &&
          bar.low<=bar.open && bar.low<=bar.close);
  }

class CReversal
  {
public:
   int hMACD, hATR;
   ENUM_TIMEFRAMES tf;
   SReversal v;
   datetime lastBar, lastHandleAttempt;

   CReversal() { hMACD=INVALID_HANDLE; hATR=INVALID_HANDLE; lastBar=0; lastHandleAttempt=0; }

   void Configure(ENUM_TIMEFRAMES period)
     {
      tf=period; lastBar=0; lastHandleAttempt=0;
      hMACD=iMACD(_Symbol,tf,12,26,9,PRICE_CLOSE);
      hATR=iATR(_Symbol,tf,26);
      Clear();
     }
   void Clear()
     {
      v.state=0; v.dir=0; v.momentum=0; v.momentumReady=false; v.dataReady=false; v.actionable=false;
      v.macdv=0; v.signal=0; v.level=0; v.structure=0;
      v.bar=0; v.rejectionBar=0; v.detail="";
     }
   void ReadMomentum()
     {
      // Standard MACD-V: EMA12-EMA26 divided by ATR26. The signal is
      // EMA9 of MACD-V, NOT MT5 iMACD's signal buffer (which is an SMA).
      // A transient handle-creation failure must not disable MACD-V for
      // the rest of the session. Retry at most once per closed bar.
      if((hMACD==INVALID_HANDLE || hATR==INVALID_HANDLE) && lastHandleAttempt!=v.bar)
        {
         lastHandleAttempt=v.bar;
         if(hMACD==INVALID_HANDLE) hMACD=iMACD(_Symbol,tf,12,26,9,PRICE_CLOSE);
         if(hATR==INVALID_HANDLE) hATR=iATR(_Symbol,tf,26);
        }
      double macd[], atr[];
      ArraySetAsSeries(macd,true); ArraySetAsSeries(atr,true);
      if(hMACD==INVALID_HANDLE || hATR==INVALID_HANDLE ||
         CopyBuffer(hMACD,0,1,RV_HISTORY,macd)!=RV_HISTORY ||
         CopyBuffer(hATR,0,1,RV_HISTORY,atr)!=RV_HISTORY) return;
      double sig=0, x=0;
      for(int i=RV_HISTORY-1;i>=0;i--)
        {
         if(!MathIsValidNumber(macd[i]) || !MathIsValidNumber(atr[i]) ||
            macd[i]==EMPTY_VALUE || atr[i]==EMPTY_VALUE || atr[i]<=0) return;
         x=100.0*macd[i]/atr[i];
         if(!MathIsValidNumber(x)) return;
         if(i==RV_HISTORY-1) sig=x;
         else sig += 0.2*(x-sig);
        }
      if(!MathIsValidNumber(sig)) return;
      v.macdv=x; v.signal=sig; v.momentumReady=true;
      if(x>sig) v.momentum=1;
      else if(x<sig) v.momentum=-1;
     }

   void Update(CPerception &eye)
     {
      if(!eye.v.ready || eye.n<20 || ArraySize(eye.r)<20 ||
         ArraySize(eye.atr)<2 || eye.r[1].time<=0) { Clear(); lastBar=0; return; }
      if(lastBar==eye.r[1].time && v.dataReady && v.momentumReady) return;
      // Do not turn missed/offline bars into a fresh live decision.
      bool canAct=(lastBar==eye.r[1].time ? v.actionable :
                   (lastBar!=0 && eye.r[2].time==lastBar));
      lastBar=eye.r[1].time; Clear(); v.bar=eye.r[1].time; v.actionable=canAct;
      double a=eye.atr[1];
      if(!MathIsValidNumber(a) || a<=0 || a==EMPTY_VALUE) return;
      for(int i=1;i<=RV_LOOKBACK+1;i++)
         if(!Reversal_ValidCandle(eye.r[i])) return;
      v.dataReady=true;
      ReadMomentum();
      // Only pivots confirmed BEFORE the rejection candle are admissible:
      // a pivot needs two newer closed bars, hence index >= k+3.
      for(int k=1;k<=RV_LOOKBACK;k++)
        {
         int h0=-1,h1=-1,l0=-1,l1=-1;
         for(int i=0;i<eye.nHi;i++)
            if(eye.swHiB[i]>=k+3) { if(h0<0) h0=i; else {h1=i; break;} }
         for(int i=0;i<eye.nLo;i++)
            if(eye.swLoB[i]>=k+3) { if(l0<0) l0=i; else {l1=i; break;} }
         if(h1<0 || l1<0) continue;
         bool up=(eye.swHiP[h0]>eye.swHiP[h1] && eye.swLoP[l0]>eye.swLoP[l1]);
         bool down=(eye.swHiP[h0]<eye.swHiP[h1] && eye.swLoP[l0]<eye.swLoP[l1]);
         double range=eye.r[k].high-eye.r[k].low;
         if(range<=0) continue;
         double upper=eye.r[k].high-MathMax(eye.r[k].open,eye.r[k].close);
         double lower=MathMin(eye.r[k].open,eye.r[k].close)-eye.r[k].low;
         bool bearEngulf=(eye.r[k].close<eye.r[k].open && eye.r[k+1].close>eye.r[k+1].open &&
                          eye.r[k].open>=eye.r[k+1].close && eye.r[k].close<=eye.r[k+1].open);
         bool bullEngulf=(eye.r[k].close>eye.r[k].open && eye.r[k+1].close<eye.r[k+1].open &&
                          eye.r[k].open<=eye.r[k+1].close && eye.r[k].close>=eye.r[k+1].open);
         int dir=0;
         if(up && eye.r[k].high>=eye.swHiP[h0]-RV_NEAR*a &&
            eye.r[k].close<eye.swHiP[h0] && (upper>=0.30*range || bearEngulf)) dir=-1;
         if(down && eye.r[k].low<=eye.swLoP[l0]+RV_NEAR*a &&
            eye.r[k].close>eye.swLoP[l0] && (lower>=0.30*range || bullEngulf)) dir=1;
         if(dir==0) continue;
         // A close beyond the rejection extreme cancels the candidate.
         bool invalid=false;
         for(int j=k-1;j>=1;j--)
            if((dir<0 && eye.r[j].close>eye.r[k].high) ||
               (dir>0 && eye.r[j].close<eye.r[k].low)) invalid=true;
         if(invalid)
           {
            if(v.state==0)
              {
               v.state=-1; v.dir=dir; v.rejectionBar=eye.r[k].time;
               v.detail="rejection invalidated by subsequent close";
              }
            continue;
           }
         double trigger=(dir>0 ? eye.r[k].high : eye.r[k].low);
         double structure=(dir>0 ? eye.swHiP[h0] : eye.swLoP[l0]);
         bool follow=(dir>0 ? eye.r[1].close>trigger && eye.r[1].close>eye.r[1].open
                            : eye.r[1].close<trigger && eye.r[1].close<eye.r[1].open);
         bool first=(dir>0 ? eye.r[2].close<=trigger : eye.r[2].close>=trigger);
         bool broken=(dir>0 ? eye.r[1].close>structure : eye.r[1].close<structure);
         bool support=(v.momentumReady && v.momentum==dir);
         int state=1;
         if(follow) state=2;
         // Candle follow-through is mandatory. Structure or the separate
         // momentum vote can corroborate it; momentum alone never acts.
         if(follow && first && (broken || support)) state=3;
         if(state<=v.state) continue; // strongest candidate, newest on ties
         v.dir=dir; v.level=trigger; v.structure=structure; v.rejectionBar=eye.r[k].time;
         v.state=state;
         v.detail="rejection="+TimeToString(v.rejectionBar,TIME_DATE|TIME_SECONDS)+
                  ";trigger="+DoubleToString(trigger,_Digits)+
                  ";structure="+DoubleToString(structure,_Digits)+
                  ";follow="+(follow ? "1":"0")+";first="+(first ? "1":"0")+
                  ";break="+(broken ? "1":"0")+
                  ";rejection_ohlc="+DoubleToString(eye.r[k].open,_Digits)+"/"+
                  DoubleToString(eye.r[k].high,_Digits)+"/"+DoubleToString(eye.r[k].low,_Digits)+"/"+
                  DoubleToString(eye.r[k].close,_Digits)+
                  ";prior_hi="+DoubleToString(eye.swHiP[h0],_Digits)+
                  ";prior_lo="+DoubleToString(eye.swLoP[l0],_Digits)+
                  ";hi_confirmed="+TimeToString(eye.r[eye.swHiB[h0]-2].time,TIME_DATE|TIME_SECONDS)+
                  ";lo_confirmed="+TimeToString(eye.r[eye.swLoB[l0]-2].time,TIME_DATE|TIME_SECONDS);
        }
      if(v.state==0 && eye.v.dir!=0 &&
         ((eye.v.dir>0 && eye.r[1].close<eye.r[1].open) ||
          (eye.v.dir<0 && eye.r[1].close>eye.r[1].open)))
        { v.state=-2; v.dir=-eye.v.dir; v.detail="opposing candle in existing trend; possible pullback"; }
     }
  };

// A reversal candidate must pass the same Hunt spread, chop, tide and
// cooldown rules as any other momentum opportunity. Existing fires win.
void Reversal_Offer(SReversal &v, CPerception &eye, CPerception &tide,
                    CHunt &hunt, EClockState clk)
  {
   if(!v.dataReady || !v.actionable || v.state!=3 || v.bar!=eye.r[1].time || hunt.fireNow || clk==CS_CLOSED ||
      !eye.v.ready || eye.v.jitter>=5 || eye.atr[1]<=0) return;
   long spread=SymbolInfoInteger(_Symbol,SYMBOL_SPREAD);
   if(spread<0 || (double)spread*_Point>=HN_SPREAD*eye.atr[1]) return;
   if(tide.v.ready && tide.v.dir!=0 && tide.v.dir!=v.dir) return;
   if(hunt.coolOn && iBarShift(_Symbol,hunt.tf,hunt.coolT)>hunt.coolBars)
      hunt.coolOn=false;
   int shift=iBarShift(_Symbol,hunt.tf,hunt.coolT);
   if(hunt.coolOn && hunt.fireT!=v.bar && shift<=hunt.coolBars &&
      MathAbs(v.level-hunt.coolLvl)<=HN_AT*eye.atr[1]) return;
   hunt.hasFire=true; hunt.fireT=v.bar; hunt.fireLvl=v.level;
   hunt.fireNow=true; hunt.fireBull=(v.dir>0);
   hunt.fireTrig=(v.dir>0 ? "bullish reversal rejection" : "bearish reversal rejection");
   hunt.sEvent="FIRED: "+hunt.fireTrig+" "+DoubleToString(v.level,_Digits);
   hunt.ce=(v.dir>0 ? CLR_UP : CLR_DN);
   string key=hunt.tfName+"|REV|"+TimeToString(v.bar,TIME_DATE|TIME_SECONDS);
   if(hunt.lastKey!=key)
     {
      hunt.lastKey=key;
      Journal_Log("OPPORTUNITY",hunt.tfName+" "+hunt.fireTrig,v.detail);
     }
  }
#endif
