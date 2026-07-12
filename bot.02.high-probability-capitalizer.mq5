//+------------------------------------------------------------------+
//|                                       TrendImpulsePullback_v2.mq5|
//|                        Trend + Impulse + Pullback Strategy       |
//|                        Robust Edition — Forex / Gold / Indices   |
//+------------------------------------------------------------------+
#property copyright "Custom EA"
#property link      ""
#property version   "2.30"

//--- Enums MUST be declared before use in inputs
enum ENUM_ASSET_CLASS { AUTO_DETECT, FOREX, GOLD, INDEX };
enum ENUM_TRADE_DIRECTION { TRADE_BOTH, TRADE_BUY_ONLY, TRADE_SELL_ONLY };

enum ENUM_STATE
{
   STATE_SEARCHING,
   STATE_IMPULSE,
   STATE_PULLBACK,
   STATE_WAITING_CONFIRMATION
};

//--- Input Parameters
input group "=== Trade Settings ==="
input double   InpLotSize           = 0.01;       // Lot Size
input ENUM_TRADE_DIRECTION InpTradeDirection = TRADE_BOTH; // Trade Direction
input bool     InpUseRiskPercent    = false;      // Use % Risk Position Sizing
input double   InpRiskPercent       = 1.0;        // Risk % Per Trade
input bool     InpAllowMinLotFallback = false;    // Allow Min Lot If Risk Lot Too Small
input double   InpMaxRiskPercentPerTrade = 0.0;   // Hard Max Risk % Per Trade (0 = disabled)
input double   InpRiskReward        = 2.0;        // Risk:Reward Ratio
input int      InpExtraSLBufferPts  = 100;        // Extra SL Buffer (points)
input int      InpMaxSpreadPts      = 80;         // Max Spread (points, 0 = disabled)
input int      InpDeviationPts      = 50;         // Max Slippage / Deviation (points)
input int      InpMaxTradesPerDay   = 3;          // Max Trades Per Day (0 = disabled)
input double   InpMaxDailyLossPercent = 3.0;      // Max Daily Loss % (0 = disabled)
input double   InpMaxEquityDrawdownPercent = 10.0; // Max Floating DD % (0 = disabled)
input int      InpCooldownMinutesAfterLoss = 60;  // Pause After Loss (minutes, 0 = disabled)
input int      InpMaxConsecutiveLossesToday = 2;  // Stop After N Daily Losses (0 = disabled)
input ulong    InpMagicNumber       = 123456;     // Magic Number

input group "=== Session Filter ==="
input bool     InpUseSessionFilter  = false;      // Use Trading Session Filter
input int      InpSessionStartHour  = 7;          // Session Start Hour (server time)
input int      InpSessionEndHour    = 20;         // Session End Hour (server time)

input group "=== EMA Filter ==="
input int      InpEMAFast           = 20;         // EMA Fast Period
input int      InpEMASlow           = 50;         // EMA Slow Period

input group "=== Regime Filter ==="
input bool     InpUseADXFilter      = true;       // Use ADX Trend Strength Filter
input ENUM_TIMEFRAMES InpADXTimeframe = PERIOD_M15; // ADX Timeframe
input int      InpADXPeriod         = 14;         // ADX Period
input double   InpMinADX            = 18.0;       // Minimum ADX
input bool     InpUseEMAGapFilter   = true;       // Require EMA Separation
input double   InpMinEMAGapATR      = 0.10;       // Min EMA Gap as ATR Multiple
input int      InpMinATRPts         = 0;          // Min ATR(14) Points (0 = disabled)
input int      InpMaxATRPts         = 0;          // Max ATR(14) Points (0 = disabled)

input group "=== Optimization Scoring ==="
input int      InpMinTesterTrades   = 10;         // Minimum Trades For OnTester Score

input group "=== Impulse Filter ==="
input int      InpImpulseMinBars    = 3;          // Min Impulse Consecutive Bars
input double   InpATRMultiplier     = 1.5;        // Impulse > ATR(14) * X

input group "=== Pullback Filter ==="
input double   InpMaxRetracePercent = 50.0;       // Max Retracement %
input bool     InpUseCandleQuality  = true;       // Use Pullback Candle Quality
input bool     InpRequireCloseBreak = true;       // Confirmation Must Close Beyond PB
input int      InpMaxSetupBars      = 24;         // Expire Setup After N M5 Bars (0 = disabled)

input group "=== High Probability Capitalization ==="
input bool     InpUseSetupQualityFilter = true;   // Use Setup Quality Filter
input double   InpMinSetupQuality       = 62.0;   // Minimum Quality Score (0-100)
input double   InpStrongSetupQuality    = 82.0;   // A-Grade Setup Score (0-100)
input bool     InpUseQualityRiskScaling = false;  // Increase Risk % On A-Grade Setups
input double   InpStrongSetupRiskMultiplier = 1.25; // Max Risk Multiplier On A-Grade Setups
input double   InpMaxQualityRiskPercent = 0.0;    // Max Scaled Risk % (0 = disabled)
input bool     InpUseQualityRRScaling   = true;   // Increase RR On A-Grade Setups
input double   InpStrongSetupRRBoost    = 0.50;   // Max RR Boost On A-Grade Setups

input group "=== Asset Class (Auto-Detect Recommended) ==="
input ENUM_ASSET_CLASS InpAssetClass = AUTO_DETECT; // Asset Class Preset

//--- Indicator Handles
int    g_handleEMA20_M5, g_handleEMA50_M5;
int    g_handleEMA20_M15, g_handleEMA50_M15;
int    g_handleATR;
int    g_handleADX = INVALID_HANDLE;

//--- Indicator Values
double g_ema20_M5, g_ema50_M5, g_ema20_M15, g_ema50_M15;
double g_atr14;
double g_adx;

//--- Asset-Adjusted Globals
ENUM_ASSET_CLASS g_assetClass;
double g_adjATRMult;
int    g_adjSLBufferPts;
double g_adjRetracePct;
double g_minLot;
double g_lotStep;
double g_maxLot;
long   g_tradeStopsLevel;      // in points
double g_tickSize;

//--- State Machine
ENUM_STATE       g_state = STATE_SEARCHING;
ENUM_ORDER_TYPE  g_pendingDirection = ORDER_TYPE_BUY;

//--- Swing Tracking
double   g_swingHigh = 0.0;
double   g_swingLow  = 0.0;
datetime g_swingTime = 0;

//--- Impulse Tracking
double   g_impulseStartPrice = 0.0;
double   g_impulseEndPrice   = 0.0;
double   g_impulseSize       = 0.0;
double   g_impulseMaxBullCandle = 0.0;
double   g_impulseMaxBearCandle = 0.0;
datetime g_impulseStartTime  = 0;

//--- Pullback Tracking
double   g_pullbackHigh = 0.0;
double   g_pullbackLow  = 0.0;
double   g_pullbackMaxBullCandle = 0.0;
double   g_pullbackMaxBearCandle = 0.0;

//--- Consecutive counters
int g_consecutiveBull = 0;
int g_consecutiveBear = 0;
int g_setupBarsAlive  = 0;

//+------------------------------------------------------------------+
//| Helper: Convert string to uppercase (renamed to avoid conflict)  |
//+------------------------------------------------------------------+
string MyStringToUpper(string str)
{
   string out = "";
   for(int i = 0; i < StringLen(str); i++)
   {
      ushort ch = StringGetCharacter(str, i);
      if(ch >= 'a' && ch <= 'z') ch = ch - 32;
      out += ShortToString(ch);
   }
   return out;
}

//+------------------------------------------------------------------+
//| Expert initialization function                                   |
//+------------------------------------------------------------------+
int OnInit()
{
   //--- Create EMA handles for M5
   g_handleEMA20_M5  = iMA(_Symbol, PERIOD_M5,  InpEMAFast, 0, MODE_EMA, PRICE_CLOSE);
   g_handleEMA50_M5  = iMA(_Symbol, PERIOD_M5,  InpEMASlow, 0, MODE_EMA, PRICE_CLOSE);
   g_handleEMA20_M15 = iMA(_Symbol, PERIOD_M15, InpEMAFast, 0, MODE_EMA, PRICE_CLOSE);
   g_handleEMA50_M15 = iMA(_Symbol, PERIOD_M15, InpEMASlow, 0, MODE_EMA, PRICE_CLOSE);
   g_handleATR       = iATR(_Symbol, PERIOD_M5, 14);
   if(InpUseADXFilter)
      g_handleADX    = iADX(_Symbol, InpADXTimeframe, InpADXPeriod);
   
   if(g_handleEMA20_M5  == INVALID_HANDLE || g_handleEMA50_M5  == INVALID_HANDLE ||
       g_handleEMA20_M15 == INVALID_HANDLE || g_handleEMA50_M15 == INVALID_HANDLE ||
       g_handleATR       == INVALID_HANDLE ||
       (InpUseADXFilter && g_handleADX == INVALID_HANDLE))
   {
      Print("Error creating indicator handles");
      return INIT_FAILED;
   }
   
   //--- History check
   if(Bars(_Symbol, PERIOD_M5)  < InpEMASlow + 20 || 
       Bars(_Symbol, PERIOD_M15) < InpEMASlow + 20)
   {
      Print("Not enough history data");
      return INIT_FAILED;
   }
   if(InpUseADXFilter && Bars(_Symbol, InpADXTimeframe) < InpADXPeriod + 20)
   {
      Print("Not enough ADX history data");
      return INIT_FAILED;
   }
   
   //--- Print symbol diagnostics
   Print("=== SYMBOL DIAGNOSTICS ===");
   Print("Symbol: ", _Symbol, " Digits: ", _Digits, " Point: ", DoubleToString(_Point, _Digits));
   Print("Tick Size: ", SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE));
   Print("Min Volume: ", SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN));
   Print("Max Volume: ", SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX));
   Print("Volume Step: ", SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP));
   Print("Trade Stops Level (pts): ", SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL));
   Print("Spread: ", SymbolInfoInteger(_Symbol, SYMBOL_SPREAD));
   
   //--- Apply asset-specific presets
   ApplyAssetPreset();
   
   ResetState();
   Print("EA Initialized. State: SEARCHING | Asset: ", EnumToString(g_assetClass));
   return INIT_SUCCEEDED;
}

//+------------------------------------------------------------------+
//| Expert deinitialization function                                 |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   IndicatorRelease(g_handleEMA20_M5);
   IndicatorRelease(g_handleEMA50_M5);
   IndicatorRelease(g_handleEMA20_M15);
   IndicatorRelease(g_handleEMA50_M15);
   IndicatorRelease(g_handleATR);
   if(g_handleADX != INVALID_HANDLE)
      IndicatorRelease(g_handleADX);
}

//+------------------------------------------------------------------+
//| Custom optimization score: reward smoother, more durable results |
//+------------------------------------------------------------------+
double OnTester()
{
   double profit   = TesterStatistics(STAT_PROFIT);
   double equityDD = TesterStatistics(STAT_EQUITY_DD);
   double pf       = TesterStatistics(STAT_PROFIT_FACTOR);
   double trades   = TesterStatistics(STAT_TRADES);
   
   if(profit <= 0.0 || equityDD <= 0.0 || pf <= 1.0 || trades < InpMinTesterTrades)
      return 0.0;
   
   double recovery = profit / equityDD;
   double cappedPF = MathMin(pf, 3.0);
   
   return recovery * cappedPF * MathSqrt(trades);
}

//+------------------------------------------------------------------+
//| Apply symbol-specific parameter presets                          |
//+------------------------------------------------------------------+
void ApplyAssetPreset()
{
   string sym = MyStringToUpper(_Symbol);
   ENUM_ASSET_CLASS detected = FOREX;
   
   if(StringFind(sym, "XAU") >= 0 || StringFind(sym, "GOLD") >= 0)
      detected = GOLD;
   else if(StringFind(sym, "US30") >= 0 || StringFind(sym, "DJ30") >= 0 || 
           StringFind(sym, "NAS") >= 0  || StringFind(sym, "USTEC") >= 0 || 
           StringFind(sym, "SPX") >= 0  || StringFind(sym, "US500") >= 0 ||
           StringFind(sym, "DE40") >= 0 || StringFind(sym, "UK100") >= 0)
      detected = INDEX;
   
   g_assetClass = (InpAssetClass == AUTO_DETECT) ? detected : InpAssetClass;
   
   //--- Defaults (GOLD behavior = base inputs)
   g_adjATRMult     = InpATRMultiplier;
   g_adjSLBufferPts = InpExtraSLBufferPts;
   g_adjRetracePct  = InpMaxRetracePercent;
   
   switch(g_assetClass)
   {
      case FOREX:
         // Looser filters for smaller forex moves
         g_adjATRMult     = InpATRMultiplier * 0.67;          // ~1.0 if base is 1.5
         g_adjSLBufferPts = (int)MathMax(InpExtraSLBufferPts * 0.5, 10.0);
         g_adjRetracePct  = 61.8;                             // Allow deeper PB
         Print("PRESET FOREX: ATRx", DoubleToString(g_adjATRMult,2), 
               " SLBuf=", g_adjSLBufferPts, " Retrace=61.8%");
         break;
         
      case INDEX:
         // Indices need larger buffers and minimum lot compliance
         g_adjSLBufferPts = (int)MathMax(InpExtraSLBufferPts * 5.0, 500.0);
         Print("PRESET INDEX: SLBuf=", g_adjSLBufferPts, " (ensure Lot>=0.1 or 1.0)");
         break;
         
      case GOLD:
         Print("PRESET GOLD: using base inputs (optimal for XAUUSD)");
         break;
   }
   
   //--- Hard symbol constraints
   g_minLot          = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   g_lotStep         = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   g_maxLot          = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   g_tradeStopsLevel = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL);
   g_tickSize        = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   
   if(g_tickSize <= 0) g_tickSize = _Point; // Fallback
}

//+------------------------------------------------------------------+
//| Expert tick function                                             |
//+------------------------------------------------------------------+
void OnTick()
{
   //--- Only process on confirmed new M5 bar
   static datetime lastBarTime = 0;
   datetime currentBarTime = iTime(_Symbol, PERIOD_M5, 0);
   if(currentBarTime == lastBarTime) return;
   lastBarTime = currentBarTime;
   
   //--- Update indicators
   if(!UpdateIndicators()) return;

   //--- Expire old setups so a late breakout does not use stale pullback levels
   if(g_state != STATE_SEARCHING)
   {
      g_setupBarsAlive++;
      if(InpMaxSetupBars > 0 && g_setupBarsAlive > InpMaxSetupBars)
      {
         Print("SETUP EXPIRED after ", g_setupBarsAlive, " M5 bars. Resetting.");
         ResetState();
         return;
      }
   }
    
   //--- One trade at a time
   if(HasOpenPosition()) return;

   //--- Do not begin new setups outside the chosen session
   if(g_state == STATE_SEARCHING && !IsTradingSessionOpen()) return;
    
   //--- State Machine
   switch(g_state)
   {
      case STATE_SEARCHING:            ProcessSearching();      break;
      case STATE_IMPULSE:              ProcessImpulse();        break;
      case STATE_PULLBACK:             ProcessPullback();       break;
      case STATE_WAITING_CONFIRMATION: ProcessConfirmation();   break;
   }
}

//+------------------------------------------------------------------+
//| Update all indicator values                                      |
//+------------------------------------------------------------------+
bool UpdateIndicators()
{
   double ema20_m5[1], ema50_m5[1], ema20_m15[1], ema50_m15[1], atr[1], adx[1];
   
   if(CopyBuffer(g_handleEMA20_M5,  0, 1, 1, ema20_m5)  != 1) return false;
   if(CopyBuffer(g_handleEMA50_M5,  0, 1, 1, ema50_m5)  != 1) return false;
   if(CopyBuffer(g_handleEMA20_M15, 0, 1, 1, ema20_m15) != 1) return false;
   if(CopyBuffer(g_handleEMA50_M15, 0, 1, 1, ema50_m15) != 1) return false;
   if(CopyBuffer(g_handleATR,       0, 1, 1, atr)       != 1) return false;
   if(InpUseADXFilter && CopyBuffer(g_handleADX, 0, 1, 1, adx) != 1) return false;
   
   g_ema20_M5  = ema20_m5[0];
   g_ema50_M5  = ema50_m5[0];
   g_ema20_M15 = ema20_m15[0];
   g_ema50_M15 = ema50_m15[0];
   g_atr14     = atr[0];
   if(InpUseADXFilter)
      g_adx = adx[0];
   else
      g_adx = 0.0;
   
   return true;
}

//+------------------------------------------------------------------+
//| EMA Trend Filters                                                |
//+------------------------------------------------------------------+
bool IsUptrendM5()  { double c = iClose(_Symbol, PERIOD_M5, 1);  return (c > g_ema20_M5  && g_ema20_M5  > g_ema50_M5);  }
bool IsDowntrendM5()  { double c = iClose(_Symbol, PERIOD_M5, 1);  return (c < g_ema20_M5  && g_ema20_M5  < g_ema50_M5);  }
bool IsUptrendM15() { double c = iClose(_Symbol, PERIOD_M15, 1); return (c > g_ema20_M15 && g_ema20_M15 > g_ema50_M15); }
bool IsDowntrendM15() { double c = iClose(_Symbol, PERIOD_M15, 1); return (c < g_ema20_M15 && g_ema20_M15 < g_ema50_M15); }

bool IsTradeDirectionAllowed(ENUM_ORDER_TYPE direction)
{
   if(InpTradeDirection == TRADE_BOTH) return true;
   if(InpTradeDirection == TRADE_BUY_ONLY && direction == ORDER_TYPE_BUY) return true;
   if(InpTradeDirection == TRADE_SELL_ONLY && direction == ORDER_TYPE_SELL) return true;
   return false;
}

bool IsRegimeOK(ENUM_ORDER_TYPE direction)
{
   if(!IsTradeDirectionAllowed(direction)) return false;
   
   double atrPts = g_atr14 / _Point;
   if(InpMinATRPts > 0 && atrPts < InpMinATRPts) return false;
   if(InpMaxATRPts > 0 && atrPts > InpMaxATRPts) return false;
   
   if(InpUseADXFilter && g_adx < InpMinADX) return false;
   
   if(InpUseEMAGapFilter && InpMinEMAGapATR > 0.0)
   {
      double minGap = g_atr14 * InpMinEMAGapATR;
      double gapM5  = MathAbs(g_ema20_M5 - g_ema50_M5);
      double gapM15 = MathAbs(g_ema20_M15 - g_ema50_M15);
      
      if(gapM5 < minGap || gapM15 < minGap)
         return false;
   }
   
   return true;
}

//+------------------------------------------------------------------+
//| 3-Bar Fractal Swing Detection (confirmed bars)                   |
//+------------------------------------------------------------------+
bool IsBullishSwingLow(int idx)
{
   double low0 = iLow(_Symbol, PERIOD_M5, idx);
   double low1 = iLow(_Symbol, PERIOD_M5, idx + 1);
   double low2 = iLow(_Symbol, PERIOD_M5, idx + 2);
   return (low1 < low0 && low1 < low2);
}

bool IsBearishSwingHigh(int idx)
{
   double high0 = iHigh(_Symbol, PERIOD_M5, idx);
   double high1 = iHigh(_Symbol, PERIOD_M5, idx + 1);
   double high2 = iHigh(_Symbol, PERIOD_M5, idx + 2);
   return (high1 > high0 && high1 > high2);
}

//+------------------------------------------------------------------+
//| Candle helpers                                                   |
//+------------------------------------------------------------------+
bool   IsBullishCandle(int idx) { return iClose(_Symbol, PERIOD_M5, idx) > iOpen(_Symbol, PERIOD_M5, idx); }
bool   IsBearishCandle(int idx) { return iClose(_Symbol, PERIOD_M5, idx) < iOpen(_Symbol, PERIOD_M5, idx); }
double CandleBodySize(int idx)  { return MathAbs(iClose(_Symbol, PERIOD_M5, idx) - iOpen(_Symbol, PERIOD_M5, idx)); }

double ClampDouble(double value, double minValue, double maxValue)
{
   if(value < minValue) return minValue;
   if(value > maxValue) return maxValue;
   return value;
}

string DirectionLabel(ENUM_ORDER_TYPE direction)
{
   return (direction == ORDER_TYPE_BUY) ? "BUY" : "SELL";
}

double SetupQualityActivation(double setupQuality)
{
   double strongScore = ClampDouble(InpStrongSetupQuality, 0.0, 100.0);
   if(setupQuality < strongScore)
      return 0.0;
   
   double room = MathMax(1.0, 100.0 - strongScore);
   return 0.5 + 0.5 * ClampDouble((setupQuality - strongScore) / room, 0.0, 1.0);
}

double EffectiveRiskPercent(double setupQuality)
{
   double baseRisk = InpRiskPercent;
   double riskPercent = baseRisk;
   bool scaled = false;
   
   if(InpUseQualityRiskScaling)
   {
      double activation = SetupQualityActivation(setupQuality);
      if(activation > 0.0)
      {
         double maxMultiplier = MathMax(1.0, InpStrongSetupRiskMultiplier);
         riskPercent *= 1.0 + ((maxMultiplier - 1.0) * activation);
         scaled = true;
      }
   }
   
   if(scaled && InpMaxQualityRiskPercent > 0.0)
      riskPercent = MathMin(riskPercent, MathMax(baseRisk, InpMaxQualityRiskPercent));
   
   return riskPercent;
}

double EffectiveRiskReward(double setupQuality)
{
   double riskReward = InpRiskReward;
   
   if(InpUseQualityRRScaling)
   {
      double activation = SetupQualityActivation(setupQuality);
      if(activation > 0.0)
         riskReward += MathMax(0.0, InpStrongSetupRRBoost) * activation;
   }
   
   return riskReward;
}

double SetupRetracePercent(ENUM_ORDER_TYPE direction)
{
   if(g_impulseSize <= 0.0)
      return 100.0;
   
   double retrace = 0.0;
   if(direction == ORDER_TYPE_BUY)
      retrace = g_impulseEndPrice - g_pullbackLow;
   else
      retrace = g_pullbackHigh - g_impulseEndPrice;
   
   return ClampDouble((retrace / g_impulseSize) * 100.0, 0.0, 100.0);
}

double SetupQualityScore(ENUM_ORDER_TYPE direction, double closePrice, double breakLevel)
{
   double score = 0.0;
   double atr = (g_atr14 > 0.0) ? g_atr14 : _Point;
   if(atr <= 0.0) atr = 0.00001;
   
   double minImpulseATR = MathMax(g_adjATRMult, 0.10);
   double impulseATR = g_impulseSize / atr;
   score += 20.0 * ClampDouble(impulseATR / (minImpulseATR * 2.0), 0.0, 1.0);
   
   if(InpUseADXFilter && InpMinADX > 0.0)
   {
      double adxRange = MathMax(InpMinADX * 0.75, 1.0);
      double adxQuality = 0.50 + 0.50 * ClampDouble((g_adx - InpMinADX) / adxRange, 0.0, 1.0);
      score += 20.0 * adxQuality;
   }
   else
   {
      score += 10.0;
   }
   
   if(InpUseEMAGapFilter && InpMinEMAGapATR > 0.0 && g_atr14 > 0.0)
   {
      double minGap = g_atr14 * InpMinEMAGapATR;
      double gapM5 = MathAbs(g_ema20_M5 - g_ema50_M5);
      double gapM15 = MathAbs(g_ema20_M15 - g_ema50_M15);
      double gapQuality = MathMin(gapM5, gapM15) / MathMax(minGap, _Point);
      score += 15.0 * ClampDouble(gapQuality / 2.0, 0.50, 1.0);
   }
   else
   {
      score += 8.0;
   }
   
   double retrace = SetupRetracePercent(direction);
   double maxRetrace = MathMax(g_adjRetracePct, 1.0);
   double pullbackQuality = 0.0;
   
   if(retrace <= 0.0)
      pullbackQuality = 0.25;
   else if(retrace <= 15.0)
      pullbackQuality = 0.55 + 0.25 * (retrace / 15.0);
   else if(retrace <= 38.2)
      pullbackQuality = 0.80 + 0.20 * ((retrace - 15.0) / 23.2);
   else
      pullbackQuality = 1.0 - 0.45 * ClampDouble((retrace - 38.2) / MathMax(maxRetrace - 38.2, 1.0), 0.0, 1.0);
   
   score += 20.0 * ClampDouble(pullbackQuality, 0.0, 1.0);
   
   double impulseMaxCandle = (direction == ORDER_TYPE_BUY) ? g_impulseMaxBullCandle : g_impulseMaxBearCandle;
   double pullbackMaxAdverse = (direction == ORDER_TYPE_BUY) ? g_pullbackMaxBearCandle : g_pullbackMaxBullCandle;
   double candleQuality = 0.50;
   
   if(impulseMaxCandle > 0.0)
   {
      if(pullbackMaxAdverse <= 0.0)
         candleQuality = 1.0;
      else
         candleQuality = 0.40 + 0.60 * (1.0 - ClampDouble(pullbackMaxAdverse / impulseMaxCandle, 0.0, 1.0));
   }
   
   score += 15.0 * ClampDouble(candleQuality, 0.0, 1.0);
   
   double breakDistance = MathAbs(closePrice - breakLevel);
   double body = CandleBodySize(1);
   double breakQuality = ClampDouble(breakDistance / MathMax(atr * 0.25, _Point), 0.0, 1.0);
   double bodyQuality = ClampDouble(body / MathMax(atr * 0.45, _Point), 0.0, 1.0);
   score += 10.0 * ((0.60 * breakQuality) + (0.40 * bodyQuality));
   
   return ClampDouble(score, 0.0, 100.0);
}

bool IsSetupQualityTradable(ENUM_ORDER_TYPE direction, double closePrice, double breakLevel, double &setupQuality)
{
   setupQuality = SetupQualityScore(direction, closePrice, breakLevel);
   
   if(!InpUseSetupQualityFilter)
      return true;
   
   double minQuality = ClampDouble(InpMinSetupQuality, 0.0, 100.0);
   if(setupQuality + 0.000001 < minQuality)
   {
      Print("SETUP QUALITY REJECTED (", DirectionLabel(direction), "): score=",
            DoubleToString(setupQuality, 1), " < min=", DoubleToString(minQuality, 1),
            " | retrace=", DoubleToString(SetupRetracePercent(direction), 1), "%");
      return false;
   }
   
   return true;
}

//+------------------------------------------------------------------+
//| STATE: Searching                                                 |
//+------------------------------------------------------------------+
void ProcessSearching()
{
   if(IsUptrendM5() && IsUptrendM15() && IsRegimeOK(ORDER_TYPE_BUY))
   {
      if(IsBullishSwingLow(1))
      {
         g_swingLow  = iLow(_Symbol, PERIOD_M5, 2);
         g_swingHigh = iHigh(_Symbol, PERIOD_M5, 1);
          g_swingTime = iTime(_Symbol, PERIOD_M5, 2);
          g_pendingDirection = ORDER_TYPE_BUY;
          ResetImpulseTracking();
          g_setupBarsAlive = 0;
          g_state = STATE_IMPULSE;
          Print("BULL SWING LOW at ", DoubleToString(g_swingLow, _Digits), " | Transition -> IMPULSE");
      }
   }
   else if(IsDowntrendM5() && IsDowntrendM15() && IsRegimeOK(ORDER_TYPE_SELL))
   {
      if(IsBearishSwingHigh(1))
      {
         g_swingHigh = iHigh(_Symbol, PERIOD_M5, 2);
         g_swingLow  = iLow(_Symbol, PERIOD_M5, 1);
          g_swingTime = iTime(_Symbol, PERIOD_M5, 2);
          g_pendingDirection = ORDER_TYPE_SELL;
          ResetImpulseTracking();
          g_setupBarsAlive = 0;
          g_state = STATE_IMPULSE;
          Print("BEAR SWING HIGH at ", DoubleToString(g_swingHigh, _Digits), " | Transition -> IMPULSE");
      }
   }
}

//+------------------------------------------------------------------+
//| STATE: Impulse                                                   |
//+------------------------------------------------------------------+
void ProcessImpulse()
{
   //--- Trend alignment guard
   if(g_pendingDirection == ORDER_TYPE_BUY && (!IsUptrendM5() || !IsUptrendM15() || !IsRegimeOK(ORDER_TYPE_BUY)))  { ResetState(); return; }
   if(g_pendingDirection == ORDER_TYPE_SELL && (!IsDowntrendM5() || !IsDowntrendM15() || !IsRegimeOK(ORDER_TYPE_SELL))) { ResetState(); return; }
   
   double high1 = iHigh(_Symbol, PERIOD_M5, 1);
   double low1  = iLow(_Symbol, PERIOD_M5, 1);
   
   if(g_pendingDirection == ORDER_TYPE_BUY)
   {
      if(IsBullishCandle(1))
      {
         g_consecutiveBull++;
         double body = CandleBodySize(1);
         if(body > g_impulseMaxBullCandle) g_impulseMaxBullCandle = body;
      }
      else { g_consecutiveBull = 0; g_impulseMaxBullCandle = 0; }
      
      if(g_consecutiveBull >= InpImpulseMinBars && high1 > g_swingHigh)
      {
         g_impulseStartPrice = g_swingLow;
         g_impulseEndPrice   = high1;
         g_impulseSize       = high1 - g_impulseStartPrice;
         g_impulseStartTime  = iTime(_Symbol, PERIOD_M5, 1);
         
         //--- ATR Filter (asset-adjusted)
         if(g_impulseSize < g_atr14 * g_adjATRMult)
         {
            Print("IMPULSE REJECTED (BUY): size=", DoubleToString(g_impulseSize,_Digits),
                  " < ATR*", DoubleToString(g_adjATRMult,2), "=", DoubleToString(g_atr14*g_adjATRMult,_Digits));
            ResetState(); return;
         }
         
         InitPullbackTracking(high1, low1);
         g_state = STATE_PULLBACK;
         Print("BULL IMPULSE confirmed. Size=", DoubleToString(g_impulseSize,_Digits), " | -> PULLBACK");
      }
   }
   else // SELL
   {
      if(IsBearishCandle(1))
      {
         g_consecutiveBear++;
         double body = CandleBodySize(1);
         if(body > g_impulseMaxBearCandle) g_impulseMaxBearCandle = body;
      }
      else { g_consecutiveBear = 0; g_impulseMaxBearCandle = 0; }
      
      if(g_consecutiveBear >= InpImpulseMinBars && low1 < g_swingLow)
      {
         g_impulseStartPrice = g_swingHigh;
         g_impulseEndPrice   = low1;
         g_impulseSize       = g_impulseStartPrice - low1;
         g_impulseStartTime  = iTime(_Symbol, PERIOD_M5, 1);
         
         //--- ATR Filter
         if(g_impulseSize < g_atr14 * g_adjATRMult)
         {
            Print("IMPULSE REJECTED (SELL): size=", DoubleToString(g_impulseSize,_Digits),
                  " < ATR*", DoubleToString(g_adjATRMult,2), "=", DoubleToString(g_atr14*g_adjATRMult,_Digits));
            ResetState(); return;
         }
         
         InitPullbackTracking(high1, low1);
         g_state = STATE_PULLBACK;
         Print("BEAR IMPULSE confirmed. Size=", DoubleToString(g_impulseSize,_Digits), " | -> PULLBACK");
      }
   }
}

//+------------------------------------------------------------------+
//| STATE: Pullback                                                  |
//+------------------------------------------------------------------+
void ProcessPullback()
{
   //--- Trend guard
   if(g_pendingDirection == ORDER_TYPE_BUY && (!IsUptrendM5() || !IsUptrendM15() || !IsRegimeOK(ORDER_TYPE_BUY)))  { ResetState(); return; }
   if(g_pendingDirection == ORDER_TYPE_SELL && (!IsDowntrendM5() || !IsDowntrendM15() || !IsRegimeOK(ORDER_TYPE_SELL))) { ResetState(); return; }
   
   double high1 = iHigh(_Symbol, PERIOD_M5, 1);
   double low1  = iLow(_Symbol, PERIOD_M5, 1);
   
   if(g_pendingDirection == ORDER_TYPE_BUY)
   {
      if(high1 > g_pullbackHigh) g_pullbackHigh = high1;
      if(low1  < g_pullbackLow)  g_pullbackLow  = low1;
      
      if(IsBearishCandle(1))
      {
         double body = CandleBodySize(1);
         if(body > g_pullbackMaxBearCandle) g_pullbackMaxBearCandle = body;
      }
      
      //--- Retracement filter (asset-adjusted)
      double maxAllowedLow = g_impulseEndPrice - (g_impulseSize * g_adjRetracePct / 100.0);
      if(low1 < maxAllowedLow)
      {
         Print("PULLBACK TOO DEEP (BUY): low=", DoubleToString(low1,_Digits),
               " limit=", DoubleToString(maxAllowedLow,_Digits));
         ResetState(); return;
      }
      
      //--- Confirmation candle ends pullback
      if(IsBullishCandle(1))
      {
         if(InpUseCandleQuality && g_pullbackMaxBearCandle >= g_impulseMaxBullCandle)
         {
            Print("PULLBACK REJECTED (BUY): bear PB candle >= bull impulse candle");
            ResetState(); return;
         }
         g_state = STATE_WAITING_CONFIRMATION;
         Print("BULL PULLBACK valid. Waiting break of ", DoubleToString(g_pullbackHigh,_Digits));
      }
   }
   else // SELL
   {
      if(high1 > g_pullbackHigh) g_pullbackHigh = high1;
      if(low1  < g_pullbackLow)  g_pullbackLow  = low1;
      
      if(IsBullishCandle(1))
      {
         double body = CandleBodySize(1);
         if(body > g_pullbackMaxBullCandle) g_pullbackMaxBullCandle = body;
      }
      
      //--- Retracement filter
      double maxAllowedHigh = g_impulseEndPrice + (g_impulseSize * g_adjRetracePct / 100.0);
      if(high1 > maxAllowedHigh)
      {
         Print("PULLBACK TOO DEEP (SELL): high=", DoubleToString(high1,_Digits),
               " limit=", DoubleToString(maxAllowedHigh,_Digits));
         ResetState(); return;
      }
      
      if(IsBearishCandle(1))
      {
         if(InpUseCandleQuality && g_pullbackMaxBullCandle >= g_impulseMaxBearCandle)
         {
            Print("PULLBACK REJECTED (SELL): bull PB candle >= bear impulse candle");
            ResetState(); return;
         }
         g_state = STATE_WAITING_CONFIRMATION;
         Print("BEAR PULLBACK valid. Waiting break of ", DoubleToString(g_pullbackLow,_Digits));
      }
   }
}

//+------------------------------------------------------------------+
//| STATE: Waiting Confirmation Break                                |
//+------------------------------------------------------------------+
void ProcessConfirmation()
{
   //--- Trend guard
   if(g_pendingDirection == ORDER_TYPE_BUY && (!IsUptrendM5() || !IsUptrendM15() || !IsRegimeOK(ORDER_TYPE_BUY)))  { ResetState(); return; }
   if(g_pendingDirection == ORDER_TYPE_SELL && (!IsDowntrendM5() || !IsDowntrendM15() || !IsRegimeOK(ORDER_TYPE_SELL))) { ResetState(); return; }
   
   double high1  = iHigh(_Symbol, PERIOD_M5, 1);
   double low1   = iLow(_Symbol, PERIOD_M5, 1);
   double close1 = iClose(_Symbol, PERIOD_M5, 1);
   
   if(g_pendingDirection == ORDER_TYPE_BUY)
   {
      double maxAllowedLow = g_impulseEndPrice - (g_impulseSize * g_adjRetracePct / 100.0);
      if(low1 < maxAllowedLow)
      {
         Print("CONFIRMATION INVALIDATED (BUY): low=", DoubleToString(low1,_Digits),
               " limit=", DoubleToString(maxAllowedLow,_Digits));
         ResetState(); return;
      }
      
      double breakLevel = g_pullbackHigh;
      if(low1 < g_pullbackLow) g_pullbackLow = low1;
      
       if(IsBullishCandle(1) && BreaksConfirmationLevel(true, high1, close1, breakLevel))
       {
          if(!CanOpenNewTrade()) { ResetState(); return; }
          double setupQuality = 0.0;
          if(!IsSetupQualityTradable(ORDER_TYPE_BUY, close1, breakLevel, setupQuality)) { ResetState(); return; }
          
          double sl = g_pullbackLow - (g_adjSLBufferPts * _Point);
          double tp = 0.0;
           
          if(ExecuteOrder(ORDER_TYPE_BUY, close1, sl, tp, setupQuality))
             Print(">>> BUY SIGNAL EXECUTED. Signal close=", DoubleToString(close1,_Digits),
                   " Quality=", DoubleToString(setupQuality, 1));
          ResetState();
       }
   }
   else // SELL
   {
      double maxAllowedHigh = g_impulseEndPrice + (g_impulseSize * g_adjRetracePct / 100.0);
      if(high1 > maxAllowedHigh)
      {
         Print("CONFIRMATION INVALIDATED (SELL): high=", DoubleToString(high1,_Digits),
               " limit=", DoubleToString(maxAllowedHigh,_Digits));
         ResetState(); return;
      }
      
      double breakLevel = g_pullbackLow;
      if(high1 > g_pullbackHigh) g_pullbackHigh = high1;
      
       if(IsBearishCandle(1) && BreaksConfirmationLevel(false, low1, close1, breakLevel))
       {
          if(!CanOpenNewTrade()) { ResetState(); return; }
          double setupQuality = 0.0;
          if(!IsSetupQualityTradable(ORDER_TYPE_SELL, close1, breakLevel, setupQuality)) { ResetState(); return; }
          
          double sl = g_pullbackHigh + (g_adjSLBufferPts * _Point);
          double tp = 0.0;
           
          if(ExecuteOrder(ORDER_TYPE_SELL, close1, sl, tp, setupQuality))
             Print(">>> SELL SIGNAL EXECUTED. Signal close=", DoubleToString(close1,_Digits),
                   " Quality=", DoubleToString(setupQuality, 1));
          ResetState();
       }
   }
}

//+------------------------------------------------------------------+
//| Price and volume helpers                                         |
//+------------------------------------------------------------------+
double NormalizePrice(double price)
{
   if(g_tickSize <= 0.0) return NormalizeDouble(price, _Digits);
   return NormalizeDouble(MathRound(price / g_tickSize) * g_tickSize, _Digits);
}

int VolumeDigitsFromStep(double step)
{
   int digits = 0;
   double scaled = step;
   
   while(digits < 8 && MathAbs(scaled - MathRound(scaled)) > 0.00000001)
   {
      scaled *= 10.0;
      digits++;
   }
   return digits;
}

double NormalizeVolume(double volume)
{
   if(volume <= 0.0) return 0.0;
   
   double step = g_lotStep;
   if(step <= 0.0) step = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   if(step <= 0.0) step = 0.01;
   
   int digits = VolumeDigitsFromStep(step);
   double normalized = MathFloor((volume + step * 0.000001) / step) * step;
   return NormalizeDouble(normalized, digits);
}

double CalculateOrderVolume(double entryPrice, double sl, double setupQuality)
{
   if(!InpUseRiskPercent)
      return InpLotSize;
   
   double riskPercent = EffectiveRiskPercent(setupQuality);
   if(riskPercent <= 0.0)
   {
      Print("Invalid effective Risk % Per Trade: ", riskPercent);
      return 0.0;
   }
   
   double priceRisk = MathAbs(entryPrice - sl);
   double tickValue = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   double tickSize  = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   
   if(tickSize <= 0.0) tickSize = g_tickSize;
   if(tickSize <= 0.0) tickSize = _Point;
   
   if(priceRisk <= 0.0 || tickValue <= 0.0)
   {
      Print("Unable to calculate risk-based volume. Price risk=", DoubleToString(priceRisk, _Digits),
            " Tick value=", DoubleToString(tickValue, 8));
      return 0.0;
   }
   
   double moneyRisk = AccountInfoDouble(ACCOUNT_EQUITY) * (riskPercent / 100.0);
   double moneyRiskPerLot = (priceRisk / tickSize) * tickValue;
   
   if(moneyRisk <= 0.0 || moneyRiskPerLot <= 0.0)
   {
      Print("Unable to calculate risk-based volume. Money risk=", DoubleToString(moneyRisk, 2),
            " Risk per lot=", DoubleToString(moneyRiskPerLot, 2));
      return 0.0;
   }
   
   return moneyRisk / moneyRiskPerLot;
}

double MoneyRiskForVolume(double volume, double entryPrice, double sl)
{
   double priceRisk = MathAbs(entryPrice - sl);
   double tickValue = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   double tickSize  = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   
   if(tickSize <= 0.0) tickSize = g_tickSize;
   if(tickSize <= 0.0) tickSize = _Point;
   
   if(volume <= 0.0 || priceRisk <= 0.0 || tickValue <= 0.0 || tickSize <= 0.0)
      return 0.0;
   
   return (priceRisk / tickSize) * tickValue * volume;
}

bool IsPerTradeRiskOK(double volume, double entryPrice, double sl)
{
   if(InpMaxRiskPercentPerTrade <= 0.0)
      return true;
   
   double equity = AccountInfoDouble(ACCOUNT_EQUITY);
   if(equity <= 0.0)
   {
      Print("Trade blocked: invalid account equity for risk check");
      return false;
   }
   
   double riskMoney = MoneyRiskForVolume(volume, entryPrice, sl);
   if(riskMoney <= 0.0)
   {
      Print("Trade blocked: unable to calculate trade risk");
      return false;
   }
   
   double riskPercent = (riskMoney / equity) * 100.0;
   if(riskPercent > InpMaxRiskPercentPerTrade + 0.000001)
   {
      Print("Trade blocked: risk ", DoubleToString(riskPercent, 2),
            "% > max ", DoubleToString(InpMaxRiskPercentPerTrade, 2),
            "% | Money risk=", DoubleToString(riskMoney, 2));
      return false;
   }
   
   return true;
}

//+------------------------------------------------------------------+
//| Trade permission filters                                         |
//+------------------------------------------------------------------+
bool IsSpreadOK()
{
   if(InpMaxSpreadPts <= 0) return true;
   
   long spread = SymbolInfoInteger(_Symbol, SYMBOL_SPREAD);
   if(spread <= 0)
   {
      double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
      double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
      if(ask > 0.0 && bid > 0.0)
         spread = (long)MathRound((ask - bid) / _Point);
   }
   
   if(spread > InpMaxSpreadPts)
   {
      Print("Trade blocked: spread ", spread, " pts > max ", InpMaxSpreadPts, " pts");
      return false;
   }
   return true;
}

bool IsTradingSessionOpen()
{
   if(!InpUseSessionFilter) return true;
   
   int startHour = (int)MathMax(0, MathMin(23, InpSessionStartHour));
   int endHour   = (int)MathMax(0, MathMin(23, InpSessionEndHour));
   
   if(startHour == endHour) return true;
   
   MqlDateTime tm;
   TimeToStruct(TimeCurrent(), tm);
   int hour = tm.hour;
   
   if(startHour < endHour)
      return (hour >= startHour && hour < endHour);
   
   return (hour >= startHour || hour < endHour);
}

datetime TodayStart()
{
   MqlDateTime tm;
   TimeToStruct(TimeCurrent(), tm);
   tm.hour = 0;
   tm.min  = 0;
   tm.sec  = 0;
   return StructToTime(tm);
}

int CountTodayEntries()
{
   if(!HistorySelect(TodayStart(), TimeCurrent()))
      return 0;
   
   int count = 0;
   int total = HistoryDealsTotal();
   
   for(int i = 0; i < total; i++)
   {
      ulong deal = HistoryDealGetTicket(i);
      if(deal == 0) continue;
      if(HistoryDealGetString(deal, DEAL_SYMBOL) != _Symbol) continue;
      if((ulong)HistoryDealGetInteger(deal, DEAL_MAGIC) != InpMagicNumber) continue;
      
      ENUM_DEAL_ENTRY entry = (ENUM_DEAL_ENTRY)HistoryDealGetInteger(deal, DEAL_ENTRY);
      if(entry == DEAL_ENTRY_IN || entry == DEAL_ENTRY_INOUT)
         count++;
   }
   return count;
}

double TodayNetProfit()
{
   if(!HistorySelect(TodayStart(), TimeCurrent()))
      return 0.0;
   
   double profit = 0.0;
   int total = HistoryDealsTotal();
   
   for(int i = 0; i < total; i++)
   {
      ulong deal = HistoryDealGetTicket(i);
      if(deal == 0) continue;
      if(HistoryDealGetString(deal, DEAL_SYMBOL) != _Symbol) continue;
      if((ulong)HistoryDealGetInteger(deal, DEAL_MAGIC) != InpMagicNumber) continue;
      
      profit += HistoryDealGetDouble(deal, DEAL_PROFIT);
      profit += HistoryDealGetDouble(deal, DEAL_COMMISSION);
      profit += HistoryDealGetDouble(deal, DEAL_SWAP);
   }
   return profit;
}

bool IsExitDeal(ENUM_DEAL_ENTRY entry)
{
   return (entry == DEAL_ENTRY_OUT || entry == DEAL_ENTRY_INOUT || entry == DEAL_ENTRY_OUT_BY);
}

double DealNetProfit(ulong deal)
{
   return HistoryDealGetDouble(deal, DEAL_PROFIT) +
          HistoryDealGetDouble(deal, DEAL_COMMISSION) +
          HistoryDealGetDouble(deal, DEAL_SWAP);
}

datetime LastLosingDealTime()
{
   datetime fromTime = TimeCurrent() - 14 * 86400;
   if(!HistorySelect(fromTime, TimeCurrent()))
      return 0;
   
   datetime lastLossTime = 0;
   int total = HistoryDealsTotal();
   
   for(int i = 0; i < total; i++)
   {
      ulong deal = HistoryDealGetTicket(i);
      if(deal == 0) continue;
      if(HistoryDealGetString(deal, DEAL_SYMBOL) != _Symbol) continue;
      if((ulong)HistoryDealGetInteger(deal, DEAL_MAGIC) != InpMagicNumber) continue;
      
      ENUM_DEAL_ENTRY entry = (ENUM_DEAL_ENTRY)HistoryDealGetInteger(deal, DEAL_ENTRY);
      if(!IsExitDeal(entry)) continue;
      
      if(DealNetProfit(deal) < 0.0)
      {
         datetime dealTime = (datetime)HistoryDealGetInteger(deal, DEAL_TIME);
         if(dealTime > lastLossTime)
            lastLossTime = dealTime;
      }
   }
   return lastLossTime;
}

bool LossCooldownActive()
{
   if(InpCooldownMinutesAfterLoss <= 0) return false;
   
   datetime lastLossTime = LastLosingDealTime();
   if(lastLossTime <= 0) return false;
   
   long cooldownSeconds = (long)InpCooldownMinutesAfterLoss * 60;
   long elapsedSeconds = (long)(TimeCurrent() - lastLossTime);
   
   if(elapsedSeconds < cooldownSeconds)
   {
      Print("Trade blocked: loss cooldown active. Minutes left=",
            (cooldownSeconds - elapsedSeconds + 59) / 60);
      return true;
   }
   return false;
}

int ConsecutiveLossesToday()
{
   if(!HistorySelect(TodayStart(), TimeCurrent()))
      return 0;
   
   int losses = 0;
   
   for(int i = HistoryDealsTotal() - 1; i >= 0; i--)
   {
      ulong deal = HistoryDealGetTicket(i);
      if(deal == 0) continue;
      if(HistoryDealGetString(deal, DEAL_SYMBOL) != _Symbol) continue;
      if((ulong)HistoryDealGetInteger(deal, DEAL_MAGIC) != InpMagicNumber) continue;
      
      ENUM_DEAL_ENTRY entry = (ENUM_DEAL_ENTRY)HistoryDealGetInteger(deal, DEAL_ENTRY);
      if(!IsExitDeal(entry)) continue;
      
      double pnl = DealNetProfit(deal);
      if(pnl < 0.0)
         losses++;
      else if(pnl > 0.0)
         break;
   }
   
   return losses;
}

bool DailyLossLimitHit()
{
   if(InpMaxDailyLossPercent <= 0.0) return false;
   
   double lossLimit = AccountInfoDouble(ACCOUNT_BALANCE) * (InpMaxDailyLossPercent / 100.0);
   double todayPnL = TodayNetProfit();
   
   if(lossLimit > 0.0 && todayPnL <= -lossLimit)
   {
      Print("Trade blocked: daily loss limit hit. Today P/L=", DoubleToString(todayPnL, 2),
            " Limit=", DoubleToString(-lossLimit, 2));
      return true;
   }
   return false;
}

bool EquityDrawdownLimitHit()
{
   if(InpMaxEquityDrawdownPercent <= 0.0) return false;
   
   double balance = AccountInfoDouble(ACCOUNT_BALANCE);
   double equity  = AccountInfoDouble(ACCOUNT_EQUITY);
   if(balance <= 0.0 || equity <= 0.0) return false;
   
   double drawdownPercent = ((balance - equity) / balance) * 100.0;
   if(drawdownPercent >= InpMaxEquityDrawdownPercent)
   {
      Print("Trade blocked: equity drawdown ", DoubleToString(drawdownPercent, 2),
            "% >= max ", DoubleToString(InpMaxEquityDrawdownPercent, 2), "%");
      return true;
   }
   return false;
}

bool CanOpenNewTrade()
{
   if(!IsTradingSessionOpen())
   {
      Print("Trade blocked: outside session window");
      return false;
   }
   
   if(!IsSpreadOK()) return false;
   
   if(EquityDrawdownLimitHit()) return false;
   
   if(LossCooldownActive()) return false;
   
   if(InpMaxConsecutiveLossesToday > 0)
   {
      int losses = ConsecutiveLossesToday();
      if(losses >= InpMaxConsecutiveLossesToday)
      {
         Print("Trade blocked: consecutive loss limit reached (", losses, "/",
               InpMaxConsecutiveLossesToday, ")");
         return false;
      }
   }
   
   if(InpMaxTradesPerDay > 0)
   {
      int tradesToday = CountTodayEntries();
      if(tradesToday >= InpMaxTradesPerDay)
      {
         Print("Trade blocked: daily trade limit reached (", tradesToday, "/", InpMaxTradesPerDay, ")");
         return false;
      }
   }
   
   if(DailyLossLimitHit()) return false;
   
   return true;
}

bool BreaksConfirmationLevel(bool isBuy, double wickExtreme, double closePrice, double level)
{
   if(InpRequireCloseBreak)
      return isBuy ? (closePrice > level) : (closePrice < level);
   
   return isBuy ? (wickExtreme > level) : (wickExtreme < level);
}

ENUM_ORDER_TYPE_FILLING GetBestFillingMode()
{
   int filling = (int)SymbolInfoInteger(_Symbol, SYMBOL_FILLING_MODE);
   
   if((filling & SYMBOL_FILLING_FOK) == SYMBOL_FILLING_FOK)
      return ORDER_FILLING_FOK;
   if((filling & SYMBOL_FILLING_IOC) == SYMBOL_FILLING_IOC)
      return ORDER_FILLING_IOC;
   
   return ORDER_FILLING_RETURN;
}

//+------------------------------------------------------------------+
//| Validate & Normalize Trade Parameters                            |
//+------------------------------------------------------------------+
bool ValidateTradeParams(ENUM_ORDER_TYPE orderType, double &volume, double &price, double &sl, double &tp, double setupQuality)
{
   //--- Trading allowed?
   if(SymbolInfoInteger(_Symbol, SYMBOL_TRADE_MODE) != SYMBOL_TRADE_MODE_FULL)
   {
      Print("Trading not allowed on ", _Symbol);
      return false;
   }

   double riskReward = EffectiveRiskReward(setupQuality);
   if(riskReward <= 0.0)
   {
      Print("Invalid effective Risk:Reward setting: ", riskReward);
      return false;
   }
   
   //--- Use current market price for real execution risk
   double priceCurrent = (orderType == ORDER_TYPE_BUY) ? SymbolInfoDouble(_Symbol, SYMBOL_ASK) 
                                                         : SymbolInfoDouble(_Symbol, SYMBOL_BID);
   if(priceCurrent <= 0.0)
   {
      Print("Invalid market price");
      return false;
   }
   
   price = NormalizePrice(priceCurrent);
   sl    = NormalizePrice(sl);
   
   //--- Enforce minimum stop distance (in price units)
   double minDist = g_tradeStopsLevel * _Point;
   if(minDist <= 0) minDist = g_tickSize; // Safety buffer if broker reports 0
   
   if(orderType == ORDER_TYPE_BUY)
   {
      if(sl <= 0.0 || sl >= price)
      {
         Print("Invalid BUY SL");
         return false;
      }
      if((price - sl) < minDist)
         sl = NormalizePrice(price - minDist - g_tickSize);
   }
   else
   {
      if(sl <= 0.0 || sl <= price)
      {
         Print("Invalid SELL SL");
         return false;
      }
      if((sl - price) < minDist)
         sl = NormalizePrice(price + minDist + g_tickSize);
   }
   
   double risk = MathAbs(price - sl);
   if(risk <= 0.0)
   {
      Print("Invalid trade risk distance");
      return false;
   }
   
   tp = (orderType == ORDER_TYPE_BUY) ? price + (risk * riskReward)
                                      : price - (risk * riskReward);
   tp = NormalizePrice(tp);
   
   if(orderType == ORDER_TYPE_BUY && (tp - price) < minDist)
      tp = NormalizePrice(price + minDist + g_tickSize);
   if(orderType == ORDER_TYPE_SELL && (price - tp) < minDist)
      tp = NormalizePrice(price - minDist - g_tickSize);
   
   volume = CalculateOrderVolume(price, sl, setupQuality);
   double rawVolume = volume;
   volume = NormalizeVolume(volume);
   
   if(volume < g_minLot)
   {
      if(InpUseRiskPercent && !InpAllowMinLotFallback)
      {
         Print("Risk lot ", DoubleToString(rawVolume, 4), " is below broker minimum ",
               DoubleToString(g_minLot, 4), ". Trade skipped.");
         return false;
      }
      
      Print("Volume ", DoubleToString(volume, 4), " below min ",
            DoubleToString(g_minLot, 4), ". Adjusting.");
      volume = g_minLot;
   }
   
   if(volume > g_maxLot)
   {
      Print("Volume ", DoubleToString(volume, 4), " exceeds max ", DoubleToString(g_maxLot, 4));
      return false;
   }
   
   double tradeRiskMoney = MoneyRiskForVolume(volume, price, sl);
   if(InpMaxRiskPercentPerTrade > 0.0 && tradeRiskMoney <= 0.0)
   {
      Print("Trade blocked: unable to calculate final money risk");
      return false;
   }
   
   if(!IsPerTradeRiskOK(volume, price, sl))
      return false;
   
   return true;
}

//+------------------------------------------------------------------+
//| Execute Market Order (with retry & detailed errors)              |
//+------------------------------------------------------------------+
bool ExecuteOrder(ENUM_ORDER_TYPE orderType, double price, double sl, double tp, double setupQuality)
{
   double volume = InpLotSize;
   
   if(!ValidateTradeParams(orderType, volume, price, sl, tp, setupQuality))
      return false;
   
   MqlTradeRequest request = {};
   MqlTradeResult  result  = {};
   
   request.action    = TRADE_ACTION_DEAL;
   request.symbol    = _Symbol;
   request.volume    = volume;
   request.type      = orderType;
   request.price     = price;
   request.sl        = sl;
   request.tp        = tp;
   request.deviation = InpDeviationPts;
   request.magic     = InpMagicNumber;
   request.comment   = "TIPv2.3 Q" + IntegerToString((int)MathRound(setupQuality));
   request.type_time = ORDER_TIME_GTC;
   request.type_filling = GetBestFillingMode();
   
   for(int attempt = 0; attempt < 3; attempt++)
   {
      ZeroMemory(result);
      ResetLastError();
       
      if(!OrderSend(request, result))
      {
         int err = GetLastError();
         Print("OrderSend failed | Error: ", err, " ", TradeErrorDescription(err));
          
         if(attempt < 2)
         {
            Sleep(150);
            double retryVolume = volume;
            if(ValidateTradeParams(orderType, retryVolume, price, sl, tp, setupQuality))
            {
               request.volume = retryVolume;
               request.price  = price;
               request.sl     = sl;
               request.tp     = tp;
               continue;
            }
         }
         return false;
      }
       
      if(result.retcode == TRADE_RETCODE_DONE || result.retcode == TRADE_RETCODE_PLACED)
      {
         string riskMode = InpUseRiskPercent ? (DoubleToString(EffectiveRiskPercent(setupQuality), 2) + "%") : "fixed lot";
         Print("Order success | Ticket: ", result.order, " Volume: ", result.volume, 
               " Price: ", DoubleToString(result.price, _Digits),
               " SL: ", DoubleToString(request.sl, _Digits),
               " TP: ", DoubleToString(request.tp, _Digits),
               " Quality: ", DoubleToString(setupQuality, 1),
               " RR: ", DoubleToString(EffectiveRiskReward(setupQuality), 2),
               " Risk: ", riskMode);
         return true;
      }
      else if(result.retcode == TRADE_RETCODE_REQUOTE || result.retcode == TRADE_RETCODE_PRICE_OFF)
      {
         Sleep(150);
         double retryVolume = volume;
         if(ValidateTradeParams(orderType, retryVolume, price, sl, tp, setupQuality))
         {
            request.volume = retryVolume;
            request.price  = price;
            request.sl     = sl;
            request.tp     = tp;
         }
         continue;
      }
      else
      {
         Print("Order rejected | Retcode: ", result.retcode, " ", TradeRetcodeDescription(result.retcode));
         return false;
      }
   }
   return false;
}

//+------------------------------------------------------------------+
//| Error code to string (GetLastError)                              |
//+------------------------------------------------------------------+
string TradeErrorDescription(int error)
{
   switch(error)
   {
      case 0:     return "OK";
      case 4:     return "ERR_NO_RESULT";
      case 10004: return "ERR_REQUOTE";
      case 10006: return "ERR_REJECT";
      case 10007: return "ERR_CANCEL";
      case 10008: return "ERR_PLACED (pending)";
      case 10009: return "ERR_DONE";
      case 10010: return "ERR_DONE_PARTIAL";
      case 10011: return "ERR_ERROR";
      case 10012: return "ERR_TIMEOUT";
      case 10013: return "ERR_INVALID";
      case 10014: return "ERR_INVALID_VOLUME";
      case 10015: return "ERR_INVALID_PRICE";
      case 10016: return "ERR_INVALID_STOPS";
      case 10017: return "ERR_TRADE_DISABLED";
      case 10018: return "ERR_MARKET_CLOSED";
      case 10019: return "ERR_NO_MONEY";
      case 10020: return "ERR_PRICE_OFF";
      case 10021: return "ERR_INVALID_EXPIRATION";
      case 10022: return "ERR_ORDER_CHANGED";
      case 10023: return "ERR_TOO_MANY_REQUESTS";
      case 10024: return "ERR_NO_CHANGES";
      case 10025: return "ERR_SERVER_DISABLES_AT";
      case 10026: return "ERR_NO_REAL_BALANCE";
      case 10027: return "ERR_LIMIT_POSITIONS";
      case 10028: return "ERR_REJECT_CANCEL";
      case 10029: return "ERR_LONG_ONLY";
      case 10030: return "ERR_SHORT_ONLY";
      case 10031: return "ERR_CLOSE_ONLY";
      case 4756:  return "ERR_TRADE_NOT_ALLOWED (check AutoTrading)";
      default:    return "ERR_UNKNOWN (" + IntegerToString(error) + ")";
   }
}

//+------------------------------------------------------------------+
//| Retcode to string (OrderSend result)                             |
//+------------------------------------------------------------------+
string TradeRetcodeDescription(uint retcode)
{
   switch(retcode)
   {
      case TRADE_RETCODE_REQUOTE:       return "REQUOTE";
      case TRADE_RETCODE_REJECT:        return "REJECT";
      case TRADE_RETCODE_CANCEL:        return "CANCEL";
      case TRADE_RETCODE_PLACED:        return "PLACED";
      case TRADE_RETCODE_DONE:          return "DONE";
      case TRADE_RETCODE_DONE_PARTIAL:  return "DONE_PARTIAL";
      case TRADE_RETCODE_ERROR:         return "ERROR";
      case TRADE_RETCODE_TIMEOUT:       return "TIMEOUT";
      case TRADE_RETCODE_INVALID:       return "INVALID";
      case TRADE_RETCODE_INVALID_VOLUME:return "INVALID_VOLUME";
      case TRADE_RETCODE_INVALID_PRICE: return "INVALID_PRICE";
      case TRADE_RETCODE_INVALID_STOPS: return "INVALID_STOPS";
      case TRADE_RETCODE_TRADE_DISABLED:return "TRADE_DISABLED";
      case TRADE_RETCODE_MARKET_CLOSED: return "MARKET_CLOSED";
      case TRADE_RETCODE_NO_MONEY:      return "NO_MONEY";
      default: return "RETCODE_" + IntegerToString(retcode);
   }
}

//+------------------------------------------------------------------+
//| Check open position for this EA                                  |
//+------------------------------------------------------------------+
bool HasOpenPosition()
{
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) == _Symbol && 
         PositionGetInteger(POSITION_MAGIC) == InpMagicNumber)
         return true;
   }
   return false;
}

//+------------------------------------------------------------------+
//| Reset full state                                                 |
//+------------------------------------------------------------------+
void ResetState()
{
   g_state = STATE_SEARCHING;
   g_swingHigh = 0.0; g_swingLow = 0.0; g_swingTime = 0;
   g_setupBarsAlive = 0;
   ResetImpulseTracking();
   g_pullbackHigh = 0.0; g_pullbackLow = 0.0;
   g_pullbackMaxBullCandle = 0.0; g_pullbackMaxBearCandle = 0.0;
}

//+------------------------------------------------------------------+
//| Reset impulse tracking only                                      |
//+------------------------------------------------------------------+
void ResetImpulseTracking()
{
   g_impulseStartPrice = 0.0; g_impulseEndPrice = 0.0; g_impulseSize = 0.0;
   g_impulseMaxBullCandle = 0.0; g_impulseMaxBearCandle = 0.0;
   g_impulseStartTime = 0;
   g_consecutiveBull = 0; g_consecutiveBear = 0;
}

//+------------------------------------------------------------------+
//| Init pullback tracking after impulse                             |
//+------------------------------------------------------------------+
void InitPullbackTracking(double high, double low)
{
   g_pullbackHigh = high;
   g_pullbackLow  = low;
   g_pullbackMaxBullCandle = 0.0;
   g_pullbackMaxBearCandle = 0.0;
}
//+------------------------------------------------------------------+
