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
//| WIDTH LAW (the user's law, restored - see the 2026-12-07 fix):   |
//| CHARACTER-CELL sizing with a CONSTANT per-char pixel width -     |
//| NO TextGetSize anywhere (v4.03 measured every width as HALF the  |
//| real one on the user's machine: panels painted half-width so     |
//| rows spilled past the background, and the word-colored segments  |
//| marched x by half a cell so they overlapped - the "text out of   |
//| panel" and "garbled" reports). The panel is monospace Cascadia:  |
//| every x-advance is chars x P_CHARW, exactly the grid the text    |
//| sits on. DIVIDER: a row of exactly "---" renders as a 1px-line   |
//| row of dim dashes. Palette: the user-approved Midnight Slate.    |
//| NEEDS: AutoVer.mqh (AB_VER) - included by the orchestrator first.|
//|                                                                  |
//| THE FIT LADDER (panel size only): P-6 budgets 118/101 chars are  |
//| the CEILING, not a floor. When the chart cannot host both panels |
//| side by side at the ceiling (budgets + pads + gap > chart width) |
//| both budgets scale down in proportion, so the panels ALWAYS fit  |
//| the chart side by side and never paint off-screen. Budgets       |
//| depend ONLY on the chart width - never on content - so the face  |
//| does not breathe frame to frame (the P-6 law holds).             |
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
#define P_MAINW_CHARS 118                             // MAIN width budget CEILING in chars (P-6)
#define P_SECW_CHARS  101                             // SECONDARY width budget CEILING in chars (P-6)
#define P_CHARW   8                                   // THE one knob: px per monospace char cell.
                                                      // Cascadia Mono 10 advances ~7.3px at 100 DPI
#define P_ROWH    (P_FONT + 7)                        // 17 px per row
#define P_MAXROWS 27                                  // 26+1 (the approved builder note): the P-5 status
                                                      // row + the session-note row must both fit
#define P_BG_Y    8                                   // panel top
#define P_PAD_X   10                                  // text inset from the panel edge (x0 + P_PAD_X)
#define P_PAD_T   4                                   // text y offset from the panel top (y0 + P_PAD_T)
#define P_BGPAD_B 14                                  // background height padding under the last row
#define P_GAP     12                                  // side-by-side gap between the panels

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

//--- P-6 (restored): the widths are CONSTANTS - the panel does not
//    breathe with content. The per-char cell is P_CHARW, always; the
//    only thing the budgets react to is the CHART width (THE FIT
//    LADDER above), which is constant for a session.
//--- P-4: one MT5 label wears ONE color - the word-colored rows are
//    painted as SEGMENTS: side-by-side labels, x advanced by whole
//    monospace cells (StringLen x P_CHARW) - exact on a mono font.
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
// THE FIT LADDER (panel size only): the P-6 budgets are the ceiling;
// when both panels at the ceiling do not fit the chart, both scale
// down in proportion so the pair always fits side by side. Pure
// function of the chart width - never of content - so no breathing.
//----------------------------------------------------------------
void Panel_Budgets(int &mainB, int &secB)
  {
   int chartW = (int)ChartGetInteger(0, CHART_WIDTH_IN_PIXELS);
   int avail  = (chartW > 400 ? chartW : 2200) - 16;   // unreadable yet: assume a wide screen
   int fit    = (avail - 2 * (P_PAD_X + 20) - P_GAP) / P_CHARW;   // cells both panels can host
   if(fit >= P_MAINW_CHARS + P_SECW_CHARS)             // wide chart: the P-6 ceilings stand
     { mainB = P_MAINW_CHARS; secB = P_SECW_CHARS; return; }
   if(fit < 1) fit = 1;
   mainB = fit * P_MAINW_CHARS / (P_MAINW_CHARS + P_SECW_CHARS);
   secB  = fit - mainB;
   if(mainB < 48) { mainB = 48; secB = fit - mainB; }
   if(secB  < 32)   secB  = 32;                        // tiny-chart floor (honest cap below)
  }

//----------------------------------------------------------------
// the one painter (internal): a column of rows at x0, at the panel
// top (P_BG_Y). Returns the panel width so the caller can place
// the next panel
//----------------------------------------------------------------
int Panel_Draw(string pfx, int x0, bool strip, string &rows[], color &cols[], int n)
  {
   if(n > P_MAXROWS) n = P_MAXROWS;
   int fitMain, fitSec;
   Panel_Budgets(fitMain, fitSec);
   int w = (pfx == OBJ_P ? fitMain : fitSec) * P_CHARW + 30;   // THE fixed cell budgets
   if(w < 300) w = 300;
   // off-screen safety: never wider than the chart allows at this x (a
   // tiny chart gets the 300px floor rather than a panel off the screen)
   int chartW = (int)ChartGetInteger(0, CHART_WIDTH_IN_PIXELS);
   int cap    = (chartW > 400 ? chartW - x0 - 8 : 1100);
   if(w > cap) w = cap;
   if(w < 300 && cap >= 300) w = 300;
   int h      = n * P_ROWH + P_BGPAD_B;
   int chartH = (int)ChartGetInteger(0, CHART_HEIGHT_IN_PIXELS);
   if(chartH > 200 && h > chartH - 16) h = chartH - 16;    // never taller than the chart
   //--- the "- - - -" separator text (P-8, the user's word: dashes instead
   //    of the solid line), sized to this panel's character budget
   int pairs = (w - 2 * P_PAD_X) / (2 * P_CHARW);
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
   ObjectSetInteger(0, bg, OBJPROP_YDISTANCE, P_BG_Y);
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
      ObjectSetInteger(0, tb, OBJPROP_YDISTANCE, P_BG_Y);
      ObjectSetInteger(0, tb, OBJPROP_XSIZE, w);
      ObjectSetInteger(0, tb, OBJPROP_YSIZE, P_PAD_T + P_ROWH + P_PAD_T);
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
            ObjectSetString(0, dsn, OBJPROP_FONT, P_FONTNAME);
            ObjectSetInteger(0, dsn, OBJPROP_FONTSIZE, P_FONT);
            ObjectSetInteger(0, dsn, OBJPROP_SELECTABLE, false);
            ObjectSetInteger(0, dsn, OBJPROP_HIDDEN, true);
            ObjectSetInteger(0, dsn, OBJPROP_ANCHOR, ANCHOR_LEFT_UPPER);
           }
         ObjectSetInteger(0, dsn, OBJPROP_CORNER, CORNER_LEFT_UPPER);
         ObjectSetInteger(0, dsn, OBJPROP_XDISTANCE, x0 + P_PAD_X);
         ObjectSetInteger(0, dsn, OBJPROP_YDISTANCE, P_BG_Y + P_PAD_T + i * P_ROWH);
         ObjectSetString(0, dsn, OBJPROP_TEXT, g_dashRow);
         ObjectSetInteger(0, dsn, OBJPROP_COLOR, CLR_DIM);
         continue;
        }
      if(ObjectFind(0, dv) >= 0) ObjectDelete(0, dv);
      if(ObjectFind(0, dsn) >= 0) ObjectDelete(0, dsn);
      //--- P-4: a segmented row paints as side-by-side colored labels.
      //    x advances by WHOLE monospace cells (chars x P_CHARW) - exact,
      //    no TextGetSize, no overlap, no gap
      if(g_segCnt[i] > 0)
        {
         int sx = x0 + P_PAD_X;
         for(int k = 0; k < g_segCnt[i]; k++)
           {
            string sn = nm + "S" + IntegerToString(k);
            if(ObjectFind(0, sn) < 0)
              {
               ObjectCreate(0, sn, OBJ_LABEL, 0, 0, 0);
               ObjectSetString(0, sn, OBJPROP_FONT, P_FONTNAME);
               ObjectSetInteger(0, sn, OBJPROP_FONTSIZE, P_FONT);
               ObjectSetInteger(0, sn, OBJPROP_SELECTABLE, false);
               ObjectSetInteger(0, sn, OBJPROP_HIDDEN, true);
               ObjectSetInteger(0, sn, OBJPROP_ANCHOR, ANCHOR_LEFT_UPPER);
              }
            ObjectSetInteger(0, sn, OBJPROP_CORNER, CORNER_LEFT_UPPER);
            ObjectSetInteger(0, sn, OBJPROP_XDISTANCE, sx);
            ObjectSetInteger(0, sn, OBJPROP_YDISTANCE, P_BG_Y + P_PAD_T + i * P_ROWH);
            ObjectSetString(0, sn, OBJPROP_TEXT, g_segTxt[i][k]);
            ObjectSetInteger(0, sn, OBJPROP_COLOR, g_segCol[i][k]);
            sx += StringLen(g_segTxt[i][k]) * P_CHARW;    // whole cells, monospace-exact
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
         ObjectSetString(0, nm, OBJPROP_FONT, P_FONTNAME);
         ObjectSetInteger(0, nm, OBJPROP_FONTSIZE,
                          (cols[i] == CLR_HEAD || cols[i] == CLR_TITLE
                           ? P_FONT_TITLE : P_FONT));   // size 11: brand + section headers (P-1)
         ObjectSetInteger(0, nm, OBJPROP_SELECTABLE, false);
         ObjectSetInteger(0, nm, OBJPROP_HIDDEN, true);
         ObjectSetInteger(0, nm, OBJPROP_ANCHOR, ANCHOR_LEFT_UPPER);
        }
      ObjectSetInteger(0, nm, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, nm, OBJPROP_XDISTANCE, x0 + P_PAD_X);
      ObjectSetInteger(0, nm, OBJPROP_YDISTANCE, P_BG_Y + P_PAD_T + i * P_ROWH);
      ObjectSetString(0, nm, OBJPROP_TEXT, rows[i]);
      ObjectSetInteger(0, nm, OBJPROP_COLOR, cols[i]);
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
   Panel_Draw(OBJ_S, 8 + g_mainW + P_GAP, false, rows, cols, n);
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
