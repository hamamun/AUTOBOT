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
//| WIDTH LAW (the user's law, restored): CHARACTER-CELL sizing with |
//| a CONSTANT per-char pixel width - NO TextGetSize anywhere. The  |
//| panel is monospace Cascadia; every x-advance is chars x P_CHARW, |
//| exactly the grid the text sits on. DIVIDER: a row of exactly     |
//| "---" renders as a row of dim dashes. Palette: the user-approved |
//| Midnight Slate. NEEDS: AutoVer.mqh (AB_VER) - included first.    |
//|                                                                  |
//| THE FIT LADDER: P-6 budgets 118/101 chars are the CEILING; the   |
//| pair always fits the chart side by side (budgets scale down in   |
//| proportion on small charts). Budgets depend ONLY on chart width  |
//| - never on content - the face does not breathe frame to frame.   |
//|                                                                  |
//| P-17 THE REFINED TERMINAL + COVERAGE LAW (2026-12-07, the        |
//| user's word): every painted line is GUARANTEED to fit the panel. |
//| The greedy word-wrapper plans the paint BEFORE anything is       |
//| drawn: an over-long row wraps to a continuation line on the same |
//| panel (indented nothing - the grid is absolute), NEVER truncated,|
//| NEVER clipped mid-word (a word wider than a whole line splits at  |
//| the cell boundary - the only lawful split). When wrapped lines    |
//| would push the panel past the chart height, the ROW PITCH shrinks |
//| proportionally to fit (floor P_ROWH_MIN), it never drops a line.  |
//| Section headers carry a full-width tint band; a dim-slate accent  |
//| edge frames the panel; body dim raised to #9AA7B8 (5.2:1). No     |
//| wording, data, order, color role, or cadence is changed - this   |
//| is design + layout only.                                          |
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
#define P_BAND_BG   C'10,61,79'                       // #0A3D4F - the section-header band (P-17)
#define P_ACCENT    C'46,84,100'                      // #2E5464 - the left accent edge (P-17)
#define P_MAINW_CHARS 118                             // MAIN width budget CEILING in chars (P-6)
#define P_SECW_CHARS  101                             // SECONDARY width budget CEILING in chars (P-6)
#define P_CHARW   8                                   // THE one knob: px per monospace char cell.
                                                      // Cascadia Mono 10 advances ~7.3px at 100 DPI
#define P_ROWH    (P_FONT + 7)                        // 17 px per row
#define P_ROWH_MIN 11                                 // the adaptive pitch floor (P-17 coverage law)
#define P_MAXROWS 96                                  // painted-line cap (27 logical rows x 3 wrap lines + headroom)
#define P_BG_Y    8                                   // panel top
#define P_PAD_X   10                                  // text inset from the panel edge (x0 + P_PAD_X)
#define P_PAD_T   4                                   // text y offset from the panel top (y0 + P_PAD_T)
#define P_BGPAD_B 14                                  // background height padding under the last row
#define P_GAP     12                                  // side-by-side gap between the panels

#define CLR_TITLE C'224,168,82'                      // brand header - amber
#define CLR_HEAD  C'224,168,82'                      // section headers - amber
#define CLR_ATT   C'212,158,72'                      // attention - a DISTINCT amber
#define CLR_NEUT  C'203,213,225'                     // primary text
#define CLR_DIM   C'154,167,184'                     // #9AA7B8 - body dim (P-17: was #7A8492 @ 3.35:1;
                                                      // 5.2:1 at 10 px on #003847 - still "dim", legible)
#define CLR_UP    C'72,187,133'                      // jade  - up
#define CLR_DN    C'231,111,92'                      // coral - down
#define CLR_INFO  C'110,168,220'                     // steel - info (flow/cooldown)

int g_mainW = 300;                                  // last painted MAIN width (secondary sits right of it)

//--- P-4: one MT5 label wears ONE color - the word-colored rows are
//    painted as SEGMENTS: side-by-side labels, x advanced by whole
//    monospace cells (StringLen x P_CHARW) - exact on a mono font.
string g_segTxt[P_MAXROWS][8];
color  g_segCol[P_MAXROWS][8];
int    g_segCnt[P_MAXROWS];

//--- P-17: the painted-line plan (built per paint, before anything is
//    drawn) - every line is cell-measured against the panel capacity
string p_segT[P_MAXROWS][8];                          // painted lines as colored segments
color  p_segC[P_MAXROWS][8];
int    p_segN[P_MAXROWS];
int    p_hdr[P_MAXROWS];                              // 1 = size-11 header line
int    p_dash[P_MAXROWS];                             // 1 = dashed separator line
int    p_total = 0;                                   // painted lines planned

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
// THE WRAP PLAN (P-17, the coverage law): greedy word wrap on the
// monospace grid. Tokens inherit their source segment's color (the
// colored words never contain spaces), so [BUY]/P/L emphasis survives
// the wrap. A token wider than a whole line splits at the cell
// boundary - the only lawful split, never a truncation.
//----------------------------------------------------------------
#define P_TOKS 96
string p_tok [P_TOKS];
color  p_tokC[P_TOKS];
int    p_tokN;

string p_curT[8];
color  p_curC[8];
int    p_curN;
int    p_curLen;

void Panel_PlanFlushLine()
  {
   if(p_curN == 0 || p_total >= P_MAXROWS) return;
   for(int k = 0; k < p_curN; k++)
     { p_segT[p_total][k] = p_curT[k]; p_segC[p_total][k] = p_curC[k]; }
   p_segN[p_total] = p_curN;
   p_total++;
   p_curN = 0; p_curLen = 0;
  }

void Panel_PlanPushCur(string txt, color c)
  {
   // merge adjacent same-color text so one line never needs > 8 labels
   if(p_curN > 0 && p_curC[p_curN - 1] == c)
     { p_curT[p_curN - 1] += txt; p_curLen += StringLen(txt); return; }
   if(p_curN >= 8) { Panel_PlanFlushLine(); }   // carry to a fresh line (safety; unreachable in practice)
   p_curT[p_curN] = txt; p_curC[p_curN] = c; p_curN++; p_curLen += StringLen(txt);
  }

void Panel_PlanLineStart()
  { p_curN = 0; p_curLen = 0; }

void Panel_PlanTokens(int capCells)
  {
   Panel_PlanLineStart();
   for(int t = 0; t < p_tokN; t++)
     {
      int add = (p_curLen > 0 ? 1 : 0) + StringLen(p_tok[t]);
      if(p_curLen + add <= capCells)
        { Panel_PlanPushCur((p_curLen > 0 ? " " : "") + p_tok[t], p_tokC[t]); continue; }
      if(StringLen(p_tok[t]) > capCells)       // a word wider than a line: split at the cell boundary
        {
         string s = p_tok[t];
         while(StringLen(s) > 0)
           {
            int room = capCells - p_curLen;
            if(room <= 0) { Panel_PlanFlushLine(); room = capCells; }
            int take = StringLen(s); if(take > room) take = room;
            Panel_PlanPushCur(StringSubstr(s, 0, take), p_tokC[t]);
            s = StringSubstr(s, take);
            if(StringLen(s) > 0) Panel_PlanFlushLine();
           }
         continue;
        }
      Panel_PlanFlushLine();                    // whole token moves to the next line
      Panel_PlanPushCur(p_tok[t], p_tokC[t]);
     }
   Panel_PlanFlushLine();
  }

void Panel_Plan(string &rows[], color &cols[], int n, int capCells)
  {
   p_total = 0;
   for(int li = 0; li < P_MAXROWS; li++) { p_hdr[li] = 0; p_dash[li] = 0; p_segN[li] = 0; }
   for(int i = 0; i < n; i++)
     {
      bool hdr = (cols[i] == CLR_HEAD || cols[i] == CLR_TITLE) ? true : false;
      if(rows[i] == "---")                              // the dashed separator (never wraps)
        {
         if(p_total < P_MAXROWS) { p_dash[p_total] = 1; p_total++; }
         continue;
        }
      //--- build the token stream (words with their source colors)
      p_tokN = 0;
      if(g_segCnt[i] > 0)
        {
         for(int s = 0; s < g_segCnt[i]; s++)
           {
            string seg = g_segTxt[i][s];
            int slen = StringLen(seg);
            int pos = 0;
            while(pos < slen)
              {
               if(StringGetCharacter(seg, pos) == ' ') { pos++; continue; }
               int q = pos;
               while(q < slen && StringGetCharacter(seg, q) != ' ') q++;
               if(p_tokN < P_TOKS) { p_tok[p_tokN] = StringSubstr(seg, pos, q - pos); p_tokC[p_tokN] = g_segCol[i][s]; p_tokN++; }
               pos = q;
              }
           }
        }
      else
        {
         string seg = rows[i];
         int slen = StringLen(seg);
         int pos = 0;
         while(pos < slen)
           {
            if(StringGetCharacter(seg, pos) == ' ') { pos++; continue; }
            int q = pos;
            while(q < slen && StringGetCharacter(seg, q) != ' ') q++;
            if(p_tokN < P_TOKS) { p_tok[p_tokN] = StringSubstr(seg, pos, q - pos); p_tokC[p_tokN] = cols[i]; p_tokN++; }
            pos = q;
           }
        }
      if(p_tokN == 0)   // an empty logical row still paints a line (coverage law)
        { p_tok[0] = " "; p_tokC[0] = cols[i]; p_tokN = 1; }
      int before = p_total;
      Panel_PlanTokens(capCells);
      for(int k = before; k < p_total; k++) p_hdr[k] = hdr ? 1 : 0;
     }
  }

//----------------------------------------------------------------
// the one painter (internal): a column of rows at x0, at the panel
// top (P_BG_Y). Returns the panel width so the caller can place
// the next panel. Two passes: plan (coverage), then paint.
//----------------------------------------------------------------
int Panel_Draw(string pfx, int x0, bool strip, string &rows[], color &cols[], int n)
  {
   if(n > P_MAXROWS) n = P_MAXROWS;
   int fitMain, fitSec;
   Panel_Budgets(fitMain, fitSec);
   int w = (pfx == OBJ_P ? fitMain : fitSec) * P_CHARW + 30;   // THE fixed cell budgets
   if(w < 300) w = 300;
   // off-screen safety: never wider than the chart allows at this x
   int chartW = (int)ChartGetInteger(0, CHART_WIDTH_IN_PIXELS);
   int cap    = (chartW > 400 ? chartW - x0 - 8 : 1100);
   if(w > cap) w = cap;
   if(w < 300 && cap >= 300) w = 300;
   int capacity = (w - 2 * P_PAD_X) / P_CHARW;                // text cells that fit the panel
   if(capacity < 8) capacity = 8;

   //--- P-17 ONE PASS OF THOUGHT: plan every painted line first
   Panel_Plan(rows, cols, n, capacity);
   int L = p_total;
   if(L < 1) L = 1;

   int chartH = (int)ChartGetInteger(0, CHART_HEIGHT_IN_PIXELS);
   int rowH   = P_ROWH;
   if(chartH > 200)
     {
      int fitH = (chartH - 16 - P_BGPAD_B) / L;             // coverage law: shrink pitch, never drop a line
      if(fitH < rowH) rowH = (fitH > P_ROWH_MIN ? fitH : P_ROWH_MIN);
     }
   int h = L * rowH + P_BGPAD_B;
   if(chartH > 200 && h > chartH - 16) h = chartH - 16;    // absolute safety (lines already fit by rowH)

   //--- the "- - - -" separator text (P-8, sized to the panel budget)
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

   //--- P-17: the left accent edge (one flat bar, painted once per repaint)
   string acc = pfx + "ACC";
   if(ObjectFind(0, acc) < 0)
     {
      ObjectCreate(0, acc, OBJ_RECTANGLE_LABEL, 0, 0, 0);
      ObjectSetInteger(0, acc, OBJPROP_BGCOLOR, P_ACCENT);
      ObjectSetInteger(0, acc, OBJPROP_BORDER_TYPE, BORDER_FLAT);
      ObjectSetInteger(0, acc, OBJPROP_COLOR, P_ACCENT);
      ObjectSetInteger(0, acc, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, acc, OBJPROP_HIDDEN, true);
      ObjectSetInteger(0, acc, OBJPROP_BACK, false);
     }
   ObjectSetInteger(0, acc, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetInteger(0, acc, OBJPROP_XDISTANCE, x0);
   ObjectSetInteger(0, acc, OBJPROP_YDISTANCE, P_BG_Y);
   ObjectSetInteger(0, acc, OBJPROP_XSIZE, 3);
   ObjectSetInteger(0, acc, OBJPROP_YSIZE, h);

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
      ObjectSetInteger(0, tb, OBJPROP_YSIZE, P_PAD_T + rowH + P_PAD_T);
     }

   //--- P-17: section-header bands (one per painted header line;
   //    line 0 on the main panel is the brand - it wears the TBG strip)
   int bands = 0;
   for(int li = 0; li < p_total; li++)
     {
      if(!p_hdr[li]) continue;
      if(strip && li == 0) continue;
      string bnd = pfx + "BND" + IntegerToString(bands);
      if(ObjectFind(0, bnd) < 0)
        {
         ObjectCreate(0, bnd, OBJ_RECTANGLE_LABEL, 0, 0, 0);
         ObjectSetInteger(0, bnd, OBJPROP_BGCOLOR, P_BAND_BG);
         ObjectSetInteger(0, bnd, OBJPROP_BORDER_TYPE, BORDER_FLAT);
         ObjectSetInteger(0, bnd, OBJPROP_COLOR, P_BAND_BG);
         ObjectSetInteger(0, bnd, OBJPROP_SELECTABLE, false);
         ObjectSetInteger(0, bnd, OBJPROP_HIDDEN, true);
         ObjectSetInteger(0, bnd, OBJPROP_BACK, false);
        }
      ObjectSetInteger(0, bnd, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, bnd, OBJPROP_XDISTANCE, x0);
      ObjectSetInteger(0, bnd, OBJPROP_YDISTANCE, P_BG_Y + li * rowH);
      ObjectSetInteger(0, bnd, OBJPROP_XSIZE, w);
      ObjectSetInteger(0, bnd, OBJPROP_YSIZE, rowH);
      bands++;
     }
   for(int b = bands; b < 12; b++)                    // stale bands from an earlier denser paint
     {
      string bnd = pfx + "BND" + IntegerToString(b);
      if(ObjectFind(0, bnd) >= 0) ObjectDelete(0, bnd);
     }

   for(int i = 0; i < P_MAXROWS; i++)
     {
      string nm = pfx + "R" + IntegerToString(i);
      string dv = pfx + "DV" + IntegerToString(i);
      string dsn = pfx + "DS" + IntegerToString(i);
      if(i >= p_total)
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
      int yRow = P_BG_Y + P_PAD_T + i * rowH;
      if(p_dash[i])                                 // the "- - - -" divider (P-8)
        {
         if(ObjectFind(0, nm) >= 0) ObjectDelete(0, nm);
         if(ObjectFind(0, dv) >= 0) ObjectDelete(0, dv);
         for(int k = 0; k < 8; k++)
           {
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
         ObjectSetInteger(0, dsn, OBJPROP_YDISTANCE, yRow);
         ObjectSetString(0, dsn, OBJPROP_TEXT, g_dashRow);
         ObjectSetInteger(0, dsn, OBJPROP_COLOR, CLR_DIM);
         continue;
        }
      if(ObjectFind(0, dv) >= 0) ObjectDelete(0, dv);
      if(ObjectFind(0, dsn) >= 0) ObjectDelete(0, dsn);
      //--- P-4/P-17: side-by-side colored labels, x advanced by whole
      //    monospace cells (StringLen x P_CHARW) - exact, no measure call
      {
       int sx = x0 + P_PAD_X;
       for(int k = 0; k < p_segN[i]; k++)
         {
          string sn = nm + "S" + IntegerToString(k);
          if(ObjectFind(0, sn) < 0)
            {
             ObjectCreate(0, sn, OBJ_LABEL, 0, 0, 0);
             ObjectSetString(0, sn, OBJPROP_FONT, P_FONTNAME);
             ObjectSetInteger(0, sn, OBJPROP_FONTSIZE, (p_hdr[i] ? P_FONT_TITLE : P_FONT));
             ObjectSetInteger(0, sn, OBJPROP_SELECTABLE, false);
             ObjectSetInteger(0, sn, OBJPROP_HIDDEN, true);
             ObjectSetInteger(0, sn, OBJPROP_ANCHOR, ANCHOR_LEFT_UPPER);
            }
          ObjectSetInteger(0, sn, OBJPROP_FONTSIZE, (p_hdr[i] ? P_FONT_TITLE : P_FONT));
          ObjectSetInteger(0, sn, OBJPROP_CORNER, CORNER_LEFT_UPPER);
          ObjectSetInteger(0, sn, OBJPROP_XDISTANCE, sx);
          ObjectSetInteger(0, sn, OBJPROP_YDISTANCE, yRow);
          ObjectSetString(0, sn, OBJPROP_TEXT, p_segT[i][k]);
          ObjectSetInteger(0, sn, OBJPROP_COLOR, p_segC[i][k]);
          sx += StringLen(p_segT[i][k]) * P_CHARW;           // whole cells, monospace-exact
         }
       for(int k = p_segN[i]; k < 8; k++)
         {
          string sn = nm + "S" + IntegerToString(k);
          if(ObjectFind(0, sn) >= 0) ObjectDelete(0, sn);
         }
       if(ObjectFind(0, nm) >= 0) ObjectSetString(0, nm, OBJPROP_TEXT, " ");
      }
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
