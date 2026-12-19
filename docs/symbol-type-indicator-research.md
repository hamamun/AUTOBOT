# Symbol-type indicator profiles: research and implementation reference

Status: RSI profile selection and the separate sideways detector are implemented in v5.14. Candidate settings have not been validated against market history, compiled in MetaEditor, or tested with an MT5 broker. This document is not evidence of trading profitability.

## Current AUTOBOT baseline

The existing five-vote forecast logic uses the same parameters for every market and each working timeframe:

| Item | Existing setting and vote |
| --- | --- |
| RSI | 14, close; buy <=35, sell >=65 |
| ADX | 14; >25 and directional indicator agrees |
| Kaufman efficiency ratio | 12 closed-bar changes; >=0.30 |
| Trend (shown as EMA in the vote) | Swing structure direction matches signal; EMA 20/50 contributes to trend confidence, not this vote |
| Volume | Last closed candle tick volume >=1.2 times mean of latest 20 closed candles, including that candle |

Default requirement is 2/5, adjustable from 1 to 5. Trend confidence, hunt filtering, stop placement, expiry, and other behavior depend on additional settings; changing EMA 20/50 would affect trend confidence, not just the five votes.

## Candidate starting reference by asset class

The sources below support conventional generic indicator references, not defensible distinct optimal numbers by asset class or by M5/M15/M30. Therefore the initial research reference is intentionally the same across types, and is **not an asset-specific performance claim**:

| Type | RSI reference | ADX reference | Bollinger reference | CCI reference |
| --- | --- | --- | --- | --- |
| Forex | 14; 30/70 | 14; 20/25 | 20; 2 deviations | 20; -100/+100 |
| Crypto | 14; 30/70 | 14; 20/25 | 20; 2 deviations | 20; -100/+100 |
| Metals | 14; 30/70 | 14; 20/25 | 20; 2 deviations | 20; -100/+100 |
| Energy | 14; 30/70 | 14; 20/25 | 20; 2 deviations | 20; -100/+100 |
| Indices | 14; 30/70 | 14; 20/25 | 20; 2 deviations | 20; -100/+100 |
| Stocks | 14; 30/70 | 14; 20/25 | 20; 2 deviations | 20; -100/+100 |
| Unknown/other | 14; 30/70 | 14; 20/25 | 20; 2 deviations | 20; -100/+100 |

These generic references differ from the current AUTOBOT RSI 35/65, and from the earlier proposed CCI 14; neither should silently replace existing logic without an explicit, tested profile. Existing EMA 20/50, ER 12/0.30, and volume 20/1.2 remain AUTOBOT baselines, not externally validated class-specific optima. No credible research reviewed establishes numeric settings for every asset class and timeframe; suggesting different values without actual testing would be speculation.

## Agreed RSI starting profiles for testing

These are proposed AUTOBOT forecast-vote thresholds, not proven optimal values. Use RSI period 14 and `PRICE_CLOSE` on each of M5, M15 and M30, evaluating the last completed candle. Buy and sell thresholds are inclusive.

| Symbol type | Period | Buy vote at or below | Sell vote at or above |
| --- | ---: | ---: | ---: |
| Forex | 14 | 35 | 65 |
| Crypto | 14 | 30 | 70 |
| Metals | 14 | 30 | 70 |
| Indices | 14 | 35 | 65 |
| Energy | 14 | 30 | 70 |
| Stocks | 14 | 35 | 65 |
| Unknown/other | 14 | 35 | 65 |

The user agreed to record these as starting profiles. They are implemented but have **not been validated against market history or MT5**. Test against the current RSI 14 / 35 / 65 baseline on representative symbols, timeframes and brokers, including out-of-sample and demo testing. More selective levels may produce fewer RSI votes and, because the existing RSI vote also selects ALT when paired with rejection or engulfing, fewer ALT forecasts. The generic indicator references above are background and are distinct from these AUTOBOT-specific candidate profiles.

## Trend-market RSI review

The agreed RSI symbol-type profiles above remain the starting candidates, including in trending conditions; implemented in v5.14 but not validated yet. RSI can remain extreme during a sustained trend, and the suggested trend-specific 40–55 / 45–60 pullback zones, wider extremes, hook-backs and divergence are research alternatives, not established superior settings for each asset class or timeframe. Compare them with the existing baseline before adoption. Source: https://www.fidelity.com/learning-center/trading-investing/technical-analysis/technical-indicator-guide/RSI

Do not replace the existing RSI exhaustion vote with a continuation vote without a separate decision: the vote also affects BASE versus ALT selection. Do not require RSI divergence for existing opposite-opportunity or opposite-trend retirement; those independent rules remain authoritative. Any regime-specific RSI design must define transitions and be validated across both trending and ranging markets.

## ADX starting candidates

The existing forecast-vote rule remains unchanged for now: ADX period 14, main line strictly above 25, with +DI/-DI confirming the opportunity's direction. It remains one of the five votes; it does not gate existing retirement signals.

For the proposed **separate sideways reversal detector**, use these initial research candidates for all symbol types:

| Working timeframe | ADX period | Main-line sideways ceiling |
| --- | ---: | --- |
| M5 | 14 | strictly below 20 |
| M15 | 14 | strictly below 22 |
| M30 | 14 | strictly below 25 |

These values are unvalidated hypotheses, not proven optimal. Test asset-specific alternatives against this shared baseline before selecting different profiles. The range ceiling applies only to the new detector and must never prevent existing reversal retirement or broker cleanup. Read completed bars; fail the new detector closed when ADX data is missing.

The submitted ideas of period 21, requiring two closed candles below threshold, H1 confirmation, slope checks and hysteresis are alternatives for later comparison, **not part of the chosen initial rule**. Two-bar confirmation or H1 confirmation may reduce signals but can delay or miss reversals. Hysteresis would require explicitly defined state and separate enter/exit thresholds. A rising-past-22 condition is redundant within a stateless below-20 gate.

## Trend-market ADX review

Keep the existing forecast-vote baseline for initial testing across symbol types and working timeframes: ADX period 14, main line strictly above 25 and +DI/-DI aligned with the opportunity. This supplies one vote; it is not a mandatory trend gate and is not currently required to rise. The submitted asset-specific floors, period 21, a rising-ADX requirement, exhaustion ceilings and session restrictions are separate, unvalidated research alternatives; compare with the existing rule before adoption.

Do not automatically tighten stops or retire forecasts because high ADX falls: falling ADX indicates weakening trend strength, not necessarily reversal. Existing independent opposite-opportunity and opposite-trend retirement rules remain unchanged. Source: https://www.cmcmarkets.com/en-gb/technical-analysis/adx-indicator

## Bollinger Bands starting candidates

For the proposed separate sideways reversal detector, start with these **unvalidated testing candidates** for every symbol type:

| Working timeframe | Period | Deviation | Applied price | Shift |
| --- | ---: | ---: | --- | ---: |
| M5 | 20 | 2.0 | Close | 0 |
| M15 | 20 | 2.0 | Close | 0 |
| M30 | 20 | 2.0 | Close | 0 |

On either of the last two completed candles, the relevant price high/low must touch or pierce that candle's corresponding upper/lower band. The latest completed candle must close back inside the relevant band. A band touch alone must never trigger retirement: the proposed ADX, CCI and score conditions also apply. This check does not alter the existing five-vote forecast score or suppress existing reversal and broker cleanup rules.

Compare these settings against wider-band candidates such as deviation 2.2 on M5 and 2.5 for volatile markets, as well as the stricter alternative requiring the touch specifically on the previous candle. Wider bands may miss or delay warnings. Band-walk and squeeze checks are later testing candidates, not initial hard blocks. The 20/2 setting is a standard reference, not a proven optimum. MT5 `iBands` buffers are 0 for the middle, 1 for the upper and 2 for the lower band: https://www.mql5.com/en/docs/indicators/ibands

## CCI starting candidates

For the proposed separate sideways reversal detector, the agreed **unvalidated testing starting point** is the same for every symbol type and working timeframe: CCI period 14, `PRICE_TYPICAL`, thresholds -100 and +100. `iCCI` requires an explicit applied-price argument. This is a test candidate, not a claim of an optimal setting; a 20-period CCI is another common reference.

Use completed bars only. Against an existing buy forecast, a bearish hook requires CCI on bar 2 >= +100 and on bar 1 < +100. Against an existing sell forecast, a bullish hook requires bar 2 <= -100 and bar 1 > -100. The hook is one component of a possible forecast retirement, never an instruction to place an opposite trade. ADX, band interaction and the proposed score still apply; existing reversal and broker cleanup rules remain independent. If indicator data is unavailable, the new detector must not trigger.

Compare the initial settings with period 20 and wider thresholds from the submitted suggestions, taking account of missed and delayed reversals, not only noise reduction. The proposed multi-bar extreme-run veto is an experiment, not an initial hard block. Existing five-vote forecast scoring remains unchanged by CCI. Official documentation: https://www.mql5.com/en/docs/indicators/icci

## Efficiency Ratio (ER) starting candidate

Keep the existing forecast vote initially: ER over 12 completed close-to-close changes, vote when ER >= 0.30, for every symbol type and M5/M15/M30. This is the existing AUTOBOT baseline, not a validated universal optimum. Compare other periods and thresholds on representative markets and out-of-sample data before choosing class-specific values. ER remains one of the existing five votes.

Do not add ER as an initial mandatory gate for the proposed separate sideways-reversal detector. ADX is already its proposed regime filter; adding another condition could suppress useful warnings. ER measures historical close-to-close path efficiency, not reversal certainty; it includes differences between closes across gaps but omits intrabar wick movement. Existing code uses zero when the path denominator is zero. If ER is later used as a sideways gate, a zero denominator must instead be treated explicitly as unavailable, not proof of a range. Alternatives such as smoothing, hysteresis, different thresholds and periods need separate testing and are not part of the initial detector. Background: https://senzoukria.com/indicators/efficiency-ratio

## Trend-market ER review

Keep the existing ER 12 / >= 0.30 forecast vote as the initial candidate for all symbol types and working timeframes. ER describes how direct recent movement has been but is unsigned; direction is assessed separately. It is one forecast vote, not a mandatory entry gate. This is an unvalidated baseline, not an asset-class optimum.

The submitted higher floors, smoothing, hysteresis, rollover detection and KAMA-scaled faster entries are research alternatives, not initial changes. Compare them against the current rule, including valid pullbacks and missed opportunities, before adoption. Falling ER alone does not confirm an opposite reversal and must not retire a forecast. Do not change entry timing or existing reversal rules as part of this ER review.

## Trend and EMA starting candidate

Keep EMA 20/50 on closing prices and the existing forecast trend vote unchanged initially across symbol types and working timeframes. The vote labeled EMA actually tests whether swing-structure direction matches the opportunity; the EMAs contribute to the perception module's trend confidence rather than directly to that vote. This is the existing baseline, not an established optimum for all markets.

EMA slope normalized by ATR, fast/slow separation, directional vetoes and alternative periods are research candidates for comparison, not initial mandatory filters for the new sideways detector. They may filter breakouts but can also suppress useful reversal warnings; ADX is already a proposed range filter. Do not make an EMA or Bollinger middle band the take-profit target as part of this change: it would change the existing forecast and trade-exit contract and needs a separate decision and testing. Moving averages can lag: https://www.fidelity.com/learning-center/trading-investing/technical-analysis/technical-indicator-guide/ema

## Trend-market EMA review

Keep EMA 20/50 and existing swing-structure direction and forecast vote as the initial baseline across asset classes and timeframes. EMAs contribute to trend confidence; the forecast vote labeled EMA uses swing direction. The submitted EMA slope, fast/slow separation, price stretch and pullback-zone requirements are unvalidated continuation-strategy alternatives, not initial gates. ATR normalization makes values scale-relative but does not establish universal thresholds. Check sufficient history and positive ATR in any future experiment.

An optional H1 EMA anchor is a separate proposal: the existing broader context is H4, not H1. Do not allow experimental filters to suppress existing reversal retirement or broker cleanup. Compare against unchanged behavior, including rejected valid opportunities and trade costs, before adoption.

## Tick volume starting candidate

Keep the existing 20-completed-candle tick-volume average and 1.2x threshold initially for all symbol types and working timeframes. The average includes the latest completed candle being evaluated. It contributes one of the existing five forecast votes and is also used by the Hunt module's decisive-candle opportunity trigger. This is the current baseline, not a proven optimum for every market or broker.

The submitted relative-volume proposal compares the latest completed candle against prior candles only; it is therefore a different calculation and changing to it can alter both forecast votes and opportunities, even with the same numerical multiplier. Compare this alternative and time-of-day baselines separately against the existing rule before any adoption. Tick volume reflects activity in the broker's feed and is not necessarily actual traded volume; session patterns and broker feeds can vary. Sources: https://www.mql5.com/en/blogs/post/774938 and https://chartschool.stockcharts.com/table-of-contents/technical-indicators-and-overlays/technical-indicators/relative-volume-rvol

Do not add a volume floor, spike or breakout veto as a mandatory part of the initial sideways-reversal detector: these hypotheses need testing and could suppress useful exits. The supplied tick-volume proposal ended mid-sentence after 'tick-volume'.

## Trend-market tick-volume review

Keep the existing 20-completed-candle average, including the candle being evaluated, and the >= 1.2x threshold as the initial baseline for all symbol types and working timeframes. This rule supplies one forecast vote and is also used by a Hunt opportunity trigger. It is not a proven optimum.

The proposed quiet-pullback / active-impulse sequence, prior-only RVOL averages and asset-specific levels are separate unvalidated research alternatives. Test across instruments, sessions and broker feeds before adoption; these changes would affect signals. Tick volume measures activity on the broker's feed, not necessarily actual traded quantity or buying versus selling pressure. A spike alone does not establish continuation or reversal. Do not automatically pause entries, retire forecasts or tighten stops solely on a tick-volume spike.

## Classification concerns

Current `Identity_Classify` uses substring matching and a broad 6–9 letter forex fallback. It cannot reliably distinguish all stocks, CFDs, crypto, and broker-specific symbols, and it has no stock category. MT5 provides broker-specific path, description, currency and other properties, but brokers can leave these blank or use inconsistent naming. The user requests automatic selection without a user override; when identification fails, use standard parameters. Do not treat vague matches as proof of reliable classification. See the MQL5 symbol properties and descriptive properties references below.

## Implementation specification (v5.14)

### Symbol type selection for profiles

Use AUTOBOT's existing automatic identity classification; do not introduce a symbol-type input, manual override, or user-selectable unknown option. Apply the agreed profile for the detected type. If the existing classifier returns `other` or no supported profile, automatically use the standard baseline: RSI 14 / 35 / 65, plus the shared ADX, Bollinger and CCI settings documented below. No user action is required. The user reports successful identification on their symbols; the current name-based forex fallback and lack of stock classification still merit testing against other broker naming conventions because a misclassified symbol is not detected as unknown. Do not claim that every broker symbol is guaranteed to classify correctly. Preserve existing identity and market-clock behavior.

### Existing forecast scoring profiles

Use the agreed RSI table above, same for M5/M15/M30, using close and inclusive thresholds. Retain the existing five votes, vote minimum input, existing ADX/ER/trend/tick-volume rules and BASE/ALT selection logic. Applying a different RSI threshold to the current `vRSI` necessarily changes both the RSI vote and ALT branch selection; test the effect explicitly and show the selected RSI profile. Do not redefine the trend vote as a direct EMA vote or change other parameters by asset class without a later decision. Preserve existing live forecasts and matching exposure across applicable chart or input reinitializations where safe, and avoid silently resetting lifecycle state or making a changed forecast inherit existing exposure. Existing classifier and master auto-trading semantics must remain unchanged.

### Separate sideways reversal detector

The following is the agreed **unvalidated research specification**, not a probability estimate and not an automatic opposite-trade signal. Apply separately to M5, M15 and M30. Evaluate only a live forecast on its own timeframe, on completed candles when perception is ready and reports range (`eye.v.dir == 0`). To prevent acting on a signal already completed when the forecast was born, the latest completed candle must be later than the forecast signal candle. Do not wait for Hunt, so its chop veto does not suppress this detector. In up/down structure trends the new detector does not act; existing independent reversal rules continue everywhere. For current-bar data unavailability or unreliable/incomplete indicator buffers, the new detector must not fire and existing logic continues.

- ADX period 14. Latest completed-bar main ADX must be strictly below the timeframe ceiling: M5 20, M15 22, M30 25. Score 20 if ADX < 20; score 10 if ADX >= 20 and below the applicable ceiling. A value at or above the ceiling makes the detector ineligible, regardless of score.
- Bollinger 20 / 2.0, close, shift 0. Against a buy forecast, the high of completed bar 1 or 2 must touch or exceed the corresponding bar's upper band; bar 1 must close strictly below its upper band. Against a sell forecast, the low of bar 1 or 2 must touch or fall below the corresponding lower band, and bar 1 must close strictly above its lower band. Band touch contributes 25 points. Compare each bar to its own contemporaneous band, with no future candles. Close-back-inside is mandatory, not additional points.
- CCI period 14, typical price. Against a buy forecast: CCI[2] >= +100 and CCI[1] < +100. Against a sell: CCI[2] <= -100 and CCI[1] > -100. The closed-bar cross is mandatory and contributes 35 points.
- Candle direction: completed bar 1 closes strictly below its open against a buy, or strictly above its open against a sell: 20 points. A doji gives no points.
- Retire when **score >= 80** and all mandatory range, ADX, band touch, close-back-inside and CCI conditions pass. Consequently an ADX below 20 with the mandatory band and CCI conditions reaches 80 without the candle-direction bonus; ADX 20–ceiling reaches 70 and requires the 20-point candle bonus. At M5 the 10-point ADX tier is unreachable. Examples: 20 + 25 + 35 = 80; 10 + 25 + 35 = 70 (no trigger); 10 + 25 + 35 + 20 = 90. These weights describe a logical test, not statistically independent evidence or a probability. Repeated evaluation of the same bar must not retire twice. Identify the signal and readings in the journal, not just the score.

Use the existing forecast termination and matching position-close / pending-cancel path, block declarations on the retirement candle, and reconcile exposure before a fresh forecast. If existing stop/target/expiry, opposite opportunity or opposite trend and the new signal coincide, preserve the existing logic's precedence and do not reopen or retire twice; record the actual reason(s) honestly. Do not make the new detector an entry signal, change take-profits, weaken independent reversal factors or bypass broker/connection uncertainty. Pending-fill/cancel races and broker refusals remain broker-dependent and need MT5 validation.

Indicator handles should be created per timeframe, checked for valid buffers and released when appropriate; avoid leaking handles on input/chart reinitialization and do not overwrite a live forecast merely because profile settings change. Ensure the research feature is not described as tested or safe for live trading without actual MT5 results.

## Validation before deployment

Evaluate M5/M15/M30 separately, several representative instruments within each class, multiple brokers, trends, ranges, breakouts, different spreads and fees, out-of-sample periods and forward demo testing. Compare unchanged baseline, profile-only, detector-only, and both together; report missed reversals, premature exits, trade counts, costs and drawdown. No market history or MT5 runtime was available for this analysis, and the tests must not be represented as completed.

## Sources

- John Bollinger's rules and default 20/2, including warnings that band tags are not signals and price can walk the bands: https://www.bollingerbands.com/bollinger-band-rules
- Common ADX, RSI and CCI starting values, with limitations: https://www.luxalgo.com/blog/top-5-price-momentum-indicators-compared/
- MT5 indicator handles and buffers: https://www.mql5.com/en/docs/indicators
- MT5 symbol properties, including broker path and calculation mode: https://www.mql5.com/en/docs/constants/environment_state/marketinfoconstants
- Broker-specific descriptive symbol properties and potential discrepancies: https://www.mql5.com/en/book/automation/symbols/symbols_description
