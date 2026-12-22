//+------------------------------------------------------------------+
//| Modules/Hands.mqh - THE HANDS (Chapter 5.7: auto-trading)         |
//|                                                                   |
//| THE COUPLING LAW (the user's amendment 7 + 5.7 approvals):        |
//|   the hands never think. They act ONLY on a live declared         |
//|   FORECAST - open when it says (BASE on the close, ALT as the     |
//|   pending re-kiss), follow its stops while it runs (TP/SL sync),  |
//|   and close/cancel the moment the forecast retires. No forecast,  |
//|   no order - nothing else can ever open a trade.                  |
//|                                                                   |
//| SAFETY LAWS:                                                      |
//|   - master input default FALSE (advisor mode until the user       |
//|     turns the hands on)                                           |
//|   - HEDGING ACCOUNT REQUIRED: on a netting account the hands      |
//|     refuse loudly forever and never place an order                |
//|   - SL/TP attached broker-side on every order - no naked          |
//|     position, not even for one tick                               |
//|   - ONE position per timeframe, per-TF magic number               |
//|   - one attempt per closed bar, HD_MAXTRY then give up honestly   |
//|     (the forecast stays live; the exam sees the failure)          |
//|   - every action and every broker refusal journaled (TRADE rows)  |
//|   - close-only symbols refuse new opens but always allow closes   |
//|                                                                   |
//| Requires: Decision.mqh (the forecasts), Journal.mqh, and the      |
//| standard library <Trade\Trade.mqh>. Orchestrator includes all     |
//| of these BEFORE this file.                                        |
//+------------------------------------------------------------------+
#ifndef HANDS_MQH
#define HANDS_MQH
#include <Trade\Trade.mqh>

#define HD_MAXTRY   5        // order attempts per forecast, then give up
#define HD_DEV      50       // slippage tolerance, points

class CHands
  {
public:
   int      slot;
   string   tfName;
   long     magic;
   bool     enabled;        // the master input
   bool     entriesAllowed; // this timeframe is not excluded from new entries
   bool     hedgeOK;        // hedging account?
   string   line;           // the AUTOTRADING row ("" = blank)
   string   lastEvent;      // the trade event row
   ulong    ticket;         // open position ticket (0 = none)
   ulong    pendTicket;     // pending order ticket (0 = none)
   long     posId;          // position identifier (history lookups)
   bool     placementUnconfirmed; // fail closed if broker outcome is uncertain
   bool     prevLive;       // the forecast's life sign last update
   int      tries;          // attempts spent on the current forecast
   int      closeTries;     // close attempts spent on a retired forecast's trade
   int      cancelTries;    // cancel attempts spent on a retired forecast's order
   datetime lastTryBar;     // one attempt per closed bar

   CTrade   trade;

   void Configure(int a_slot, string a_name, long a_magic, bool a_enabled)
     {
      slot = a_slot; tfName = a_name; magic = a_magic; enabled = a_enabled;
      line = ""; lastEvent = "";
      ticket = 0; pendTicket = 0; posId = 0;
      entriesAllowed = true; placementUnconfirmed = false;
      prevLive = false; tries = 0; closeTries = 0; cancelTries = 0; lastTryBar = 0;
      trade.SetExpertMagicNumber(magic);
      trade.SetDeviationInPoints(HD_DEV);
      // the filling mode the symbol actually supports (no 10030 surprises)
      int fm = (int)SymbolInfoInteger(_Symbol, SYMBOL_FILLING_MODE);
      if((fm & SYMBOL_FILLING_FOK) != 0)      trade.SetTypeFilling(ORDER_FILLING_FOK);
      else if((fm & SYMBOL_FILLING_IOC) != 0) trade.SetTypeFilling(ORDER_FILLING_IOC);
      else                                    trade.SetTypeFilling(ORDER_FILLING_RETURN);
      // Record the exact startup reading used by the existing safety gate.
      // Do not infer that every non-hedging value means a netting account.
      ResetLastError();
      long accountMode = AccountInfoInteger(ACCOUNT_MARGIN_MODE);
      int accountModeError = GetLastError();
      hedgeOK = ((ENUM_ACCOUNT_MARGIN_MODE)accountMode == ACCOUNT_MARGIN_MODE_RETAIL_HEDGING);
      string modeName = EnumToString((ENUM_ACCOUNT_MARGIN_MODE)accountMode);
      string accountCheck = tfName + " account mode=" + modeName +
                            " raw=" + IntegerToString(accountMode) +
                            " error=" + IntegerToString(accountModeError) +
                            " hedging=" + (hedgeOK ? "yes" : "no") +
                            " autotrade=" + (enabled ? "on" : "off") +
                            " version=" + AB_VER;
      Print("AUTOBOT: ", accountCheck);
      Journal_Log("ACCOUNT_CHECK", accountCheck,
                  "startup reading used by hedging safety gate; error 0 means no error recorded");
     }

   // A fresh forecast must never inherit an earlier same-symbol/TF trade.
   bool HasExposure()
     {
      for(int i=PositionsTotal()-1; i>=0; i--)
        {
         ulong t = PositionGetTicket(i);
         if(t != 0 && PositionGetString(POSITION_SYMBOL) == _Symbol &&
            PositionGetInteger(POSITION_MAGIC) == magic) return(true);
        }
      for(int i=OrdersTotal()-1; i>=0; i--)
        {
         ulong t = OrderGetTicket(i);
         if(t != 0 && OrderGetString(ORDER_SYMBOL) == _Symbol &&
            OrderGetInteger(ORDER_MAGIC) == magic) return(true);
        }
      return(false);
     }

   // Actual automatic entries require a broker-visible position before
   // the ALT forecast is marked filled. Excluded/advisor timeframes with
   // no outstanding exposure use the hypothetical quote instead.
   bool BrokerTracksEntry()
     {
      if(!enabled || !hedgeOK) return(false);
      return(entriesAllowed || ticket != 0 || pendTicket != 0 ||
             placementUnconfirmed || HasExposure());
     }

   bool HasConfirmedPosition(int dirn)
     {
      if(!TerminalInfoInteger(TERMINAL_CONNECTED) || dirn == 0) return(false);
      for(int i=PositionsTotal()-1; i>=0; i--)
        {
         ulong t = PositionGetTicket(i);
         if(t == 0 || PositionGetString(POSITION_SYMBOL) != _Symbol ||
            PositionGetInteger(POSITION_MAGIC) != magic) continue;
         long type = PositionGetInteger(POSITION_TYPE);
         if((dirn > 0 && type == POSITION_TYPE_BUY) ||
            (dirn < 0 && type == POSITION_TYPE_SELL)) return(true);
        }
      return(false);
     }

   bool CanDeclare()
     {
      if(!enabled) return(true); // advisor-only forecasts remain available
      if(!TerminalInfoInteger(TERMINAL_CONNECTED) || placementUnconfirmed ||
         ticket != 0 || pendTicket != 0) return(false);
      return(!HasExposure());
     }

   //----------------------------------------------------------------
   // THE UPDATE - the coupling law, every tick and every heartbeat
   //----------------------------------------------------------------
   //----------------------------------------------------------------
   // THE RETIREMENT SWEEP (v5.24) - a retired forecast takes its order with
   // it. It runs BEFORE every guard in Update (advisor mode, netting account,
   // no connection, closed market): those may stop a NEW trade, never the
   // closing of one the bot already owns. Same law for all three hands - the
   // body reads only this instance's magic and symbol.
   //----------------------------------------------------------------
   void SweepRetired(CDecision &dec)
     {
         // Cancel pending orders first: they can fill during retirement.
         for(int i=OrdersTotal()-1; i>=0; i--)
           {
            ulong t = OrderGetTicket(i);
            if(t == 0 || OrderGetString(ORDER_SYMBOL) != _Symbol ||
               OrderGetInteger(ORDER_MAGIC) != magic) continue;
            bool sent = trade.OrderDelete(t);
            uint rc = trade.ResultRetcode();
            if(sent && rc == TRADE_RETCODE_DONE && !OrderSelect(t))
              {
               cancelTries = 0;
               lastEvent = "trade: pending cancellation confirmed";
               Journal_Log("TRADE", tfName + " pending cancellation confirmed", "forecast retired");
              }
            else
              {
               // The order vanished without a confirmed cancel. If the broker
               // says it ended (canceled/expired/rejected) there is nothing to
               // retry - but a fill in flight is still caught by the position
               // scan below. An unknown or filled record blocks new entries
               // until the broker state becomes visible: never call a
               // disappearance a cancellation.
               if(!OrderSelect(t))
                 {
                  bool known = HistoryOrderSelect(t);
                  long state = (known ? HistoryOrderGetInteger(t, ORDER_STATE) : -1);
                  if(known && (state == ORDER_STATE_CANCELED || state == ORDER_STATE_EXPIRED ||
                               state == ORDER_STATE_REJECTED))
                    {
                     if(t == pendTicket) pendTicket = 0;   // nothing left to retry
                    }
                  else
                     placementUnconfirmed = true;          // it may have filled
                 }
               cancelTries++;
               lastEvent = "trade: cancel unconfirmed " + IntegerToString((int)rc);
               // the sweep may retry every second: journal the first attempt and
               // then once a minute, never one line per heartbeat
               if(cancelTries == 1 || cancelTries % 60 == 0)
                  Journal_Log("TRADE", tfName + " cancel unconfirmed " + IntegerToString((int)rc),
                              "retry " + IntegerToString(cancelTries) +
                              " - will recheck while the order exists");
              }
           }
         // Scan positions after cancellations so fills are also closed.
         for(int i=PositionsTotal()-1; i>=0; i--)
           {
            ulong t = PositionGetTicket(i);
            if(t == 0 || PositionGetString(POSITION_SYMBOL) != _Symbol ||
               PositionGetInteger(POSITION_MAGIC) != magic) continue;
            long pid = (long)PositionGetInteger(POSITION_IDENTIFIER);
            bool sent = trade.PositionClose(t);
            uint rc = trade.ResultRetcode();
            if(sent && rc == TRADE_RETCODE_DONE && !PositionSelectByTicket(t))
              {
               closeTries = 0;
               lastEvent = "trade: close confirmed (forecast retired)";
               JournalClosed(pid, "forecast retired");
              }
            else
              {
               // the truth stays on the row until the broker agrees
               closeTries++;
               lastEvent = "trade: closing (retry " + IntegerToString(closeTries) +
                           ") - forecast retired, broker rc " + IntegerToString((int)rc);
               // same throttle: the row tells every second, the journal once a minute
               if(closeTries == 1 || closeTries % 60 == 0)
                  Journal_Log("TRADE", tfName + " close unconfirmed " + IntegerToString((int)rc),
                              "retry " + IntegerToString(closeTries) +
                              " - the forecast is retired, the trade follows");
              }
           }
      // A missing pending ticket is retained until history confirms its final
      // state (the next update reconciles it). A missing POSITION is only
      // released once the broker's closing deal is visible.
      if(ticket > 0 && !PositionSelectByTicket(ticket)) OnPositionGone(dec);
     }

   void Update(CDecision &dec, EClockState clk)
     {
      //--- life-sign detection FIRST (works even while disabled, so a
      //    mid-flight enable never opens an old forecast by surprise)
      bool justBorn    = (!prevLive && dec.f.live);   // the retirement path is the sweep below
      prevLive = dec.f.live;
      if(justBorn) tries = 0;               // a fresh forecast, fresh attempts

      // v5.24: a dead forecast closes its own trade on EVERY update, before
      // any guard can return. The order belongs to the forecast.
      if(!dec.f.live) SweepRetired(dec);

      if(!enabled)
        {
         line = "";
         if(lastEvent == "") lastEvent = "hands off (advisor only)";
         Compose(dec);       // 5.8: a real position still shows (never hidden)
         return;
        }
      if(!hedgeOK)
        {
         line = "";
         lastEvent = "netting account - hedging required, hands refuse";
         Compose(dec);       // 5.8: broker truth is always shown
         return;
        }

      if(!TerminalInfoInteger(TERMINAL_CONNECTED))
        {
         lastEvent = "trade: connection unavailable - broker state unconfirmed";
         return;
        }
      if(clk != CS_CLOSED)
        {
         // Resolve a submitted order only from broker-visible evidence.
         if(placementUnconfirmed && HasExposure())
           {
            placementUnconfirmed = false;
            AdoptPosition(dec, "broker confirmed");
            if(ticket == 0)
               for(int i=OrdersTotal()-1; i>=0; i--)
                 {
                  ulong t = OrderGetTicket(i);
                  if(t != 0 && OrderGetString(ORDER_SYMBOL) == _Symbol &&
                     OrderGetInteger(ORDER_MAGIC) == magic) { pendTicket = t; break; }
                 }
           }
         // Reconcile disappeared orders before opening anything else.
         // An unfilled cancellation/expiry retires the matching forecast;
         // a fill is adopted, never mistaken for a cancellation.
         if(pendTicket > 0 && !OrderSelect(pendTicket))
           {
            ulong missing = pendTicket;
            bool known = HistoryOrderSelect(missing);
            long state = (known ? HistoryOrderGetInteger(missing, ORDER_STATE) : -1);
            long pendingPosId = (known ? HistoryOrderGetInteger(missing, ORDER_POSITION_ID) : 0);
            if(known && (state == ORDER_STATE_CANCELED || state == ORDER_STATE_EXPIRED ||
                         state == ORDER_STATE_REJECTED))
              {
               pendTicket = 0;
               AdoptPosition(dec, "pending partially filled");
               dec.RetireOnTradeClosed("pending order canceled or expired");
               lastEvent = "trade: pending order closed - forecast retired";
               Journal_Log("TRADE", tfName + " pending closed", "matching forecast retired");
              }
            else
              {
               AdoptPosition(dec, "pending filled");
               if(known && state == ORDER_STATE_FILLED && ticket > 0)
                  pendTicket = 0;
               else if(known && state == ORDER_STATE_FILLED && pendingPosId > 0 &&
                       HasClosingDeal(pendingPosId))
                 {
                  pendTicket = 0;
                  dec.RetireOnTradeClosed("filled position closed");
                  lastEvent = "trade: filled position closed - forecast retired";
                  Journal_Log("TRADE", tfName + " filled position closed", "matching forecast retired");
                 }
               else
                  lastEvent = "trade: pending outcome unconfirmed - waiting for broker";
              }
           }

         // Position closure must be processed before OpenFor: otherwise a
         // manually/broker-closed trade could be reopened for the old forecast.
         if(ticket > 0 && !PositionSelectByTicket(ticket))
            OnPositionGone(dec);

         //--- THE COUPLING: birth opens; retirement closes (below)
         if(dec.f.live)
           {
            if(ticket == 0 && pendTicket == 0 && !placementUnconfirmed)
              {
               if(!entriesAllowed)
                  lastEvent = "hands: new entries disabled for " + tfName;
               else if(dec.f.branch == "ALT" && dec.f.trigged && dec.f.quoteTriggered)
                  lastEvent = "hands: advisor-only entry passed - wait for fresh forecast";
               else
                  OpenFor(dec);
              }
            else if(ticket > 0) SyncStops(dec);
           }
         // (a retired forecast was already swept at the top of this Update)

         //--- did the position vanish broker-side (TP/SL/manual)?
         if(ticket > 0 && !PositionSelectByTicket(ticket))
            OnPositionGone(dec);
        }

      Compose(dec);
     }

   //----------------------------------------------------------------
   // ADOPT EXPOSURE - whatever the broker already holds with our magic
   // (position first, then a resting order). 5.8: used before every open
   // and after a reload, so a lost ticket can never become a duplicate.
   //----------------------------------------------------------------
   bool AdoptExposure(CDecision &dec)
     {
      if(ticket > 0 || pendTicket > 0) return(true);
      AdoptPosition(dec, "existing exposure found");
      if(ticket > 0) return(true);
      for(int i=OrdersTotal()-1; i>=0; i--)
        {
         ulong t = OrderGetTicket(i);
         if(t == 0 || OrderGetString(ORDER_SYMBOL) != _Symbol ||
            OrderGetInteger(ORDER_MAGIC) != magic) continue;
         pendTicket = t;
         lastEvent = "trade: pending order #" + IntegerToString((long)t) + " adopted";
         Journal_Log("TRADE", tfName + " pending order adopted",
                     "broker exposure already existed - no second order");
         return(true);
        }
      return(false);
     }

   //----------------------------------------------------------------
   // OPEN - only a live forecast can reach this line of code
   //----------------------------------------------------------------
   void OpenFor(CDecision &dec)
     {
      //--- 5.8: never a second order for the same slot - if the broker
      //    already holds our exposure, follow that instead
      if(AdoptExposure(dec)) return;
      //--- close-only symbols: never open, still able to close
      if((ENUM_SYMBOL_TRADE_MODE)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_MODE)
         != SYMBOL_TRADE_MODE_FULL)
        {
         lastEvent = "hands wait: symbol not fully tradeable";
         return;
        }
      //--- one attempt per closed bar, HD_MAXTRY then honest surrender
      datetime bar1 = iTime(_Symbol, dec.tf, 1);
      if(lastTryBar == bar1) return;
      if(tries >= HD_MAXTRY)
        {
         lastEvent = "trade: hands gave up after " + IntegerToString(HD_MAXTRY) + " attempts";
         Journal_Log("TRADE", tfName + " hands gave up (" + IntegerToString(HD_MAXTRY) +
                     " attempts)", "the forecast stays live - the exam sees the failure");
         return;
        }
      lastTryBar = bar1;
      tries++;

      double sl = NormalizeDouble(dec.f.sl, _Digits);
      double tp = NormalizeDouble(dec.f.tp, _Digits);
      double lots = NormalizeDouble(dec.f.lots, 8);   // kill float fuzz: no 10014 surprises
      string cmt = "AUTOBOT " + tfName + " " + dec.f.branch;
      bool ok = false;
      bool limitSent = false;
      bool pending = (dec.f.branch == "ALT" && !dec.f.trigged);
      double px = NormalizeDouble(dec.f.entry, _Digits);

      if(pending)      // the re-kiss form: a limit at the pending level
        {
         double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
         double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
         if(dec.f.dirn > 0)
           {
            if(px < ask) { limitSent = true; ok = trade.BuyLimit(lots, px, _Symbol, sl, tp, ORDER_TIME_GTC, 0, cmt); }
            else         ok = trade.Buy(lots, _Symbol, 0, sl, tp, cmt);   // re-kiss is NOW
           }
         else
           {
            if(px > bid) { limitSent = true; ok = trade.SellLimit(lots, px, _Symbol, sl, tp, ORDER_TIME_GTC, 0, cmt); }
            else         ok = trade.Sell(lots, _Symbol, 0, sl, tp, cmt);
           }
        }
      else             // BASE: live at the close - market, stops attached
        {
         if(dec.f.dirn > 0) ok = trade.Buy(lots, _Symbol, 0, sl, tp, cmt);
         else               ok = trade.Sell(lots, _Symbol, 0, sl, tp, cmt);
        }

      uint openRc = trade.ResultRetcode();
      if(openRc == TRADE_RETCODE_TIMEOUT || openRc == TRADE_RETCODE_CONNECTION)
         placementUnconfirmed = true;
      if(ok && (openRc == TRADE_RETCODE_DONE || openRc == TRADE_RETCODE_PLACED ||
                openRc == TRADE_RETCODE_DONE_PARTIAL))
        {
         if(limitSent)
           {
            pendTicket = trade.ResultOrder();
            // If the submitted order is not visible yet, reconcile on the
            // next update even if a resulting position is already visible.
            // Otherwise a zero order ticket could lead to a duplicate entry.
            placementUnconfirmed = !OrderSelect(pendTicket);
            lastEvent = (OrderSelect(pendTicket) ? "trade: pending verified @ " :
                         "trade: pending submitted, verification pending @ ") + DoubleToString(px, _Digits);
            Journal_Log("TRADE", tfName + " pending submitted @ " + DoubleToString(px, _Digits) +
                        " lots " + DoubleToString(lots, 2) + " SL" + DoubleToString(sl, _Digits) +
                        " TP" + DoubleToString(tp, _Digits),
                        "forecast " + dec.f.branch + "/" + dec.f.grade + " " +
                        IntegerToString(dec.f.votes) + "/5 - the hands follow");
           }
         else
           {
            AdoptPosition(dec, "opened");
            if(ticket == 0) placementUnconfirmed = true;
           }
        }
      else
        {
         lastEvent = (placementUnconfirmed ? "trade: ORDER OUTCOME UNKNOWN " : "trade: ORDER FAILED ") + IntegerToString((int)trade.ResultRetcode()) +
                     " (" + trade.ResultRetcodeDescription() + ") attempt " +
                     IntegerToString(tries) + "/" + IntegerToString(HD_MAXTRY);
         Journal_Log("TRADE", tfName + (placementUnconfirmed ? " order outcome unknown: " : " order failed: ") +
                     IntegerToString((int)trade.ResultRetcode()) + " " +
                     trade.ResultRetcodeDescription(),
                     placementUnconfirmed ? "new entries blocked until broker state is visible" :
                                            "broker rejected request; retry next bar");
        }
     }

   //----------------------------------------------------------------
   // ADOPT - take responsibility for a position with our magic
   // (also the orphan sweep: a recompile mid-trade re-adopts)
   //----------------------------------------------------------------
   void AdoptPosition(CDecision &dec, string how)
     {
      for(int i=0; i<PositionsTotal(); i++)
        {
         ulong t = PositionGetTicket(i);
         if(t == 0) continue;
         if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
         if(PositionGetInteger(POSITION_MAGIC) != magic)   continue;
         ticket = t;
         posId  = (long)PositionGetInteger(POSITION_IDENTIFIER);
         // v5.26 C: the open-bar law needs the REAL fill time - taken from the
         // broker, so a restored ticket carries the truth, not the reload time
         dec.f.openT = (datetime)PositionGetInteger(POSITION_TIME);
         lastEvent = "trade: " + how + " " + DoubleToString(PositionGetDouble(POSITION_VOLUME), 2) +
                     " @ " + DoubleToString(PositionGetDouble(POSITION_PRICE_OPEN), _Digits);
         Journal_Log("TRADE", tfName + " " + how + " lots " +
                     DoubleToString(PositionGetDouble(POSITION_VOLUME), 2) + " @ " +
                     DoubleToString(PositionGetDouble(POSITION_PRICE_OPEN), _Digits) +
                     " SL" + DoubleToString(PositionGetDouble(POSITION_SL), _Digits) +
                     " TP" + DoubleToString(PositionGetDouble(POSITION_TP), _Digits),
                     "forecast " + dec.f.branch + "/" + dec.f.grade + " " +
                     IntegerToString(dec.f.votes) + "/5 - stops live broker-side");
         return;
        }
     }

   //----------------------------------------------------------------
   // THE SYNC WIRE (the user's law): if the forecast's stops change
   // while the trade runs, the trade's stops follow. Silence when
   // equal - the wire never touches a matching contract.
   //----------------------------------------------------------------
   void SyncStops(CDecision &dec)
     {
      if(!PositionSelectByTicket(ticket)) return;
      // 5.8: a RESTORED ticket must still be OUR position before it is touched
      // (the hands never modify a foreign position)
      if(PositionGetString(POSITION_SYMBOL) != _Symbol ||
         PositionGetInteger(POSITION_MAGIC) != magic)
        {
         ticket = 0; posId = 0;
         dec.f.openT = 0;
         lastEvent = "trade: restored ticket is not ours - released";
         Journal_Log("TRADE", tfName + " restored ticket released",
                     "symbol/magic mismatch - nothing was modified");
         return;
        }
      // v5.26 C: a position that is ours also knows its own birth - the
      // open-bar law reads it from the broker, never from the reload clock
      if(dec.f.openT == 0)
         dec.f.openT = (datetime)PositionGetInteger(POSITION_TIME);
      // v5.25: the stop the forecast wants is the TRAIL once it is armed
      // (the plan's SL stays on the FORECAST row; the broker gets the tighter
      // of the two, and the trade row already prints the broker's own SL)
      double wantTp = NormalizeDouble(dec.f.tp, _Digits);
      double wantSl = NormalizeDouble(dec.SLForBroker(), _Digits);
      double pTp = PositionGetDouble(POSITION_TP);
      double pSl = PositionGetDouble(POSITION_SL);
      if(MathAbs(wantTp - pTp) < _Point/2 && MathAbs(wantSl - pSl) < _Point/2) return;
      // v5.25: never send a stop the price has already passed - the broker
      // rejects it (invalid stops) and the row would report a fake failure.
      // Such a stop means "the trade is being closed"; the retirement sweep
      // follows the closure when the broker reports it.
      MqlTick q;
      if(SymbolInfoTick(_Symbol, q))
        {
         double need = (double)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL) * _Point;
         if(need < _Point) need = _Point;
         if(dec.f.dirn > 0 && wantSl > q.bid - need) return;
         if(dec.f.dirn < 0 && wantSl < q.ask + need) return;
        }
      if(trade.PositionModify(ticket, wantSl, wantTp))
        {
         string slTxt = DoubleToString(wantSl, _Digits);
         string tpTxt = DoubleToString(wantTp, _Digits);
         if(dec.TrailArmed())
           {
            string scoreTxt = (dec.f.trailGrade == "" ? "-" :
                                IntegerToString(dec.f.trailVotes) + "/5 " + dec.f.trailGrade);
            lastEvent = "trade: TRAIL stop " + slTxt + " (score " + scoreTxt +
                        ") | TP " + tpTxt;
            Journal_Log("TRADE", tfName + " trail stop " + slTxt + " TP " + tpTxt,
                        "profit locked in steps - the live score at this bar: " +
                        IntegerToString(dec.f.trailVotes) + "/5 " + dec.f.trailGrade);
           }
         else
           {
            lastEvent = "trade: stops synced to the forecast (SL " + slTxt + " TP " + tpTxt + ")";
            Journal_Log("TRADE", tfName + " stops synced: SL " + slTxt + " TP " + tpTxt,
                        "the coupling law: the trade follows the forecast");
           }
        }
      else
        {
         lastEvent = "trade: sync FAILED " + IntegerToString((int)trade.ResultRetcode()) +
                     " (" + trade.ResultRetcodeDescription() + ")";
         Journal_Log("TRADE", tfName + " sync failed: " +
                     IntegerToString((int)trade.ResultRetcode()), "the wire reports, never lies");
        }
     }

   //----------------------------------------------------------------
   // GONE - the broker closed it (TP/SL) or the user did: read the
   // history and tell the truth about which door and how much
   //----------------------------------------------------------------
   bool HasClosingDeal(long pid)
     {
      if(pid <= 0 || !HistorySelectByPosition((ulong)pid)) return(false);
      int total = HistoryDealsTotal();
      double opened = 0.0, closed = 0.0;
      for(int i=0; i<total; i++)
        {
         ulong dt = HistoryDealGetTicket(i);
         long entry = HistoryDealGetInteger(dt, DEAL_ENTRY);
         double volume = HistoryDealGetDouble(dt, DEAL_VOLUME);
         if(entry == DEAL_ENTRY_IN) opened += volume;
         else if(entry == DEAL_ENTRY_OUT || entry == DEAL_ENTRY_OUT_BY) closed += volume;
        }
      // A prior partial close is not proof that the whole position is gone.
      return(opened > 0.0 && closed > 0.0 && closed + 1e-8 >= opened);
     }

   void OnPositionGone(CDecision &dec)
     {
      long pid = posId;
      // A missing position alone is not proof of closure: wait for the
      // broker's closing deal before clearing the ticket or the forecast.
      if(!HasClosingDeal(pid))
        {
         lastEvent = "trade: closure unconfirmed - waiting for broker history";
         return;
        }
      ticket = 0; posId = 0;
      dec.RetireOnTradeClosed("broker or manual position close");
      lastEvent = "trade: position closed - forecast retired";
      Journal_Log("TRADE", tfName + " position close confirmed",
                  "matching forecast retired; no retry for that forecast");
     }

   //----------------------------------------------------------------
   void JournalClosed(long pid, string why)
     {
      double profit = 0; string rTxt = "unknown";
      if(HistorySelectByPosition(pid))
        {
         int total = HistoryDealsTotal();
         for(int i=0; i<total; i++)
           {
            ulong dt = HistoryDealGetTicket(i);
            if((long)HistoryDealGetInteger(dt, DEAL_ENTRY) != DEAL_ENTRY_OUT) continue;
            profit = HistoryDealGetDouble(dt, DEAL_PROFIT);
            long r = (long)HistoryDealGetInteger(dt, DEAL_REASON);
            rTxt = (r == DEAL_REASON_TP ? "TP" :
                    (r == DEAL_REASON_SL ? "SL" :
                    (r == DEAL_REASON_EXPERT ? "hands" : "manual/broker")));
           }
        }
      Journal_Log("TRADE", tfName + " CLOSED " + rTxt + " " +
                  (profit >= 0 ? "+" : "") + DoubleToString(profit, 2) + " (real)",
                  "the forecast retired (" + why + ") - the trade followed");
     }

   //----------------------------------------------------------------
   // THE ROW - the real trade; ONE price at the end: ask for buys,
   // bid for sells (the user's law)
   //----------------------------------------------------------------
   void Compose(CDecision &dec)
     {
      // v5.20 THE TRADE ROW (the user's order, exact):
      // A/B/C | Buy/sell [Open/Limit] | E | L | SL | TP | P/L | ~n/nBar | Ask/Bid: x
      // Broker values win; the forecast supplies the grade, the contract
      // numbers and the duration. Markers colour only buy/sell and money.
      line = "";
      int    done = 0;
      if(dec.f.born > 0)
        {
         int age = iBarShift(_Symbol, dec.tf, dec.f.born);
         done = (age > 1 ? age - 1 : 0);
        }
      string gr = (dec.f.recovered ? "R" : (dec.f.grade == "" ? "-" : dec.f.grade));
      // a recovered trade has NO planned duration: say the elapsed bars only,
      // and say nothing at all when there is nothing true to say
      string dur = "";
      if(dec.f.durBars > 0)
         dur = "~" + IntegerToString(done) + "/" + IntegerToString(dec.f.durBars) + "Bar";
      else if(done > 0)
         dur = "~" + IntegerToString(done) + "Bar";

      if(ticket > 0 && PositionSelectByTicket(ticket))
        {
         double op = PositionGetDouble(POSITION_PRICE_OPEN);
         double vl = PositionGetDouble(POSITION_VOLUME);
         double sl = PositionGetDouble(POSITION_SL);
         double tp = PositionGetDouble(POSITION_TP);
         double pf = PositionGetDouble(POSITION_PROFIT);      // real money, broker truth
         bool   buy = ((long)PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
         double px  = (buy ? SymbolInfoDouble(_Symbol, SYMBOL_ASK)
                           : SymbolInfoDouble(_Symbol, SYMBOL_BID));
         string money = (pf >= 0 ? "+$" : "-$") + DoubleToString(MathAbs(pf), 2);
         line = tfName + "  " + gr + " | " +
                (buy ? Panel_MkUp() + "Buy" + Panel_MkEnd()
                     : Panel_MkDn() + "Sell" + Panel_MkEnd()) +
                " [Open] | E: " + DoubleToString(op, _Digits) +
                " | L: " + DoubleToString(vl, 2) +
                " | SL: " + DoubleToString(sl, _Digits) +
                " | TP: " + DoubleToString(tp, _Digits) +
                " | P/L: " + (pf >= 0 ? Panel_MkUp() : Panel_MkDn()) + money + Panel_MkEnd() +
                (dur == "" ? "" : " | " + dur) +
                " | " + (buy ? "Ask: " : "Bid: ") +
                DoubleToString(px, _Digits);
        }
      else if(pendTicket > 0 && OrderSelect(pendTicket))
        {
         long   otype = OrderGetInteger(ORDER_TYPE);
         double opx = OrderGetDouble(ORDER_PRICE_OPEN);
         double osl = OrderGetDouble(ORDER_SL);
         double otp = OrderGetDouble(ORDER_TP);
         double ovl = OrderGetDouble(ORDER_VOLUME_CURRENT);
         bool   buy = (otype == ORDER_TYPE_BUY_LIMIT);
         double px  = (buy ? SymbolInfoDouble(_Symbol, SYMBOL_ASK)
                           : SymbolInfoDouble(_Symbol, SYMBOL_BID));
         line = tfName + "  " + gr + " | " +
                (buy ? Panel_MkUp() + "Buy" + Panel_MkEnd()
                     : Panel_MkDn() + "Sell" + Panel_MkEnd()) +
                " [Limit] | E: " + DoubleToString(opx, _Digits) +
                " | L: " + DoubleToString(ovl, 2) +
                " | SL: " + DoubleToString(osl, _Digits) +
                " | TP: " + DoubleToString(otp, _Digits) +
                " | P/L: +$0.00" +                       // a resting order earns nothing yet
                (dur == "" ? "" : " | " + dur) +
                " | " + (buy ? "Ask: " : "Bid: ") +
                DoubleToString(px, _Digits);
        }
     }
  };
#endif // HANDS_MQH
