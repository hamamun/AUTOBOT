//+------------------------------------------------------------------+
//| TradeHistory.mqh - secondary panel, read-only history summary    |
//| Signals and linked positions from the new structured journal.  |
//| Trades are reconciled with available MT5 deals.                 |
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

// Read RFC-style quoted fields ourselves: FileReadString in CSV mode is
// documented to stop at delimiters, including those in readable text.
// TXT mode supplies physical lines; quoted newlines are joined until closed.
// Return 1 for a record, 0 for EOF, -1 for malformed/truncated data.
int History_ReadRecord(int f, string &fields[])
  {
   if(FileIsEnding(f)) return(0);
   string line=FileReadString(f), field="";
   int col=0, state=0; // 0=start, 1=unquoted, 2=quoted, 3=after quote
   if(ArrayResize(fields,J_N)!=J_N) return(-1);
   for(int i=0;i<J_N;i++) fields[i]="";
   int p=0;
   while(true)
     {
      if(p>=StringLen(line))
        {
         if(state==2)
           {
            if(FileIsEnding(f)) return(-1);
            field+="\n"; line=FileReadString(f); p=0; continue;
           }
         if(col!=J_N-1) return(-1);
         fields[col]=field; return(1);
        }
      ushort c=StringGetCharacter(line,p++);
      if(state==2)
        {
         if(c=='"')
           {
            if(p<StringLen(line) && StringGetCharacter(line,p)=='"') { field+="\""; p++; }
            else state=3;
           }
         else field+=ShortToString(c);
        }
      else if(c==',')
        {
         if(col>=J_N-1) return(-1);
         fields[col++]=field; field=""; state=0;
        }
      else if(c=='"')
        { if(state!=0) return(-1); state=2; }
      else
        { if(state==3) return(-1); field+=ShortToString(c); state=1; }
     }
   // MetaEditor requires an explicit return after the loop.
   return(-1);
  }

// Count only this account's new structured forecast IDs and links. Older
// entries and positions with no matching forecast are deliberately excluded.
bool History_Signals(string pcDate, int &today, int &all, long &linked[])
  {
   today=0; all=0; ArrayResize(linked,0);
   if(g_journalFault || ArraySize(g_journalQueue)>0) return(false); // never show stale counts while writes are pending
   // Do not share with a writer: a snapshot must not see a partial row.
   int f=FileOpen(Journal_Path(),FILE_READ|FILE_TXT|FILE_ANSI|FILE_COMMON|FILE_SHARE_READ);
   if(f==INVALID_HANDLE) return(false);
   if(Journal_CompleteTail(Journal_Path(),FileSize(f))!=1) { FileClose(f); return(false); }
   string fields[];
   if(FileIsEnding(f) || FileReadString(f)!=Journal_Header())
     { FileClose(f); return(false); }
   string forecasts[], linkForecast[], orderForecast[]; long positions[], orderIds[];
   string account=IntegerToString(AccountInfoInteger(ACCOUNT_LOGIN));
   while(true)
     {
      int status=History_ReadRecord(f,fields);
      if(status==0) break;
      if(status<0) { FileClose(f); return(false); }
      if(fields[J_ACCOUNT]!=account || fields[J_SERVER]!=AccountInfoString(ACCOUNT_SERVER) ||
         fields[J_SYMBOL]!=_Symbol) continue;
      if(fields[J_EVENT]=="FORECAST_DATA" && fields[J_FORECAST]=="") { FileClose(f); return(false); }
      if(fields[J_FORECAST]=="") continue;
      if(fields[J_TF]!="M5" && fields[J_TF]!="M15" && fields[J_TF]!="M30") continue;
      if(fields[J_EVENT]=="FORECAST_DATA")
        {
         bool found=false;
         for(int i=0;i<ArraySize(forecasts);i++) if(forecasts[i]==fields[J_FORECAST]) { found=true; break; }
         if(found) continue;
         int n=ArraySize(forecasts); if(ArrayResize(forecasts,n+1,128)!=n+1) { FileClose(f); return(false); }
         forecasts[n]=fields[J_FORECAST]; all++;
         if(StringSubstr(fields[J_PC],0,10)==pcDate) today++;
        }
      else if(fields[J_EVENT]=="ORDER_ATTEMPT")
        {
         long id=StringToInteger(fields[J_ORDER]); if(id<=0) continue;
         int n=ArraySize(orderIds);
         if(ArrayResize(orderIds,n+1,128)!=n+1 || ArrayResize(orderForecast,n+1,128)!=n+1)
           { FileClose(f); return(false); }
         orderIds[n]=id; orderForecast[n]=fields[J_FORECAST];
        }
      else if(fields[J_EVENT]=="POSITION_LINK")
        {
         long id=StringToInteger(fields[J_POSITION]); if(id<=0) continue;
         int n=ArraySize(positions);
         if(ArrayResize(positions,n+1,128)!=n+1 || ArrayResize(linkForecast,n+1,128)!=n+1)
           { FileClose(f); return(false); }
         positions[n]=id; linkForecast[n]=fields[J_FORECAST];
        }
     }
   FileClose(f);
   for(int i=0;i<ArraySize(positions);i++)
     {
      bool found=false;
      for(int j=0;j<ArraySize(forecasts);j++) if(forecasts[j]==linkForecast[i]) { found=true; break; }
      if(!found) continue;
      // A same-magic orphan may be re-adopted. Do not count it unless a
      // broker entry deal proves it came from this forecast's recorded order.
      if(!HistorySelectByPosition((ulong)positions[i])) return(false);
      bool matched=false;
      for(int d=0;d<HistoryDealsTotal() && !matched;d++)
        {
         ulong deal=HistoryDealGetTicket(d); if(deal==0) return(false);
         if((ENUM_DEAL_ENTRY)HistoryDealGetInteger(deal,DEAL_ENTRY)!=DEAL_ENTRY_IN) continue;
         long order=HistoryDealGetInteger(deal,DEAL_ORDER);
         for(int k=0;k<ArraySize(orderIds);k++)
            if(orderIds[k]==order && orderForecast[k]==linkForecast[i]) { matched=true; break; }
        }
      if(!matched) continue;
      int n=ArraySize(linked); if(ArrayResize(linked,n+1,128)!=n+1) return(false);
      linked[n]=positions[i];
     }
   ArraySort(linked);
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
// entry is linked to a new forecast are included, even if inputs change. Archived history,
// account-level charges without position IDs and other symbols are not.
bool History_Trades(datetime svFrom, datetime svUntil,
                    bool todayValid, long &linked[], SHistoryCounts &today, SHistoryCounts &all)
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
      if((ENUM_DEAL_ENTRY)HistoryDealGetInteger(d,DEAL_ENTRY) != DEAL_ENTRY_IN) continue;
      long id = HistoryDealGetInteger(d,DEAL_POSITION_ID);
      if(id <= 0 || History_Find(linked,id) < 0) continue;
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

void History_Refresh()
  {
   datetime svFrom=0, svUntil=0;
   string pcDate="";
   bool todayValid=Clock_PcHistoryWindow(svFrom,svUntil,pcDate);
   ulong now=Clock_MonotonicMs();
   if(g_historyLast > 0 && now-g_historyLast < 10000 && pcDate == g_historyPcDate &&
      todayValid == g_todayOK) return;
   g_historyLast=now; g_historyPcDate=pcDate; g_todayOK=todayValid;
   long linked[];
   g_signalOK=History_Signals(pcDate,g_signalToday,g_signalAll,linked);
   g_tradeOK=g_signalOK && History_Trades(svFrom,svUntil,todayValid,linked,g_histToday,g_histAll);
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
