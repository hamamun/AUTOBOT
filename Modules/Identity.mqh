//+------------------------------------------------------------------+
//| Modules/Identity.mqh - what the instrument IS (Chapter 1)        |
//| Sources: the symbol string + the broker's own symbol properties. |
//| No external service, no web calls - everything MT5 already knows.|
//| OWNERS: classification + the identity card. This module derives  |
//| NO time meaning (Clock Law: MarketClock is the single owner).    |
//+------------------------------------------------------------------+
#ifndef IDENTITY_MQH
#define IDENTITY_MQH

enum EMarketType { MT_CRYPTO=0, MT_METALS=1, MT_ENERGY=2,
                   MT_INDEX=3,  MT_FOREX=4, MT_OTHER=5 };

struct SIdentity
  {
   EMarketType type;
   string      typeName;
   bool        tradeable;     // SYMBOL_TRADE_MODE_FULL
   bool        closeOnly;     // SYMBOL_TRADE_MODE_CLOSEONLY
   int         digits;
   double      point;
   double      tickSize;
   double      tickValue;
   double      volMin;
   double      volMax;
   double      volStep;
   string      oneLine;       // journal fingerprint (one line, pipe-separated)
  };

//--- classification: the symbol string -> type name (v2-proven map, carried)
string Identity_Classify(string sym)
  {
   string s = sym;
   StringToUpper(s);
   // metals
   if(StringFind(s,"XAU")>=0 || StringFind(s,"GOLD")>=0 ||
      StringFind(s,"XAG")>=0 || StringFind(s,"SILVER")>=0 ||
      StringFind(s,"XPT")>=0 || StringFind(s,"XPD")>=0)
      return("metals");
   // energy
   if(StringFind(s,"OIL")>=0 || StringFind(s,"WTI")>=0 || StringFind(s,"BRENT")>=0 ||
      StringFind(s,"NGAS")>=0 || StringFind(s,"NATGAS")>=0 || StringFind(s,"COAL")>=0 ||
      StringFind(s,"HEATING")>=0)
      return("energy");
   // crypto
   if(StringFind(s,"BTC")>=0 || StringFind(s,"ETH")>=0 || StringFind(s,"XRP")>=0 ||
      StringFind(s,"SOL")>=0 || StringFind(s,"DOGE")>=0 || StringFind(s,"ADA")>=0 ||
      StringFind(s,"LTC")>=0 || StringFind(s,"DOT")>=0 || StringFind(s,"BCH")>=0 ||
      StringFind(s,"XLM")>=0 || StringFind(s,"AVAX")>=0 || StringFind(s,"LINK")>=0)
      return("crypto");
   // indices
   if(StringFind(s,"UK100")>=0 || StringFind(s,"US30")>=0 || StringFind(s,"US100")>=0 ||
      StringFind(s,"US500")>=0 || StringFind(s,"NAS")>=0  || StringFind(s,"SPX")>=0  ||
      StringFind(s,"GER40")>=0 || StringFind(s,"DE40")>=0 || StringFind(s,"DE30")>=0 ||
      StringFind(s,"DAX")>=0  || StringFind(s,"JPN225")>=0 || StringFind(s,"FTSE")>=0 ||
      StringFind(s,"DJI")>=0  || StringFind(s,"NDX")>=0   || StringFind(s,"NIKKEI")>=0 ||
      StringFind(s,"HK50")>=0 || StringFind(s,"AUS200")>=0 || StringFind(s,"EU50")>=0 ||
      StringFind(s,"STOXX")>=0 || StringFind(s,"CAC")>=0  || StringFind(s,"IBEX")>=0 ||
      StringFind(s,"SMI")>=0  || StringFind(s,"ASX")>=0   || StringFind(s,"TSX")>=0 ||
      StringFind(s,"DOW")>=0  || StringFind(s,"SP500")>=0)
      return("index");
   // forex fallback: 6 alphabetic chars (+ broker suffix tail <= 3)
   string letters = "";
   for(int i=0; i<StringLen(sym); i++)
     {
      ushort c = StringGetCharacter(sym, i);
      if((c>='A' && c<='Z') || (c>='a' && c<='z'))
         letters += CharToString((uchar)c);
     }
   if(StringLen(letters) >= 6 && StringLen(letters) <= 9)
      return("forex");
   return("other");
  }

EMarketType Identity_TypeEnum(string tn)
  {
   if(tn == "crypto") return(MT_CRYPTO);
   if(tn == "metals") return(MT_METALS);
   if(tn == "energy") return(MT_ENERGY);
   if(tn == "index")  return(MT_INDEX);
   if(tn == "forex")  return(MT_FOREX);
   return(MT_OTHER);
  }

//--- build the identity card from the broker's own facts
bool Identity_Build(SIdentity &id)
  {
   id.typeName  = Identity_Classify(_Symbol);
   id.type      = Identity_TypeEnum(id.typeName);
   long tm      = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_MODE);
   id.tradeable = (tm == SYMBOL_TRADE_MODE_FULL);
   id.closeOnly = (tm == SYMBOL_TRADE_MODE_CLOSEONLY);
   id.digits    = _Digits;
   id.point     = _Point;
   id.tickSize  = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   id.tickValue = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   id.volMin    = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   id.volMax    = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   id.volStep   = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   id.oneLine   = _Symbol + "|" + id.typeName +
                  "|" + (id.tradeable ? "tradeable" :
                         (id.closeOnly ? "close-only" : "disabled")) +
                  "|d" + IntegerToString(id.digits) +
                  "|vol " + DoubleToString(id.volMin, 2) + ".." +
                  DoubleToString(id.volMax, 2) + "/" + DoubleToString(id.volStep, 2);
   return(id.tickSize > 0 && id.tickValue > 0);
  }

#endif // IDENTITY_MQH
