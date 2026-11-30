//+------------------------------------------------------------------+
//| Modules/Journal.mqh - the evidence engine (Chapter 1 scope)      |
//| v2-proven CSV pattern, carried. One file per symbol in           |
//| Common\Files\AUTOBOT\<symbol>.csv                                |
//| Columns: pc_time,sv_time,event,what,why                          |
//| Callable from all modules (Ch2 rule 4). The future Exam module   |
//| may READ journals; it may never drive behavior.                  |
//| Time stamps carry their origin in the COLUMN NAMES (Clock Law 3).|
//| Include-guarded: modules that need the journal declare it.       |
//+------------------------------------------------------------------+
#ifndef JOURNAL_MQH
#define JOURNAL_MQH
#define J_DIR "AUTOBOT"

void Journal_Escape(string &s)
  {
   StringReplace(s, "\"", "\"\"");
  }

void Journal_Log(string ev, string what, string why)
  {
   string fn = J_DIR + "\\" + _Symbol + ".csv";
   FolderCreate(J_DIR, FILE_COMMON);                    // no-op if it exists
   bool fresh = !FileIsExist(fn, FILE_COMMON);
   int f = FileOpen(fn, FILE_READ|FILE_WRITE|FILE_TXT|FILE_ANSI|FILE_COMMON|FILE_SHARE_READ);
   if(f == INVALID_HANDLE)
     { Print("AUTOBOT: journal unavailable (", fn, ")"); return; }
   if(fresh)
      FileWriteString(f, "pc_time,sv_time,event,what,why\n");
   FileSeek(f, 0, SEEK_END);
   string w = what, q = why;
   Journal_Escape(w);
   Journal_Escape(q);
   FileWriteString(f,
      TimeToString(TimeLocal(),   TIME_DATE|TIME_SECONDS) + "," +   // pc_time
      TimeToString(TimeCurrent(), TIME_DATE|TIME_SECONDS) + "," +   // sv_time
      ev + ",\"" + w + "\",\"" + q + "\"\n");
   FileClose(f);
  }

#endif  // JOURNAL_MQH
