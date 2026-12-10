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
#define HD_QUOTE_MAX_AGE 60  // a trading quote older than this (seconds) is not live
#define HD_GONE_WAITS 20     // updates a vanished ticket may stay unexplained before it is a phantom
#define HD_INTENT_MS  120000 // v5.17 (audit A-1): an open intent may outlive its story this long
                             // (ms) before it is abandoned as unresolvable - never forever

// v5.17 (audit C-1): one generation number per OnTick, bumped by the
// orchestrator, so a hands slot can tell "already tried this tick" from
// "tried on a previous tick, free to retry".
ulong g_tickGen = 1;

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
   datetime triesBorn;      // v5.17 (audit A-2): the birth those attempts belong to
   datetime lastTryBar;     // one attempt per closed bar
   datetime bornAt;         // v5.13: the birth bar the tracked order belongs to
   datetime positionBorn;   // birth of tracked position, kept through retirement
   long positionSeq;        // structured forecast sequence for this position
   double observedBest, observedWorst; // executable quotes observed while online
   long observedPid;
   bool observedGap;
   bool     recoveryBlocked; // identity is ambiguous; never guess ownership
   string   termNote;        // v5.15: why the TERMINAL link is not usable ("" = ok)
   int      goneWaits;       // v5.16: consecutive ticks a tracked ticket was not a live position
   ulong    intentSince;     // v5.17: first tick an open intent owned no live story
   datetime lastSyncNoteBar; // v5.17: one unconfirmed-sync journal row per bar
   uint     lastSyncNoteRet; // v5.17: ...and only when the reason changed
   ulong    closeSentTicket;  // v5.17 (audit C-1): ticket already asked to close this tick
   ulong    closeSentOrder;   // v5.17: pending order already asked to delete this tick
   ulong    closeSentGen;     // v5.17: which tick generation those two belong to

   int      blockTF, blockScore;
   datetime blockedNoticeBorn;
   string   blockedNoticeReason;
   ulong    lastCancelAttempt;
   ulong    lastUnconfirmedAt; // journal heartbeat while a pend stays stuck
   datetime lastBlockedCloseBar; // v5.16: one journal row per bar while a close is owed
   CTrade   trade;

   void Configure(int a_slot, string a_name, long a_magic, bool a_enabled)
     {
      slot = a_slot; tfName = a_name; magic = a_magic; enabled = a_enabled;
      line = ""; lastEvent = "";
      ticket = 0; pendTicket = 0; posId = 0;
      prevLive = false; tries = 0; triesBorn = 0; lastTryBar = 0; bornAt = 0; positionBorn = 0; positionSeq = 0;
      observedBest=0; observedWorst=0; observedPid=0; observedGap=false;
      recoveryBlocked = false; termNote = ""; goneWaits = 0;
      intentSince = 0; lastSyncNoteBar = 0; lastSyncNoteRet = 0;
      closeSentTicket = 0; closeSentOrder = 0; closeSentGen = 0;
      blockTF = 0; blockScore = 1; blockedNoticeBorn = 0;
      blockedNoticeReason = ""; lastCancelAttempt = 0; lastUnconfirmedAt = 0;
      lastBlockedCloseBar = 0;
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

   // Account-server-scoped trading identities; terminal globals are shared
   // across accounts. Stable 32-bit FNV-1a fingerprint of the server name.
   string TrackKey(string suffix)
     {
      return(FilterKey("r" + IntegerToString(Decision_ServerHash()) + "_" + suffix));
     }

   bool ConfigureFilters(int tfBlock, int scoreBlock, CDecision &dec)
     {
      blockTF = tfBlock; blockScore = scoreBlock;
      string tfKey = FilterKey("tf"), scoreKey = FilterKey("score");
      if(StringLen(FilterKey("cancel")) > 63 || StringLen(FilterKey("score")) > 63 ||
         StringLen(TrackKey("reqorder")) > 63 || StringLen(TrackKey("born")) > 63)
        { Print("AUTOBOT: filter or trade memory key too long; refusing initialization"); return(false); }
      // Before these inputs existed, the effective defaults were none/1.
      int oldTF = (GlobalVariableCheck(tfKey) ? (int)GlobalVariableGet(tfKey) : 0);
      int oldScore = (GlobalVariableCheck(scoreKey) ? (int)GlobalVariableGet(scoreKey) : 1);
      if(oldTF != blockTF || oldScore != blockScore)
         if(GlobalVariableSet(FilterKey("cancel"), 1) == 0) return(false);
      if(GlobalVariableSet(tfKey, blockTF) == 0 || GlobalVariableSet(scoreKey, blockScore) == 0)
         return(false);
      GlobalVariablesFlush();
      if(!recoveryBlocked && !GlobalVariableCheck(TrackKey("open"))) CancelFilterPendings(dec);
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
         if(newlyAdopted && bornAt == dec.f.born) JournalPositionLink(dec,pt);
         if(newlyAdopted)
           {
            lastEvent = "trade: broker position matched to order";
            Journal_Log("TRADE", tfName + " broker position matched to order",
                        "the position continues under forecast management");
           }
         if(dec.f.live && bornAt == dec.f.born && dec.f.branch == "ALT" && !dec.f.trigged)
           {
            dec.f.trigged = true;
            dec.f.waterMark = dec.f.entry;
            dec.f.lastEvent = "TRIGGERED at pending - broker position confirmed";
            dec.Persist();
           }
         return(true);
        }
      return(false);
     }

   // v5.17 (audit A-1, THE WEDGE): this resolver used to require
   // `dec.f.live && dec.f.born == bornAt`. The intent is written BEFORE the
   // send, so any result that was neither "accepted" nor in a short
   // hard-coded reject list (REQUOTE 10004, TIMEOUT 10012, PRICE_CHANGED
   // 10020, CONNECTION 10031, POSITION_CLOSED 10036, ...) left `open` set -
   // and the moment the forecast then retired through any door, the
   // condition became permanently false. The intent could never resolve,
   // every later Update() returned here, and the timeframe's trading AND
   // its declarations were dead until the global was deleted by hand.
   //
   // The intent is scoped to the BIRTH it was written under. A story that
   // has retired can no longer be duplicated by a fresh one, so an intent
   // the broker never identified is abandoned - with a journal row, after a
   // bounded wait, and only when it provably belongs to no live story.
   void AbandonOpenIntent(string why)
     {
      Journal_Log("TRADE", tfName + " open intent abandoned: " + why,
                  "no order or deal can ever resolve it; the timeframe is free again");
      GlobalVariableDel(TrackKey("open"));
      GlobalVariableDel(TrackKey("reqorder"));
      GlobalVariableDel(TrackKey("deal"));
      GlobalVariablesFlush();
      intentSince = 0;
     }

   // Resume a request interrupted after the broker returned a ticket. Market
   // orders may supply a deal rather than an order in MqlTradeResult. Resolve
   // only the exact saved deal; an unavailable history record remains unknown.
   bool ResolveOpenIntent(CDecision &dec)
     {
      if(!GlobalVariableCheck(TrackKey("open"))) { intentSince = 0; return(true); }
      if(!(bool)TerminalInfoInteger(TERMINAL_CONNECTED)) return(false);
      double savedBorn = GlobalVariableGet(TrackKey("open"));
      if(savedBorn <= 0) return(false);
      datetime intentBorn = (datetime)savedBorn;
      // Whose story is this intent? It is still OWNED only if the live
      // forecast claims that birth, or a broker object we actually track
      // belongs to it. A bare bornAt is residue - Update() clears it only at
      // the END, which this early return never reaches - so trusting it alone
      // would rebuild the very wedge this fix removes.
      bool ownStory = ((dec.f.live && dec.f.born == intentBorn) ||
                       ((ticket > 0 || pendTicket > 0) && bornAt == intentBorn));

      // Bounded wait for an intent that belongs to no live story. Measured
      // on the terminal clock, not on ticks, so a quiet symbol is not
      // starved of the answer.
      if(!ownStory)
        {
         ulong now = GetTickCount64();
         if(intentSince == 0) intentSince = now;
         else if(now - intentSince > HD_INTENT_MS)
           { AbandonOpenIntent("the story retired and no broker identity ever arrived"); return(true); }
        }
      else intentSince = 0;

      ulong order = 0;
      bool identityKnown = false;
      if(GlobalVariableCheck(TrackKey("reqorder")))
        {
         double v = GlobalVariableGet(TrackKey("reqorder"));
         if(v <= 0 || v > 9007199254740991.0) return(false);
         order = (ulong)v; identityKnown = true;
        }
      else if(GlobalVariableCheck(TrackKey("deal")))
        {
         double v = GlobalVariableGet(TrackKey("deal"));
         if(v <= 0 || v > 9007199254740991.0) return(false);
         ulong deal = (ulong)v;
         if(HistoryDealSelect(deal))
           {
            if(HistoryDealGetString(deal, DEAL_SYMBOL) != _Symbol ||
               HistoryDealGetInteger(deal, DEAL_MAGIC) != magic ||
               HistoryDealGetInteger(deal, DEAL_ENTRY) != DEAL_ENTRY_IN)
              {
               // A foreign deal can never answer this intent. While it is
               // the live story's, keep waiting (it may still appear); once
               // the story is gone, it is not evidence of our fill.
               return(ownStory ? false : true);
              }
            long o = HistoryDealGetInteger(deal, DEAL_ORDER);
            if(o > 0 && o <= 9007199254740991) { order = (ulong)o; identityKnown = true; }
           }
        }

      if(!identityKnown)
        {
         // No order and no deal: the result carried neither. That is not
         // evidence of a fill, but it must not wedge the timeframe either.
         return(false);
        }
      if(pendTicket > 0 && pendTicket != order)
        {
         // A different order is already tracked. While this is the live
         // story's intent the conflict is real and waits; once the story is
         // gone it is a stale memory, and the bounded wait above settles it.
         return(false);
        }
      if(GlobalVariableSet(TrackKey("ptk"), (double)order) == 0 ||
         GlobalVariableSet(TrackKey("born"), (double)intentBorn) == 0) return(false);
      pendTicket = order;
      if(ownStory) bornAt = intentBorn;
      GlobalVariablesFlush();
      // The history panel verifies the entry deal's order against an
      // ORDER_ATTEMPT row. Market requests may initially have recorded
      // order zero; emit the resolved identity before clearing the intent.
      string row[]; Journal_New(row,"ORDER_ATTEMPT",tfName,Journal_ForecastId(tfName,dec.f.born,dec.f.journalSeq));
      row[J_ORDER]=IntegerToString((long)order); row[J_PHASE]="resolved broker order identity";
      row[J_CONFIRM]="request identity recovered; broker entry deal still required";
      Journal_Emit(row);
      if(!GlobalVariableDel(TrackKey("open"))) return(false);
      GlobalVariableDel(TrackKey("reqorder"));
      GlobalVariableDel(TrackKey("deal"));
      GlobalVariablesFlush();
      intentSince = 0;
      return(true);
     }

   // A single exit deal can be only a partial close. Require the selected
   // history to account for the full entry volume before claiming closure.
   bool PositionClosedInHistory(long pid)
     {
      if(pid <= 0 || !HistorySelectByPosition((ulong)pid)) return(false);
      double entered = 0, exited = 0;
      for(int i=0; i<HistoryDealsTotal(); i++)
        {
         ulong d = HistoryDealGetTicket(i);
         if(d == 0) return(false);
         ENUM_DEAL_TYPE type = (ENUM_DEAL_TYPE)HistoryDealGetInteger(d, DEAL_TYPE);
         if(type != DEAL_TYPE_BUY && type != DEAL_TYPE_SELL) continue;
         ENUM_DEAL_ENTRY ent = (ENUM_DEAL_ENTRY)HistoryDealGetInteger(d, DEAL_ENTRY);
         double volume = HistoryDealGetDouble(d, DEAL_VOLUME);
         if(volume <= 0) return(false);
         if(ent == DEAL_ENTRY_IN) entered += volume;
         else if(ent == DEAL_ENTRY_OUT || ent == DEAL_ENTRY_OUT_BY) exited += volume;
         else return(false); // ambiguous reversal or unfamiliar entry type
        }
      double step = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
      double tolerance = MathMax(step > 0 ? step * 0.25 : 0.0, 0.00000001);
      return(entered > 0 && exited > 0 && MathAbs(entered - exited) <= tolerance);
     }

   // THE DEAL WIRE (FIX-6, the root-cause fix): the order record is not
   // the only broker evidence of a fill. When the executed order cannot
   // be selected from history, sits in a non-terminal state, or carries
   // no ORDER_POSITION_ID, the ENTRY DEAL is the broker's own exact link
   // from THIS order to the position it opened (DEAL_ORDER ->
   // DEAL_POSITION_ID). Identity from the broker, never a guess; with no
   // such deal the outcome stays unresolved, exactly as before.
   long DealPositionId(ulong order)
     {
      if(order == 0) return(0);
      // The order was placed at/after its forecast's birth bar; that
      // bounds the deal window (same request form TradeHistory uses).
      datetime from = (bornAt > 0 ? bornAt : TimeCurrent() - 604800);
      if(!HistorySelect(from, TimeCurrent() + 86400)) return(0);
      for(int i = HistoryDealsTotal() - 1; i >= 0; i--)
        {
         ulong d = HistoryDealGetTicket(i);
         if(d == 0) continue;
         if((ulong)HistoryDealGetInteger(d, DEAL_ORDER) != order) continue;
         if(HistoryDealGetString(d, DEAL_SYMBOL) != _Symbol ||
            HistoryDealGetInteger(d, DEAL_MAGIC) != magic) continue;
         if((ENUM_DEAL_ENTRY)HistoryDealGetInteger(d, DEAL_ENTRY) != DEAL_ENTRY_IN) continue;
         long pid = HistoryDealGetInteger(d, DEAL_POSITION_ID);
         if(pid > 0) return(pid);
        }
      return(0);
     }

   // One fill outcome, whichever wire found it: adopt the exact position
   // through the filter fill, or prove from position-scoped history that
   // it already ended. pid <= 0 means nothing is known yet - unresolved
   // stays unresolved (fail closed; missing history is not a cancel).
   bool FinishPendingFill(CDecision &dec, long pid)
     {
      if(pid <= 0) return(false);
      if(!AdoptFilterFill(dec, pid))
        {
         if(!PositionClosedInHistory(pid)) return(false);
         if(bornAt == dec.f.born)
           {
            JournalPendingRecovery(dec,pendTicket);
            JournalClosed(pid, "pending filled and closed");
            if(dec.f.live) dec.ForceRetire("broker position from pending closed");
           }
        }
      pendTicket = 0;
      PersistTicket();
      return(true);
     }

   // Resolve the exact tracked order; missing history is NOT proof of a
   // cancellation. A partial fill can coexist with a resting remainder.
   // The order record answers first; the entry-deal wire (FIX-6) answers
   // whenever it cannot - the fill must be detected either way.
   bool ReconcilePending(CDecision &dec)
     {
      if(pendTicket == 0) return(true);
      if(!(bool)TerminalInfoInteger(TERMINAL_CONNECTED)) return(false);
      ulong order = pendTicket;
      if(OrderSelect(order))
        {
         if(OrderGetString(ORDER_SYMBOL) != _Symbol || OrderGetInteger(ORDER_MAGIC) != magic)
           {
            // The tracked ticket names another identity: the broker will
            // never confirm it here. Block for manual review instead of
            // waiting forever on an answer that cannot arrive (every other
            // identity guard in this file does the same).
            recoveryBlocked = true;
            return(false);
           }
         long pid = OrderGetInteger(ORDER_POSITION_ID);
         ENUM_ORDER_STATE activeState = (ENUM_ORDER_STATE)OrderGetInteger(ORDER_STATE);
         double initialVolume = OrderGetDouble(ORDER_VOLUME_INITIAL);
         double remainingVolume = OrderGetDouble(ORDER_VOLUME_CURRENT);
         // A partial/finished execution without a visible position id
         // cannot be treated as an entirely unfilled order: the entry
         // deal supplies the broker's own id when the order has none.
         bool executedLook = (activeState == ORDER_STATE_PARTIAL ||
                              activeState == ORDER_STATE_FILLED ||
                              (initialVolume > 0 && remainingVolume < initialVolume - 0.00000001));
         if(pid <= 0 && executedLook) pid = DealPositionId(order);
         if(pid > 0)
           {
            if(!AdoptFilterFill(dec, pid))
              {
               // The fill's position already ended (proved by its own
               // history): the resting order itself is understood and
               // keeps its identity for the sweep/remainder.
               if(!PositionClosedInHistory(pid)) return(false);
               if(bornAt == dec.f.born)
                 {
                  JournalPendingRecovery(dec,order);
                  JournalClosed(pid, "pending fill closed while order rests");
                  if(dec.f.live) dec.ForceRetire("broker position from pending closed");
                 }
              }
           }
         else if(executedLook) return(false);   // execution seen, no link yet
         return(true);
        }
      if(!HistoryOrderSelect(order))
        {
         // Not (yet) selectable from the program's history: the entry
         // deal still names the fill (FIX-6); without it, unresolved.
         return(FinishPendingFill(dec, DealPositionId(order)));
        }
      if(HistoryOrderGetString(order, ORDER_SYMBOL) != _Symbol ||
         HistoryOrderGetInteger(order, ORDER_MAGIC) != magic)
        {
         // Same law as the active branch above: a history record that
         // names another identity blocks recovery for manual review.
         recoveryBlocked = true;
         return(false);
        }
      ENUM_ORDER_STATE state = (ENUM_ORDER_STATE)HistoryOrderGetInteger(order, ORDER_STATE);
      long pid = HistoryOrderGetInteger(order, ORDER_POSITION_ID);
      if(state != ORDER_STATE_FILLED && state != ORDER_STATE_CANCELED &&
         state != ORDER_STATE_EXPIRED && state != ORDER_STATE_REJECTED)
        {
         // A non-terminal state is not an answer; the entry deal decides
         // whether the fill already happened (FIX-6).
         return(FinishPendingFill(dec, DealPositionId(order)));
        }
      if(pid > 0) return(FinishPendingFill(dec, pid));
      if(state != ORDER_STATE_CANCELED && state != ORDER_STATE_EXPIRED &&
         state != ORDER_STATE_REJECTED)
        {
         // FILLED with no position id on the order record (some servers
         // never set it): the entry deal carries the link (FIX-6).
         return(FinishPendingFill(dec, DealPositionId(order)));
        }
      double initialVolume = HistoryOrderGetDouble(order, ORDER_VOLUME_INITIAL);
      double remainingVolume = HistoryOrderGetDouble(order, ORDER_VOLUME_CURRENT);
      if(initialVolume <= 0 || remainingVolume < initialVolume - 0.00000001)
         // execution is visible on the record but no position id is: the
         // entry-deal wire answers exactly as on the active branch (FIX-6);
         // with no such deal the outcome stays unresolved (fail closed).
         return(FinishPendingFill(dec, DealPositionId(order)));
      if(dec.f.live && bornAt == dec.f.born && !GlobalVariableCheck(FilterKey("cancel")))
         dec.ForceRetire("the broker pending was removed without a fill");
      pendTicket = 0;
      PersistTicket();
      return(true);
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
      // Use the same exact-order reconciliation for filter changes; a
      // missing history record or partial fill remains unresolved.
      if(pendTicket > 0 && !OrderSelect(pendTicket))
        {
         if(!ReconcilePending(dec)) return(false);
         if(dec.f.live && dec.f.branch == "ALT")
           {
            if(GlobalVariableSet(FilterKey("skip"), (double)dec.f.born) == 0) return(false);
            GlobalVariablesFlush();
           }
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
      MqlTick quote;
      if(!TerminalQuote(quote)) return;   // v5.15: the terminal's own live quote only
      double px=(dir==POSITION_TYPE_BUY ? quote.bid : quote.ask);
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

   void JournalPositionLink(CDecision &dec, ulong t, bool fresh=true)
     {
      if(!PositionSelectByTicket(t)) return;
      long pid=PositionGetInteger(POSITION_IDENTIFIER);
      if(fresh && dec.f.live && bornAt==dec.f.born)
         dec.CaptureAdaptiveBasis((pid>0 ? pid : -1),PositionGetDouble(POSITION_PRICE_OPEN),
                                  PositionGetDouble(POSITION_SL),PositionGetDouble(POSITION_VOLUME));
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
      bool accepted = (sent && (ret==TRADE_RETCODE_DONE || ret==TRADE_RETCODE_NO_CHANGES));
      r[J_CONFIRM]=(accepted ? "accepted; broker values unverified" : "not confirmed");
      if(PositionSelectByTicket(ticket))
        {
         double sl=PositionGetDouble(POSITION_SL), tp=PositionGetDouble(POSITION_TP);
         r[J_ACTUAL_SL]=DoubleToString(sl,_Digits); r[J_ACTUAL_TP]=DoubleToString(tp,_Digits);
         if(accepted && MathAbs(sl-wantSl)<_Point/2 && MathAbs(tp-wantTp)<_Point/2)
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
         PositionGetInteger(POSITION_MAGIC) != magic ||
         PositionGetInteger(POSITION_IDENTIFIER) != posId) return(0);
      ENUM_POSITION_TYPE kind = (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
      if((dec.f.dirn > 0 && kind != POSITION_TYPE_BUY) ||
         (dec.f.dirn < 0 && kind != POSITION_TYPE_SELL)) return(0);
      return(PositionGetDouble(POSITION_PRICE_OPEN));
     }

   // Supply only a verified current position matching this forecast. Paper
   // positions have no broker identity and use their simulated entry/stop.
   bool AdaptivePosition(CDecision &dec, long &pid, double &entry, double &lots)
     {
      if(!dec.f.live || !dec.f.trigged) return(false);
      if(PaperReady())
        {
         pid=0; entry=dec.f.entry; lots=dec.f.lots;
         if(!dec.f.adaptiveBasis) dec.CaptureAdaptiveBasis(0,entry,dec.f.sl,lots);
         return(dec.f.adaptiveBasis);
        }
      if(!enabled || recoveryBlocked || ticket==0 || bornAt!=dec.f.born ||
         !PositionSelectByTicket(ticket)) return(false);
      if(PositionGetString(POSITION_SYMBOL)!=_Symbol || PositionGetInteger(POSITION_MAGIC)!=magic ||
         PositionGetInteger(POSITION_IDENTIFIER)!=posId) return(false);
      ENUM_POSITION_TYPE kind=(ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
      if((dec.f.dirn>0 && kind!=POSITION_TYPE_BUY) || (dec.f.dirn<0 && kind!=POSITION_TYPE_SELL)) return(false);
      pid=posId; entry=PositionGetDouble(POSITION_PRICE_OPEN); lots=PositionGetDouble(POSITION_VOLUME);
      return(dec.f.adaptiveBasis);
     }

   // Do not reinterpret a real position or pending as a paper trade after
   // auto-trading is disabled. Broker-side protection remains in place.
   bool PaperReady()
     {
      return(!enabled && !recoveryBlocked && ticket == 0 && pendTicket == 0 &&
             !GlobalVariableCheck(TrackKey("open")) && !GlobalVariableCheck(FilterKey("cancel")));
     }

   // THE ADAPTIVE-STOP GATE (v5.16). This answers ONE question: may this
   // tick's adaptive stop proposal be applied to a matched position? It is
   // NOT a gate on the forecast itself. Until v5.15 it was both - and that
   // structural mistake is exactly the user's frozen row: while any broker
   // identity stayed unresolved, the decision engine never ran again, so
   // DEATH, WITHDRAWN, the chandelier exit, TIME UP and the half-life
   // EXPIRY all froze with it, leaving a live forecast on the panel with no
   // trade behind it. A forecast is an OPINION that must live and die on
   // its own clock; only the ACT of moving a real stop waits for identity.
   bool IdentityResolved(CDecision &dec)
     {
      if(recoveryBlocked || !(bool)TerminalInfoInteger(TERMINAL_CONNECTED) ||
         GlobalVariableCheck(TrackKey("open"))) return(false);
      if(!CancelFilterPendings(dec) && ticket == 0) return(false);
      if(!ReconcilePending(dec)) return(false);
      if(ticket > 0 && !PositionSelectByTicket(ticket)) return(false);
      return(true);
     }

   // The forecast may always run; the adaptive trail may not run blind.
   bool DecisionReady(CDecision &dec)
     {
      return(IdentityResolved(dec));
     }

   // Is either tracked identity still alive at the broker right now?
   bool TrackedObjectLive()
     {
      if(ticket > 0 && PositionSelectByTicket(ticket)) return(true);
      if(pendTicket > 0 && OrderSelect(pendTicket)) return(true);
      return(false);
     }

   // Does the broker still hold ANY object this pair of hands owns (this
   // symbol + this magic)? Used only by the stale-identity release below;
   // it answers "is there still something to protect?", never "is it mine?".
   bool AnyOwnBrokerObject()
     {
      for(int j=0; j<PositionsTotal(); j++)
        {
         ulong t = PositionGetTicket(j);
         if(t > 0 && PositionGetString(POSITION_SYMBOL) == _Symbol &&
            PositionGetInteger(POSITION_MAGIC) == magic) return(true);
        }
      for(int j=0; j<OrdersTotal(); j++)
        {
         ulong t = OrderGetTicket(j);
         if(t > 0 && OrderGetString(ORDER_SYMBOL) == _Symbol &&
            OrderGetInteger(ORDER_MAGIC) == magic) return(true);
        }
      return(false);
     }

   // The state a recovery guard was looking at, carried in the journal
   // row that accompanies "manual review required": which identity
   // memories exist, the legacy key, and the tracked tickets.
   string BlockedState()
     {
      string r = "tk=";    r += (GlobalVariableCheck(TrackKey("tk")) ? "1" : "0");
      r += " ptk=";        r += (GlobalVariableCheck(TrackKey("ptk")) ? "1" : "0");
      r += " open=";       r += (GlobalVariableCheck(TrackKey("open")) ? "1" : "0");
      r += " born=";       r += (GlobalVariableCheck(TrackKey("born")) ? "1" : "0");
      r += " legacy=";     r += (GlobalVariableCheck("AB_" + _Symbol + "_" + tfName + "_lv") ? "1" : "0");
      r += " ticket=";     r += IntegerToString((long)ticket);
      r += " pend=";       r += IntegerToString((long)pendTicket);
      int np = 0, no = 0;
      for(int j=0; j<PositionsTotal(); j++)
        {
         ulong t = PositionGetTicket(j);
         if(t > 0 && PositionGetString(POSITION_SYMBOL) == _Symbol &&
            PositionGetInteger(POSITION_MAGIC) == magic) np++;
        }
      for(int j=0; j<OrdersTotal(); j++)
        {
         ulong t = OrderGetTicket(j);
         if(t > 0 && OrderGetString(ORDER_SYMBOL) == _Symbol &&
            OrderGetInteger(ORDER_MAGIC) == magic) no++;
        }
      r += " pos=";         r += IntegerToString(np);
      r += " ord=";         r += IntegerToString(no);
      return(r);
     }

   //----------------------------------------------------------------
   // THE TERMINAL LINK (v5.15, the user's law): "the autotrading should
   // connect directly to the MT5 terminal trading section ... not from
   // anywhere else". Every price the hands act on must be the TERMINAL's
   // own live quote for this symbol - the same tick the terminal's
   // Trade tab uses. A missing tick, a stale tick, or a broken bid/ask
   // pair is NOT a price: the hands refuse to act and say so. Nothing
   // cached, nothing inferred, no other source. Returns false with
   // termNote set to the reason.
   //----------------------------------------------------------------
   bool TerminalQuote(MqlTick &q)
     {
      termNote = "";
      if(!(bool)TerminalInfoInteger(TERMINAL_CONNECTED))
        { termNote = "terminal disconnected - no live quote"; return(false); }
      if(!SymbolInfoTick(_Symbol, q))
        { termNote = "terminal has no tick for " + _Symbol; return(false); }
      if(!MathIsValidNumber(q.bid) || !MathIsValidNumber(q.ask) ||
         q.bid <= 0 || q.ask <= 0 || q.bid > q.ask ||
         q.bid == EMPTY_VALUE || q.ask == EMPTY_VALUE)
        { termNote = "terminal quote unavailable (bad bid/ask)"; return(false); }
      // A quote the terminal has not refreshed is a frozen price, not a
      // market. Judged against the TERMINAL clock (server time). A tick
      // timestamp AHEAD of that clock is a server/terminal skew, not
      // evidence of a live market - it refuses exactly like a frozen one.
      datetime now = TimeCurrent();
      if(q.time > 0 && now > 0)
        {
         long age = (long)now - (long)q.time;
         if(age > HD_QUOTE_MAX_AGE)
           { termNote = "terminal quote stale (" + IntegerToString(age) + "s old)";
             return(false); }
         if(age < -HD_QUOTE_MAX_AGE)
           { termNote = "terminal quote timestamp ahead of the clock - server skew";
             return(false); }
        }
      return(true);
     }

   // The terminal's own permission switches (the Trade tab's Algo
   // Trading button + the account's expert permission). When the
   // terminal refuses trades, the hands do not pretend to trade.
   bool TerminalTradingAllowed()
     {
      termNote = "";
      if(!(bool)TerminalInfoInteger(TERMINAL_TRADE_ALLOWED))
        { termNote = "terminal: Algo Trading is off in the Trade tab"; return(false); }
      if(!(bool)MQLInfoInteger(MQL_TRADE_ALLOWED))
        { termNote = "terminal: expert trading disabled for this EA"; return(false); }
      if(!(bool)AccountInfoInteger(ACCOUNT_TRADE_EXPERT))
        { termNote = "terminal: account does not allow expert trading"; return(false); }
      return(true);
     }

   // The user-facing terminal link line (the AUTOTRADING row, v5.15):
   // one read-only sentence proving where prices and permissions come
   // from. It never changes state - it only reports the terminal.
   string TerminalLinkText()
     {
      MqlTick q;
      bool qOK = TerminalQuote(q);
      string quoteFault = termNote;      // TerminalTradingAllowed clears it
      bool permOK = TerminalTradingAllowed();
      string s = "Terminal: " +
                 ((bool)TerminalInfoInteger(TERMINAL_CONNECTED) ? "connected" : "DISCONNECTED") +
                 " | Algo " + (permOK ? "on" : "OFF") +
                 " | tick " + (qOK ? TimeToString(q.time, TIME_SECONDS) : "none") +
                 " | " + _Symbol;
      if(qOK)
         s += " bid " + DoubleToString(q.bid, _Digits) +
              " ask " + DoubleToString(q.ask, _Digits);
      else
         s += " (" + quoteFault + ")";
      if(!permOK) s += " (" + termNote + ")";
      return(s);
     }

   // MAY THE HANDS SEND AT ALL? The terminal's permission switches only -
   // no quote required. This is the gate for every action that does NOT
   // create new risk: closing a retired forecast, cancelling its pending,
   // syncing a protective stop. A quiet symbol must never lose its
   // protection just because no tick arrived in the last minute.
   bool TerminalCanSend()
     {
      if(!(bool)TerminalInfoInteger(TERMINAL_CONNECTED))
        { termNote = "terminal disconnected"; return(false); }
      return(TerminalTradingAllowed());
     }

   // MAY THE HANDS CREATE NEW RISK? Permission AND a live, fresh quote.
   // Used by the opening path (OpenFor re-proves it at the order itself).
   bool TerminalReady()
     {
      MqlTick q;
      if(!TerminalQuote(q)) return(false);
      return(TerminalTradingAllowed());
     }

   // v5.17 (audit C-1): Hands::Update runs TWICE per tick - once before the
   // decision reads the new bar (so broker state is reconciled first) and
   // once after it acts. Every send in here was written as if it ran once,
   // so one tick could issue the same close/delete twice: the second landed
   // on an already-closing position and overwrote lastEvent with "close
   // unconfirmed <retcode>" - reporting FAILURE for a close that had just
   // succeeded. One attempt per tick per object, whichever call gets there
   // first. A close REDUCES risk, so the guard never outlives the tick.
   bool CloseSentThisTick(ulong t)
     {
      if(t == 0) return(false);
      if(closeSentGen != g_tickGen) return(false);
      return(closeSentTicket == t);
     }
   bool DeleteSentThisTick(ulong t)
     {
      if(t == 0) return(false);
      if(closeSentGen != g_tickGen) return(false);
      return(closeSentOrder == t);
     }
   void NoteCloseSent(ulong t)
     {
      if(closeSentGen != g_tickGen) { closeSentGen = g_tickGen; closeSentTicket = 0; closeSentOrder = 0; }
      if(t > 0) closeSentTicket = t;
     }
   void NoteDeleteSent(ulong t)
     {
      if(closeSentGen != g_tickGen) { closeSentGen = g_tickGen; closeSentTicket = 0; closeSentOrder = 0; }
      if(t > 0) closeSentOrder = t;
     }

   //----------------------------------------------------------------
   // THE COUPLING LAW, every tick and every heartbeat
   //----------------------------------------------------------------
   void Update(CDecision &dec, EClockState clk)
     {
      // A tracked open position remains on the normal management path
      // while an unrelated pending is being cancelled. Without a tracked
      // position, wait: the pending may have just filled.
      // Every waiting path below repaints the row from CURRENT broker
      // state (FIX-6): a return without Compose froze the last snapshot -
      // the panel kept showing the pre-fill PENDING row with its stale
      // price while the fill was never adopted.
      //--- THE STALE-IDENTITY RELEASE (v5.15, the user's screenshot: the
      //    M5 row froze on "recovery identity uncertain" while no M5
      //    forecast was live and the broker held nothing with our magic).
      //    The guard exists to protect a RUNNING order, never to wall off
      //    a market that has nothing left to protect. When nothing is
      //    tracked, nothing of ours exists broker-side, and no live
      //    forecast claims the memory, the block is evidence of a stale
      //    memory - it is released WITH a journal row. Any live forecast
      //    or any of our tickets keeps the block standing (manual review
      //    stays the answer then - the guard never guesses ownership).
      if(recoveryBlocked && !TrackedObjectLive() && !AnyOwnBrokerObject() &&
         (!dec.f.live || !dec.f.trigged))
        {
         // Nothing exists to protect: no tracked ticket is live at the
         // broker, nothing of ours exists with this magic, and either no
         // forecast is live or it never opened (a TRIGGED forecast may
         // still owe its closed trade's history - that stays manual).
         Journal_Log("SYSTEM", tfName + " recovery released: " + BlockedState(),
                     "no live tracked object, no own broker object, no open story - stale memory cleared");
         recoveryBlocked = false;
         ticket = 0; pendTicket = 0; posId = 0; bornAt = 0;
         PersistTicket();           // drop the stale identities from memory too
         lastEvent = "trade: stale identity memory cleared - hands free";
        }
      if(recoveryBlocked)
        {
         // One journal row per entry into recovery: the panel line is
         // the law, this row names the state the guard was looking at.
         if(lastEvent != "trade: recovery identity uncertain - manual review required")
            Journal_Log("SYSTEM", tfName + " recovery blocked: " + BlockedState(),
                        "manual review required; the state above names the guard");
         lastEvent = "trade: recovery identity uncertain - manual review required";
         Compose(dec); return;
        }
      if(!ResolveOpenIntent(dec))
        { lastEvent = "trade: open outcome unconfirmed - waiting for broker"; Compose(dec); return; }
      if(!CancelFilterPendings(dec) && ticket == 0) { Compose(dec); return; }
      //--- life-sign detection FIRST (works even while disabled, so a
      //    mid-flight enable never opens an old forecast by surprise)
      bool justBorn    = (!prevLive && dec.f.live);   // the retirement path is the sweep below
      prevLive = dec.f.live;
      // v5.17 (audit A-2): the SWAP door retires the old story and declares
      // the fresh one inside Decision::Update, so `f.live` is true on both
      // sides and justBorn never fires. Budgeting attempts off that edge let
      // five refusals accumulate across a whole chain of stories and then
      // "give up" on a forecast that had never been tried once. A new birth
      // is a new budget - however the story changed hands.
      if(justBorn || (dec.f.live && dec.f.born != triesBorn))
        { tries = 0; triesBorn = dec.f.born; }

      if(!enabled)
        {
         // v5.16 FIX: hands off must not mean EYES OFF (the user's report:
         // a live forecast with no trade left, while the terminal was flat).
         // Turning Auto Trading off used to return HERE - before any
         // reconciliation - so a real position that the broker closed (SL,
         // TP, or the user manually) was never noticed, and its forecast
         // stayed live forever beside an empty AUTOTRADING row. The block
         // below only READS the broker: it never sends, closes, cancels or
         // modifies anything while the hands are off.
         if(ticket > 0 && !PositionSelectByTicket(ticket))
            OnPositionGone(dec);          // read-only: history names the truth
         if(ticket > 0 && PositionSelectByTicket(ticket))
            Compose(dec);                 // show the real, still-open trade
         else
            line = "";
         if(ticket > 0 || pendTicket > 0 || AnyOwnBrokerObject())
            lastEvent = "hands off - broker still holds " + BlockedState();
         else if(lastEvent == "" || StringFind(lastEvent, "hands off - broker") == 0)
            lastEvent = "hands off (advisor only)";
         return;
        }
      if(!hedgeOK)
        {
         line = "";
         lastEvent = "netting account - hedging required, hands refuse";
         return;
        }

      // Read broker state before deciding or opening anything. A disappeared
      // object is unresolved until its own history identifies the outcome.
      if(!(bool)TerminalInfoInteger(TERMINAL_CONNECTED))
        { lastEvent = "trade: disconnected - broker state unconfirmed"; Compose(dec); return; }
      if(!ReconcilePending(dec))
        {
         // An already matched partial position still needs its confirmed
         // protection followed while the remainder/history is unavailable.
         if(clk != CS_CLOSED && dec.f.live && bornAt == dec.f.born &&
            ticket > 0 && PositionSelectByTicket(ticket)) SyncStops(dec);
         // An identity mismatch blocks recovery (recoveryBlocked): waiting
         // on the broker can never answer it, so say what is true instead
         // of the generic wait - every other identity guard does the same.
         if(recoveryBlocked)
            lastEvent = "trade: recovery identity uncertain - manual review required";
         else
            lastEvent = "trade: pending outcome unconfirmed - waiting for broker";
         // Evidence in the journal while this state persists (once a
         // minute): the panel line alone never said which record is
         // missing, and a stuck wait must leave a trail to diagnose.
         ulong now = GetTickCount64();
         if(lastUnconfirmedAt == 0 || now - lastUnconfirmedAt >= 60000)
           {
            lastUnconfirmedAt = now;
            string why;
            if(recoveryBlocked)
               why = "tracked ticket identity differs from this chart";
            else
              {
               // Probe the evidence exactly as ReconcilePending just did
               // and name the missing link: which record still holds the
               // order, what state it is in, and whether either wire
               // carries a position id. The panel line stays generic; the
               // journal row carries the diagnosis.
               bool act = OrderSelect(pendTicket);
               bool his = (!act && HistoryOrderSelect(pendTicket));
               long recPid = 0;
               int  recState = -1;
               if(act)
                 {
                  recState = (int)OrderGetInteger(ORDER_STATE);
                  recPid   =  OrderGetInteger(ORDER_POSITION_ID);
                 }
               else if(his)
                 {
                  recState = (int)HistoryOrderGetInteger(pendTicket, ORDER_STATE);
                  recPid   =  HistoryOrderGetInteger(pendTicket, ORDER_POSITION_ID);
                 }
               long wirePid = DealPositionId(pendTicket);
               string src = act ? "active" : "history";
               if(act || his)
                  why = src + " order state=" +
                        IntegerToString(recState) + " posId=" +
                        IntegerToString(recPid) + "; entry deal posId=" +
                        IntegerToString(wirePid);
               else
                  why = "no order record; entry deal posId=" +
                        IntegerToString(wirePid);
               if(ticket == 0 && (recPid > 0 || wirePid > 0))
                  why = why + "; link exists but position not adoptable";
              }
            Journal_Log("TRADE", tfName + " pending unconfirmed (ticket " +
                        IntegerToString((long)pendTicket) + ")", why);
           }
         Compose(dec);   // repaint from live state: no stale PENDING row
         return;
        }
      if(ticket > 0 && !PositionSelectByTicket(ticket))
        {
         // A lost or unset pid heals from the broker's own history the
         // moment it is available; a proven-foreign identity blocks.
         if(posId <= 0)
           {
            int v = HistoryTicketVerdict(ticket);
            if(v > 0) posId = (long)ticket;
            else if(v < 0)
              {
               recoveryBlocked = true;
               lastEvent = "trade: tracked position identity changed - manual review";
               Compose(dec); return;
              }
           }
         OnPositionGone(dec);
         if(ticket > 0)
           {
            // v5.16 (the user's report): a tracked ticket that is not a live
            // position AND whose history the terminal will not produce is a
            // PHANTOM - and before this fix it froze the timeframe silently
            // and forever (no trade, no new order, no explanation). It is
            // not evidence of anything, so it is counted; when the wait is
            // clearly not a settle-in-progress, the phantom identity is
            // dropped WITH a journal row. If the broker later proves a deal
            // under that id, HistoryTicketVerdict blocks for manual review
            // exactly as before - ownership is still never guessed.
            goneWaits++;
            if(goneWaits >= HD_GONE_WAITS && !dec.f.live)
              {
               Journal_Log("SYSTEM", tfName + " phantom tracked identity dropped: " +
                           BlockedState(), "tracked ticket is not a live position and its "
                           "history is unavailable for " + IntegerToString(goneWaits) +
                           " updates - no forecast owes it");
               ticket = 0; posId = 0; bornAt = (pendTicket > 0 ? bornAt : 0);
               PersistTicket();
               lastEvent = "trade: phantom identity dropped - hands free";
              }
            else
               lastEvent = "trade: tracked position vanished - reading its history";
            Compose(dec);
            return;
           }
        }
      else goneWaits = 0;

      if(clk != CS_CLOSED)
        {

         //--- THE BORN-GUARD (v5.13 FIX-2): the forecast's birth changed
         //    = a NEW story (the swap door). The tracked order belongs to
         //    the OLD story - close/delete it FIRST; the fresh order
         //    opens below through the normal coupling. This is the fix
         //    for the SyncStops-contamination path (the old ticket must
         //    never wear the new story's stops). THE ATOMIC ORDER: the
         //    swap completes only when the old order is gone - a failed
         //    close retries next update (bornAt stays old), the fresh
         //    open waits (the coupling sees ticket/pend still set).
         if(!dec.f.live && ticket == 0 && pendTicket == 0)
            bornAt = 0;
         else if(dec.f.live && bornAt != dec.f.born)
           {
            bool swapped = true;
            if(ticket > 0)
              {
               if(PositionSelectByTicket(ticket))
                 {
                  if(PositionGetString(POSITION_SYMBOL)!=_Symbol ||
                     PositionGetInteger(POSITION_MAGIC)!=magic ||
                     PositionGetInteger(POSITION_IDENTIFIER)!=posId)
                    { recoveryBlocked=true; lastEvent="trade: tracked position identity changed - manual review"; return; }
                  // Send once per TICK (v5.17 audit C-1: Update runs twice);
                  // even DONE plus disappearance does not replace complete,
                  // position-scoped close history.
                  bool sentClose = false; uint closeRet = 0;
                  if(CloseSentThisTick(ticket))
                     sentClose = true;              // already asked this tick
                  else
                    {
                     sentClose = trade.PositionClose(ticket);
                     closeRet = trade.ResultRetcode();
                     NoteCloseSent(ticket);
                    }
                  if(!sentClose || (closeRet != 0 && closeRet != TRADE_RETCODE_DONE))
                     lastEvent = "trade: swap close unconfirmed " + IntegerToString((int)closeRet);
                 }
               if(!(bool)TerminalInfoInteger(TERMINAL_CONNECTED) || PositionSelectByTicket(ticket))
                  swapped=false;
               else
                 {
                  OnPositionGone(dec); // validates full entry/exit history before clearing identity
                  if(ticket>0) swapped=false;
                  else
                    {
                     lastEvent="trade: swapped out - the fresh story takes the wheel";
                     Journal_Log("TRADE",tfName+" swapped out: old position confirmed closed",
                                 "complete broker history confirmed before the new order");
                    }
                 }
              }
            if(swapped && pendTicket > 0)
              {
               // Retain the ticket even after an accepted delete: the order
               // can fill concurrently. Reconcile its history next update.
               if(OrderSelect(pendTicket) && !DeleteSentThisTick(pendTicket))
                 {
                  bool sentDelete = trade.OrderDelete(pendTicket);
                  uint deleteRet = trade.ResultRetcode();
                  NoteDeleteSent(pendTicket);
                  if(!sentDelete || deleteRet != TRADE_RETCODE_DONE)
                     lastEvent = "trade: swap cancel unconfirmed " + IntegerToString((int)deleteRet);
                 }
               swapped = false;
              }
            if(swapped)
               bornAt = dec.f.born;           // the fresh story takes the wheel
           }

         // A failed or uncertain swap still owns the old trade. Do not
         // apply the new forecast's stops to it, or open the new trade.
         if(dec.f.live && bornAt != dec.f.born)
           {
            ObservePosition();
            Compose(dec);
            return;
           }

         //--- THE TERMINAL LINK (v5.15; SPLIT BY RISK in v5.16). The hands
         //    act only through the terminal's own trading section. The
         //    terminal's PERMISSION gates everything; a live FRESH QUOTE
         //    gates only new risk. Closing a retired forecast and syncing a
         //    protective stop REDUCE risk and must never wait for a tick -
         //    on a quiet symbol that would abandon a position to its old
         //    stops (the self-audit finding: protection is not optional).
         //    The read-only reconciliation above is gated by neither.
         if(!TerminalCanSend())
           {
            lastEvent = "terminal link: " + termNote;
            // A retired forecast with a live position OWES a close. If the
            // terminal will not let us send it, say so once per bar in the
            // journal - never let a blocked close look like a quiet market.
            if(!dec.f.live && (ticket > 0 || pendTicket > 0) &&
               lastBlockedCloseBar != iTime(_Symbol, dec.tf, 1))
              {
               lastBlockedCloseBar = iTime(_Symbol, dec.tf, 1);
               Journal_Log("TRADE", tfName + " CLOSE OWED but the terminal refuses: " + termNote,
                           "the forecast retired; the position is still open - retried every update");
              }
            Compose(dec); return;
           }

         //--- THE COUPLING: birth opens; retirement closes (below)
         if(dec.f.live)
           {
            if(ticket == 0 && pendTicket == 0)
              {
               // NEW RISK: the terminal must be able to show us a live price
               // for it (a frozen market is not an entry).
               if(!TerminalReady())
                 {
                  lastEvent = "terminal link: " + termNote;
                  Compose(dec); return;
                 }
               OpenFor(dec);
              }
            else if(ticket > 0)                SyncStops(dec);
            else if(pendTicket > 0)            SyncPending(dec);
           }
         else
           {
            // Keep tracked IDs until broker history proves each outcome.
            // Retry requests on later updates rather than reporting a send as
            // a confirmed close/cancellation.
            if(ticket>0 && PositionSelectByTicket(ticket))
              {
               if(PositionGetString(POSITION_SYMBOL)!=_Symbol ||
                  PositionGetInteger(POSITION_MAGIC)!=magic ||
                  PositionGetInteger(POSITION_IDENTIFIER)!=posId)
                 { recoveryBlocked=true; lastEvent="trade: tracked position identity changed - manual review"; return; }
               // v5.17 (audit C-1): one request per tick. The second
               // Update() of the same tick used to fire a second close and
               // overwrite this line with "close unconfirmed" - reporting
               // failure for a close that had just been accepted.
               if(CloseSentThisTick(ticket))
                  lastEvent = "trade: close requested - confirming broker";
               else
                 {
                  bool sent = trade.PositionClose(ticket);
                  uint ret = trade.ResultRetcode();
                  NoteCloseSent(ticket);
                  lastEvent = (sent && ret == TRADE_RETCODE_DONE ?
                               "trade: close requested - confirming broker" :
                               "trade: close unconfirmed " + IntegerToString((int)ret));
                 }
              }
            if(pendTicket>0 && OrderSelect(pendTicket))
              {
               if(OrderGetString(ORDER_SYMBOL)!=_Symbol || OrderGetInteger(ORDER_MAGIC)!=magic)
                 { recoveryBlocked=true; lastEvent="trade: tracked order identity changed - manual review"; return; }
               if(DeleteSentThisTick(pendTicket))
                  lastEvent = "trade: cancel requested - confirming broker";
               else
                 {
                  bool sent = trade.OrderDelete(pendTicket);
                  uint ret = trade.ResultRetcode();
                  NoteDeleteSent(pendTicket);
                  lastEvent = (sent && ret == TRADE_RETCODE_DONE ?
                               "trade: cancel requested - confirming broker" :
                               "trade: cancel unconfirmed " + IntegerToString((int)ret));
                 }
              }
            if(ticket == 0 && pendTicket == 0) bornAt = 0;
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
      bool confirmed = false;
      if(OrderSelect(pendTicket))
        {
         double actualPx=OrderGetDouble(ORDER_PRICE_OPEN), actualSl=OrderGetDouble(ORDER_SL), actualTp=OrderGetDouble(ORDER_TP);
         jr[J_ACTUAL_SL]=DoubleToString(actualSl,_Digits); jr[J_ACTUAL_TP]=DoubleToString(actualTp,_Digits);
         if(sent && (ret==TRADE_RETCODE_DONE || ret==TRADE_RETCODE_NO_CHANGES) &&
            MathAbs(actualPx-wantPx)<_Point/2 && MathAbs(actualSl-wantSl)<_Point/2 &&
            MathAbs(actualTp-wantTp)<_Point/2)
           { jr[J_CONFIRM]="confirmed by order"; confirmed = true; }
        }
      Journal_Emit(jr);
      if(confirmed)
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
         lastEvent = "trade: pending sync unconfirmed " + IntegerToString((int)ret) +
                     " (" + trade.ResultRetcodeDescription() + ")";
         // v5.17 (audit A-3): evidence, not a heartbeat - see SyncStops.
         datetime syncBar = iTime(_Symbol, dec.tf, 0);
         if(syncBar != lastSyncNoteBar || ret != lastSyncNoteRet)
           {
            lastSyncNoteBar = syncBar; lastSyncNoteRet = ret;
            Journal_Log("TRADE", tfName + " pending sync unconfirmed: " +
                        IntegerToString((int)ret), "broker state will be rechecked");
           }
        }
     }

   //----------------------------------------------------------------
   // THE RESTART MEMORY (v5.13 FIX-4): the tracked order's tickets are
   // written to terminal GlobalVariables every heartbeat, so a restart
   // can find the order and RE-ADOPT it (never re-open, never sweep).
   //----------------------------------------------------------------
   void PersistTicket()
     {
      if(recoveryBlocked) return; // preserve evidence for manual recovery
      if(AccountInfoString(ACCOUNT_SERVER) == "") return;
      if(ticket > 0 || pendTicket > 0)
         GlobalVariableSet(TrackKey("born"), (double)bornAt);
      else if(!GlobalVariableCheck(TrackKey("open")))
         GlobalVariableDel(TrackKey("born"));
      if(ticket > 0)
        { GlobalVariableSet(TrackKey("tk"), (double)ticket); GlobalVariableSet(TrackKey("pid"), (double)posId); }
      else { GlobalVariableDel(TrackKey("tk")); GlobalVariableDel(TrackKey("pid")); }
      if(ticket>0 && observedPid==posId && posId<=9007199254740991 && observedBest>0 && observedWorst>0)
        {
         GlobalVariableSet(TrackKey("obsPid"),(double)posId);
         GlobalVariableSet(TrackKey("obsBorn"),(double)positionBorn);
         GlobalVariableSet(TrackKey("obsSeq"),(double)positionSeq);
         GlobalVariableSet(TrackKey("obsBest"),observedBest);
         GlobalVariableSet(TrackKey("obsWorst"),observedWorst);
        }
      if(pendTicket > 0) GlobalVariableSet(TrackKey("ptk"), (double)pendTicket);
      else               GlobalVariableDel(TrackKey("ptk"));
     }

   // Restore the observed range only when its position and original story
   // match; this remains an observed range with a gap across the restart.
   void RestoreObserved(CDecision &dec)
     {
      observedPid = posId; observedGap = true;
      if(dec.f.live && bornAt == dec.f.born)
        { positionBorn = dec.f.born; positionSeq = dec.f.journalSeq; }
      if(GlobalVariableCheck(TrackKey("obsPid")) &&
         (long)GlobalVariableGet(TrackKey("obsPid")) == posId &&
         GlobalVariableCheck(TrackKey("obsBorn")) &&
         (datetime)GlobalVariableGet(TrackKey("obsBorn")) == bornAt &&
         GlobalVariableCheck(TrackKey("obsSeq")) &&
         GlobalVariableCheck(TrackKey("obsBest")) && GlobalVariableCheck(TrackKey("obsWorst")))
        {
         long savedSeq = (long)GlobalVariableGet(TrackKey("obsSeq"));
         if(dec.f.live && bornAt == dec.f.born && savedSeq != dec.f.journalSeq) return;
         positionBorn = bornAt; positionSeq = savedSeq;
         observedBest = GlobalVariableGet(TrackKey("obsBest"));
         observedWorst = GlobalVariableGet(TrackKey("obsWorst"));
        }
     }

   // Position history under a candidate identifier:
   //  1 = proven ours (every trading deal is this symbol and magic)
   //  0 = nothing yet (no position history available - not an answer)
   // -1 = proven foreign (some trading deal carries another identity)
   int HistoryTicketVerdict(ulong cand)
     {
      if(cand == 0 || !HistorySelectByPosition(cand)) return(0);
      int seen = 0;
      for(int i=0; i<HistoryDealsTotal(); i++)
        {
         ulong d = HistoryDealGetTicket(i);
         if(d == 0) continue;
         ENUM_DEAL_TYPE tp = (ENUM_DEAL_TYPE)HistoryDealGetInteger(d, DEAL_TYPE);
         if(tp != DEAL_TYPE_BUY && tp != DEAL_TYPE_SELL) continue;
         if(HistoryDealGetString(d, DEAL_SYMBOL) != _Symbol ||
            HistoryDealGetInteger(d, DEAL_MAGIC) != magic) return(-1);
         seen++;
        }
      return(seen > 0 ? 1 : 0);
     }

   // Reload exact saved identities rather than adopting an arbitrary position
   // with the same magic. Unknown/legacy identities are held for review.
   bool RestoreTracked(CDecision &dec)
     {
      if(AccountInfoString(ACCOUNT_SERVER) == "")
        { recoveryBlocked = true; return(true); }
      string legacy = "AB_" + _Symbol + "_" + tfName + "_";
      bool hasTk = GlobalVariableCheck(TrackKey("tk"));
      bool hasPt = GlobalVariableCheck(TrackKey("ptk"));
      if(!hasTk && !hasPt && (GlobalVariableCheck(legacy + "tk") || GlobalVariableCheck(legacy + "ptk")))
        {
         // Old-format identity memory is not account-scoped: migrate only
         // what the broker itself confirms under this symbol and magic
         // (live position, proven position history, or an active order);
         // anything else stays ambiguous and holds for review.
         bool tkOk = false, ptOk = false;
         if(GlobalVariableCheck(legacy + "tk"))
           {
            double lt = GlobalVariableGet(legacy + "tk");
            if(lt > 0 && lt <= 9007199254740991.0)
              {
               ulong lc = (ulong)lt;
               if(PositionSelectByTicket(lc) &&
                  PositionGetString(POSITION_SYMBOL) == _Symbol &&
                  PositionGetInteger(POSITION_MAGIC) == magic)
                  tkOk = (GlobalVariableSet(TrackKey("tk"), lt) != 0 &&
                          GlobalVariableSet(TrackKey("pid"),
                          (double)PositionGetInteger(POSITION_IDENTIFIER)) != 0);
               else if(HistoryTicketVerdict(lc) > 0)
                  tkOk = (GlobalVariableSet(TrackKey("tk"), lt) != 0 &&
                          GlobalVariableSet(TrackKey("pid"), lt) != 0);
              }
           }
         if(GlobalVariableCheck(legacy + "ptk"))
           {
            double lp = GlobalVariableGet(legacy + "ptk");
            if(lp > 0 && lp <= 9007199254740991.0 &&
               OrderSelect((ulong)lp) &&
               OrderGetString(ORDER_SYMBOL) == _Symbol &&
               OrderGetInteger(ORDER_MAGIC) == magic)
               ptOk = (GlobalVariableSet(TrackKey("ptk"), lp) != 0);
           }
         if(!tkOk && !ptOk) { recoveryBlocked = true; return(true); }
         hasTk = tkOk; hasPt = ptOk;
         GlobalVariableDel(legacy + "tk");
         GlobalVariableDel(legacy + "ptk");
         GlobalVariablesFlush();
        }
      bool hasOpen = GlobalVariableCheck(TrackKey("open"));
      if(!hasTk && !hasPt && !hasOpen) return(false);
      if(!GlobalVariableCheck(TrackKey("born")))
        {
         // The restored forecast carries its own exact birth - use it;
         // only tracked objects with NO birth record anywhere stay
         // ambiguous.
         if(dec.f.live && dec.f.born > 0)
            bornAt = (datetime)dec.f.born;
         else { recoveryBlocked = true; return(true); }
        }
      else
         bornAt = (datetime)GlobalVariableGet(TrackKey("born"));
      prevLive = true;
      if(hasTk)
        {
         double t = GlobalVariableGet(TrackKey("tk"));
         double id = GlobalVariableCheck(TrackKey("pid")) ? GlobalVariableGet(TrackKey("pid")) : 0;
         if(t <= 0 || t > 9007199254740991.0)
           { recoveryBlocked = true; return(true); }
         ticket = (ulong)t;
         if(id <= 0 || id > 9007199254740991.0)
           {
            // The pid memory is missing or broken: recover the identity
            // from the broker itself - the live position's own identifier,
            // or position history whose deals all prove this symbol and
            // magic under this exact ticket. Guess nothing; ambiguity
            // still blocks.
            if(PositionSelectByTicket(ticket) &&
               PositionGetString(POSITION_SYMBOL) == _Symbol &&
               PositionGetInteger(POSITION_MAGIC) == magic)
               posId = PositionGetInteger(POSITION_IDENTIFIER);
            else
              {
               int v = HistoryTicketVerdict(ticket);
               if(v > 0) posId = (long)ticket;
               else if(v < 0) { recoveryBlocked = true; return(true); }
               // v == 0: history not available yet - leave posId unset;
               // the update wait-loop re-proves every tick and heals the
               // moment the broker's history arrives. Never freeze on a
               // transient condition.
              }
           }
         else
            posId = (long)id;
         if(PositionSelectByTicket(ticket))
           {
            if(PositionGetString(POSITION_SYMBOL) != _Symbol ||
               PositionGetInteger(POSITION_MAGIC) != magic ||
               PositionGetInteger(POSITION_IDENTIFIER) != posId)
              { recoveryBlocked = true; return(true); }
            if(bornAt == dec.f.born)
              {
               // A restored position with no saved original basis may have
               // already had its stop walked; never infer its original R.
               if(dec.adaptiveOn && dec.trailOn && !dec.f.adaptiveBasis)
                 { dec.f.adaptivePaused=true; dec.Persist();
                   Journal_Log("SYSTEM",tfName+" adaptive trail paused on restore",
                               "original entry/stop basis unavailable; manual review"); }
               JournalPositionLink(dec,ticket,false);
               if(dec.f.branch == "ALT" && !dec.f.trigged)
                 { dec.f.trigged = true; dec.f.waterMark = dec.f.entry; dec.Persist(); }
              }
           }
         RestoreObserved(dec);
        }
      if(hasPt)
        {
         double t = GlobalVariableGet(TrackKey("ptk"));
         if(t <= 0 || t > 9007199254740991.0)
           { recoveryBlocked = true; return(true); }
         pendTicket = (ulong)t;
        }
      lastEvent = "trade: restored tracked identities - reconciling broker";
      return(true);
     }

   //----------------------------------------------------------------
   // OPEN - only a live forecast can reach this line of code
   //----------------------------------------------------------------
   void OpenFor(CDecision &dec)
     {
      if(GlobalVariableCheck(FilterKey("cancel"))) return;
      if(AccountInfoString(ACCOUNT_SERVER) == "")
        { lastEvent = "trade: account server unavailable"; return; }
      if(GlobalVariableCheck(TrackKey("open")))
        { lastEvent = "trade: earlier open outcome unknown - manual reconciliation required"; return; }
      if(!FilterAllows(dec)) return;
      // v5.15: the price comes from the TERMINAL's trading section only -
      // the same gate Update() already passed, re-proven at the order.
      MqlTick quote;
      if(!TerminalQuote(quote))
        { lastEvent = "hands wait: " + termNote; return; }
      if(!TerminalTradingAllowed())
        { lastEvent = "terminal link: " + termNote; return; }
      //--- close-only symbols: never open, still able to close
      if((ENUM_SYMBOL_TRADE_MODE)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_MODE)
         != SYMBOL_TRADE_MODE_FULL)
        {
         lastEvent = "hands wait: symbol not fully tradeable";
         return;
        }
      // Do not submit a target already behind price or inside the broker's
      // minimum distance. Pending limits are checked against their entry;
      // immediate market executions use their actual exit-side quote.
      double initialTp=NormalizeDouble(dec.f.tp,_Digits);
      double plannedEntry=NormalizeDouble(dec.f.entry,_Digits);
      double tickSize=SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_SIZE);
      long stops=0;
      if(!MathIsValidNumber(initialTp) || initialTp<=0 || initialTp==EMPTY_VALUE ||
         !MathIsValidNumber(plannedEntry) || plannedEntry<=0 || plannedEntry==EMPTY_VALUE ||
         !MathIsValidNumber(tickSize) || tickSize<=0 || tickSize==EMPTY_VALUE ||
         !SymbolInfoInteger(_Symbol,SYMBOL_TRADE_STOPS_LEVEL,stops) || stops<0)
        { lastEvent="trade: target or broker distance unavailable"; return; }
      bool limitPending=(dec.f.branch=="ALT" && !dec.f.trigged &&
                        (dec.f.dirn>0 ? plannedEntry<quote.ask : plannedEntry>quote.bid));
      // v5.17 (audit B-3): an ALT whose planned entry has drifted to the
      // wrong side of the book is NOT a limit - the order form below sends
      // a MARKET order ("re-kiss is NOW"). Such an entry must be measured
      // against the price it will actually be filled at, exactly like BASE:
      // a Buy pays the ask, a Sell hits the bid. Validating it against the
      // friendlier side let a target through that the broker then refused
      // with 10016, burning an attempt and journaling phantom failures.
      double targetSide=(limitPending ? plannedEntry : (dec.f.dirn>0 ? quote.ask : quote.bid));
      double minTargetDistance=(double)stops*_Point;
      if(dec.f.dirn>0 ? initialTp<=targetSide+minTargetDistance
                     : initialTp>=targetSide-minTargetDistance)
        {
         if(lastEvent!="trade: target invalid at current price - waiting")
            Journal_Log("TRADE",tfName+" target invalid at current price",
                        "no order submitted; forecast retains its existing target");
         lastEvent="trade: target invalid at current price - waiting"; return;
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

      // Remove stale recovery candidates before creating a new intent.
      // A failure leaves the new request unsent.
      if((GlobalVariableCheck(TrackKey("reqorder")) && !GlobalVariableDel(TrackKey("reqorder"))) ||
         (GlobalVariableCheck(TrackKey("deal")) && !GlobalVariableDel(TrackKey("deal"))))
        { lastEvent = "trade: cannot clear old request identity"; return; }
      GlobalVariablesFlush();
      // Durable fail-closed intent: a crash or timeout cannot silently send
      // the same forecast a second time. Only clear after a tracked order or
      // an explicitly rejected result. No blind retry for unknown outcomes.
      dec.Persist();
      if(GlobalVariableSet(TrackKey("born"), (double)bornAt) == 0 ||
         GlobalVariableSet(TrackKey("open"), (double)dec.f.born) == 0)
        { lastEvent = "trade: cannot persist request intent"; return; }
      GlobalVariablesFlush();

      if(pending)      // the re-kiss form: a limit at the pending level
        {
         double ask = quote.ask;
         double bid = quote.bid;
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
      uint ret = trade.ResultRetcode();
      ulong order = trade.ResultOrder(), deal = trade.ResultDeal();
      bool accepted = (ok && (ret == TRADE_RETCODE_DONE ||
                              ret == TRADE_RETCODE_DONE_PARTIAL || ret == TRADE_RETCODE_PLACED));
      if(accepted)
        {
         // ResultOrder may be zero for a market execution. A confirmed deal
         // gives its originating order once the exact deal is in history.
         bool stored = false;
         if(order > 0 && order <= 9007199254740991)
            stored = (GlobalVariableSet(TrackKey("reqorder"), (double)order) != 0);
         else if(deal > 0 && deal <= 9007199254740991)
            stored = (GlobalVariableSet(TrackKey("deal"), (double)deal) != 0);
         GlobalVariablesFlush();
         if(stored && ResolveOpenIntent(dec))
           {
            lastEvent = "trade: order accepted - verifying broker state";
            ReconcilePending(dec);
           }
         else
            lastEvent = "trade: accepted request - waiting for broker identity";
        }
      else if(order == 0 && deal == 0 &&
              (ret == TRADE_RETCODE_REQUOTE || ret == TRADE_RETCODE_REJECT ||
               ret == TRADE_RETCODE_INVALID || ret == TRADE_RETCODE_INVALID_VOLUME ||
               ret == TRADE_RETCODE_INVALID_PRICE || ret == TRADE_RETCODE_INVALID_STOPS ||
               ret == TRADE_RETCODE_INVALID_EXPIRATION || ret == TRADE_RETCODE_NO_MONEY ||
               ret == TRADE_RETCODE_TRADE_DISABLED || ret == TRADE_RETCODE_MARKET_CLOSED ||
               ret == TRADE_RETCODE_INVALID_FILL || ret == TRADE_RETCODE_TIMEOUT ||
               ret == TRADE_RETCODE_PRICE_CHANGED || ret == TRADE_RETCODE_PRICE_OFF ||
               ret == TRADE_RETCODE_POSITION_CLOSED || ret == TRADE_RETCODE_LIMIT_ORDERS ||
               ret == TRADE_RETCODE_LIMIT_VOLUME || ret == TRADE_RETCODE_SHORT_ONLY ||
               ret == TRADE_RETCODE_LONG_ONLY || ret == TRADE_RETCODE_CLOSE_ONLY))
        {
         // A result carrying NO order and NO deal cannot have produced a
         // position of its own: these retcodes are the broker saying the
         // request was not executed. The intent must die here, or it
         // outlives the forecast that wrote it and wedges the timeframe.
         GlobalVariableDel(TrackKey("open")); GlobalVariablesFlush();
         lastEvent = "trade: ORDER REJECTED " + IntegerToString((int)ret);
         Journal_Log("TRADE", tfName + " order rejected: " + IntegerToString((int)ret),
                     "no fill confirmed; retry on a later bar");
        }
      else
        {
         // Genuinely unknown: a result we cannot classify, or one carrying an
         // identifier that history has not produced yet. The intent stays -
         // fail closed - and the bounded resolver above releases it only
         // once no live story can still own it.
         lastEvent = "trade: open outcome unknown " + IntegerToString((int)ret) +
                     " - no automatic retry";
         Journal_Log("TRADE", tfName + " open outcome unknown: " + IntegerToString((int)ret),
                     "inspect broker orders and deals; new orders blocked until resolved");
        }
     }

   //----------------------------------------------------------------
   // THE SYNC WIRE (the user's law): if the forecast's stops change
   // while the trade runs, the trade's stops follow. Silence when
   // equal - the wire never touches a matching contract.
   //----------------------------------------------------------------
   void SyncStops(CDecision &dec)
     {
      if(!dec.f.live || bornAt!=dec.f.born || !PositionSelectByTicket(ticket)) return;
      if(PositionGetString(POSITION_SYMBOL)!=_Symbol || PositionGetInteger(POSITION_MAGIC)!=magic ||
         PositionGetInteger(POSITION_IDENTIFIER)!=posId ||
         (dec.f.dirn>0 && PositionGetInteger(POSITION_TYPE)!=POSITION_TYPE_BUY) ||
         (dec.f.dirn<0 && PositionGetInteger(POSITION_TYPE)!=POSITION_TYPE_SELL))
        { recoveryBlocked=true; lastEvent="trade: tracked position identity changed - manual review"; return; }
      double wantTp = NormalizeDouble(dec.f.tp, _Digits);
      double wantSl = NormalizeDouble(dec.f.sl, _Digits);
      double pTp = PositionGetDouble(POSITION_TP);
      double pSl = PositionGetDouble(POSITION_SL);
      if(MathAbs(wantTp - pTp) < _Point/2 && MathAbs(wantSl - pSl) < _Point/2) return;
      // Never replace a stronger broker stop with a weaker forecast stop,
      // even when a TP change is also requested.
      ENUM_POSITION_TYPE kind = (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
      if(pSl > 0 && (wantSl <= 0 ||
         (kind == POSITION_TYPE_BUY && wantSl < pSl - _Point/2) ||
         (kind == POSITION_TYPE_SELL && wantSl > pSl + _Point/2)))
        {
         // v5.17 (audit B-5): refusing the weaker wall is right, but leaving
         // dec.f.sl divergent was not - the FORECAST row and the AUTOTRADING
         // row then showed two different numbers both labelled SL:, for as
         // long as the position lived. The broker's wall is the truth the
         // contract actually has; adopt it so the panel stops lying and the
         // next walk starts from reality. This never loosens anything: only
         // a stop the broker already holds is adopted.
         lastEvent = "trade: sync refused - broker stop is stronger";
         if(MathIsValidNumber(pSl) && pSl != EMPTY_VALUE && MathAbs(dec.f.sl-pSl) > _Point/2)
           {
            dec.f.sl = pSl; dec.ComposeLine(); dec.Persist();
            Journal_Log("SYSTEM", tfName + " forecast stop adopted from the broker: " +
                        DoubleToString(pSl, _Digits),
                        "the broker wall was stronger; the forecast now shows what it really has");
           }
         return;
        }
      // A stale/off-side TP must not suppress a valid SL improvement. Keep
      // the broker's existing TP in that request; do not manufacture a TP.
      double sendTp=wantTp;
      bool slChanged=(MathAbs(wantSl-pSl)>=_Point/2);
      bool tpChanged=(MathAbs(wantTp-pTp)>=_Point/2);
      MqlTick q;
      if(tpChanged && SymbolInfoTick(_Symbol,q) && q.bid>0 && q.ask>0 &&
         q.bid<=q.ask && MathIsValidNumber(q.bid) && MathIsValidNumber(q.ask) &&
         q.bid!=EMPTY_VALUE && q.ask!=EMPTY_VALUE)
        {
         long stopDistance=SymbolInfoInteger(_Symbol,SYMBOL_TRADE_STOPS_LEVEL);
         long freezeDistance=SymbolInfoInteger(_Symbol,SYMBOL_TRADE_FREEZE_LEVEL);
         if(stopDistance>=0 && freezeDistance>=0)
           {
            double distance=MathMax((double)stopDistance,(double)freezeDistance)*_Point;
            bool invalid=(wantTp<=0 || (kind==POSITION_TYPE_BUY ? wantTp<=q.bid+distance
                                                                  : wantTp>=q.ask-distance));
            if(invalid)
              {
               if(slChanged) sendTp=pTp;
               else
                 {
                  if(lastEvent!="trade: TP proposal invalid - broker target retained")
                     Journal_Log("SYSTEM",tfName+" TP proposal invalid",
                                 "broker target retained until a valid target can be sent");
                  lastEvent="trade: TP proposal invalid - broker target retained";
                  return;
                 }
              }
           }
        }
      bool sent=trade.PositionModify(ticket, wantSl, sendTp);
      uint ret=trade.ResultRetcode();
      JournalModify(pSl,pTp,wantSl,sendTp,sent,ret);
      bool confirmed = (sent && (ret == TRADE_RETCODE_DONE || ret == TRADE_RETCODE_NO_CHANGES) &&
                        PositionSelectByTicket(ticket));
      if(confirmed)
         confirmed = (MathAbs(PositionGetDouble(POSITION_SL)-wantSl) < _Point/2 &&
                      MathAbs(PositionGetDouble(POSITION_TP)-sendTp) < _Point/2);
      // Retry only an explicitly rejected invalid-stops result, never an
      // ambiguous outcome, and only if the broker position is unchanged.
      if(!confirmed && ret==TRADE_RETCODE_INVALID_STOPS && slChanged && tpChanged &&
         MathAbs(sendTp-wantTp)<_Point/2 && PositionSelectByTicket(ticket) &&
         MathAbs(PositionGetDouble(POSITION_SL)-pSl)<_Point/2 &&
         MathAbs(PositionGetDouble(POSITION_TP)-pTp)<_Point/2)
        {
         sendTp=pTp;
         sent=trade.PositionModify(ticket,wantSl,sendTp);
         ret=trade.ResultRetcode();
         JournalModify(pSl,pTp,wantSl,sendTp,sent,ret);
         confirmed=(sent && (ret==TRADE_RETCODE_DONE || ret==TRADE_RETCODE_NO_CHANGES) &&
                    PositionSelectByTicket(ticket) &&
                    MathAbs(PositionGetDouble(POSITION_SL)-wantSl)<_Point/2 &&
                    MathAbs(PositionGetDouble(POSITION_TP)-sendTp)<_Point/2);
        }
      if(MathAbs(sendTp-wantTp)>=_Point/2)
         Journal_Log("SYSTEM",tfName+" TP update deferred while protecting SL",
                     "broker TP retained; forecast target remains unconfirmed");
      // An explicit rejection is not a live stop. Restore the actual broker
      // wall so a stale impossible proposal cannot block a later safer lock.
      if(!confirmed && ret==TRADE_RETCODE_INVALID_STOPS && PositionSelectByTicket(ticket))
        {
         double actualSl=PositionGetDouble(POSITION_SL);
         if(actualSl>0 && MathIsValidNumber(actualSl) && actualSl!=EMPTY_VALUE)
           { dec.f.sl=actualSl; dec.ComposeLine(); dec.Persist(); }
        }
      if(confirmed)
        {
         lastEvent = "trade: stops synced (SL " +
                     DoubleToString(wantSl, _Digits) + " TP " + DoubleToString(sendTp, _Digits) + ")";
         Journal_Log("TRADE", tfName + " stops synced: SL " + DoubleToString(wantSl, _Digits) +
                     " TP " + DoubleToString(sendTp, _Digits),
                     "the coupling law: the trade follows the forecast");
        }
      else
        {
         lastEvent = "trade: sync unconfirmed " + IntegerToString((int)ret) +
                     " (" + trade.ResultRetcodeDescription() + ")";
         // v5.17 (audit A-3): the panel line updates every call, but the
         // JOURNAL row is evidence, not a heartbeat. Hands::Update runs
         // twice per tick and every timer second, so a persistently
         // unplaceable stop used to write several records per tick - each
         // with its own synchronous file round-trip - until the 512-record
         // queue filled and the history panel went blind as collateral.
         // One row per bar, and only when the reason actually changed.
         datetime syncBar = iTime(_Symbol, dec.tf, 0);
         if(syncBar != lastSyncNoteBar || ret != lastSyncNoteRet)
           {
            lastSyncNoteBar = syncBar; lastSyncNoteRet = ret;
            Journal_Log("TRADE", tfName + " sync unconfirmed: " +
                        IntegerToString((int)ret), "broker state will be rechecked");
           }
        }
     }

   //----------------------------------------------------------------
   // GONE - the broker closed it (TP/SL) or the user did: read the
   // history and tell the truth about which door and how much
   //----------------------------------------------------------------
   void OnPositionGone(CDecision &dec)
     {
      long pid = posId;
      if(pid <= 0 || !(bool)TerminalInfoInteger(TERMINAL_CONNECTED) ||
         !PositionClosedInHistory(pid))
        { lastEvent = "trade: position outcome unconfirmed - waiting for complete history"; return; }
      bool anyOut = false;
      double profit = 0; string rTxt = "unknown";
      for(int i=0; i<HistoryDealsTotal(); i++)
        {
         ulong dt = HistoryDealGetTicket(i);
         if(dt == 0) continue;
         ENUM_DEAL_ENTRY entry = (ENUM_DEAL_ENTRY)HistoryDealGetInteger(dt, DEAL_ENTRY);
         if(entry != DEAL_ENTRY_OUT && entry != DEAL_ENTRY_OUT_BY) continue;
         anyOut = true;
         profit += HistoryDealGetDouble(dt, DEAL_PROFIT);
         long reason = HistoryDealGetInteger(dt, DEAL_REASON);
         rTxt = (reason == DEAL_REASON_TP ? "TP" : (reason == DEAL_REASON_SL ? "SL" :
                (reason == DEAL_REASON_CLIENT ? "manual (user)" :
                (reason == DEAL_REASON_EXPERT ? "expert" : "manual/broker"))));
        }
      if(!anyOut) { lastEvent = "trade: position outcome unconfirmed - waiting for exit deal"; return; }
      Journal_PositionDeals(tfName,positionBorn,positionSeq,pid);
      JournalObserved(pid);
      ticket = 0; posId = 0; PersistTicket();
      lastEvent = "trade: CLOSED " + rTxt + " " + (profit >= 0 ? "+" : "") +
                  DoubleToString(profit, 2) + " (real, gross)";
      Journal_Log("TRADE", tfName + " " + lastEvent, "broker exit deal observed");
      if(dec.f.live && bornAt == dec.f.born)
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
            long ent = (long)HistoryDealGetInteger(dt, DEAL_ENTRY);
            if(ent != DEAL_ENTRY_OUT && ent != DEAL_ENTRY_OUT_BY) continue;
            profit += HistoryDealGetDouble(dt, DEAL_PROFIT);  // partial closes sum, as in OnPositionGone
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
