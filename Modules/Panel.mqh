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
//| PALETTE (v5.20, the user's picture): background C'0,43,54',      |
//| text C'131,148,150', group headers stay amber. Only the words    |
//| the user named keep a colour of their own: buy = green,          |
//| sell = red, a money amount = green/red by its sign.              |
//|                                                                  |
//| WRAP LAW (v5.19/v5.20): MT5 keeps only the first 63 characters   |
//| of a chart object's text. Every row is wrapped at P_WRAP with    |
//| the five heads (M5/M15/M30/TIDE/FLOW) padded to one body column, |
//| and a row that carries "|" fields is cut AT THE PIPE.            |
//|                                                                  |
//| SEGMENTS (v5.20): a row may carry colour markers (chars 1..3)    |
//| that are never drawn and never counted: the painter splits the   |
//| line into runs and draws each run at its own x, exactly aligned  |
//| because the font is monospaced.                                  |
//|                                                                  |
//| NEEDS: AutoVer.mqh (AB_VER) - included by the orchestrator first.|
//+------------------------------------------------------------------+
#ifndef PANEL_MQH
#define PANEL_MQH
#include "AutoVer.mqh"

#define OBJ_P     "AB1_"
#define OBJ_S     "AB2_"
#define P_FONT    10                                 // one size for the whole face
#define P_ROWH    (P_FONT + 7)
#define P_CHARW    9                                 // per-char px of a 10 pt monospace
// THE PANEL IS ONE PLATFORM-MAX LINE WIDE (v5.22, the user's rule): the
// platform keeps 63 characters of a chart object, so the panel is 63
// characters wide - never wider. A measured advance outside this band is a
// lie (MT5 measures in a font the labels do not use), and a lie would make
// the box three times too wide again. 10 pt monospace lives inside 5..13 px.
#define P_PANELCH 63                                 // the platform's 63 characters
#define P_MINCHW   5
#define P_MAXCHW  13
// P_MAXROWS is the row capacity of one panel. The MAIN face needs 27 in the
// worst case (header 1 + out-of-range 1 + market 1 + note 1 + divider 1 +
// TREND 6 + divider 1 + FORECAST 7 + divider 1 + AUTOTRADING 7). It was 26 -
// one row short, so a 24/7 symbol (clock note "24/7 market") on a non-M5/15/30
// chart wrote row 27 into a 26-row array ("array out of range", the EA dies).
// 34 = that worst case plus headroom; the composers also stop cleanly when the
// panel is full, so a future extra row can never crash the face again.
#define P_MAXROWS 34

//----------------------------------------------------------------
// THE WRAP LAW (v5.19): MetaTrader keeps only the first 63 characters
// of a chart object's text and cuts the rest with no error, so a wide
// panel can never make a long row readable. Every logical row is
// wrapped at P_WRAP into as many physical lines as it needs. The five
// heads the user named - M5, M15, M30, TIDE, FLOW - are the row heads:
// they are padded to ONE column so every body is left-aligned, and a
// wrapped line starts under the BODY column, never under the head.
// A row built from "|" fields is cut AT THE PIPE (the user's rule).
// Group headers and headless rows are left exactly as composed.
//----------------------------------------------------------------
#define P_WRAP     60                     // < 63: the platform's silent cut
#define P_HEADW     6                     // "M5    " / "TIDE: " -> body column
#define P_MAXLINES 80                     // physical lines one panel may paint

#define CLR_TITLE C'224,168,82'                      // brand header - amber (unchanged)
#define CLR_HEAD  C'224,168,82'                      // section headers - amber (unchanged)
#define CLR_ATT   C'224,168,82'                      // attention - amber
#define CLR_TEXT  C'131,148,150'                     // THE face text (the user's picture)
#define CLR_NEUT  CLR_TEXT                           // every plain row
#define CLR_DIM   CLR_TEXT                           // (one text colour, as asked)
#define CLR_UP    C'72,187,133'                      // green - "buy" and a positive amount
#define CLR_DN    C'231,111,92'                      // red   - "sell" and a negative amount
#define CLR_INFO  CLR_TEXT                           // (kept for the older call sites)
#define CLR_BG    C'0,43,54'                         // panel background (the user's picture)
#define CLR_BAR   C'7,54,66'                         // title strip / divider tint
#define CLR_EDGE  C'30,70,84'                        // panel border / divider line

int g_mainW = 300;                                  // last painted MAIN width (secondary sits right of it)

//----------------------------------------------------------------
// THE MEASURE (v5.20): TextGetSize measures the font that TextSetFont
// set - NOT the font of the label. The old code never called
// TextSetFont, so it sized Consolas 10 rows with the terminal's
// default font and the panel came out ~75% too wide. Now the probe is
// measured in the font the labels actually use, and the sub-pixel
// advance is kept (g_advW / g_advN) so segments land exactly.
// The 63-char platform cap is handled by the wrap, never by width.
//----------------------------------------------------------------
int  g_charw    = P_CHARW;
int  g_advW     = P_CHARW * 20;                     // width of a 20-char probe
int  g_advN     = 20;
bool g_charwOK  = false;
bool g_widthSaid = false;                           // the width is printed once
int  g_lastLn[2] = {0, 0};                          // physical lines painted last time
int  g_segs[2][P_MAXLINES];                         // segments painted per line last time

string Panel_Pad(int n)                   // n spaces (the body indent)
  {
   string s = "";
   for(int i=0; i<n; i++) s += " ";
   return(s);
  }

//--- the colour markers inside a row (never drawn, never counted)
string Panel_MkUp()   { return(CharToString((uchar)1)); }   // green from here
string Panel_MkDn()   { return(CharToString((uchar)2)); }   // red from here
string Panel_MkEnd()  { return(CharToString((uchar)3)); }   // back to the row colour
bool   Panel_IsMk(ushort c) { return(c == 1 || c == 2 || c == 3); }

string Panel_Clean(string s)              // the same text with no markers
  {
   string out = "";
   for(int i=0; i<StringLen(s); i++)
     {
      ushort c = StringGetCharacter(s, i);
      if(!Panel_IsMk(c)) out += CharToString((uchar)c);
     }
   return(out);
  }

int Panel_VisLen(string s)                // characters the eye sees
  {
   int n = 0;
   for(int i=0; i<StringLen(s); i++)
      if(!Panel_IsMk(StringGetCharacter(s, i))) n++;
   return(n);
  }

string Panel_TrimLeft(string s)           // drop leading spaces, keep markers
  {
   int i = 0;
   while(i < StringLen(s) && StringGetCharacter(s, i) == ' ') i++;
   return(StringSubstr(s, i));
  }

//--- the marker still open at the end of a chunk (0 = none)
int Panel_OpenMk(string s)
  {
   int open = 0;
   for(int i=0; i<StringLen(s); i++)
     {
      ushort c = StringGetCharacter(s, i);
      if(c == 1 || c == 2) open = (int)c;
      else if(c == 3)      open = 0;
     }
   return(open);
  }

//--- the raw index of the k-th visible character
int Panel_RawAtVis(string s, int k)
  {
   int vis = 0;
   for(int i=0; i<StringLen(s); i++)
     {
      if(Panel_IsMk(StringGetCharacter(s, i))) continue;
      if(vis == k) return(i);
      vis++;
     }
   return(StringLen(s));
  }

//--- where to cut a row that is too long for `room` characters:
//    the space that starts a "|" field, else the last space, else -1
int Panel_CutAt(string s, int room)
  {
   int vis = 0, lastSpace = -1, lastPipe = -1;
   for(int i=0; i<StringLen(s); i++)
     {
      ushort c = StringGetCharacter(s, i);
      if(Panel_IsMk(c)) continue;
      if(vis >= room) break;
      if(c == ' ')
        {
         int j = i + 1;
         while(j < StringLen(s) && Panel_IsMk(StringGetCharacter(s, j))) j++;
         lastSpace = i;
         if(j < StringLen(s) && StringGetCharacter(s, j) == '|') lastPipe = i;
        }
      vis++;
     }
   if(lastPipe >= 0) return(lastPipe);      // the pipe rule first
   if(lastSpace >= 0) return(lastSpace);
   return(-1);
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
      body = Panel_TrimLeft(body);
      hw = P_HEADW;
     }
   nc = 0;
   int openMk = 0;                          // a colour that carries to the next line
   int guard = 0;
   while(guard++ < P_MAXLINES)
     {
      string lead = (nc == 0 && head != "" ? head + Panel_Pad(hw - StringLen(head))
                                           : Panel_Pad(hw));
      if(openMk != 0)                       // a colour carries to this line
         lead += (openMk == 1 ? Panel_MkUp() : Panel_MkDn());
      int room = P_WRAP - Panel_VisLen(lead);
      if(room < 10) room = 10;
      if(Panel_VisLen(body) <= room)
        {
         ArrayResize(out, nc + 1);
         out[nc] = (nc == 0 && head == "" ? row : lead + body);
         nc++;
         return;
        }
      int cut = Panel_CutAt(body, room);                 // pipe rule, then a space
      if(cut <= 0) cut = Panel_RawAtVis(body, room);     // one unbreakable token
      string chunk = StringSubstr(body, 0, cut);
      openMk = Panel_OpenMk(chunk);
      if(openMk != 0) chunk += Panel_MkEnd();            // never leak a colour
      ArrayResize(out, nc + 1);
      out[nc] = lead + chunk;
      nc++;
      body = Panel_TrimLeft(StringSubstr(body, cut));
      if(Panel_VisLen(body) == 0) return;
     }
  }

//--- paint one run of a line at a character column
void Panel_PutRun(string pfx, int line, int seg, int x, int y, string txt, color c)
  {
   string nm = (seg == 0 ? pfx + "R" + IntegerToString(line)
                         : pfx + "R" + IntegerToString(line) + "S" + IntegerToString(seg));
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
   ObjectSetInteger(0, nm, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, nm, OBJPROP_YDISTANCE, y);
   ObjectSetString(0, nm, OBJPROP_TEXT, txt);
   ObjectSetInteger(0, nm, OBJPROP_COLOR, c);
  }

//----------------------------------------------------------------
// the measure - one probe in the font the labels really use
//----------------------------------------------------------------
void Panel_MeasureChar()
  {
   if(g_charwOK) return;
   g_charwOK = true;
   if(!TextSetFont("Consolas", P_FONT*10, 0)) return;   // keep the fallback
   string probe = "MMMMMMMMMMMMMMMMMMMM";               // 20 chars, monospaced
   uint pw = 0, ph = 0;
   if(TextGetSize(probe, pw, ph) && pw > 0)
     {
      int cw = (int)((pw + 19) / 20);                   // round up: never clip
      if(cw >= P_MINCHW && cw <= P_MAXCHW)              // a believable 10 pt advance
        {
         g_advW  = (int)pw;
         g_advN  = 20;
         g_charw = cw;
        }
      // else: the probe measured a font the labels do not use. Keep the
      // 10 pt estimate (g_advW/g_advN still hold P_CHARW per character).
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

   // WIDTH = the platform's 63 characters at the font's real advance. The
   // wrap already keeps every line inside 60, so the box can never be too
   // narrow for the text and is never wider than the platform can read.
   int w = P_PANELCH * g_charw + 22;
   if(w < 300) w = 300;
   // WIDTH LAW v2: the panel may use the whole chart, never more than the
   // chart (x0 aware, so the secondary column right of the main obeys too).
   // Fallback 1100 only when the chart width cannot be read yet.
   int chartW = (int)ChartGetInteger(0, CHART_WIDTH_IN_PIXELS);
   int cap    = (chartW > 400 ? chartW - x0 - 8 : 1100);
   if(w > cap) w = cap;
   if(!g_widthSaid)                                 // once: what the font really is
     {
      g_widthSaid = true;
      Print("AUTOBOT panel: char ", g_charw, " px, width ", w,
            " px (", P_PANELCH, " characters)");
     }
   int h = nl * P_ROWH + 14;

   string bg = pfx + "BG";
   if(ObjectFind(0, bg) < 0) ObjectCreate(0, bg, OBJ_RECTANGLE_LABEL, 0, 0, 0);
   // the COLOUR is applied every time: an object left on the chart by an
   // older build would otherwise keep the old palette forever (v5.21)
   ObjectSetInteger(0, bg, OBJPROP_BGCOLOR, CLR_BG);
   ObjectSetInteger(0, bg, OBJPROP_BORDER_TYPE, BORDER_FLAT);
   ObjectSetInteger(0, bg, OBJPROP_COLOR, CLR_EDGE);
   ObjectSetInteger(0, bg, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, bg, OBJPROP_HIDDEN, true);
   ObjectSetInteger(0, bg, OBJPROP_BACK, false);
   ObjectSetInteger(0, bg, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetInteger(0, bg, OBJPROP_XDISTANCE, x0);
   ObjectSetInteger(0, bg, OBJPROP_YDISTANCE, 8);
   ObjectSetInteger(0, bg, OBJPROP_XSIZE, w);
   ObjectSetInteger(0, bg, OBJPROP_YSIZE, h);

   //--- title strip behind row 0 (main panel only - the brand header)
   if(strip)
     {
      string tb = pfx + "TBG";
      if(ObjectFind(0, tb) < 0) ObjectCreate(0, tb, OBJ_RECTANGLE_LABEL, 0, 0, 0);
      ObjectSetInteger(0, tb, OBJPROP_BGCOLOR, CLR_BAR);
      ObjectSetInteger(0, tb, OBJPROP_BORDER_TYPE, BORDER_FLAT);
      ObjectSetInteger(0, tb, OBJPROP_COLOR, CLR_BAR);
      ObjectSetInteger(0, tb, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, tb, OBJPROP_HIDDEN, true);
      ObjectSetInteger(0, tb, OBJPROP_BACK, false);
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
         for(int j=0; j<g_segs[wid][i]; j++)
            if(ObjectFind(0, nm + "S" + IntegerToString(j)) >= 0)
               ObjectDelete(0, nm + "S" + IntegerToString(j));
         g_segs[wid][i] = 0;
         continue;
        }
      if(ldiv[i])                                     // divider line
        {
         if(ObjectFind(0, nm) >= 0) ObjectDelete(0, nm);
         for(int j=1; j<g_segs[wid][i]; j++)
            if(ObjectFind(0, nm + "S" + IntegerToString(j)) >= 0)
               ObjectDelete(0, nm + "S" + IntegerToString(j));
         g_segs[wid][i] = 1;
         if(ObjectFind(0, dv) < 0) ObjectCreate(0, dv, OBJ_RECTANGLE_LABEL, 0, 0, 0);
         ObjectSetInteger(0, dv, OBJPROP_BGCOLOR, CLR_EDGE);
         ObjectSetInteger(0, dv, OBJPROP_BORDER_TYPE, BORDER_FLAT);
         ObjectSetInteger(0, dv, OBJPROP_COLOR, CLR_EDGE);
         ObjectSetInteger(0, dv, OBJPROP_SELECTABLE, false);
         ObjectSetInteger(0, dv, OBJPROP_HIDDEN, true);
         ObjectSetInteger(0, dv, OBJPROP_BACK, false);
         ObjectSetInteger(0, dv, OBJPROP_CORNER, CORNER_LEFT_UPPER);
         ObjectSetInteger(0, dv, OBJPROP_XDISTANCE, x0 + 10);
         ObjectSetInteger(0, dv, OBJPROP_YDISTANCE, 12 + i * P_ROWH + P_ROWH/2);
         ObjectSetInteger(0, dv, OBJPROP_XSIZE, w - 28);
         ObjectSetInteger(0, dv, OBJPROP_YSIZE, 1);
         continue;
        }
      if(ObjectFind(0, dv) >= 0) ObjectDelete(0, dv);

      //--- the runs of this line (a marker switches the colour)
      string raw = lns[i];
      color  base = lcs[i];
      color  cur  = base;
      string run  = "";
      int    col  = 0;        // visible column where the run starts
      int    vis  = 0;        // visible characters counted so far
      int    seg  = 0;
      int    y    = 12 + i * P_ROWH;
      for(int k=0; k<StringLen(raw); k++)
        {
         ushort ch = StringGetCharacter(raw, k);
         if(ch == 1) { if(run != "") { Panel_PutRun(pfx,i,seg, x0+10+(col*g_advW)/g_advN, y, run, cur); seg++; } run=""; cur=CLR_UP; continue; }
         if(ch == 2) { if(run != "") { Panel_PutRun(pfx,i,seg, x0+10+(col*g_advW)/g_advN, y, run, cur); seg++; } run=""; cur=CLR_DN; continue; }
         if(ch == 3) { if(run != "") { Panel_PutRun(pfx,i,seg, x0+10+(col*g_advW)/g_advN, y, run, cur); seg++; } run=""; cur=base; continue; }
         if(run == "") col = vis;                 // the run starts at this column
         run += CharToString((uchar)ch);
         vis++;
        }
      if(run != "") { Panel_PutRun(pfx,i,seg, x0+10+(col*g_advW)/g_advN, y, run, cur); seg++; }
      //--- clear the runs this line no longer has
      for(int j=seg; j<g_segs[wid][i]; j++)
         if(ObjectFind(0, nm + "S" + IntegerToString(j)) >= 0)
            ObjectDelete(0, nm + "S" + IntegerToString(j));
      g_segs[wid][i] = seg;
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
   g_lastLn[1] = 0;
   ChartRedraw(0);
  }

void Panel_Wipe()
  {
   ObjectsDeleteAll(0, OBJ_P);
   ObjectsDeleteAll(0, OBJ_S);
   g_lastLn[0] = 0;
   g_lastLn[1] = 0;
   ChartRedraw(0);
  }
#endif // PANEL_MQH
