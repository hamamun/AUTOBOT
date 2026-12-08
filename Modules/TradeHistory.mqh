//+------------------------------------------------------------------+
//| TradeHistory.mqh - secondary panel, read-only history summary    |
//| Signals: the shared symbol journal, not account-separated.       |
//| Trades: available MT5 deals attributed by entry position ID.    |
//+------------------------------------------------------------------+
#ifndef TRADEHISTORY_MQH
#define TRADEHISTORY_MQH

struct SHistoryCounts
  {
   int trades, wins, losses, be;
   double net;
  };
struct SHistoryPosition
  {
   double opened, closed, net;
   datetime svClosed;
   bool openNow, ambiguous;
  };

SHistoryCounts g_histToday, g_histAll;
int g_signalToday = 0, g_signalAll = 0;
bool g_signalOK = false, g_tradeOK = false, g_todayOK = false;
ulong g_historyLast = 0;
string g_historyPcDate = "";

void History_Clear(SHistoryCounts &c)
  { c.trades=0; c.wins=0; c.losses=0; c.be=0; c.net=0; }

void History_Add(SHistoryCounts &c, double net)
  {
   c.trades++; c.net += net;
   if(net > 0) c.wins++;
   else if(net < 0) c.losses++;
   else c.be++;
  }

// Journal is shared by symbol in Common Files and may include other accounts
// or installations. Count declarations, not orders or refused forecasts.
bool History_Signals(string pcDate, int &today, int &all)
  {
   today=0; all=0;
   int f = FileOpen(J_DIR + "\\" + _Symbol + ".csv",
                    FILE_READ|FILE_CSV|FILE_ANSI|FILE_COMMON|FILE_SHARE_READ|FILE_SHARE_WRITE, ',');
   if(f == INVALID_HANDLE) return(false);
   while(!FileIsEnding(f))
     {
      string pc = FileReadString(f);
      string sv = FileReadString(f);
      string ev = FileReadString(f);
      string what = FileReadString(f);
      string why = FileReadString(f);
      if(ev != "FORECAST") continue;
      if(StringFind(what,"M5 declared:") != 0 &&
         StringFind(what,"M15 declared:") != 0 &&
         StringFind(what,"M30 declared:") != 0) continue;
      all++;
      if(StringSubstr(pc,0,10) == pcDate) today++;
     }
   FileClose(f);
   return(true);
  }

int History_Find(long &ids[], long id)
  {
   int n = ArraySize(ids);
   if(n == 0) return(-1);
   int i = ArrayBsearch(ids, id);
   if(i < 0 || i >= n || ids[i] != id) return(-1);
   return(i);
  }

// Group all deals by position identifier, including entry commission and
// manual exit deals (their exit magic can differ). Only positions whose
// entry belongs to one of our three magics are included. Archived history,
// account-level charges without position IDs and other symbols are not.
bool History_Trades(long baseMagic, datetime svFrom, datetime svUntil,
                    bool todayValid, SHistoryCounts &today, SHistoryCounts &all)
  {
   History_Clear(today); History_Clear(all);
   if(!HistorySelect(0, TimeCurrent()+86400)) return(false);
   int nd = HistoryDealsTotal();
   long ids[];
   for(int i=0; i<nd; i++)
     {
      ulong d = HistoryDealGetTicket(i);
      if(d == 0) return(false);
      if(HistoryDealGetString(d,DEAL_SYMBOL) != _Symbol) continue;
      long mag = HistoryDealGetInteger(d,DEAL_MAGIC);
      if(mag < baseMagic || mag > baseMagic+2) continue;
      if((ENUM_DEAL_ENTRY)HistoryDealGetInteger(d,DEAL_ENTRY) != DEAL_ENTRY_IN) continue;
      long id = HistoryDealGetInteger(d,DEAL_POSITION_ID);
      if(id <= 0) continue;
      int n=ArraySize(ids);
      if(ArrayResize(ids,n+1,1024) != n+1) return(false);
      ids[n]=id;
     }
   ArraySort(ids);
   int nIds=ArraySize(ids), unique=0;
   for(int i=0; i<nIds; i++)
      if(unique == 0 || ids[i] != ids[unique-1]) ids[unique++]=ids[i];
   if(ArrayResize(ids,unique) != unique) return(false);
   SHistoryPosition p[];
   if(ArrayResize(p,unique) != unique) return(false);
   for(int i=0; i<unique; i++)
     { p[i].opened=0; p[i].closed=0; p[i].net=0; p[i].svClosed=0; p[i].openNow=false; p[i].ambiguous=false; }
   for(int i=0; i<nd; i++)
     {
      ulong d=HistoryDealGetTicket(i);
      if(d == 0) return(false);
      int j=History_Find(ids,HistoryDealGetInteger(d,DEAL_POSITION_ID));
      if(j < 0) continue;
      p[j].net += HistoryDealGetDouble(d,DEAL_PROFIT) + HistoryDealGetDouble(d,DEAL_SWAP) +
                  HistoryDealGetDouble(d,DEAL_COMMISSION) + HistoryDealGetDouble(d,DEAL_FEE);
      ENUM_DEAL_TYPE ty=(ENUM_DEAL_TYPE)HistoryDealGetInteger(d,DEAL_TYPE);
      if(ty != DEAL_TYPE_BUY && ty != DEAL_TYPE_SELL) continue;
      ENUM_DEAL_ENTRY ent=(ENUM_DEAL_ENTRY)HistoryDealGetInteger(d,DEAL_ENTRY);
      double vol=HistoryDealGetDouble(d,DEAL_VOLUME);
      if(ent == DEAL_ENTRY_IN) p[j].opened += vol;
      else if(ent == DEAL_ENTRY_OUT || ent == DEAL_ENTRY_OUT_BY)
        {
         p[j].closed += vol;
         datetime svTime=(datetime)HistoryDealGetInteger(d,DEAL_TIME);
         if(svTime > p[j].svClosed) p[j].svClosed=svTime;
        }
      else if(ent == DEAL_ENTRY_INOUT) p[j].ambiguous=true;
     }
   for(int i=PositionsTotal()-1; i>=0; i--)
     {
      ulong t=PositionGetTicket(i);
      if(t == 0) continue;
      int j=History_Find(ids,PositionGetInteger(POSITION_IDENTIFIER));
      if(j >= 0) p[j].openNow=true;
     }
   int digits=(int)AccountInfoInteger(ACCOUNT_CURRENCY_DIGITS);
   if(digits < 0 || digits > 8 || AccountInfoString(ACCOUNT_CURRENCY) == "") return(false);
   for(int i=0; i<unique; i++)
     {
      if(p[i].ambiguous || p[i].openNow || p[i].opened <= 0 || p[i].svClosed <= 0 ||
         p[i].closed + 0.00000001 < p[i].opened) continue;
      double net=NormalizeDouble(p[i].net,digits);
      if(net == 0.0) net=0.0;  // avoid displaying a negative zero
      History_Add(all,net);
      if(todayValid && p[i].svClosed >= svFrom && p[i].svClosed < svUntil)
         History_Add(today,net);
     }
   return(true);
  }

void History_Refresh(long baseMagic)
  {
   datetime svFrom=0, svUntil=0;
   string pcDate="";
   bool todayValid=Clock_PcHistoryWindow(svFrom,svUntil,pcDate);
   ulong now=Clock_MonotonicMs();
   if(g_historyLast > 0 && now-g_historyLast < 10000 && pcDate == g_historyPcDate &&
      todayValid == g_todayOK) return;
   g_historyLast=now; g_historyPcDate=pcDate; g_todayOK=todayValid;
   g_signalOK=History_Signals(pcDate,g_signalToday,g_signalAll);
   g_tradeOK=History_Trades(baseMagic,svFrom,svUntil,todayValid,g_histToday,g_histAll);
  }

string History_Row(string label, int signals, bool signalOK, SHistoryCounts &c, bool tradeOK)
  {
   string s=label + " S:" + (signalOK ? IntegerToString(signals) : "--");
   if(!tradeOK) return(s + " | T:-- | W:-- | L:-- | BE:-- | P/L:--");
   int digits=(int)AccountInfoInteger(ACCOUNT_CURRENCY_DIGITS);
   string currency=AccountInfoString(ACCOUNT_CURRENCY);
   double net=NormalizeDouble(c.net,digits);
   if(net == 0.0) net=0.0;
   return(s + " | T:" + IntegerToString(c.trades) + " | W:" + IntegerToString(c.wins) +
          " | L:" + IntegerToString(c.losses) + " | BE:" + IntegerToString(c.be) +
          " | P/L:" + (net >= 0 ? "+" : "") + DoubleToString(net,digits) + " " + currency);
  }
#endif
