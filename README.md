# TrendImpulsePullback_v2 (bot.02.high-probability-capitalizer)

An MQL5 Expert Advisor for MetaTrader 5 that trades a **Trend + Impulse + Pullback** strategy on Forex, Gold, and Index symbols.

## How it works

The EA runs a simple state machine on confirmed M5 bars:

1. **Searching** — waits for a fractal swing low/high aligned with the M5/M15 EMA trend (and optional ADX regime filter).
2. **Impulse** — waits for a run of consecutive same-direction candles that breaks the swing and clears an ATR-based minimum size.
3. **Pullback** — tracks the retracement against the impulse, rejecting setups that retrace too deep or show a stronger opposing candle than the impulse itself.
4. **Waiting Confirmation** — waits for price to break back through the pullback extreme (close or wick, depending on settings) before entering.

Every candidate setup is scored 0–100 by `SetupQualityScore()` (impulse strength, ADX, EMA separation, retracement depth, candle quality, breakout strength). Setups below `InpMinSetupQuality` are skipped, and "A-grade" setups above `InpStrongSetupQuality` can optionally get a boosted risk % and/or risk:reward ratio.

## Risk management

- Fixed lot size or equity-%-based position sizing (`InpUseRiskPercent`)
- Optional hard cap on risk % per trade regardless of sizing mode
- Daily trade count limit, daily loss limit, floating equity drawdown limit
- Cooldown after a loss and a max-consecutive-losses-per-day stop
- Session-hour filter and max spread filter

## Asset presets

`InpAssetClass` can auto-detect FOREX / GOLD / INDEX from the chart symbol (or be forced), adjusting the ATR multiplier, SL buffer, and max retracement to suit each asset class.

## Usage

1. Copy the `.mq5` file into your MetaTrader 5 `MQL5/Experts` folder (or open it directly in MetaEditor).
2. Compile it in MetaEditor.
3. Attach it to an M5 chart of the symbol you want to trade.
4. Review and tune the grouped input parameters (Trade Settings, Session Filter, EMA/Regime/Impulse/Pullback filters, Setup Quality, Asset Class) for your broker and instrument.
5. Backtest in the Strategy Tester before running on a live or demo account.

## Disclaimer

This is an automated trading tool provided as-is. Backtest and forward-test thoroughly on a demo account before risking real capital. Past performance does not guarantee future results.
