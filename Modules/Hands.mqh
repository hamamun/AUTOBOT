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
   bool     hedgeOK;        // hedging account?
   string   line;           // the AUTOTRADING row ("" = blank)
   string   lastEvent;      // the trade event row
   ulong    ticket;         // open position ticket (0 = none)
   ulong    pendTicket;     // pending order ticket (0 = none)
   long     posId;          // position identifier (history lookups)
   bool     prevLive;       // the forecast's life sign last update
   int      tries;          // attempts spent on the current forecast
   datetime lastTryBar;     // one attempt per closed bar
   datetime bornAt;         // v5.13: the birth bar the tracked order belongs to
   datetime positionBorn;   // birth of tracked position, kept through retirement
   long positionSeq;        // structured forecast sequence for this position
   double observedBest, observedWorst; // executable quotes observed while online
   long observedPid;
   bool observedGap;

   int      blockTF, blockScore;
   datetime blockedNoticeBorn;
   string   blockedNoticeReason;
   ulong    lastCancelAttempt;
   CTrade   trade;

   void Configure(int a_slot, string a_name, long a_magic, bool a_enabled)
     {
      slot = a_slot; tfName = a_name; magic = a_magic; enabled = a_enabled;
      line = ""; lastEvent = "";
      ticket = 0; pendTicket = 0; posId = 0;
      prevLive = false; tries = 0; lastTryBar = 0; bornAt = 0; positionBorn = 0; positionSeq = 0;
      observedBest=0; observedWorst=0; observedPid=0; observedGap=false;
      blockTF = 0; blockScore = 1; blockedNoticeBorn = 0;
      blockedNoticeReason = ""; lastCancelAttempt = 0;
      trade.SetExpertMagicNumber(magic);
      trade.SetDeviationInPoints(HD_DEV);
      // the filling mode the symbol actually supports (no 10030 surprises)
      int fm = (int)SymbolInfoInteger(_Symbol, SYMBOL_FILLING_MODE);
      if((fm & SYMBOL_FILLING_FOK) != 0)      trade.SetTypeFilling(ORDER_FILLING_FOK);
      else if((fm & SYMBOL_FILLING_IOC) != 0) trade.SetTypeFilling(ORDER_FILLING_IOC);
      else                                    trade.SetTypeFilling(ORDER_FILLING_RETURN);
      hedgeOK = ((ENUM_ACCOUNT_MARGIN_MODE)AccountInfoInteger(ACCOUNT_MARGIN_MODE)
                 == ACCOUNT_MARGIN_MODE_RETAIL_HEDGING);
     }

   // These keys are per account, symbol and magic/TF, separate from the
   // forecast persistence keys. The pending cancellation marker survives a
   // reinitialization or crash until all owned pending orders are gone.
   string FilterKey(string suffix)
     {
      return("AF_" + IntegerToString(AccountInfoInteger(ACCOUNT_LOGIN)) + "_" +
             _Symbol + "_" + IntegerToString(magic) + "_" + suffix);
     }

   bool ConfigureFilters(int tfBlock, int scoreBlock, CDecision &dec)
     {
      blockTF = tfBlock; blockScore = scoreBlock;
      string tfKey = FilterKey("tf"), scoreKey = FilterKey("score");
      if(StringLen(FilterKey("cancel")) > 63 || StringLen(FilterKey("score")) > 63)
        { Print("AUTOBOT: filter memory key too long; refusing initialization"); return(false); }
      // Before these inputs existed, the effective defaults were none/1.
      int oldTF = (GlobalVariableCheck(tfKey) ? (int)GlobalVariableGet(tfKey) : 0);
      int oldScore = (GlobalVariableCheck(scoreKey) ? (int)GlobalVariableGet(scoreKey) : 1);
      if(oldTF != blockTF || oldScore != blockScore)
         if(GlobalVariableSet(FilterKey("cancel"), 1) == 0) return(false);
      if(GlobalVariableSet(tfKey, blockTF) == 0 || GlobalVariableSet(scoreKey, blockScore) == 0)
         return(false);
      GlobalVariablesFlush();
      CancelFilterPendings(dec);
      return(true);
     }

   bool AdoptFilterFill(CDecision &dec, long filledId)
     {
      if(filledId <= 0) return(false);
      for(int j=PositionsTotal()-1; j>=0; j--)
        {
         ulong pt = PositionGetTicket(j);
         if(pt == 0 || PositionGetInteger(POSITION_IDENTIFIER) != filledId ||
            PositionGetString(POSITION_SYMBOL) != _Symbol ||
            PositionGetInteger(POSITION_MAGIC) != magic) continue;
         bool newlyAdopted = (ticket != pt);
         ticket = pt; posId = filledId;
         if(newlyAdopted) JournalPositionLink(dec,pt);
         if(newlyAdopted)
           {
            lastEvent = "trade: pending filled during filter change";
            Journal_Log("TRADE", tfName + " pending filled during filter change",
                        "the position continues under forecast management");
           }
         if(dec.f.live && dec.f.branch == "ALT" && !dec.f.trigged)
           {
            dec.f.trigged = true;
            dec.f.waterMark = dec.f.entry;
            dec.f.lastEvent = "TRIGGERED at pending - contract live";
           }
         return(true);
        }
      return(false);
     }

   // Returns false while cancellation is outstanding. Positions are never
   // deleted here. Retries also run with auto-trading disabled or closed.
   bool CancelFilterPendings(CDecision &dec)
     {
      string cancelKey = FilterKey("cancel");
      if(!GlobalVariableCheck(cancelKey)) return(true);
      ulong now = GetTickCount64();
      if(lastCancelAttempt > 0 && now - lastCancelAttempt < 1000) return(false);
      lastCancelAttempt = now;
      bool waiting = false;
      for(int i=OrdersTotal()-1; i>=0; i--)
        {
         ulong t = OrderGetTicket(i);
         if(t == 0 || OrderGetString(ORDER_SYMBOL) != _Symbol ||
            OrderGetInteger(ORDER_MAGIC) != magic) continue;
         // A partially filled pending may already have an open position.
         if(t == pendTicket)
            AdoptFilterFill(dec, OrderGetInteger(ORDER_POSITION_ID));
         // Persist before sending the delete: a crash must not re-place it.
         if(dec.f.live && dec.f.branch == "ALT")
           {
            if(GlobalVariableSet(FilterKey("skip"), (double)dec.f.born) == 0) return(false);
            GlobalVariablesFlush();
           }
         bool sent = trade.OrderDelete(t);
         uint ret = trade.ResultRetcode();
         if(sent && ret == TRADE_RETCODE_DONE && !OrderSelect(t))
           {
            // Keep the tracked ticket until history confirms whether any
            // volume filled before deletion (including a partial fill).
            lastEvent = "trade: pending canceled (filter changed)";
            Journal_Log("TRADE", tfName + " pending canceled: filter changed",
                        "the filter change cancels pending orders");
           }
         else
           {
            waiting = true;
            lastEvent = "trade: filter cancel FAILED " + IntegerToString((int)ret) + " (retry)";
            Journal_Log("TRADE", tfName + " filter cancel failed: " + IntegerToString((int)ret),
                        "pending cancellation retries; it can still fill");
           }
        }
      // A tracked order may have filled during cancellation or while the
      // EA was restarting. Do not treat a vanished pending as a new signal.
      if(pendTicket > 0 && !OrderSelect(pendTicket))
        {
         ulong old = pendTicket;
         if(!HistoryOrderSelect(old)) return(false);
         ENUM_ORDER_STATE st = (ENUM_ORDER_STATE)HistoryOrderGetInteger(old, ORDER_STATE);
         long filledId = HistoryOrderGetInteger(old, ORDER_POSITION_ID);
         bool anyFill = (st == ORDER_STATE_FILLED || st == ORDER_STATE_PARTIAL || filledId > 0);
         if(anyFill)
           {
            // Find the position created by this order, not another position
            // that happens to have the same magic number.
            if(filledId <= 0) return(false);
            bool found = AdoptFilterFill(dec, filledId);
            if(!found)
              {
               // It may already have opened and closed before we saw it.
               // A closing deal is proof; otherwise wait for visibility.
               bool closed = false;
               if(HistorySelectByPosition((ulong)filledId))
                  for(int j=HistoryDealsTotal()-1; j>=0; j--)
                    {
                     ulong deal = HistoryDealGetTicket(j);
                     if(deal == 0) continue;
                     ENUM_DEAL_ENTRY ent = (ENUM_DEAL_ENTRY)HistoryDealGetInteger(deal, DEAL_ENTRY);
                     if(ent == DEAL_ENTRY_OUT || ent == DEAL_ENTRY_OUT_BY)
                       { closed = true; break; }
                    }
               if(!closed) return(false);
               JournalPendingRecovery(dec,old);
               JournalClosed(filledId, "filter change");
               if(dec.f.live) dec.ForceRetire("the filled pending already closed - the story follows its order");
              }
           }
         else if(st != ORDER_STATE_CANCELED && st != ORDER_STATE_EXPIRED &&
                 st != ORDER_STATE_REJECTED)
            return(false);
         if(dec.f.live && dec.f.branch == "ALT")
           {
            if(GlobalVariableSet(FilterKey("skip"), (double)dec.f.born) == 0) return(false);
            GlobalVariablesFlush();
           }
         pendTicket = 0;
        }
      if(waiting) return(false);
      GlobalVariableDel(cancelKey);
      GlobalVariablesFlush();
      return(true);
     }

   bool FilterAllows(CDecision &dec)
     {
      string why = "";
      if(blockTF == slot+1) why = tfName + " filter";
      else if(dec.f.votes <= blockScore)
         why = "score " + IntegerToString(dec.f.votes) + "/5 (blocked through " +
               IntegerToString(blockScore) + "/5)";
      else if(GlobalVariableCheck(FilterKey("skip")) &&
              (datetime)GlobalVariableGet(FilterKey("skip")) == dec.f.born)
         why = "pending canceled after filter change";
      if(why == "") return(true);
      lastEvent = "trade blocked: " + why;
      if(blockedNoticeBorn != dec.f.born || blockedNoticeReason != why)
        {
         Journal_Log("TRADE", tfName + " trade blocked: " + why,
                     "filters prevent a new order, not forecast management");
         blockedNoticeBorn = dec.f.born; blockedNoticeReason = why;
        }
      return(false);
     }

   void ObservePosition()
     {
      if(ticket==0 || !PositionSelectByTicket(ticket)) return;
      long pid=PositionGetInteger(POSITION_IDENTIFIER);
      ENUM_POSITION_TYPE dir=(ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
      double px=SymbolInfoDouble(_Symbol,dir==POSITION_TYPE_BUY ? SYMBOL_BID : SYMBOL_ASK);
      if(px<=0) return;
      if(observedPid!=pid || observedBest<=0 || observedWorst<=0)
        { observedPid=pid; observedBest=px; observedWorst=px; }
      else if(dir==POSITION_TYPE_BUY)
        { if(px>observedBest) observedBest=px; if(px<observedWorst) observedWorst=px; }
      else
        { if(px<observedBest) observedBest=px; if(px>observedWorst) observedWorst=px; }
     }

   void JournalObserved(long pid)
     {
      string r[]; Journal_New(r,"OBSERVED_RANGE",tfName,Journal_ForecastId(tfName,positionBorn,positionSeq));
      r[J_POSITION]=IntegerToString(pid);
      if(observedPid==pid && observedBest>0 && observedWorst>0)
        { r[J_BEST]=DoubleToString(observedBest,_Digits); r[J_WORST]=DoubleToString(observedWorst,_Digits); }
      r[J_PHASE]=(observedGap ? "observed quotes; restart gap possible" : "observed quotes only");
      Journal_Emit(r);
     }

   void JournalPositionLink(CDecision &dec, ulong t)
     {
      if(!PositionSelectByTicket(t)) return;
      long pid=PositionGetInteger(POSITION_IDENTIFIER);
      if(observedPid!=pid) { observedPid=pid; observedBest=0; observedWorst=0; observedGap=false; }
      positionBorn=dec.f.born; positionSeq=dec.f.journalSeq;
      string id=Journal_ForecastId(tfName,positionBorn,positionSeq);
      string r[]; Journal_New(r,"POSITION_LINK",tfName,id);
      r[J_POSITION]=IntegerToString(pid); r[J_TICKET]=IntegerToString((long)t);
      r[J_EVENT_KEY]="LINK:"+id+":"+r[J_POSITION];
      r[J_CONFIRM]="candidate; verify entry deal order against forecast request";
      r[J_FILL]=DoubleToString(PositionGetDouble(POSITION_PRICE_OPEN),_Digits);
      r[J_LOTS]=DoubleToString(PositionGetDouble(POSITION_VOLUME),8);
      r[J_ACTUAL_SL]=DoubleToString(PositionGetDouble(POSITION_SL),_Digits);
      r[J_ACTUAL_TP]=DoubleToString(PositionGetDouble(POSITION_TP),_Digits);
      Journal_Emit(r);
     }

   // A pending can fill and close while the EA is offline. Recover only a
   // candidate from the saved broker order; the history panel independently
   // requires a matching recorded forecast request and entry deal.
   void JournalPendingRecovery(CDecision &dec, ulong order)
     {
      if(order==0 || !HistoryOrderSelect(order)) return;
      if(HistoryOrderGetString(order,ORDER_SYMBOL)!=_Symbol ||
         HistoryOrderGetInteger(order,ORDER_MAGIC)!=magic) return;
      long pid=HistoryOrderGetInteger(order,ORDER_POSITION_ID);
      if(pid<=0) return;
      string id=Journal_ForecastId(tfName,dec.f.born,dec.f.journalSeq);
      string r[]; Journal_New(r,"POSITION_LINK",tfName,id);
      r[J_POSITION]=IntegerToString(pid); r[J_ORDER]=IntegerToString((long)order);
      r[J_EVENT_KEY]="LINK:"+id+":"+r[J_POSITION];
      r[J_CONFIRM]="recovered candidate; verify entry deal order against forecast request";
      Journal_Emit(r);
      Journal_PositionDeals(tfName,dec.f.born,dec.f.journalSeq,pid,true);
     }

   void JournalModify(double oldSl, double oldTp, double wantSl,
                      double wantTp, bool sent, uint ret)
     {
      string r[]; Journal_New(r,"STOP_MODIFY",tfName,Journal_ForecastId(tfName,positionBorn,positionSeq));
      r[J_POSITION]=IntegerToString(posId); r[J_TICKET]=IntegerToString((long)ticket);
      r[J_OLD_SL]=DoubleToString(oldSl,_Digits); r[J_OLD_TP]=DoubleToString(oldTp,_Digits);
      r[J_WANT_SL]=DoubleToString(wantSl,_Digits); r[J_WANT_TP]=DoubleToString(wantTp,_Digits);
      r[J_BID]=Journal_Quote(SymbolInfoDouble(_Symbol,SYMBOL_BID));
      r[J_ASK]=Journal_Quote(SymbolInfoDouble(_Symbol,SYMBOL_ASK));
      r[J_RETCODE]=IntegerToString((int)ret);
      r[J_CONFIRM]=(sent && ret==TRADE_RETCODE_DONE ? "accepted; broker values unverified" : "not confirmed");
      if(PositionSelectByTicket(ticket))
        {
         double sl=PositionGetDouble(POSITION_SL), tp=PositionGetDouble(POSITION_TP);
         r[J_ACTUAL_SL]=DoubleToString(sl,_Digits); r[J_ACTUAL_TP]=DoubleToString(tp,_Digits);
         if(sent && ret==TRADE_RETCODE_DONE && MathAbs(sl-wantSl)<_Point/2 && MathAbs(tp-wantTp)<_Point/2)
            r[J_CONFIRM]="confirmed by position";
        }
      Journal_Emit(r);
     }

   // Only a tracked position belonging to this forecast may supply the
   // lock price. No order in auto mode means no assumed broker fill.
   double LockEntry(CDecision &dec)
     {
      if(!dec.f.live) return(0);
      if(ticket == 0) return(enabled ? 0 : dec.f.entry);  // advisor-only forecast
      if(bornAt != dec.f.born || !PositionSelectByTicket(ticket)) return(0);
      if(PositionGetString(POSITION_SYMBOL) != _Symbol ||
         PositionGetInteger(POSITION_MAGIC) != magic) return(0);
      ENUM_POSITION_TYPE kind = (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
      if((dec.f.dirn > 0 && kind != POSITION_TYPE_BUY) ||
         (dec.f.dirn < 0 && kind != POSITION_TYPE_SELL)) return(0);
      return(PositionGetDouble(POSITION_PRICE_OPEN));
     }

   //----------------------------------------------------------------
   // THE UPDATE - the coupling law, every tick and every heartbeat
   //----------------------------------------------------------------
   void Update(CDecision &dec, EClockState clk)
     {
      // A tracked open position remains on the normal management path
      // while an unrelated pending is being cancelled. Without a tracked
      // position, wait: the pending may have just filled.
      if(!CancelFilterPendings(dec) && ticket == 0) return;
      //--- life-sign detection FIRST (works even while disabled, so a
      //    mid-flight enable never opens an old forecast by surprise)
      bool justBorn    = (!prevLive && dec.f.live);   // the retirement path is the sweep below
      prevLive = dec.f.live;
      if(justBorn) tries = 0;               // a fresh forecast, fresh attempts

      if(!enabled)
        {
         line = "";
         if(lastEvent == "") lastEvent = "hands off (advisor only)";
         return;
        }
      if(!hedgeOK)
        {
         line = "";
         lastEvent = "netting account - hedging required, hands refuse";
         return;
        }

      if(clk != CS_CLOSED)
        {
         //--- a pending may have FILLED (order gone -> adopt the position)
         //    or been DELETED (user/broker) -> the forecast follows it out
         //    (v5.11: the re-place asymmetry is dead - the user's law)
         if(pendTicket > 0 && !OrderSelect(pendTicket))
           {
            pendTicket = 0;
            AdoptPosition(dec, "pending filled");
            if(ticket == 0)
               dec.ForceRetire("the pending was removed (user or broker) - the story follows its order");
           }

         //--- THE BORN-GUARD (v5.13 FIX-2): the forecast's birth changed
         //    = a NEW story (the swap door). The tracked order belongs to
         //    the OLD story - close/delete it FIRST; the fresh order
         //    opens below through the normal coupling. This is the fix
         //    for the SyncStops-contamination path (the old ticket must
         //    never wear the new story's stops). THE ATOMIC ORDER: the
         //    swap completes only when the old order is gone - a failed
         //    close retries next update (bornAt stays old), the fresh
         //    open waits (the coupling sees ticket/pend still set).
         if(!dec.f.live)
            bornAt = 0;                        // the story died: the tracking memory dies too
         else if(bornAt != dec.f.born)
           {
            bool swapped = true;
            if(ticket > 0)
              {
               if(PositionSelectByTicket(ticket))
                 {
                  if(trade.PositionClose(ticket))
                    {
                     lastEvent = "trade: swapped out - the fresh story takes the wheel";
                     Journal_Log("TRADE", tfName + " swapped out: the fresh story replaces it",
                                 "the swap door (v5.13): one story, one order");
                     // A true CTrade return does not prove the position closed.
                     // Record only broker history actually available; the
                     // structured summary checks the position is no longer live.
                     Journal_PositionDeals(tfName,positionBorn,positionSeq,posId);
                     JournalObserved(posId);
                     ticket = 0; posId = 0;
                    }
                  else
                    {
                     swapped = false;
                     lastEvent = "trade: swap close FAILED " +
                                 IntegerToString((int)trade.ResultRetcode()) +
                                 " - the old order leaves first (retry)";
                     Journal_Log("TRADE", tfName + " swap close failed: " +
                                 IntegerToString((int)trade.ResultRetcode()),
                                 "honest failure - the atomic order: the old order leaves first");
                    }
                 }
               else
                 {
                  //--- the old order died on its own the same instant (the
                  //    broker's SL/TP beat the swap): report it honestly
                  //    from the history - its story is already retired
                  //    (REVERSED); the fresh forecast must NOT die with it
                  JournalClosed(posId, "the swap door");
                  lastEvent = "trade: swapped out (the old order closed itself) - the fresh story takes the wheel";
                  ticket = 0; posId = 0;
                 }
              }
            if(swapped && pendTicket > 0)
              {
               if(!OrderSelect(pendTicket))
                  pendTicket = 0;              // vanished (filled->adopted above): nothing to delete
               else if(trade.OrderDelete(pendTicket))
                  pendTicket = 0;
               else
                  swapped = false;             // finish the swap on the next update
              }
            if(swapped)
               bornAt = dec.f.born;           // the fresh story takes the wheel
           }

         //--- THE COUPLING: birth opens; retirement closes (below)
         if(dec.f.live)
           {
            if(ticket == 0 && pendTicket == 0) OpenFor(dec);
            else if(ticket > 0)                SyncStops(dec);
            else if(pendTicket > 0)            SyncPending(dec);
           }
         else
           {
            //--- THE RETIREMENT SWEEP (the strongest form of the safety
            //    net): with no live forecast, NO trade of ours may exist
            //    - tracked or not. An orphan left by a clean start is
            //    still ours and still illegal; the broker's own SL/TP
            //    close is caught by the found-flag and reported from
            //    the deal history - the truth is never lost.
            bool found = false;
            for(int i=PositionsTotal()-1; i>=0; i--)
              {
               ulong t = PositionGetTicket(i);
               if(t == 0) continue;
               if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
               if(PositionGetInteger(POSITION_MAGIC) != magic)   continue;
               if(t == ticket) found = true;
               long pid = (long)PositionGetInteger(POSITION_IDENTIFIER);
               if(trade.PositionClose(t))
                 {
                  lastEvent = "trade: CLOSED by the forecast (forecast retired)";
                  JournalClosed(pid, "forecast retired");
                 }
               else
                 {
                  lastEvent = "trade: close FAILED " + IntegerToString((int)trade.ResultRetcode()) +
                              " (" + trade.ResultRetcodeDescription() + ")";
                  Journal_Log("TRADE", tfName + " close failed: " +
                              IntegerToString((int)trade.ResultRetcode()), "retry on the next update");
                 }
              }
            bool foundP = false;
            for(int i=OrdersTotal()-1; i>=0; i--)
              {
               ulong t = OrderGetTicket(i);
               if(t == 0) continue;
               if(OrderGetString(ORDER_SYMBOL) != _Symbol) continue;
               if(OrderGetInteger(ORDER_MAGIC) != magic)   continue;
               if(t == pendTicket) foundP = true;
               if(trade.OrderDelete(t))
                  lastEvent = "trade: pending canceled (forecast retired)";
               else
                  lastEvent = "trade: cancel FAILED " + IntegerToString((int)trade.ResultRetcode()) +
                              " (" + trade.ResultRetcodeDescription() + ")";
              }
            if(ticket > 0 && !found)     OnPositionGone(dec);   // the broker beat us to it
            if(pendTicket > 0 && !foundP) pendTicket = 0;    // vanished: filled->adopt above, or gone
            ticket = 0; posId = 0; pendTicket = 0; bornAt = 0;
           }

         //--- did the position vanish broker-side (TP/SL/manual)?
         if(ticket > 0 && !PositionSelectByTicket(ticket))
            OnPositionGone(dec);
        }

      ObservePosition();
      Compose(dec);
     }

   //----------------------------------------------------------------
   // THE PENDING WIRE (v5.13 FIX-3, the user's law): the resting order
   // is born of the forecast - its entry/SL/TP follow the forecast the
   // same bar (the trail's walk reaches the pending too). Silence when
   // equal - the wire never touches a matching contract.
   //----------------------------------------------------------------
   void SyncPending(CDecision &dec)
     {
      if(!OrderSelect(pendTicket)) return;
      double wantPx = NormalizeDouble(dec.f.entry, _Digits);
      double wantSl = NormalizeDouble(dec.f.sl, _Digits);
      double wantTp = NormalizeDouble(dec.f.tp, _Digits);
      double oPx = OrderGetDouble(ORDER_PRICE_OPEN);
      double oSl = OrderGetDouble(ORDER_SL);
      double oTp = OrderGetDouble(ORDER_TP);
      if(MathAbs(wantPx - oPx) < _Point/2 && MathAbs(wantSl - oSl) < _Point/2 &&
         MathAbs(wantTp - oTp) < _Point/2) return;
      bool sent=trade.OrderModify(pendTicket,wantPx,wantSl,wantTp,ORDER_TIME_GTC,0);
      uint ret=trade.ResultRetcode();
      string jr[]; Journal_New(jr,"PENDING_MODIFY",tfName,Journal_ForecastId(tfName,dec.f.born,dec.f.journalSeq));
      jr[J_ORDER]=IntegerToString((long)pendTicket); jr[J_ENTRY]=DoubleToString(wantPx,_Digits);
      jr[J_OLD_SL]=DoubleToString(oSl,_Digits); jr[J_OLD_TP]=DoubleToString(oTp,_Digits);
      jr[J_WANT_SL]=DoubleToString(wantSl,_Digits); jr[J_WANT_TP]=DoubleToString(wantTp,_Digits);
      jr[J_RETCODE]=IntegerToString((int)ret); jr[J_CONFIRM]="not confirmed";
      if(OrderSelect(pendTicket))
        {
         double actualPx=OrderGetDouble(ORDER_PRICE_OPEN), actualSl=OrderGetDouble(ORDER_SL), actualTp=OrderGetDouble(ORDER_TP);
         jr[J_ACTUAL_SL]=DoubleToString(actualSl,_Digits); jr[J_ACTUAL_TP]=DoubleToString(actualTp,_Digits);
         if(sent && ret==TRADE_RETCODE_DONE && MathAbs(actualPx-wantPx)<_Point/2 &&
            MathAbs(actualSl-wantSl)<_Point/2 && MathAbs(actualTp-wantTp)<_Point/2)
            jr[J_CONFIRM]="confirmed by order";
        }
      Journal_Emit(jr);
      if(sent)
        {
         lastEvent = "trade: stops synced (pending) (entry " + DoubleToString(wantPx, _Digits) +
                     " SL " + DoubleToString(wantSl, _Digits) +
                     " TP " + DoubleToString(wantTp, _Digits) + ")";
         Journal_Log("TRADE", tfName + " stops synced (pending): entry " +
                     DoubleToString(wantPx, _Digits) + " SL " + DoubleToString(wantSl, _Digits) +
                     " TP " + DoubleToString(wantTp, _Digits),
                     "the coupling law: the order follows the forecast (v5.13)");
        }
      else
        {
         lastEvent = "trade: pending sync FAILED " + IntegerToString((int)trade.ResultRetcode()) +
                     " (" + trade.ResultRetcodeDescription() + ")";
         Journal_Log("TRADE", tfName + " pending sync failed: " +
                     IntegerToString((int)trade.ResultRetcode()),
                     "honest failure - retry on the next update");
        }
     }

   //----------------------------------------------------------------
   // THE RESTART MEMORY (v5.13 FIX-4): the tracked order's tickets are
   // written to terminal GlobalVariables every heartbeat, so a restart
   // can find the order and RE-ADOPT it (never re-open, never sweep).
   //----------------------------------------------------------------
   void PersistTicket()
     {
      string p = "AB_" + _Symbol + "_" + tfName + "_";
      if(ticket > 0)
        { GlobalVariableSet(p + "tk", (double)ticket); GlobalVariableSet(p + "pid", (double)posId); }
      else { GlobalVariableDel(p + "tk"); GlobalVariableDel(p + "pid"); }
      if(ticket>0 && observedPid==posId && posId<=9007199254740991 && observedBest>0 && observedWorst>0)
        {
         GlobalVariableSet(FilterKey("obsPid"),(double)posId);
         GlobalVariableSet(FilterKey("obsBorn"),(double)positionBorn);
         GlobalVariableSet(FilterKey("obsSeq"),(double)positionSeq);
         GlobalVariableSet(FilterKey("obsBest"),observedBest);
         GlobalVariableSet(FilterKey("obsWorst"),observedWorst);
        }
      if(pendTicket > 0) GlobalVariableSet(p + "ptk", (double)pendTicket);
      else               GlobalVariableDel(p + "ptk");
     }

   void RestoreAdoptPosition(ulong t, CDecision &dec)
     {
      if(!PositionSelectByTicket(t)) return;
      ticket = t;
      posId  = (long)PositionGetInteger(POSITION_IDENTIFIER);
      prevLive = true; bornAt = dec.f.born; tries = 0;
      JournalPositionLink(dec,t);
      if(posId<=9007199254740991 && GlobalVariableCheck(FilterKey("obsPid")) &&
         (long)GlobalVariableGet(FilterKey("obsPid"))==posId && GlobalVariableCheck(FilterKey("obsBorn")) &&
         (datetime)GlobalVariableGet(FilterKey("obsBorn"))==dec.f.born &&
         GlobalVariableCheck(FilterKey("obsSeq")) && (long)GlobalVariableGet(FilterKey("obsSeq"))==dec.f.journalSeq &&
         GlobalVariableCheck(FilterKey("obsBest")) && GlobalVariableCheck(FilterKey("obsWorst")))
        { observedBest=GlobalVariableGet(FilterKey("obsBest")); observedWorst=GlobalVariableGet(FilterKey("obsWorst")); }
      observedGap=true;
      lastEvent = "trade: restored with order (re-adopted, never re-opened)";
      dec.f.lastEvent = "(restored with order) - the doors judge on the first closed bar";
      Journal_Log("TRADE", tfName + " restored: re-adopted ticket " +
                  IntegerToString((int)t) + " @ " +
                  DoubleToString(PositionGetDouble(POSITION_PRICE_OPEN), _Digits) +
                  " SL" + DoubleToString(PositionGetDouble(POSITION_SL), _Digits) +
                  " TP" + DoubleToString(PositionGetDouble(POSITION_TP), _Digits),
                  "the persistence amendment (v5.13): the order keeps its forecast");
     }

   void RestoreAdoptPending(ulong t, CDecision &dec)
     {
      if(!OrderSelect(t)) return;
      pendTicket = t;
      prevLive = true; bornAt = dec.f.born; tries = 0;
      lastEvent = "trade: restored with pending (re-adopted, never re-placed)";
      dec.f.lastEvent = "(restored with pending) - the doors judge on the first closed bar";
      Journal_Log("TRADE", tfName + " restored: re-adopted pending " +
                  IntegerToString((int)t),
                  "the persistence amendment (v5.13): the order keeps its forecast");
     }

   //----------------------------------------------------------------
   // OPEN - only a live forecast can reach this line of code
   //----------------------------------------------------------------
   void OpenFor(CDecision &dec)
     {
      if(GlobalVariableCheck(FilterKey("cancel"))) return;
      if(!FilterAllows(dec)) return;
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
      bool pending = (dec.f.branch == "ALT" && !dec.f.trigged);
      double px = NormalizeDouble(dec.f.entry, _Digits);

      if(pending)      // the re-kiss form: a limit at the pending level
        {
         double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
         double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
         if(dec.f.dirn > 0)
           {
            if(px < ask) ok = trade.BuyLimit(lots, px, _Symbol, sl, tp, ORDER_TIME_GTC, 0, cmt);
            else         ok = trade.Buy(lots, _Symbol, 0, sl, tp, cmt);   // re-kiss is NOW
           }
         else
           {
            if(px > bid) ok = trade.SellLimit(lots, px, _Symbol, sl, tp, ORDER_TIME_GTC, 0, cmt);
            else         ok = trade.Sell(lots, _Symbol, 0, sl, tp, cmt);
           }
        }
      else             // BASE: live at the close - market, stops attached
        {
         if(dec.f.dirn > 0) ok = trade.Buy(lots, _Symbol, 0, sl, tp, cmt);
         else               ok = trade.Sell(lots, _Symbol, 0, sl, tp, cmt);
        }

      string req[]; Journal_New(req,"ORDER_ATTEMPT",tfName,Journal_ForecastId(tfName,dec.f.born,dec.f.journalSeq));
      req[J_DIRECTION]=(dec.f.dirn>0 ? "BUY":"SELL"); req[J_BRANCH]=dec.f.branch;
      req[J_LOTS]=DoubleToString(lots,8); req[J_ENTRY]=DoubleToString(px,_Digits);
      req[J_WANT_SL]=DoubleToString(sl,_Digits); req[J_WANT_TP]=DoubleToString(tp,_Digits);
      req[J_ORDER]=IntegerToString((long)trade.ResultOrder()); req[J_RETCODE]=IntegerToString((int)trade.ResultRetcode());
      req[J_PHASE]=(pending ? "ALT order request":"market order request");
      req[J_CONFIRM]=(ok ? "request returned true; verify broker" : "request returned false");
      Journal_Emit(req);
      if(ok)
        {
         if(pending)
           {
            pendTicket = trade.ResultOrder();
            lastEvent = "trade: pending placed @ " + DoubleToString(px, _Digits);
            Journal_Log("TRADE", tfName + " pending placed @ " + DoubleToString(px, _Digits) +
                        " lots " + DoubleToString(lots, 2) + " SL" + DoubleToString(sl, _Digits) +
                        " TP" + DoubleToString(tp, _Digits),
                        "forecast " + dec.f.branch + "/" + dec.f.grade + " " +
                        IntegerToString(dec.f.votes) + "/5 - the hands follow");
           }
         else
            AdoptPosition(dec, "opened");
        }
      else
        {
         lastEvent = "trade: ORDER FAILED " + IntegerToString((int)trade.ResultRetcode()) +
                     " (" + trade.ResultRetcodeDescription() + ") attempt " +
                     IntegerToString(tries) + "/" + IntegerToString(HD_MAXTRY);
         Journal_Log("TRADE", tfName + " order failed: " +
                     IntegerToString((int)trade.ResultRetcode()) + " " +
                     trade.ResultRetcodeDescription(),
                     "the broker refused - honest failure, retry next bar");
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
         JournalPositionLink(dec,t);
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
      double wantTp = NormalizeDouble(dec.f.tp, _Digits);
      double wantSl = NormalizeDouble(dec.f.sl, _Digits);
      double pTp = PositionGetDouble(POSITION_TP);
      double pSl = PositionGetDouble(POSITION_SL);
      if(MathAbs(wantTp - pTp) < _Point/2 && MathAbs(wantSl - pSl) < _Point/2) return;
      bool sent=trade.PositionModify(ticket, wantSl, wantTp);
      uint ret=trade.ResultRetcode();
      JournalModify(pSl,pTp,wantSl,wantTp,sent,ret);
      if(sent)
        {
         lastEvent = "trade: stops synced (SL " +
                     DoubleToString(wantSl, _Digits) + " TP " + DoubleToString(wantTp, _Digits) + ")";
         Journal_Log("TRADE", tfName + " stops synced: SL " + DoubleToString(wantSl, _Digits) +
                     " TP " + DoubleToString(wantTp, _Digits),
                     "the coupling law: the trade follows the forecast");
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
   void OnPositionGone(CDecision &dec)
     {
      long pid = posId;
      Journal_PositionDeals(tfName,positionBorn,positionSeq,pid);
      JournalObserved(pid);
      ticket = 0; posId = 0;
      double profit = 0; string rTxt = "unknown";   // BEFORE the block: used after it
                                                    // (the v5.09 door read it out of scope
                                                    //  - a guaranteed F7 error, caught pre-build)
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
                    (r == DEAL_REASON_CLIENT ? "manual (user)" :
                    (r == DEAL_REASON_EXPERT ? "expert" : "manual/broker"))));
           }
         lastEvent = "trade: CLOSED " + rTxt + " " + (profit >= 0 ? "+" : "") +
                     DoubleToString(profit, 2) + " (real)";
         Journal_Log("TRADE", tfName + " CLOSED " + rTxt + " " +
                     DoubleToString(profit, 2) + " (real)",
                     "the broker executed - the exam compares with the forecast");
        }
      // THE COUPLING DOOR: the position's death retires its live forecast
      // immediately - no window, no re-open on the same story
      dec.ForceRetire(rTxt == "manual (user)" ?
                      "STOPPED by the user (manual close) - the story follows its trade" :
                      "STOPPED by the broker (" + rTxt + " fired) - the story follows its trade");
     }

   //----------------------------------------------------------------
   void JournalClosed(long pid, string why)
     {
      Journal_PositionDeals(tfName,(pid==posId ? positionBorn : 0),(pid==posId ? positionSeq : 0),pid);
      if(pid==posId) JournalObserved(pid);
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
                    (r == DEAL_REASON_EXPERT ? "hands" :
                    (r == DEAL_REASON_CLIENT ? "manual (user)" : "manual/broker"))));
           }
        }
      Journal_Log("TRADE", tfName + " CLOSED " + rTxt + " " +
                  (profit >= 0 ? "+" : "") + DoubleToString(profit, 2) + " (real)",
                  "the forecast retired (" + why + ") - the trade followed");
     }

   //----------------------------------------------------------------
   // THE ROW - the real trade; ONE price at the end: ask for buys,
   // bid for sells (the user's law - unchanged in the CODE, now NAMED
   // on the row per panelfix P-3: BID:/ASK:). The branch letter and
   // the TP-distance parenthetical are the SHOW pass-through from the
   // decision (display wiring only - tpMoney stays Decision's own).
   //----------------------------------------------------------------
   void Compose(CDecision &dec)
     {
      string bl = (dec.f.branch == "BASE" ? "B" : "A");   // the branch LETTER, dynamic
                                                           // (the confirmed ruling) - declared
                                                           // here: BOTH branches use it
      if(ticket > 0 && PositionSelectByTicket(ticket))
        {
         double op = PositionGetDouble(POSITION_PRICE_OPEN);
         double vl = PositionGetDouble(POSITION_VOLUME);
         double sl = PositionGetDouble(POSITION_SL);
         double tp = PositionGetDouble(POSITION_TP);
         double pf = PositionGetDouble(POSITION_PROFIT);
         long   pt = PositionGetInteger(POSITION_TYPE);
         bool   buy = (pt == POSITION_TYPE_BUY);
         double px  = (buy ? SymbolInfoDouble(_Symbol, SYMBOL_ASK)
                           : SymbolInfoDouble(_Symbol, SYMBOL_BID));
         //--- the P-3 OPEN row (panelfix.md, the user's byte-exact form)
         line = tfName + " " + bl + " " + (buy ? "[BUY]" : "[SELL]") +
                " E:" + DoubleToString(op, _Digits) +
                " L:" + DoubleToString(vl, 2) +
                " SL:" + DoubleToString(sl, _Digits) +
                " TP:" + DoubleToString(tp, _Digits) +
                " P/L:$" + (pf >= 0 ? "+" : "-") + DoubleToString(MathAbs(pf), 2);
         if(dec.f.tpMoney > 0)                       // the TP-distance money =
           {                                          // floating P/L minus the
            double gap = pf - dec.f.tpMoney;          // forecast's profit-at-TP
            line += " (" + (gap >= 0 ? "+$" : "-$") + DoubleToString(MathAbs(gap), 2) + ")";
           }
         line += (buy ? " ASK:" : " BID:") + DoubleToString(px, _Digits);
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
         //--- the P-3 PENDING row (panelfix.md, the user's byte-exact form)
         line = tfName + " " + bl + " " + (buy ? "[BUY]" : "[SELL]") +
                " PENDING" +
                " E:" + DoubleToString(opx, _Digits) +
                " L:" + DoubleToString(ovl, 2) +
                " SL:" + DoubleToString(osl, _Digits) +
                " TP:" + DoubleToString(otp, _Digits) +
                (buy ? " ASK:" : " BID:") + DoubleToString(px, _Digits);
        }
      else
         line = "";                        // the blank stays, like forecast
     }
  };
#endif // HANDS_MQH
