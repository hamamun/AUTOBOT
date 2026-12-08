//+------------------------------------------------------------------+
//| Journal.mqh - one structured event journal per symbol           |
//| Original what/why text remains verbatim; structured columns are  |
//| blank when the value is unknown or does not apply.               |
//+------------------------------------------------------------------+
#ifndef JOURNAL_MQH
#define JOURNAL_MQH
#include "AutoVer.mqh"
#define J_DIR "AUTOBOT"
#define J_N 69
#define J_QUEUE_MAX 512
#define J_SCHEMA "1"

// Fixed indices shared by event writers and the history reader.
enum EJournalField
  {
   J_PC=0,J_SV,J_EVENT,J_WHAT,J_WHY,J_ACCOUNT,J_SYMBOL,J_TF,J_FORECAST,
   J_POSITION,J_ORDER,J_DEAL,J_VERSION,J_SETTINGS,J_DIRECTION,J_BRANCH,J_VOTES,
   J_ENTRY,J_LOTS,J_BIRTH_SL,J_BIRTH_TP,J_RISK,J_CLOSE,J_HIGH,J_LOW,J_ATR,J_WATER,
   J_HEALTH_SCORE,J_CONF_PART,J_HEALTH_PART,J_INTACT_PART,J_AGE_PART,J_OLD_TP,
   J_WANT_TP,J_ACTUAL_TP,J_OLD_SL,J_WANT_SL,J_ACTUAL_SL,J_RETCODE,J_CONFIRM,
   J_DEAL_TIME,J_REASON,J_GROSS,J_COMMISSION,J_SWAP,J_FEE,J_NET,J_CURRENCY,
   J_BAR_TIME,J_BID,J_ASK,J_STOP_CANDIDATE,J_CHANDELIER,J_RATCHET,J_EVENT_KEY,
   J_PHASE,J_TICKET,J_BEST,J_WORST,J_FILL,J_AGE,J_HEALTH_ON,J_TRAIL_ON,
   J_DURATION,J_TRIGGERED,J_TP_FLOOR,J_EXTRA,J_SERVER,J_SCHEMA_FIELD
  };

string g_journalQueue[];
string g_journalPaths[];  // retain original symbol path if chart symbol changes
string g_journalSettings="";
bool g_journalWarned=false;
bool g_journalFault=false; // partial writes need manual review, not blind retry

string Journal_Path() { return(J_DIR + "\\Autobot " + _Symbol + ".csv"); }
string Journal_Header()
  {
   return("pc_time,sv_time,event,what,why,account,symbol,timeframe,forecast_id,position_id,order_id,deal_id,ea_version,settings,direction,branch,votes,planned_entry,lots,birth_sl,birth_tp,risk_distance,bar_close,bar_high,bar_low,atr,watermark,health_score,confidence_component,health_component,intact_component,age_component,old_tp,proposed_tp,actual_tp,old_sl,proposed_sl,actual_sl,retcode,confirmation,deal_server_time,deal_reason,gross,commission,swap,fee,net,currency,bar_server_time,bid,ask,stop_candidate,chandelier,ratchet,event_key,phase,position_ticket,best_observed,worst_observed,actual_fill,age_bars,health_enabled,trail_enabled,duration_bars,triggered,tp_floor,extra,account_server,schema");
  }
// Durable, account/symbol/timeframe-scoped monotonic sequence. A missing
// sequence is recorded as unknown rather than fabricating a link.
string Journal_InstallationId()
  {
   // Separate terminals sharing Common Files have separate global variables.
   // Hash the data path rather than storing a PC user name in the CSV.
   string path=TerminalInfoString(TERMINAL_DATA_PATH);
   ulong hash=0xCBF29CE484222325;
   for(int i=0;i<StringLen(path);i++)
     { hash^=(ulong)StringGetCharacter(path,i); hash*=1099511628211; }
   return(IntegerToString((long)hash));
  }
long Journal_NextForecastSeq(string tf)
  {
   string key="AJ_"+IntegerToString(AccountInfoInteger(ACCOUNT_LOGIN))+"_"+_Symbol+"_"+tf+"_seq";
   if(StringLen(key)>63) { Print("AUTOBOT: journal forecast key too long"); return(0); }
   // Serialize initial creation as well as increments across EAs sharing
   // this terminal. The file is also the cross-instance writer lock.
   FolderCreate(J_DIR,FILE_COMMON);
   int f=FileOpen(Journal_Path(),FILE_READ|FILE_WRITE|FILE_TXT|FILE_ANSI|FILE_COMMON|FILE_SHARE_READ);
   if(f==INVALID_HANDLE) { Print("AUTOBOT: cannot allocate journal ID while file is locked"); return(0); }
   if(!GlobalVariableCheck(key) && GlobalVariableSet(key,0)==0) { FileClose(f); return(0); }
   long result=0;
   for(int i=0;i<32;i++)
     {
      double old=GlobalVariableGet(key);
      if(old<0 || old>=9007199254740990.0) break;
      if(GlobalVariableSetOnCondition(key,old+1,old)) { result=(long)(old+1); break; }
     }
   GlobalVariablesFlush();
   FileClose(f);
   if(result<=0) Print("AUTOBOT: could not allocate journal forecast ID");
   return(result);
  }
string Journal_ForecastId(string tf, datetime born, long seq)
  {
   if(born <= 0 || tf == "" || seq <= 0) return("");
   return(AccountInfoString(ACCOUNT_SERVER) + ":" + IntegerToString(AccountInfoInteger(ACCOUNT_LOGIN)) + ":" + _Symbol + ":" + tf + ":" +
          Journal_InstallationId() + ":" + IntegerToString((long)born) + ":" + IntegerToString(seq));
  }

void Journal_New(string &r[], string event, string tf, string forecast)
  {
   ArrayResize(r,J_N);
   for(int i=0; i<J_N; i++) r[i]="";
   r[J_PC]=TimeToString(TimeLocal(),TIME_DATE|TIME_SECONDS);
   r[J_SV]=TimeToString(TimeCurrent(),TIME_DATE|TIME_SECONDS);
   r[J_EVENT]=event; r[J_ACCOUNT]=IntegerToString(AccountInfoInteger(ACCOUNT_LOGIN));
   r[J_SYMBOL]=_Symbol; r[J_SERVER]=AccountInfoString(ACCOUNT_SERVER);
   r[J_TF]=tf; r[J_FORECAST]=forecast;
   r[J_VERSION]=AB_VER; r[J_SCHEMA_FIELD]=J_SCHEMA;
  }
// A missing/invalid quote is unknown, not a zero market price.
string Journal_Quote(double price)
  { return(price>0 ? DoubleToString(price,_Digits) : ""); }
string Journal_Quoted(string s)
  {
   StringReplace(s,"\"","\"\"");
   return("\"" + s + "\"");
  }
// FileWriteString adds CR before lone LF in TXT mode. Count the bytes
// in that normalized string using the same ANSI codepage as the file.
int Journal_ExpectedBytes(string text)
  {
   string normalized="";
   for(int i=0;i<StringLen(text);i++)
     {
      ushort c=StringGetCharacter(text,i);
      if(c=='\n' && (i==0 || StringGetCharacter(text,i-1)!='\r')) normalized+="\r";
      normalized+=ShortToString(c);
     }
   uchar bytes[];
   int n=StringToCharArray(normalized,bytes,0,-1,CP_ACP);
   return(n>0 ? n-1 : 0);
  }
bool Journal_WriteFull(int f,string text)
  {
   int expected=Journal_ExpectedBytes(text);
   uint actual=FileWriteString(f,text);
   if(expected<=0 || actual!=(uint)expected)
     {
      // A partial row cannot safely be retried in place. Keep the queued
      // row and make history unavailable instead of appending bad CSV.
      g_journalFault=true;
      Print("AUTOBOT: incomplete journal write; stop and inspect CSV before reuse");
      return(false);
     }
   return(true);
  }
// 1=complete, 0=incomplete, -1=unable to inspect (retry later).
int Journal_CompleteTail(string path,ulong size)
  {
   if(size==0) return(1);
   int f=FileOpen(path,FILE_READ|FILE_BIN|FILE_COMMON|FILE_SHARE_READ|FILE_SHARE_WRITE);
   if(f==INVALID_HANDLE) return(-1);
   if(!FileSeek(f,-1,SEEK_END)) { FileClose(f); return(-1); }
   ResetLastError();
   int last=FileReadInteger(f,CHAR_VALUE), error=GetLastError();
   FileClose(f);
   if(error!=0) return(-1);
   return(last==10 ? 1 : 0);
  }
void Journal_Flush()
  {
   if(g_journalFault) return;
   while(ArraySize(g_journalQueue)>0)
     {
      FolderCreate(J_DIR,FILE_COMMON);
      string path=g_journalPaths[0];
      int f=FileOpen(path,FILE_READ|FILE_WRITE|FILE_TXT|FILE_ANSI|FILE_COMMON|FILE_SHARE_READ);
      if(f==INVALID_HANDLE)
        {
         if(!g_journalWarned) Print("AUTOBOT: structured journal unavailable; records queued (error ",GetLastError(),")");
         g_journalWarned=true; return;
        }
      ulong size=FileSize(f);
      if(size==0)
        {
         if(!Journal_WriteFull(f,Journal_Header()+"\n")) { FileClose(f); return; }
        }
      else
        {
         int tail=Journal_CompleteTail(path,size);
         if(tail<0)
           { FileClose(f); if(!g_journalWarned) Print("AUTOBOT: cannot inspect journal tail; records queued"); g_journalWarned=true; return; }
         if(tail==0)
           { g_journalFault=true; FileClose(f); Print("AUTOBOT: incomplete journal tail; inspect CSV before reuse"); return; }
         if(!FileSeek(f,0,SEEK_SET))
           { FileClose(f); if(!g_journalWarned) Print("AUTOBOT: cannot seek journal header; records queued"); g_journalWarned=true; return; }
         string existing=FileReadString(f);
         if(existing != Journal_Header())
           {
            if(!g_journalWarned) Print("AUTOBOT: structured journal header mismatch; records not written");
            g_journalWarned=true; FileClose(f); return;
           }
        }
      if(!FileSeek(f,0,SEEK_END))
        { FileClose(f); if(!g_journalWarned) Print("AUTOBOT: cannot seek journal end; records queued"); g_journalWarned=true; return; }
      int count=ArraySize(g_journalQueue), written=0;
      while(written<count && g_journalPaths[written]==path)
        {
         if(!Journal_WriteFull(f,g_journalQueue[written])) break;
         written++;
        }
      FileFlush(f); FileClose(f);
      if(written > 0)
        {
         for(int i=written; i<count; i++)
           { g_journalQueue[i-written]=g_journalQueue[i]; g_journalPaths[i-written]=g_journalPaths[i]; }
         ArrayResize(g_journalQueue,count-written); ArrayResize(g_journalPaths,count-written);
        }
      if(g_journalFault) return;
      if(written==0)
        {
         if(!g_journalWarned) Print("AUTOBOT: structured journal write failed; records queued");
         g_journalWarned=true; return;
        }
      g_journalWarned=false;
     }
  }

void Journal_Emit(string &r[])
  {
   if(ArraySize(r)!=J_N) { Print("AUTOBOT: invalid structured journal row"); return; }
   int n=ArraySize(g_journalQueue);
   if(n>=J_QUEUE_MAX) { Print("AUTOBOT: structured journal queue full - record lost"); return; }
   string line="";
   for(int i=0; i<J_N; i++) line+=(i==0 ? "" : ",") + Journal_Quoted(r[i]);
   line+="\n";
   if(ArrayResize(g_journalQueue,n+1,128)!=n+1) { Print("AUTOBOT: journal queue allocation failed - record lost"); return; }
   if(ArrayResize(g_journalPaths,n+1,128)!=n+1)
     { ArrayResize(g_journalQueue,n); Print("AUTOBOT: journal path allocation failed - record lost"); return; }
   g_journalQueue[n]=line; g_journalPaths[n]=Journal_Path();
   Journal_Flush();
  }
void Journal_Log(string ev, string what, string why)
  {
   string tf="";
   if(StringFind(what,"M5 ")==0 || StringFind(what,"M5:")==0) tf="M5";
   else if(StringFind(what,"M15 ")==0 || StringFind(what,"M15:")==0) tf="M15";
   else if(StringFind(what,"M30 ")==0 || StringFind(what,"M30:")==0) tf="M30";
   else if(StringFind(what,"H4 ")==0 || StringFind(what,"H4:")==0) tf="H4";
   string r[]; Journal_New(r,ev,tf,""); r[J_WHAT]=what; r[J_WHY]=why;
   Journal_Emit(r);
  }
// Replay broker deals by position. event_key is stable so recovery replays
// can be deduplicated; deal_server_time is the actual broker event time.
void Journal_PositionDeals(string tf, datetime born, long seq, long pid, bool candidate=false)
  {
   if(pid<=0) return;
   if(!HistorySelectByPosition((ulong)pid))
     {
      string no[]; Journal_New(no,"BROKER_HISTORY_UNAVAILABLE",tf,Journal_ForecastId(tf,born,seq));
      no[J_POSITION]=IntegerToString(pid); no[J_EXTRA]="position deal history unavailable"; Journal_Emit(no);
      return;
     }
   int total=HistoryDealsTotal();
   double gross=0,commission=0,swap=0,fee=0,opened=0,closed=0;
   bool ambiguous=false;
   for(int i=0; i<total; i++)
     {
      ulong d=HistoryDealGetTicket(i); if(d==0) continue;
      double gp=HistoryDealGetDouble(d,DEAL_PROFIT), cm=HistoryDealGetDouble(d,DEAL_COMMISSION);
      double sw=HistoryDealGetDouble(d,DEAL_SWAP), fe=HistoryDealGetDouble(d,DEAL_FEE);
      gross+=gp; commission+=cm; swap+=sw; fee+=fe;
      ENUM_DEAL_TYPE ty=(ENUM_DEAL_TYPE)HistoryDealGetInteger(d,DEAL_TYPE);
      ENUM_DEAL_ENTRY ent=(ENUM_DEAL_ENTRY)HistoryDealGetInteger(d,DEAL_ENTRY);
      double vol=HistoryDealGetDouble(d,DEAL_VOLUME);
      if(ty==DEAL_TYPE_BUY || ty==DEAL_TYPE_SELL)
        {
         if(ent==DEAL_ENTRY_IN) opened+=vol;
         else if(ent==DEAL_ENTRY_OUT || ent==DEAL_ENTRY_OUT_BY) closed+=vol;
         else if(ent==DEAL_ENTRY_INOUT) ambiguous=true;
        }
      string r[]; Journal_New(r,"BROKER_DEAL",tf,Journal_ForecastId(tf,born,seq));
      r[J_POSITION]=IntegerToString(pid); r[J_DEAL]=IntegerToString((long)d);
      if(candidate) r[J_CONFIRM]="forecast association is a recovered candidate";
      r[J_ORDER]=IntegerToString(HistoryDealGetInteger(d,DEAL_ORDER));
      r[J_EVENT_KEY]="DEAL:"+r[J_ACCOUNT]+":"+r[J_DEAL];
      r[J_DEAL_TIME]=TimeToString((datetime)HistoryDealGetInteger(d,DEAL_TIME),TIME_DATE|TIME_SECONDS);
      r[J_REASON]=IntegerToString(HistoryDealGetInteger(d,DEAL_REASON));
      r[J_PHASE]=EnumToString(ent); r[J_LOTS]=DoubleToString(vol,8);
      r[J_FILL]=DoubleToString(HistoryDealGetDouble(d,DEAL_PRICE),_Digits);
      r[J_GROSS]=DoubleToString(gp,8); r[J_COMMISSION]=DoubleToString(cm,8);
      r[J_SWAP]=DoubleToString(sw,8); r[J_FEE]=DoubleToString(fe,8);
      r[J_NET]=DoubleToString(gp+cm+sw+fe,8); r[J_CURRENCY]=AccountInfoString(ACCOUNT_CURRENCY);
      Journal_Emit(r);
     }
   bool live=false;
   for(int i=PositionsTotal()-1; i>=0; i--)
     { if(PositionGetTicket(i)>0 && PositionGetInteger(POSITION_IDENTIFIER)==pid) { live=true; break; } }
   if(!live && !ambiguous && opened>0 && closed+0.00000001>=opened)
     {
      string r[]; Journal_New(r,"POSITION_SUMMARY",tf,Journal_ForecastId(tf,born,seq));
      r[J_POSITION]=IntegerToString(pid); r[J_EVENT_KEY]="SUMMARY:"+r[J_ACCOUNT]+":"+r[J_POSITION];
      if(candidate) r[J_CONFIRM]="forecast association is a recovered candidate";
      r[J_GROSS]=DoubleToString(gross,8); r[J_COMMISSION]=DoubleToString(commission,8);
      r[J_SWAP]=DoubleToString(swap,8); r[J_FEE]=DoubleToString(fee,8);
      r[J_NET]=DoubleToString(gross+commission+swap+fee,8); r[J_CURRENCY]=AccountInfoString(ACCOUNT_CURRENCY);
      r[J_PHASE]="available position-linked deals"; Journal_Emit(r);
     }
  }
#endif
