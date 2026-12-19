//+------------------------------------------------------------------+
//| Modules/Panel.mqh - the readable face (Ch1 + Ch3 + Ch4 scope)    |
//| A DUMB RENDERER: the orchestrator decides the faces and composes |
//| the rows; this module only paints. It derives NO time, NO facts, |
//| NO verdicts, NO opportunities.                                   |
//|                                                                  |
//| TWO PANELS (Ch4 contract, user-specified):                       |
//|   MAIN panel  - prefix AB1_, x=8: brand header, live row, TREND. |
//|   SECONDARY   - prefix AB2_, RIGHT of the main panel: the        |
//|   OPPORTUNITY section (calculation / working progress - never a  |
//|   decision). Shown only when the orchestrator asks (the input    |
//|   "secondary panel", default false).                             |
//|                                                                  |
//| WIDTH LAW (v2 lesson, carried): char-count sizing with a safe    |
//| constant - NO TextGetSize (silent zero on some PCs), no DPI      |
//| guesses. DIVIDER: a row of exactly "---" renders as a 1px line.  |
//| Palette: the user-approved Midnight Slate (v2 contract).         |
//| NEEDS: AutoVer.mqh (AB_VER) - included by the orchestrator first.|
//+------------------------------------------------------------------+
#ifndef PANEL_MQH
#define PANEL_MQH
#include "AutoVer.mqh"

#define OBJ_P     "AB1_"
#define OBJ_S     "AB2_"
#define P_FONT    10
#define P_ROWH    (P_FONT + 7)
#define P_CHARW   10                                 // FALLBACK per-char px (see WIDTH LAW)
// P_MAXROWS is the row capacity of one panel. The MAIN face needs 27 in the
// worst case (header 1 + out-of-range 1 + market 1 + note 1 + divider 1 +
// TREND 6 + divider 1 + FORECAST 7 + divider 1 + AUTOTRADING 7). It was 26 -
// one row short, so a 24/7 symbol (clock note "24/7 market") on a non-M5/15/30
// chart wrote row 27 into a 26-row array ("array out of range", the EA dies).
// 34 = that worst case plus headroom; the composers also stop cleanly when the
// panel is full, so a future extra row can never crash the face again.
#define P_MAXROWS 34

#define CLR_TITLE C'224,168,82'                      // brand header - amber
#define CLR_HEAD  C'224,168,82'                      // section headers - amber
#define CLR_ATT   C'224,168,82'                      // attention - amber
#define CLR_NEUT  C'203,213,225'                     // primary text
#define CLR_DIM   C'122,132,146'                     // labels, idle
#define CLR_UP    C'72,187,133'                      // jade  - up
#define CLR_DN    C'231,111,92'                      // coral - down
#define CLR_INFO  C'110,168,220'                     // steel - info (flow/fire)

int g_mainW = 300;                                  // last painted MAIN width (secondary sits right of it)

//----------------------------------------------------------------
// WIDTH LAW v4.03: the per-char width is MEASURED ONCE with
// TextGetSize (v2-proven API) so Windows DPI scaling is respected -
// the fixed 8px guess cut real text on scaled screens (user's live
// screenshot). If the measure silently fails (the known v2 trap:
// returns 0), we fall back to the safe constant P_CHARW=10.
//----------------------------------------------------------------
int  g_charw    = P_CHARW;
bool g_charwOK  = false;
int  g_lastLn[2] = {0, 0};   // physical lines painted last time (main=0, secondary=1)

void Panel_MeasureChar()
  {
   if(g_charwOK) return;
   g_charwOK = true;
   string probe = "XAUUSDm | metals | OPEN | spread 0000 pts | sv 00:00:00";
   uint pw = 0, ph = 0;
   if(TextGetSize(probe, pw, ph) && pw > 0)
      g_charw = (int)((pw + StringLen(probe) - 1) / StringLen(probe));
  }

//----------------------------------------------------------------
// THE WRAP LAW (v5.19, the user's rule): MetaTrader keeps only the
// first 63 characters of a chart object's text and cuts the rest with
// no error, so a wide panel can never make a long row readable. Every
// logical row is now wrapped at P_WRAP into as many physical lines as
// it needs. The five heads the user named - M5, M15, M30, TIDE, FLOW -
// are the row heads: they are padded to ONE column so every body is
// left-aligned, and a wrapped line starts under the BODY column, never
// under the head. Group headers (T R E N D, O P P O R T U N I T Y, ...)
// and headless rows are left exactly as the composer wrote them.
//----------------------------------------------------------------
#define P_WRAP     60                     // < 63: the platform's silent cut
#define P_HEADW     6                     // "M5    " / "TIDE: " -> body column
#define P_MAXLINES 80                     // physical lines one panel may paint

string Panel_Pad(int n)                   // n spaces (the body indent)
  {
   string s = "";
   for(int i=0; i<n; i++) s += " ";
   return(s);
  }

//--- does the row start with one of the five heads? (returns the head)
bool Panel_HeadOf(string s, string &head)
  {
   string hd[5] = {"M5", "M15", "M30", "TIDE", "FLOW"};
   for(int i=0; i<5; i++)
     {
      int hl = StringLen(hd[i]);
      if(StringLen(s) < hl || StringSubstr(s, 0, hl) != hd[i]) continue;
      int k = hl;
      if(k < StringLen(s) && StringGetCharacter(s, k) == ':') k++;
      // a head must end at a word boundary ("M50" is not the M5 head)
      if(k < StringLen(s) && StringGetCharacter(s, k) != ' ') continue;
      head = StringSubstr(s, 0, k);
      return(true);
     }
   return(false);
  }

//--- one logical row -> 1..k physical lines (line 0 carries the head)
void Panel_WrapRow(string row, string &out[], int &nc)
  {
   string head = "", body = row;
   int hw = 0;
   if(Panel_HeadOf(row, head))
     {
      body = StringSubstr(row, StringLen(head));
      StringTrimLeft(body);
      hw = P_HEADW;
     }
   nc = 0;
   int guard = 0;
   while(guard++ < P_MAXLINES)
     {
      string lead = (nc == 0 && head != "" ? head + Panel_Pad(hw - StringLen(head))
                                           : Panel_Pad(hw));
      int room = P_WRAP - StringLen(lead);
      if(room < 10) room = 10;                 // never paint a 0-char line
      if(StringLen(body) <= room)
        {
         ArrayResize(out, nc + 1);
         out[nc] = (nc == 0 && head == "" ? row : lead + body);
         nc++;
         return;
        }
      int cut = room;
      while(cut > 0 && StringGetCharacter(body, cut) != ' ') cut--;
      if(cut <= 0) cut = room;                 // one long unbreakable token
      ArrayResize(out, nc + 1);
      out[nc] = lead + StringSubstr(body, 0, cut);
      nc++;
      body = StringSubstr(body, cut);
      StringTrimLeft(body);
      if(body == "") return;
     }
  }

//----------------------------------------------------------------
// the one painter (internal): a column of rows at x0
// returns the panel width so the caller can place the next panel
//----------------------------------------------------------------
int Panel_Draw(string pfx, int x0, bool strip, string &rows[], color &cols[], int n)
  {
   if(n > P_MAXROWS) n = P_MAXROWS;
   Panel_MeasureChar();

   //--- 1. logical rows -> physical lines (the wrap law)
   string lns[P_MAXLINES]; color lcs[P_MAXLINES]; bool ldiv[P_MAXLINES];
   int nl = 0;
   for(int i=0; i<n && nl < P_MAXLINES; i++)
     {
      if(rows[i] == "---")                     // divider line
        {
         lns[nl] = ""; lcs[nl] = CLR_DIM; ldiv[nl] = true; nl++;
         continue;
        }
      string part[]; int pc = 0;
      Panel_WrapRow(rows[i], part, pc);
      for(int j=0; j<pc && nl<P_MAXLINES; j++)
        {
         lns[nl] = part[j]; lcs[nl] = cols[i]; ldiv[nl] = false; nl++;
        }
     }

   int maxLen = 0;
   for(int i=0; i<nl; i++)
      if(!ldiv[i] && StringLen(lns[i]) > maxLen)
         maxLen = StringLen(lns[i]);
   int w = maxLen * g_charw + 30;
   if(w < 300) w = 300;
   // WIDTH LAW v2: the panel may use the whole chart, never more than the
   // chart (x0 aware, so the secondary column right of the main obeys too).
   // Fallback 1100 only when the chart width cannot be read yet.
   int chartW = (int)ChartGetInteger(0, CHART_WIDTH_IN_PIXELS);
   int cap    = (chartW > 400 ? chartW - x0 - 8 : 1100);
   if(w > cap) w = cap;
   int h = nl * P_ROWH + 14;

   string bg = pfx + "BG";
   if(ObjectFind(0, bg) < 0)
     {
      ObjectCreate(0, bg, OBJ_RECTANGLE_LABEL, 0, 0, 0);
      ObjectSetInteger(0, bg, OBJPROP_BGCOLOR, C'16,20,28');
      ObjectSetInteger(0, bg, OBJPROP_BORDER_TYPE, BORDER_FLAT);
      ObjectSetInteger(0, bg, OBJPROP_COLOR, C'54,62,76');
      ObjectSetInteger(0, bg, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, bg, OBJPROP_HIDDEN, true);
      ObjectSetInteger(0, bg, OBJPROP_BACK, false);
     }
   ObjectSetInteger(0, bg, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetInteger(0, bg, OBJPROP_XDISTANCE, x0);
   ObjectSetInteger(0, bg, OBJPROP_YDISTANCE, 8);
   ObjectSetInteger(0, bg, OBJPROP_XSIZE, w);
   ObjectSetInteger(0, bg, OBJPROP_YSIZE, h);

   //--- title strip behind row 0 (main panel only - the brand header)
   if(strip)
     {
      string tb = pfx + "TBG";
      if(ObjectFind(0, tb) < 0)
        {
         ObjectCreate(0, tb, OBJ_RECTANGLE_LABEL, 0, 0, 0);
         ObjectSetInteger(0, tb, OBJPROP_BGCOLOR, C'26,32,42');
         ObjectSetInteger(0, tb, OBJPROP_BORDER_TYPE, BORDER_FLAT);
         ObjectSetInteger(0, tb, OBJPROP_COLOR, C'26,32,42');
         ObjectSetInteger(0, tb, OBJPROP_SELECTABLE, false);
         ObjectSetInteger(0, tb, OBJPROP_HIDDEN, true);
         ObjectSetInteger(0, tb, OBJPROP_BACK, false);
        }
      ObjectSetInteger(0, tb, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, tb, OBJPROP_XDISTANCE, x0);
      ObjectSetInteger(0, tb, OBJPROP_YDISTANCE, 8);
      ObjectSetInteger(0, tb, OBJPROP_XSIZE, w);
      ObjectSetInteger(0, tb, OBJPROP_YSIZE, 4 + P_ROWH + 4);
     }

   //--- 2. paint the physical lines (and clear the ones no longer used:
   //    only up to the previous count - never 160 lookups on every tick)
   int wid = (strip ? 0 : 1);
   int old = g_lastLn[wid];
   g_lastLn[wid] = nl;
   for(int i=0; i<nl || i<old; i++)
     {
      string nm = pfx + "R" + IntegerToString(i);
      string dv = pfx + "DV" + IntegerToString(i);
      if(i >= nl)
        {
         if(ObjectFind(0, nm) >= 0) ObjectDelete(0, nm);
         if(ObjectFind(0, dv) >= 0) ObjectDelete(0, dv);
         continue;
        }
      if(ldiv[i])                                     // divider line
        {
         if(ObjectFind(0, nm) >= 0) ObjectDelete(0, nm);
         if(ObjectFind(0, dv) < 0)
           {
            ObjectCreate(0, dv, OBJ_RECTANGLE_LABEL, 0, 0, 0);
            ObjectSetInteger(0, dv, OBJPROP_BGCOLOR, C'44,52,64');
            ObjectSetInteger(0, dv, OBJPROP_BORDER_TYPE, BORDER_FLAT);
            ObjectSetInteger(0, dv, OBJPROP_COLOR, C'44,52,64');
            ObjectSetInteger(0, dv, OBJPROP_SELECTABLE, false);
            ObjectSetInteger(0, dv, OBJPROP_HIDDEN, true);
            ObjectSetInteger(0, dv, OBJPROP_BACK, false);
           }
         ObjectSetInteger(0, dv, OBJPROP_CORNER, CORNER_LEFT_UPPER);
         ObjectSetInteger(0, dv, OBJPROP_XDISTANCE, x0 + 10);
         ObjectSetInteger(0, dv, OBJPROP_YDISTANCE, 12 + i * P_ROWH + P_ROWH/2);
         ObjectSetInteger(0, dv, OBJPROP_XSIZE, w - 28);
         ObjectSetInteger(0, dv, OBJPROP_YSIZE, 1);
         continue;
        }
      if(ObjectFind(0, dv) >= 0) ObjectDelete(0, dv);
      if(ObjectFind(0, nm) < 0)
        {
         ObjectCreate(0, nm, OBJ_LABEL, 0, 0, 0);
         ObjectSetString(0, nm, OBJPROP_FONT, "Consolas");
         ObjectSetInteger(0, nm, OBJPROP_FONTSIZE, P_FONT);
         ObjectSetInteger(0, nm, OBJPROP_SELECTABLE, false);
         ObjectSetInteger(0, nm, OBJPROP_HIDDEN, true);
         ObjectSetInteger(0, nm, OBJPROP_ANCHOR, ANCHOR_LEFT_UPPER);
        }
      ObjectSetInteger(0, nm, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, nm, OBJPROP_XDISTANCE, x0 + 10);
      ObjectSetInteger(0, nm, OBJPROP_YDISTANCE, 12 + i * P_ROWH);
      ObjectSetString(0, nm, OBJPROP_TEXT, lns[i]);
      ObjectSetInteger(0, nm, OBJPROP_COLOR, lcs[i]);
     }
   ChartRedraw(0);
   return(w);
  }

void Panel_Paint(string &rows[], color &cols[], int n)
  {
   g_mainW = Panel_Draw(OBJ_P, 8, true, rows, cols, n);
  }

void Panel_Paint2(string &rows[], color &cols[], int n)   // secondary: right of main
  {
   Panel_Draw(OBJ_S, 8 + g_mainW + 12, false, rows, cols, n);
  }

void Panel_Wipe2()                                        // remove secondary only
  {
   ObjectsDeleteAll(0, OBJ_S);
   ChartRedraw(0);
  }

void Panel_Wipe()
  {
   ObjectsDeleteAll(0, OBJ_P);
   ObjectsDeleteAll(0, OBJ_S);
   ChartRedraw(0);
  }
#endif // PANEL_MQH
