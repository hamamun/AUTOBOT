//+------------------------------------------------------------------+
//| Modules/Panel.mqh - the readable face (Ch1 + Ch3 + Ch4 scope)    |
//| A DUMB RENDERER: the orchestrator decides the faces and composes |
//| the rows; this module only paints. It derives NO time, NO facts, |
//| NO verdicts, NO opportunities.                                   |
//|                                                                  |
//| TWO PANELS (Ch4 contract, user-specified):                       |
//|   MAIN panel  - prefix AB1_, x=8: brand header, live row, TREND. |
//|   SECONDARY   - prefix AB2_, RIGHT of the main panel (BELOW it   |
//|   when the chart is too narrow - P-10's fit rule): the           |
//|   OPPORTUNITY section (calculation / working progress - never a  |
//|   decision). Shown only when the orchestrator asks (the input    |
//|   "Show Secondary Panel", default false).                        |
//|                                                                  |
//| WIDTH LAW (P-6 + P-14 + P-15, the current truth): the budgets    |
//| COVER the counted worst rows (118 main / 101 secondary chars -   |
//| measured from the wordings, the user's word); pixels = budget x  |
//| the measured advance. ONE measure source (TextGetSize) x the     |
//| resolution law (TERMINAL_SCREEN_DPI / 96) x the user's           |
//| "Panel Scale" input - the override that cannot lie (P-15).       |
//| NO auto-sizing: the width never depends on the current rows.     |
//| DIVIDER: a row of exactly "---" renders as "- - - -" text (P-8). |
//| Palette: the user-approved Midnight Slate (v2 contract) + the    |
//| user's #003847 background (P-1).                                 |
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
#define P_MAINW_CHARS 118                             // MAIN width budget in chars - the counted worst row (P-6)
#define P_SECW_CHARS  101                             // SECONDARY width budget in chars (P-6)
#define P_ROWH    (P_FONT + 7)
#define P_CHARW   10                                 // FALLBACK per-char px (see WIDTH LAW)
#define P_MAXROWS 37                                  // the P-16 amendment recount: the trade
                                                      // events are TWO rows each now - the true
                                                      // worst face is 36 (header + status/closed
                                                      // + clock note + 3 dividers + trend 6 +
                                                      // forecast 10 + auto 14) + 1 headroom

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

//--- P-4: one MT5 label wears ONE color - the word-colored rows are
//    painted as SEGMENTS: side-by-side labels, x advanced by the
//    measured width x the resolution factor (P-14, one law everywhere).
string g_segTxt[P_MAXROWS][8];
color  g_segCol[P_MAXROWS][8];
int    g_segCnt[P_MAXROWS];
string g_dashRow = "";                              // the "- - - -" separator text (per panel, P-8)

//--- P-15: the user's scale override (the certain cure on machines
//    whose DPI APIs lie - set 2.0 once and arithmetic decides).
double g_panelScale = 1.0;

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
// THE MEASURE (P-15: ONE source, no branches): TextGetSize in the
// resolved font, x the resolution law (TERMINAL_SCREEN_DPI / 96)
// x the user's Panel Scale. The P-10 label probe is DROPPED - the
// field proved both sources lie identically; the user's scale is
// the override that cannot lie. g_dpiF is the TOTAL factor - the
// segment advances ride the same law (P-14).
//----------------------------------------------------------------
int    g_charw    = P_CHARW;
bool   g_charwOK  = false;
double g_dpiF     = 1.0;                            // the TOTAL factor (dpi law x user scale)
int    g_raw       = 0;                             // the raw report (for the self-report)
int    g_rawLen    = 0;
string g_font      = P_FONTNAME;                    // the RESOLVED panel font (P-9: falls back
                                                    // to Consolas where Cascadia is missing)

void Panel_MeasureChar()
  {
   if(g_charwOK) return;
   g_charwOK = true;
   string probe = "XAUUSDm | metals | OPEN | spread 0000 pts | sv 00:00:00";
   g_rawLen = StringLen(probe);
   //--- P-9: TextSetFont REPORTS whether the font took. On a Windows
   //    without "Cascadia Mono" it fails silently - resolve ONCE, fall
   //    back to Consolas (present on every Windows).
   if(!TextSetFont(g_font, P_FONT))
      g_font = "Consolas";              // the field-proof fallback
   g_raw = 0;
   uint pw = 0, ph = 0;
   if(TextGetSize(probe, pw, ph) && pw > 0) g_raw = (int)pw;
   //--- P-14 THE RESOLUTION LAW x P-15 THE USER'S SCALE: the raw report
   //    is NOMINAL-96 units while MT5 renders object text at the system
   //    scale (the field proof: a 200% machine rendered ~2x the report).
   //    The DPI factor follows the monitor; the user's Scale input is
   //    the override that wins when the monitor's own numbers lie.
   long dpi = TerminalInfoInteger(TERMINAL_SCREEN_DPI);
   double f = (dpi > 0 ? (double)dpi / 96.0 : 1.0);
   g_dpiF = f * g_panelScale;
   if(g_raw > 0)
      g_charw = (int)((g_raw * g_dpiF + g_rawLen - 1) / g_rawLen);
   if(g_charw < 4) g_charw = 4;
  }

void Panel_SetScale(double s)
  {
   if(s < 0.5) s = 0.5;                 // sane clamps - a typo cannot shrink/hide the panel
   if(s > 4.0) s = 4.0;
   if(s != g_panelScale) g_charwOK = false;   // a changed scale re-measures at the next paint
   g_panelScale = s;
  }

//----------------------------------------------------------------
// P-15 THE SELF-REPORT: one line, logged at init - every future
// screenshot self-proves its numbers (dpi / scale / factor / raw /
// charw / the two widths). Ends version + measure guessing forever.
//----------------------------------------------------------------
string Panel_Report()
  {
   Panel_MeasureChar();
   long dpi = TerminalInfoInteger(TERMINAL_SCREEN_DPI);
   int wMain = P_MAINW_CHARS * g_charw + 30;
   int wSec  = P_SECW_CHARS  * g_charw + 30;
   return("panel measure: dpi " + IntegerToString((int)dpi) +
          " | user scale " + DoubleToString(g_panelScale, 2) +
          " | total factor " + DoubleToString(g_dpiF, 2) +
          " | raw " + IntegerToString(g_raw) + " px / " + IntegerToString(g_rawLen) + " chars" +
          " | charw " + IntegerToString(g_charw) + " px" +
          " | main w " + IntegerToString(wMain) + " px" +
          " | secondary w " + IntegerToString(wSec) + " px");
  }

//----------------------------------------------------------------
// P-15 THE DEDUP: one helper for the segment-label cleanup that was
// copied three times (the dash branch, the plain branch, the tail).
//----------------------------------------------------------------
void Panel_DropSegs(string nm)
  {
   for(int k = 0; k < 8; k++)
     {
      string sn = nm + "S" + IntegerToString(k);
      if(ObjectFind(0, sn) >= 0) ObjectDelete(0, sn);
     }
  }

//----------------------------------------------------------------
// P-15 THE WIDTH (the user's word): the fixed budgets COVER the
// counted worst rows - nothing here reads the current rows. NO
// auto-sizing: the width is budget x advance + pad, floor 300.
//----------------------------------------------------------------
int Panel_WidthFor(string pfx)
  {
   int w = (pfx == OBJ_P ? P_MAINW_CHARS : P_SECW_CHARS) * g_charw + 30;
   if(w < 300) w = 300;
   return(w);
  }

void Panel_BuildDash(int w)
  {
   int pairs = (w - 30) / (2 * g_charw);
   if(pairs < 8) pairs = 8;
   g_dashRow = "";
   for(int d = 0; d < pairs; d++) g_dashRow += "- ";
  }

//----------------------------------------------------------------
// the row loop (P-15: split out of the old six-job Draw) - the dash
// rows, the segment rows, the plain rows, and every cleanup.
//----------------------------------------------------------------
void Panel_DrawRows(string pfx, int x0, int y0, string &rows[], color &cols[], int n)
  {
   for(int i=0; i<P_MAXROWS; i++)
     {
      string nm = pfx + "R" + IntegerToString(i);
      string dv = pfx + "DV" + IntegerToString(i);
      string dsn = pfx + "DS" + IntegerToString(i);
      if(i >= n)
        {
         if(ObjectFind(0, nm) >= 0) ObjectDelete(0, nm);
         if(ObjectFind(0, dv) >= 0) ObjectDelete(0, dv);
         ObjectDelete(0, dsn);
         Panel_DropSegs(nm);
         continue;
        }
      if(rows[i] == "---")                            // the "- - - -" divider (P-8, the user's word)
        {
         if(ObjectFind(0, nm) >= 0) ObjectDelete(0, nm);
         if(ObjectFind(0, dv) >= 0) ObjectDelete(0, dv);   // the old solid-line form is gone
         Panel_DropSegs(nm);                        // no stale segments on a dash row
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
      ObjectDelete(0, dsn);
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
      Panel_DropSegs(nm);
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
  }

//----------------------------------------------------------------
// the one painter (internal): a column of rows at (x0, y0)
// returns the panel width so the caller can place the next panel
//----------------------------------------------------------------
int Panel_Draw(string pfx, int x0, int y0, bool strip, string &rows[], color &cols[], int n)
  {
   if(n > P_MAXROWS) n = P_MAXROWS;
   Panel_MeasureChar();
   int w = Panel_WidthFor(pfx);
   int h = n * P_ROWH + 14;
   Panel_BuildDash(w);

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

   Panel_DrawRows(pfx, x0, y0, rows, cols, n);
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
