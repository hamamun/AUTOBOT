//+------------------------------------------------------------------+
//| Modules/Panel.mqh - the readable face (Chapter 3 scope)          |
//| A DUMB RENDERER: the orchestrator decides the face and composes  |
//| the rows; this module only paints. It derives NO time, NO facts, |
//| NO verdicts.                                                     |
//|                                                                  |
//| WIDTH LAW (v2 lesson, carried): char-count sizing with a safe    |
//| constant - NO TextGetSize (silent zero on some PCs), no DPI      |
//| guesses. Truncation is impossible at current row sizes.          |
//| DIVIDER convention: a row of exactly "---" renders as a 1px line.|
//| Palette: the user-approved Midnight Slate (v2 contract).         |
//| NEEDS: AutoVer.mqh (AB_VER) - included by the orchestrator first.|
//+------------------------------------------------------------------+
#ifndef PANEL_MQH
#define PANEL_MQH
#include "AutoVer.mqh"

#define OBJ_P     "AB1_"
#define P_FONT    10
#define P_ROWH    (P_FONT + 7)
#define P_CHARW   8                                  // safe per-char px (see WIDTH LAW)
#define P_MAXROWS 16

#define CLR_TITLE C'224,168,82'                      // brand header - amber
#define CLR_HEAD  C'224,168,82'                      // section headers - amber
#define CLR_ATT   C'224,168,82'                      // attention - amber
#define CLR_NEUT  C'203,213,225'                     // primary text
#define CLR_DIM   C'122,132,146'                     // labels, idle
#define CLR_UP    C'72,187,133'                      // jade  - up
#define CLR_DN    C'231,111,92'                      // coral - down
#define CLR_INFO  C'110,168,220'                     // steel - info (flow line)

void Panel_Paint(string &rows[], color &cols[], int n)
  {
   if(n > P_MAXROWS) n = P_MAXROWS;
   int maxLen = 0;
   for(int i=0; i<n; i++)
      if(rows[i] != "---" && StringLen(rows[i]) > maxLen)
         maxLen = StringLen(rows[i]);
   int w = maxLen * P_CHARW + 30;
   if(w < 300) w = 300;
   if(w > 900) w = 900;
   int h = n * P_ROWH + 14;

   string bg = OBJ_P + "BG";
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
   ObjectSetInteger(0, bg, OBJPROP_XDISTANCE, 8);
   ObjectSetInteger(0, bg, OBJPROP_YDISTANCE, 8);
   ObjectSetInteger(0, bg, OBJPROP_XSIZE, w);
   ObjectSetInteger(0, bg, OBJPROP_YSIZE, h);

   //--- title strip behind row 0 (the brand header sits on it)
   string tb = OBJ_P + "TBG";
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
   ObjectSetInteger(0, tb, OBJPROP_XDISTANCE, 8);
   ObjectSetInteger(0, tb, OBJPROP_YDISTANCE, 8);
   ObjectSetInteger(0, tb, OBJPROP_XSIZE, w);
   ObjectSetInteger(0, tb, OBJPROP_YSIZE, 4 + P_ROWH + 4);

   for(int i=0; i<P_MAXROWS; i++)
     {
      string nm = OBJ_P + "R" + IntegerToString(i);
      string dv = OBJ_P + "DV" + IntegerToString(i);
      if(i >= n)
        {
         if(ObjectFind(0, nm) >= 0) ObjectDelete(0, nm);
         if(ObjectFind(0, dv) >= 0) ObjectDelete(0, dv);
         continue;
        }
      if(rows[i] == "---")                            // divider line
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
         ObjectSetInteger(0, dv, OBJPROP_XDISTANCE, 18);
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
      ObjectSetInteger(0, nm, OBJPROP_XDISTANCE, 18);
      ObjectSetInteger(0, nm, OBJPROP_YDISTANCE, 12 + i * P_ROWH);
      ObjectSetString(0, nm, OBJPROP_TEXT, rows[i]);
      ObjectSetInteger(0, nm, OBJPROP_COLOR, cols[i]);
     }
   ChartRedraw(0);
  }

void Panel_Wipe()
  {
   ObjectsDeleteAll(0, OBJ_P);
   ChartRedraw(0);
  }
#endif // PANEL_MQH
