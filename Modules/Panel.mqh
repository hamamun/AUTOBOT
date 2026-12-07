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
#define P_FONT    10                                 // ALL text size 10 (P-1, the user's law)
#define P_FONT_TITLE 11                               // size 11: the brand + section headers only (P-1)
#define P_FONTNAME  "Cascadia Mono"                   // the panel font (P-1, the user's pick)
#define P_PANEL_BG  C'0,56,71'                        // #003847 - the panel background (P-1, both panels)
#define P_MAINW_CHARS 118                             // MAIN fixed width budget in chars (P-6, the user's word)
#define P_SECW_CHARS  101                             // SECONDARY fixed width budget in chars (P-6)
#define P_ROWH    (P_FONT + 7)
#define P_CHARW   10                                 // FALLBACK per-char px (see WIDTH LAW)
#define P_MAXROWS 27                                  // 26+1 (the approved builder note): the P-5 status
                                                      // row + the session-note row must both fit

#define CLR_TITLE C'224,168,82'                      // brand header - amber
#define CLR_HEAD  C'224,168,82'                      // section headers - amber
#define CLR_ATT   C'212,158,72'                      // attention - a DISTINCT amber (the recheck
                                                      // fix: P-4 makes attention rows dim; a
                                                      // value shared with CLR_HEAD would defeat
                                                      // the dim sweep and the size-11 rule)
#define CLR_NEUT  C'203,213,225'                     // primary text
#define CLR_DIM   C'122,132,146'                     // labels, idle
#define CLR_UP    C'72,187,133'                      // jade  - up
#define CLR_DN    C'231,111,92'                      // coral - down
#define CLR_INFO  C'110,168,220'                     // steel - info (flow/cooldown)

int g_mainW = 300;                                  // last painted MAIN width (secondary sits right of it)
int g_mainH = 0;                                    // last painted MAIN height (P-10: the placement
                                                    // decision needs it when the secondary stacks)

//--- P-6: the widths are CONSTANTS - the panel no longer breathes with
//    content (the user's finding: autosize left dead space - the old
//    measure ran in the wrong font AND the width resized every frame).
//--- P-4: one MT5 label wears ONE color - the word-colored rows are
//    painted as SEGMENTS: side-by-side labels, x advanced by the exact
//    TextGetSize pixel width of each segment (monospace-safe).
string g_segTxt[P_MAXROWS][8];
color  g_segCol[P_MAXROWS][8];
int    g_segCnt[P_MAXROWS];
string g_dashRow = "";                              // the "- - - -" separator text (per panel, P-8)

void Panel_ResetSegs()
  {
   for(int i = 0; i < P_MAXROWS; i++) g_segCnt[i] = 0;
  }

bool Panel_Seg(int row, string txt, color c)
  {
   if(row < 0 || row >= P_MAXROWS) return(false);
   int k = g_segCnt[row];
   if(k >= 8 || txt == "") return(false);
   g_segTxt[row][k] = txt; g_segCol[row][k] = c;
   g_segCnt[row]++;
   return(true);
  }

//----------------------------------------------------------------
// WIDTH LAW v4.03: the per-char width is MEASURED ONCE with
// TextGetSize (v2-proven API) so Windows DPI scaling is respected -
// the fixed 8px guess cut real text on scaled screens (user's live
// screenshot). If the measure silently fails (the known v2 trap:
// returns 0), we fall back to the safe constant P_CHARW=10.
//----------------------------------------------------------------
int  g_charw    = P_CHARW;
bool g_charwOK  = false;
double g_dpiF   = 1.0;                              // P-14: the resolution factor (report ->
                                                    // rendered). The segment advances ride it
                                                    // too - the same law everywhere.
string g_font   = P_FONTNAME;                       // the RESOLVED panel font (P-9: falls back
                                                    // to Consolas where Cascadia is missing)

void Panel_MeasureChar()
  {
   if(g_charwOK) return;
   g_charwOK = true;
   string probe = "XAUUSDm | metals | OPEN | spread 0000 pts | sv 00:00:00";
   int plen = StringLen(probe);
   //--- P-9: TextSetFont REPORTS whether the font took. On a Windows
   //    without "Cascadia Mono" it fails silently - resolve ONCE, fall
   //    back to Consolas (present on every Windows).
   if(!TextSetFont(g_font, P_FONT))
      g_font = "Consolas";              // the field-proof fallback
   //--- P-10: measure the RENDERER when possible - the probe as a REAL
   //    label in the panel font, its OBJPROP_XSIZE read back.
   int raw = 0;                                        // the raw (nominal-96) total
   string pn = OBJ_P + "MEAS";
   if(ObjectFind(0, pn) >= 0) ObjectDelete(0, pn);
   if(ObjectCreate(0, pn, OBJ_LABEL, 0, 0, 0))
     {
      ObjectSetInteger(0, pn, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, pn, OBJPROP_XDISTANCE, -2000);   // off-screen
      ObjectSetInteger(0, pn, OBJPROP_YDISTANCE, -2000);
      ObjectSetString(0, pn, OBJPROP_FONT, g_font);
      ObjectSetInteger(0, pn, OBJPROP_FONTSIZE, P_FONT);
      ObjectSetString(0, pn, OBJPROP_TEXT, probe);
      ObjectSetInteger(0, pn, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, pn, OBJPROP_HIDDEN, true);
      long lx = ObjectGetInteger(0, pn, OBJPROP_XSIZE);
      ObjectDelete(0, pn);
      if(lx > 0) raw = (int)lx;
     }
   //--- fallback: the metrics API
   if(raw <= 0)
     {
      uint pw = 0, ph = 0;
      TextSetFont(g_font, P_FONT);
      if(TextGetSize(probe, pw, ph) && pw > 0) raw = (int)pw;
     }
   //--- P-14 THE RESOLUTION LAW (the user's order: "no matter what is the
   //    resolution of the monitor it will properly show"): the raw report
   //    is NOMINAL-96 units on BOTH known machines, while MT5 renders
   //    object text at the SYSTEM scale. The field proof: a 200%-scale
   //    machine rendered ~2x the report (the v5.16 screenshots - the text
   //    ran ~1.8-2x past its background); a 96-dpi machine renders 1x
   //    (= the report, clean). So the report is scaled by the DPI factor
   //    and the budgets land in TRUE rendered pixels on ANY monitor.
   //    The factor is stored (g_dpiF) BEFORE any return - the segment
   //    advances ride the SAME factor (a forecast/trade row's colored
   //    words must not overlap on scaled machines).
   long dpi = TerminalInfoInteger(TERMINAL_SCREEN_DPI);
   double f = (dpi > 0 ? (double)dpi / 96.0 : 1.0);
   g_dpiF = f;
   if(raw <= 0) return;                    // nothing worked - the constant stands
   g_charw = (int)((raw * f + plen - 1) / plen);
   if(g_charw < 4) g_charw = 4;
  }

//----------------------------------------------------------------
// the one painter (internal): a column of rows at x0
// returns the panel width so the caller can place the next panel
//----------------------------------------------------------------
int Panel_Draw(string pfx, int x0, int y0, bool strip, string &rows[], color &cols[], int n)
  {
   if(n > P_MAXROWS) n = P_MAXROWS;
   Panel_MeasureChar();
   int w = (pfx == OBJ_P ? P_MAINW_CHARS : P_SECW_CHARS) * g_charw + 30;   // P-6: the fixed budgets
   //--- P-9: the background is NEVER narrower than its own rows. The budget
   //    IS the worst-row width, so this only grows if a future wording runs
   //    longer (it never breathes back down). The old chart-width cap is
   //    RETIRED: on a chart too narrow for the budget it cut the background
   //    BELOW the rows and the text floated over the candles (the field
   //    report's spill). The chart window edge clips now - the user's fixed
   //    width is honored, nothing floats over the chart.
   int cwMax = 0;
   for(int i = 0; i < n; i++)
      if(rows[i] != "---" && StringLen(rows[i]) > cwMax)
         cwMax = StringLen(rows[i]);
   if(cwMax * g_charw + 30 > w)
      w = cwMax * g_charw + 30;
   if(w < 300) w = 300;
   int h = n * P_ROWH + 14;
   //--- the "- - - -" separator text (P-8, the user's word: dashes instead
   //    of the solid line), sized to this panel's character budget
   int pairs = (w - 30) / (2 * g_charw);
   if(pairs < 8) pairs = 8;
   g_dashRow = "";
   for(int d = 0; d < pairs; d++) g_dashRow += "- ";

   string bg = pfx + "BG";
   if(ObjectFind(0, bg) < 0)
     {
      ObjectCreate(0, bg, OBJ_RECTANGLE_LABEL, 0, 0, 0);
      ObjectSetInteger(0, bg, OBJPROP_BGCOLOR, P_PANEL_BG);
      ObjectSetInteger(0, bg, OBJPROP_BORDER_TYPE, BORDER_FLAT);
      ObjectSetInteger(0, bg, OBJPROP_COLOR, C'54,62,76');
      ObjectSetInteger(0, bg, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, bg, OBJPROP_HIDDEN, true);
      ObjectSetInteger(0, bg, OBJPROP_BACK, false);
     }
   ObjectSetInteger(0, bg, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetInteger(0, bg, OBJPROP_XDISTANCE, x0);
   ObjectSetInteger(0, bg, OBJPROP_YDISTANCE, y0);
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
      ObjectSetInteger(0, tb, OBJPROP_YDISTANCE, y0);
      ObjectSetInteger(0, tb, OBJPROP_XSIZE, w);
      ObjectSetInteger(0, tb, OBJPROP_YSIZE, 4 + P_ROWH + 4);
     }

   for(int i=0; i<P_MAXROWS; i++)
     {
      string nm = pfx + "R" + IntegerToString(i);
      string dv = pfx + "DV" + IntegerToString(i);
      string dsn = pfx + "DS" + IntegerToString(i);
      if(i >= n)
        {
         if(ObjectFind(0, nm) >= 0) ObjectDelete(0, nm);
         if(ObjectFind(0, dv) >= 0) ObjectDelete(0, dv);
         if(ObjectFind(0, dsn) >= 0) ObjectDelete(0, dsn);
         for(int k = 0; k < 8; k++)
           {
            string sn = nm + "S" + IntegerToString(k);
            if(ObjectFind(0, sn) >= 0) ObjectDelete(0, sn);
           }
         continue;
        }
      if(rows[i] == "---")                            // the "- - - -" divider (P-8, the user's word)
        {
         if(ObjectFind(0, nm) >= 0) ObjectDelete(0, nm);
         if(ObjectFind(0, dv) >= 0) ObjectDelete(0, dv);   // the old solid-line form is gone
         for(int k = 0; k < 8; k++)                     // no stale segments on a dash row
           {                                             // (rows shift when the note appears)
            string sn = nm + "S" + IntegerToString(k);
            if(ObjectFind(0, sn) >= 0) ObjectDelete(0, sn);
           }
         if(ObjectFind(0, dsn) < 0)
           {
            ObjectCreate(0, dsn, OBJ_LABEL, 0, 0, 0);
            ObjectSetString(0, dsn, OBJPROP_FONT, g_font);
            ObjectSetInteger(0, dsn, OBJPROP_FONTSIZE, P_FONT);
            ObjectSetInteger(0, dsn, OBJPROP_SELECTABLE, false);
            ObjectSetInteger(0, dsn, OBJPROP_HIDDEN, true);
            ObjectSetInteger(0, dsn, OBJPROP_ANCHOR, ANCHOR_LEFT_UPPER);
           }
         ObjectSetInteger(0, dsn, OBJPROP_CORNER, CORNER_LEFT_UPPER);
         ObjectSetInteger(0, dsn, OBJPROP_XDISTANCE, x0 + 10);
         ObjectSetInteger(0, dsn, OBJPROP_YDISTANCE, y0 + 4 + i * P_ROWH);
         ObjectSetString(0, dsn, OBJPROP_TEXT, g_dashRow);
         ObjectSetInteger(0, dsn, OBJPROP_COLOR, CLR_DIM);
         continue;
        }
      if(ObjectFind(0, dv) >= 0) ObjectDelete(0, dv);
      if(ObjectFind(0, dsn) >= 0) ObjectDelete(0, dsn);
      //--- P-4: a segmented row paints as side-by-side colored labels
      if(g_segCnt[i] > 0)
        {
         int sx = x0 + 10;
         for(int k = 0; k < g_segCnt[i]; k++)
           {
            string sn = nm + "S" + IntegerToString(k);
            if(ObjectFind(0, sn) < 0)
              {
               ObjectCreate(0, sn, OBJ_LABEL, 0, 0, 0);
               ObjectSetString(0, sn, OBJPROP_FONT, g_font);
               ObjectSetInteger(0, sn, OBJPROP_FONTSIZE, P_FONT);
               ObjectSetInteger(0, sn, OBJPROP_SELECTABLE, false);
               ObjectSetInteger(0, sn, OBJPROP_HIDDEN, true);
               ObjectSetInteger(0, sn, OBJPROP_ANCHOR, ANCHOR_LEFT_UPPER);
              }
            ObjectSetInteger(0, sn, OBJPROP_CORNER, CORNER_LEFT_UPPER);
            ObjectSetInteger(0, sn, OBJPROP_XDISTANCE, sx);
            ObjectSetInteger(0, sn, OBJPROP_YDISTANCE, y0 + 4 + i * P_ROWH);
            ObjectSetString(0, sn, OBJPROP_TEXT, g_segTxt[i][k]);
            ObjectSetInteger(0, sn, OBJPROP_COLOR, g_segCol[i][k]);
            uint sw = 0, sh = 0;
            TextGetSize(g_segTxt[i][k], sw, sh);   // the one true 3-arg signature (the recheck fix)
            sx += (int)(sw * g_dpiF);              // P-14: the advance in RENDERED pixels
                                                   // (the same resolution law as the widths)
           }
         for(int k = g_segCnt[i]; k < 8; k++)
           {
            string sn = nm + "S" + IntegerToString(k);
            if(ObjectFind(0, sn) >= 0) ObjectDelete(0, sn);
           }
         if(ObjectFind(0, nm) >= 0) ObjectSetString(0, nm, OBJPROP_TEXT, " ");
         continue;
        }
      for(int k = 0; k < 8; k++)
        {
         string sn = nm + "S" + IntegerToString(k);
         if(ObjectFind(0, sn) >= 0) ObjectDelete(0, sn);
        }
      if(ObjectFind(0, nm) < 0)
        {
         ObjectCreate(0, nm, OBJ_LABEL, 0, 0, 0);
         ObjectSetString(0, nm, OBJPROP_FONT, g_font);
         ObjectSetInteger(0, nm, OBJPROP_FONTSIZE,
                          (cols[i] == CLR_HEAD || cols[i] == CLR_TITLE
                           ? P_FONT_TITLE : P_FONT));   // size 11: brand + section headers (P-1)
         ObjectSetInteger(0, nm, OBJPROP_SELECTABLE, false);
         ObjectSetInteger(0, nm, OBJPROP_HIDDEN, true);
         ObjectSetInteger(0, nm, OBJPROP_ANCHOR, ANCHOR_LEFT_UPPER);
        }
      ObjectSetInteger(0, nm, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, nm, OBJPROP_XDISTANCE, x0 + 10);
      ObjectSetInteger(0, nm, OBJPROP_YDISTANCE, y0 + 4 + i * P_ROWH);
      ObjectSetString(0, nm, OBJPROP_TEXT, rows[i]);
      ObjectSetInteger(0, nm, OBJPROP_COLOR, cols[i]);
     }
   ChartRedraw(0);
   return(w);
  }

void Panel_Paint(string &rows[], color &cols[], int n)
  {
   g_mainW = Panel_Draw(OBJ_P, 8, 8, true, rows, cols, n);
   g_mainH = (n > P_MAXROWS ? P_MAXROWS : n) * P_ROWH + 14;   // P-10: the placement decision needs the main's height
  }

void Panel_Paint2(string &rows[], color &cols[], int n)   // secondary: right of main
  {
   //--- P-4 ENFORCED AT THE PAINTER (P-9): every secondary row but the
   //    section headers is dim - no caller path can ever show the hunt's
   //    palette. The field report's colored FIRED rows die here forever.
   for(int i = 0; i < n; i++)
      if(cols[i] != CLR_HEAD)
         cols[i] = CLR_DIM;
   //--- P-10 THE FIT RULE: side by side when the chart is wide enough
   //    for both budgets; otherwise the secondary paints BELOW the main
   //    (left-aligned) - it must never fall past the window edge and
   //    vanish. The fixed budgets are honored either way; only the
   //    position adapts to the chart.
   Panel_MeasureChar();
   int wSec = P_SECW_CHARS * g_charw + 30;
   if(wSec < 300) wSec = 300;
   int sideX = 8 + g_mainW + 12;
   int x0 = sideX, y0 = 8;
   long chartW = ChartGetInteger(0, CHART_WIDTH_IN_PIXELS);
   if(chartW > 400 && sideX + wSec > chartW - 4)
      { x0 = 8; y0 = 8 + g_mainH + 8; }      // no room beside -> below the main
   Panel_Draw(OBJ_S, x0, y0, false, rows, cols, n);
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
