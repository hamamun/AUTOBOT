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
//| exactly the grid the text sits on. Palette: the user-approved    |
//| Midnight Slate family, deep teal kept. NEEDS: AutoVer.mqh (AB_VER)|
//| - included first.                                                |
//|                                                                  |
//| THE FIT LADDER: P-6 budgets 118/101 chars are the CEILING; the   |
//| pair always fits the chart side by side (budgets scale down in   |
//| proportion on small charts). Budgets depend ONLY on chart width  |
//| - never on content - the face does not breathe frame to frame.   |
//|                                                                  |
//| P-17 THE REFINED TERMINAL + COVERAGE LAW (2026-12-07): every      |
//| painted line is GUARANTEED to fit the panel. The greedy word-    |
//| wrapper plans the paint BEFORE anything is drawn: an over-long   |
//| row wraps to a continuation line on the same panel, NEVER         |
//| truncated, NEVER clipped mid-word (a word wider than a whole line |
//| splits at the cell boundary). When wrapped lines push the panel   |
//| past the chart height, the ROW PITCH shrinks (floor P_ROWH_MIN),  |
//| it never drops a line. No wording, data, order, color role, or    |
//| cadence is changed - design + layout only.                        |
//|                                                                  |
//| P-18 THE REFINED GRID (2026-12-07, the user's approved mock):    |
//| design + layout only, same items, same order, same words:        |
//|   * brand block: the composer's "AUTOBOT v5.13" splits at the     |
//|     last space - "A U T O B O T" letterspaced amber left, the     |
//|     version FAINT right-floated; an amber 3px tick rides a 1px    |
//|     hairline under the strip (both panels keep the kept strip).  |
//|   * section headers: dim 2-char index + the composer's spaced     |
//|     caps in amber + a 1px hairline running to the panel's right   |
//|     edge. NO tint band (P-17 band retired by the user's word).   |
//|   * the TF tag (M5/M15/M30) paints FAINT on a fixed 34px gutter;  |
//|     row content starts at a fixed x. Continuation lines start at  |
//|     the left inset (absolute grid).                              |
//|   * TWO-TONE DIM: absence/idle rows ("-", "none yet", "refused:",  |
//|     "gates: -") paint #5A6673; the body keeps #9AA7B8.            |
//|   * the AUTOTRADING switch row renders as THREE ghost chips       |
//|     (1px bordered boxes) IF it parses on " | " into exactly 3      |
//|     parts and fits the width - otherwise the plain row paints    |
//|     (fallback law). Words, order and count are the composer's.   |
//|   * "---" separator rows paint as AIR (the dashes retire); the     |
//|     uniform pitch is kept; section structure comes from the       |
//|     hairlined headers.                                           |
//|   * PLAN votes rows keep the LEFT FLOW (user ruling Q6).          |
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
#define P_ACCENT    C'46,84,100'                      // #2E5464 - the left accent edge (P-17, kept)
#define P_CHIP_BD   C'30,74,88'                       // #1E4A58 - the ghost-chip border (P-18)
#define P_HAIR      C'28,74,92'                       // #1C4A5C - the 1px hairline (P-18)
#define P_MAINW_CHARS 118                             // MAIN width budget CEILING in chars (P-6)
#define P_SECW_CHARS  101                             // SECONDARY width budget CEILING in chars (P-6)
#define P_CHARW   8                                   // THE one knob: px per monospace char cell.
                                                      // Cascadia Mono 10 advances ~7.3px at 100 DPI
#define P_ROWH    (P_FONT + 7)                        // 17 px per row
#define P_ROWH_MIN 11                                 // the adaptive pitch floor (P-17 coverage law)
#define P_MAXROWS 96                                  // painted-line cap (27 logical rows x 3 wrap lines + headroom)
#define P_BG_Y    8                                   // panel top
#define P_TXT_X   18                                  // text inset from the panel edge (P-18)
#define P_GUT     34                                  // the TF gutter: tag at +18, content at +52 (P-18)
#define P_TAGFIT  5                                   // extra cells a tag row must have to wrap safely (>34px)
#define P_PAD_T   4                                   // text y offset from the panel top (y0 + P_PAD_T)
#define P_BGPAD_B 14                                  // background height padding under the last row
#define P_TICK_GAP 14                                 // space under the brand strip: amber tick + hairline (P-18)
#define P_GAP     12                                  // side-by-side gap between the panels

#define CLR_TITLE C'224,168,82'                      // brand header - amber
#define CLR_HEAD  C'224,168,82'                      // section headers - amber
#define CLR_ATT   C'212,158,72'                      // attention - a DISTINCT amber
#define CLR_NEUT  C'203,213,225'                     // primary text
#define CLR_DIM   C'154,167,184'                     // #9AA7B8 - body dim (P-17: was #7A8492 @ 3.35:1;
                                                      // 5.2:1 at 10 px on #003847 - still "dim", legible)
#define CLR_FAINT C'90,102,115'                      // #5A6673 - the absence/idle second dim tone (P-18)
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

//--- P-17/P-18: the painted-line plan (built per paint, before anything
//    is drawn) - every line is cell-measured against the panel capacity
string p_segT[P_MAXROWS][8];                          // painted lines as colored segments
color  p_segC[P_MAXROWS][8];
int    p_segN[P_MAXROWS];
int    p_hdr[P_MAXROWS];                              // 1 = size-11 header line
int    p_brand[P_MAXROWS];                            // 1 = the CLR_TITLE brand line (main strip)
int    p_dash[P_MAXROWS];                             // 1 = "---" air line (P-18: paints NOTHING)
int    p_gut[P_MAXROWS];                              // 1 = first line of a TF-tag row
string p_tagT[P_MAXROWS];                             // the TF tag text for gutted lines
int    p_chips[P_MAXROWS];                            // 1 = the AUTOTRADING ghost-chips line
int    p_total = 0;                                   // painted lines planned
string p_chipTx[3];                                   // the 3 chip texts (P_chips line only)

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
// small string helpers (P-18) - plain MQL5, no regex
//----------------------------------------------------------------
string Panel_Concat8(int row)                        // the plain text of a logical row
  {
   string out = "";
   if(g_segCnt[row] > 0)
      for(int s = 0; s < g_segCnt[row]; s++) out += g_segTxt[row][s];
   else
      return("");
   return(out);
  }

string Panel_Trim(string s)                          // leading/trailing spaces off
  {
   StringTrimLeft(s);                                // in-place (MQL5 returns int, the count)
   StringTrimRight(s);                               // in-place
   return(s);
  }

// split "M5 rest" / "M15 rest" / "M30 rest" (tag + rest). The tag is the
// FIRST word only. Returns false when the row does not start with a tag.
bool Panel_SplitTag(string plain, string &tag, string &rest)
  {
   string head = Panel_Trim(plain);
   string tgs[3] = {"M5", "M15", "M30"};
   for(int i = 0; i < 3; i++)
     {
      string t = tgs[i];
      if(StringLen(head) < StringLen(t)) continue;
      if(StringSubstr(head, 0, StringLen(t)) != t) continue;
      int nx = StringLen(t);
      if(nx == StringLen(head)) { tag = t; rest = ""; return(true); }
      int ch = StringGetCharacter(head, nx);
      if(ch == ' ') { tag = t; rest = StringSubstr(head, nx); return(true); }
     }
   tag = ""; rest = plain;
   return(false);
  }

// the absence/idle content law (P-18): the dimmed second tone applies
// when the row body (tag removed) is empty-ish or an idle declaration
bool Panel_FaintRest(string rest)
  {
   string t = Panel_Trim(rest);
   if(t == "-") return(true);
   if(StringFind(t, "none yet") >= 0) return(true);
   if(StringFind(t, "refused:") >= 0) return(true);
   if(StringFind(t, "gates: -") >= 0) return(true);
   return(false);
  }

void Panel_Spaced(string s, string &out)             // "ABC" -> "A B C"
  {
   out = "";
   int L = StringLen(s);
   for(int i = 0; i < L; i++)
     {
      out += StringSubstr(s, i, 1);
      if(i < L - 1) out += " ";
     }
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
   int fit    = (avail - 2 * (P_TXT_X + 20) - P_GAP) / P_CHARW;   // cells both panels can host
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
   p_chipTx[0] = ""; p_chipTx[1] = ""; p_chipTx[2] = "";
   for(int li = 0; li < P_MAXROWS; li++)
     { p_hdr[li] = 0; p_brand[li] = 0; p_dash[li] = 0; p_gut[li] = 0; p_tagT[li] = ""; p_chips[li] = 0; p_segN[li] = 0; }
   for(int i = 0; i < n; i++)
     {
      bool hdr = (cols[i] == CLR_HEAD || cols[i] == CLR_TITLE) ? true : false;
      bool brand = (cols[i] == CLR_TITLE) ? true : false;
      string plain = (g_segCnt[i] > 0) ? Panel_Concat8(i) : rows[i];
      if(rows[i] == "---")                              // the "---" separator: AIR (P-18) - paints nothing
        {
         if(p_total < P_MAXROWS) { p_dash[p_total] = 1; p_total++; }
         continue;
        }
      //--- P-18 two-tone dim: idle rows go FAINT (tag removed before matching)
      string tag, rest;
      bool hasTag = Panel_SplitTag(plain, tag, rest);
      bool faint = Panel_FaintRest(hasTag ? rest : plain);
      //--- P-18 the AUTOTRADING ghost-chips row (fallback to the plain row)
      if(!hdr && StringFind(plain, "Place SL:") >= 0 && StringFind(plain, " | Auto Trading:") >= 0
         && StringFind(plain, " | Health Trail:") >= 0)
        {
         string parts[3]; int pc = 0;
         string s = plain; int cut = 0;
         while(pc < 2 && (cut = StringFind(s, " | ")) >= 0)
           { parts[pc] = Panel_Trim(StringSubstr(s, 0, cut)); pc++; s = StringSubstr(s, cut + 3); }
         if(pc == 2) parts[2] = Panel_Trim(s);      // the tail is the third chip
         bool chipsOk = (pc == 2);
         bool fits = true;
         int totPx = 0;
         for(int k = 0; k < 3; k++) totPx += StringLen(parts[k]) * P_CHARW + 16 + (k > 0 ? 9 : 0);
         if(totPx > capCells * P_CHARW) fits = false;
         if(fits && chipsOk && p_total < P_MAXROWS)
           {
            p_chips[p_total] = 1;
            p_chipTx[0] = parts[0]; p_chipTx[1] = parts[1]; p_chipTx[2] = parts[2];
            p_segN[p_total] = 0;
            p_total++;
            continue;
           }
         // else: fall through to the plain wrapped paint (fallback law)
        }
      //--- build the token stream (words with their source colors)
      p_tokN = 0;
      if(g_segCnt[i] > 0)
        {
         for(int s = 0; s < g_segCnt[i]; s++)
           {
            string seg = g_segTxt[i][s];
            color segc = faint ? CLR_FAINT : g_segCol[i][s];
            int slen = StringLen(seg);
            int pos = 0;
            while(pos < slen)
              {
               if(StringGetCharacter(seg, pos) == ' ') { pos++; continue; }
               int q = pos;
               while(q < slen && StringGetCharacter(seg, q) != ' ') q++;
               if(p_tokN < P_TOKS) { p_tok[p_tokN] = StringSubstr(seg, pos, q - pos); p_tokC[p_tokN] = segc; p_tokN++; }
               pos = q;
              }
           }
        }
      else
        {
         string seg = rows[i];
         color segc = faint ? CLR_FAINT : cols[i];
         int slen = StringLen(seg);
         int pos = 0;
         while(pos < slen)
           {
            if(StringGetCharacter(seg, pos) == ' ') { pos++; continue; }
            int q = pos;
            while(q < slen && StringGetCharacter(seg, q) != ' ') q++;
            if(p_tokN < P_TOKS) { p_tok[p_tokN] = StringSubstr(seg, pos, q - pos); p_tokC[p_tokN] = segc; p_tokN++; }
            pos = q;
           }
        }
      //--- P-18: pull the leading TF tag out of the stream (it paints on the gutter)
      string tagTok = "";
      if(p_tokN > 0 && (p_tok[0] == "M5" || p_tok[0] == "M15" || p_tok[0] == "M30"))
        {
         tagTok = p_tok[0];
         for(int k = 0; k < p_tokN - 1; k++) { p_tok[k] = p_tok[k + 1]; p_tokC[k] = p_tokC[k + 1]; }
         p_tokN--;
        }
      if(p_tokN == 0)   // an empty logical row still paints a line (coverage law)
        { p_tok[0] = " "; p_tokC[0] = faint ? CLR_FAINT : cols[i]; p_tokN = 1; }
      int capRow = capCells - (tagTok != "" ? P_TAGFIT : 0);   // the gutter costs cells
      if(capRow < 1) capRow = 1;                               // the wrap loop needs at least one cell
      int before = p_total;
      Panel_PlanTokens(capRow);
      for(int k = before; k < p_total; k++) { p_hdr[k] = hdr ? 1 : 0; if(brand) p_brand[k] = 1; }
      if(tagTok != "" && before < P_MAXROWS) { p_gut[before] = 1; p_tagT[before] = tagTok; }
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
   int capacity = (w - 2 * P_TXT_X) / P_CHARW;               // text cells that fit the panel
   if(capacity < 8) capacity = 8;

   //--- P-17 ONE PASS OF THOUGHT: plan every painted line first
   Panel_Plan(rows, cols, n, capacity);
   int L = p_total;
   if(L < 1) L = 1;

   int chartH = (int)ChartGetInteger(0, CHART_HEIGHT_IN_PIXELS);
   int rowH   = P_ROWH;
   if(chartH > 200)
     {
      int fitH = (chartH - 16 - P_BGPAD_B - (strip ? P_TICK_GAP : 0)) / L;   // coverage law: shrink pitch, never drop a line
      if(fitH < rowH) rowH = (fitH > P_ROWH_MIN ? fitH : P_ROWH_MIN);
     }
   int h = L * rowH + P_BGPAD_B + (strip ? P_TICK_GAP : 0);
   if(chartH > 200 && h > chartH - 16) h = chartH - 16;    // absolute safety (lines already fit by rowH)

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

      //--- P-18: the amber tick + the 1px hairline under the brand strip
      int tickY = P_BG_Y + P_PAD_T + rowH + 4;
      string tick = pfx + "TICK";
      if(ObjectFind(0, tick) < 0)
        {
         ObjectCreate(0, tick, OBJ_RECTANGLE_LABEL, 0, 0, 0);
         ObjectSetInteger(0, tick, OBJPROP_BGCOLOR, CLR_TITLE);
         ObjectSetInteger(0, tick, OBJPROP_BORDER_TYPE, BORDER_FLAT);
         ObjectSetInteger(0, tick, OBJPROP_COLOR, CLR_TITLE);
         ObjectSetInteger(0, tick, OBJPROP_SELECTABLE, false);
         ObjectSetInteger(0, tick, OBJPROP_HIDDEN, true);
         ObjectSetInteger(0, tick, OBJPROP_BACK, false);
        }
      ObjectSetInteger(0, tick, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, tick, OBJPROP_XDISTANCE, x0);
      ObjectSetInteger(0, tick, OBJPROP_YDISTANCE, tickY);
      ObjectSetInteger(0, tick, OBJPROP_XSIZE, 54);
      ObjectSetInteger(0, tick, OBJPROP_YSIZE, 3);
      string thl = pfx + "THL";
      if(ObjectFind(0, thl) < 0)
        {
         ObjectCreate(0, thl, OBJ_RECTANGLE_LABEL, 0, 0, 0);
         ObjectSetInteger(0, thl, OBJPROP_BGCOLOR, P_HAIR);
         ObjectSetInteger(0, thl, OBJPROP_BORDER_TYPE, BORDER_FLAT);
         ObjectSetInteger(0, thl, OBJPROP_COLOR, P_HAIR);
         ObjectSetInteger(0, thl, OBJPROP_SELECTABLE, false);
         ObjectSetInteger(0, thl, OBJPROP_HIDDEN, true);
         ObjectSetInteger(0, thl, OBJPROP_BACK, false);
        }
      ObjectSetInteger(0, thl, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, thl, OBJPROP_XDISTANCE, x0);
      ObjectSetInteger(0, thl, OBJPROP_YDISTANCE, tickY + 1);
      ObjectSetInteger(0, thl, OBJPROP_XSIZE, w);
      ObjectSetInteger(0, thl, OBJPROP_YSIZE, 1);
     }

   //--- one-time stale sweep: P-17 tint bands and P-8 dash labels retire (P-18)
   for(int b = 0; b < 12; b++)
     {
      string bnd = pfx + "BND" + IntegerToString(b);
      if(ObjectFind(0, bnd) >= 0) ObjectDelete(0, bnd);
     }
   for(int lb = 0; lb < P_MAXROWS; lb++)
     {
      string dso = pfx + "DS" + IntegerToString(lb);
      if(ObjectFind(0, dso) >= 0) ObjectDelete(0, dso);
     }

   int secIdx = 0;      // the P-18 2-char section index (01..) per panel paint
   int hairSlot = 0;    // hairline object slots (HL0..11), swept after the pass
   bool chipsPainted = false;
   for(int i = 0; i < P_MAXROWS; i++)
     {
      string nm  = pfx + "R" + IntegerToString(i);
      string dv  = pfx + "DV" + IntegerToString(i);
      string tag = pfx + "R" + IntegerToString(i) + "TAG";
      if(i >= p_total)
        {
         if(ObjectFind(0, nm) >= 0) ObjectDelete(0, nm);
         if(ObjectFind(0, dv) >= 0) ObjectDelete(0, dv);
         if(ObjectFind(0, tag) >= 0) ObjectDelete(0, tag);
         for(int k = 0; k < 8; k++)
           {
            string sn = nm + "S" + IntegerToString(k);
            if(ObjectFind(0, sn) >= 0) ObjectDelete(0, sn);
           }
         continue;
        }
      int yRow = P_BG_Y + P_PAD_T + i * rowH + (strip && i > 0 ? P_TICK_GAP : 0);
      if(p_dash[i])                                  // the "---" separator: AIR (P-18) - nothing paints
        {
         if(ObjectFind(0, nm) >= 0) ObjectDelete(0, nm);
         if(ObjectFind(0, dv) >= 0) ObjectDelete(0, dv);
         if(ObjectFind(0, tag) >= 0) ObjectDelete(0, tag);
         for(int k = 0; k < 8; k++)
           {
            string sn = nm + "S" + IntegerToString(k);
            if(ObjectFind(0, sn) >= 0) ObjectDelete(0, sn);
           }
         continue;
        }
      if(ObjectFind(0, dv) >= 0) ObjectDelete(0, dv);
      //--------------------------------------------------------------
      // P-18 BRAND line (strip panel, the CLR_TITLE row): "A U T O B O T"
      // letterspaced amber left + the version FAINT right-floated
      //--------------------------------------------------------------
      if(p_brand[i])
        {
         string brand = "";
         for(int k = 0; k < p_segN[i]; k++) brand += p_segT[i][k];
         string pureL = brand;
         string pureR = "";
         int cut = -1;
         for(int sp = StringLen(brand) - 1; sp >= 0; sp--)
            if(StringGetCharacter(brand, sp) == ' ') { cut = sp; break; }
         if(cut > 0)
           { pureL = StringSubstr(brand, 0, cut); pureR = StringSubstr(brand, cut + 1); }
         string spaced;
         Panel_Spaced(pureL, spaced);
         string s0 = nm + "S0", s1 = nm + "S1";
         if(ObjectFind(0, s0) < 0)
           {
            ObjectCreate(0, s0, OBJ_LABEL, 0, 0, 0);
            ObjectSetString(0, s0, OBJPROP_FONT, P_FONTNAME);
            ObjectSetInteger(0, s0, OBJPROP_SELECTABLE, false);
            ObjectSetInteger(0, s0, OBJPROP_HIDDEN, true);
            ObjectSetInteger(0, s0, OBJPROP_ANCHOR, ANCHOR_LEFT_UPPER);
           }
         ObjectSetInteger(0, s0, OBJPROP_FONTSIZE, P_FONT_TITLE);
         ObjectSetInteger(0, s0, OBJPROP_CORNER, CORNER_LEFT_UPPER);
         ObjectSetInteger(0, s0, OBJPROP_XDISTANCE, x0 + P_TXT_X);
         ObjectSetInteger(0, s0, OBJPROP_YDISTANCE, yRow);
         ObjectSetString(0, s0, OBJPROP_TEXT, spaced);
         ObjectSetInteger(0, s0, OBJPROP_COLOR, CLR_TITLE);
         if(pureR != "")
           {
            if(ObjectFind(0, s1) < 0)
              {
               ObjectCreate(0, s1, OBJ_LABEL, 0, 0, 0);
               ObjectSetString(0, s1, OBJPROP_FONT, P_FONTNAME);
               ObjectSetInteger(0, s1, OBJPROP_SELECTABLE, false);
               ObjectSetInteger(0, s1, OBJPROP_HIDDEN, true);
               ObjectSetInteger(0, s1, OBJPROP_ANCHOR, ANCHOR_LEFT_UPPER);
              }
            ObjectSetInteger(0, s1, OBJPROP_FONTSIZE, P_FONT);
            ObjectSetInteger(0, s1, OBJPROP_CORNER, CORNER_LEFT_UPPER);
            ObjectSetInteger(0, s1, OBJPROP_XDISTANCE, x0 + w - P_TXT_X - StringLen(pureR) * P_CHARW);
            ObjectSetInteger(0, s1, OBJPROP_YDISTANCE, yRow + 1);
            ObjectSetString(0, s1, OBJPROP_TEXT, pureR);
            ObjectSetInteger(0, s1, OBJPROP_COLOR, CLR_FAINT);
           }
         else
            if(ObjectFind(0, s1) >= 0) ObjectDelete(0, s1);
         for(int k = 2; k < 8; k++)
           {
            string sn = nm + "S" + IntegerToString(k);
            if(ObjectFind(0, sn) >= 0) ObjectDelete(0, sn);
           }
         if(ObjectFind(0, tag) >= 0) ObjectDelete(0, tag);
         if(ObjectFind(0, nm) >= 0) ObjectSetString(0, nm, OBJPROP_TEXT, " ");
         continue;
        }
      //--------------------------------------------------------------
      // P-18 SECTION HEADER (CLR_HEAD, never the brand): dim 2-char
      // index + the composer's spaced amber caps + a 1px hairline
      // running from the caps' end to the panel's right edge
      //--------------------------------------------------------------
      if(p_hdr[i])
        {
         secIdx++;
         string idxStr = (secIdx < 10 ? "0" : "") + IntegerToString(secIdx);
         string caps = "";
         for(int k = 0; k < p_segN[i]; k++) caps += p_segT[i][k];
         string s0 = nm + "S0", s1 = nm + "S1";
         if(ObjectFind(0, s0) < 0)
           {
            ObjectCreate(0, s0, OBJ_LABEL, 0, 0, 0);
            ObjectSetString(0, s0, OBJPROP_FONT, P_FONTNAME);
            ObjectSetInteger(0, s0, OBJPROP_SELECTABLE, false);
            ObjectSetInteger(0, s0, OBJPROP_HIDDEN, true);
            ObjectSetInteger(0, s0, OBJPROP_ANCHOR, ANCHOR_LEFT_UPPER);
           }
         ObjectSetInteger(0, s0, OBJPROP_FONTSIZE, P_FONT);
         ObjectSetInteger(0, s0, OBJPROP_CORNER, CORNER_LEFT_UPPER);
         ObjectSetInteger(0, s0, OBJPROP_XDISTANCE, x0 + P_TXT_X);
         ObjectSetInteger(0, s0, OBJPROP_YDISTANCE, yRow);
         ObjectSetString(0, s0, OBJPROP_TEXT, idxStr);
         ObjectSetInteger(0, s0, OBJPROP_COLOR, CLR_FAINT);
         int capsX = x0 + P_TXT_X + 2 * P_CHARW + 10;
         if(ObjectFind(0, s1) < 0)
           {
            ObjectCreate(0, s1, OBJ_LABEL, 0, 0, 0);
            ObjectSetString(0, s1, OBJPROP_FONT, P_FONTNAME);
            ObjectSetInteger(0, s1, OBJPROP_SELECTABLE, false);
            ObjectSetInteger(0, s1, OBJPROP_HIDDEN, true);
            ObjectSetInteger(0, s1, OBJPROP_ANCHOR, ANCHOR_LEFT_UPPER);
           }
         ObjectSetInteger(0, s1, OBJPROP_FONTSIZE, P_FONT_TITLE);
         ObjectSetInteger(0, s1, OBJPROP_CORNER, CORNER_LEFT_UPPER);
         ObjectSetInteger(0, s1, OBJPROP_XDISTANCE, capsX);
         ObjectSetInteger(0, s1, OBJPROP_YDISTANCE, yRow);
         ObjectSetString(0, s1, OBJPROP_TEXT, caps);
         ObjectSetInteger(0, s1, OBJPROP_COLOR, CLR_HEAD);
         for(int k = 2; k < 8; k++)
           {
            string sn = nm + "S" + IntegerToString(k);
            if(ObjectFind(0, sn) >= 0) ObjectDelete(0, sn);
           }
         if(ObjectFind(0, tag) >= 0) ObjectDelete(0, tag);
         //--- the hairline from the caps' end to the panel's right edge
         if(hairSlot < 12)
           {
            int hairX = capsX + StringLen(caps) * P_CHARW + 10;
            int hairR = x0 + w - P_TXT_X;
            if(hairX < hairR)
              {
               string hln = pfx + "HL" + IntegerToString(hairSlot);
               if(ObjectFind(0, hln) < 0)
                 {
                  ObjectCreate(0, hln, OBJ_RECTANGLE_LABEL, 0, 0, 0);
                  ObjectSetInteger(0, hln, OBJPROP_BGCOLOR, P_HAIR);
                  ObjectSetInteger(0, hln, OBJPROP_BORDER_TYPE, BORDER_FLAT);
                  ObjectSetInteger(0, hln, OBJPROP_COLOR, P_HAIR);
                  ObjectSetInteger(0, hln, OBJPROP_SELECTABLE, false);
                  ObjectSetInteger(0, hln, OBJPROP_HIDDEN, true);
                  ObjectSetInteger(0, hln, OBJPROP_BACK, false);
                 }
               ObjectSetInteger(0, hln, OBJPROP_CORNER, CORNER_LEFT_UPPER);
               ObjectSetInteger(0, hln, OBJPROP_XDISTANCE, hairX);
               ObjectSetInteger(0, hln, OBJPROP_YDISTANCE, yRow + rowH / 2);
               ObjectSetInteger(0, hln, OBJPROP_XSIZE, hairR - hairX);
               ObjectSetInteger(0, hln, OBJPROP_YSIZE, 1);
               hairSlot++;
              }
           }
         if(ObjectFind(0, nm) >= 0) ObjectSetString(0, nm, OBJPROP_TEXT, " ");
         continue;
        }
      //--------------------------------------------------------------
      // P-18 the AUTOTRADING ghost-chips line: three 1px boxes, same words
      //--------------------------------------------------------------
      if(p_chips[i])
        {
         chipsPainted = true;
         int cx = x0 + P_TXT_X;
         int chipH = (rowH - 2 > 14 ? rowH - 2 : 14);
         int cy = yRow + (rowH - chipH) / 2;
         for(int k = 0; k < 3; k++)
           {
            string box = pfx + "CH" + IntegerToString(k);
            string lab = pfx + "CL" + IntegerToString(k);
            int chw = StringLen(p_chipTx[k]) * P_CHARW + 16;
            if(ObjectFind(0, box) < 0)
              {
               ObjectCreate(0, box, OBJ_RECTANGLE_LABEL, 0, 0, 0);
               ObjectSetInteger(0, box, OBJPROP_BGCOLOR, P_PANEL_BG);
               ObjectSetInteger(0, box, OBJPROP_BORDER_TYPE, BORDER_FLAT);
               ObjectSetInteger(0, box, OBJPROP_COLOR, P_CHIP_BD);
               ObjectSetInteger(0, box, OBJPROP_SELECTABLE, false);
               ObjectSetInteger(0, box, OBJPROP_HIDDEN, true);
               ObjectSetInteger(0, box, OBJPROP_BACK, false);
              }
            ObjectSetInteger(0, box, OBJPROP_CORNER, CORNER_LEFT_UPPER);
            ObjectSetInteger(0, box, OBJPROP_XDISTANCE, cx);
            ObjectSetInteger(0, box, OBJPROP_YDISTANCE, cy);
            ObjectSetInteger(0, box, OBJPROP_XSIZE, chw);
            ObjectSetInteger(0, box, OBJPROP_YSIZE, chipH);
            if(ObjectFind(0, lab) < 0)
              {
               ObjectCreate(0, lab, OBJ_LABEL, 0, 0, 0);
               ObjectSetString(0, lab, OBJPROP_FONT, P_FONTNAME);
               ObjectSetInteger(0, lab, OBJPROP_SELECTABLE, false);
               ObjectSetInteger(0, lab, OBJPROP_HIDDEN, true);
               ObjectSetInteger(0, lab, OBJPROP_ANCHOR, ANCHOR_LEFT_UPPER);
              }
            ObjectSetInteger(0, lab, OBJPROP_FONTSIZE, P_FONT);
            ObjectSetInteger(0, lab, OBJPROP_CORNER, CORNER_LEFT_UPPER);
            ObjectSetInteger(0, lab, OBJPROP_XDISTANCE, cx + 8);
            ObjectSetInteger(0, lab, OBJPROP_YDISTANCE, yRow + (rowH - P_FONT) / 2);
            ObjectSetString(0, lab, OBJPROP_TEXT, p_chipTx[k]);
            ObjectSetInteger(0, lab, OBJPROP_COLOR, CLR_DIM);
            cx += chw + 9;
           }
         if(ObjectFind(0, nm) >= 0) ObjectSetString(0, nm, OBJPROP_TEXT, " ");
         if(ObjectFind(0, dv) >= 0) ObjectDelete(0, dv);
         for(int k = 0; k < 8; k++)
           {
            string sn = nm + "S" + IntegerToString(k);
            if(ObjectFind(0, sn) >= 0) ObjectDelete(0, sn);
           }
         if(ObjectFind(0, tag) >= 0) ObjectDelete(0, tag);
         continue;
        }
      //--------------------------------------------------------------
      // a normal body/tf line: tag on the gutter (FAINT) + segments on
      // the content column; continuation lines start at the left inset
      //--------------------------------------------------------------
      if(p_gut[i])
        {
         if(ObjectFind(0, tag) < 0)
           {
            ObjectCreate(0, tag, OBJ_LABEL, 0, 0, 0);
            ObjectSetString(0, tag, OBJPROP_FONT, P_FONTNAME);
            ObjectSetInteger(0, tag, OBJPROP_SELECTABLE, false);
            ObjectSetInteger(0, tag, OBJPROP_HIDDEN, true);
            ObjectSetInteger(0, tag, OBJPROP_ANCHOR, ANCHOR_LEFT_UPPER);
           }
         ObjectSetInteger(0, tag, OBJPROP_FONTSIZE, P_FONT);
         ObjectSetInteger(0, tag, OBJPROP_CORNER, CORNER_LEFT_UPPER);
         ObjectSetInteger(0, tag, OBJPROP_XDISTANCE, x0 + P_TXT_X);
         ObjectSetInteger(0, tag, OBJPROP_YDISTANCE, yRow);
         ObjectSetString(0, tag, OBJPROP_TEXT, p_tagT[i]);
         ObjectSetInteger(0, tag, OBJPROP_COLOR, CLR_FAINT);
        }
      else
         if(ObjectFind(0, tag) >= 0) ObjectDelete(0, tag);
      {
       int sx = x0 + P_TXT_X + (p_gut[i] ? P_GUT : 0);
       for(int k = 0; k < p_segN[i]; k++)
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
          ObjectSetInteger(0, sn, OBJPROP_FONTSIZE, P_FONT);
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
   if(!chipsPainted)                                   // ghost chips retire with the row
     {
      for(int k = 0; k < 3; k++)
        {
         string box = pfx + "CH" + IntegerToString(k), lab = pfx + "CL" + IntegerToString(k);
         if(ObjectFind(0, box) >= 0) ObjectDelete(0, box);
         if(ObjectFind(0, lab) >= 0) ObjectDelete(0, lab);
        }
     }
   for(int b = hairSlot; b < 12; b++)                  // stale hairline slots from an earlier denser paint
     {
      string hln = pfx + "HL" + IntegerToString(b);
      if(ObjectFind(0, hln) >= 0) ObjectDelete(0, hln);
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
