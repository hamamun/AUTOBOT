# STBuild.md — SmartTrader build log & living spec

One page on purpose: short notes of what each approved step must implement later.
Rule: no step is built until the user approves it here. Each step = few words, not essays.

---

## FUNDAMENTALS (fixed by user — every step must respect these)

- **F1. Timeframe guard:** M5 / M15 only. Any other chart → message
  "out of range — return to M5/M15", EA does not run.
- **F2. One instance, two horizons:** attached to either M5 or M15, the EA
  computes and forecasts BOTH timeframes (its own chart TF + the other one).
  Two independent reads, each on its own nature.
- **F3. Market state first — before anything:** on every check the EA determines
  OPEN / CLOSED / HOLD (broker maintenance, trade disabled).
  - OPEN → full forecast work
  - CLOSED → "market closed — opens <day date time> MT5 server time" (server
    time shown, never local PC time); no forecasting
  - HOLD (session break / trade disabled) → shown, no forecasting
- **F4. Symbol type classification:** currency (forex), metals (gold/silver),
  energy (oil), indices, crypto, etc. Each type has different trade statistics,
  sessions and behavior.
- **F5. Auto-parameters per symbol type:** all internal parameters are defined
  automatically from the symbol type profile — expert-tuned, no user tuning.
  Rule: every parameter value must come from (a) market convention, (b) the
  symbol-type statistics, or (c) evidence from the Step 5 history exam —
  never arbitrary. Indicator periods themselves (EMA 20/50, ATR 14, CHOP
  61.8/38.2) stay standard/universal; the type profiles vary the calibrations
  and weights around them, not the tools.

---

## Ground rules (agreed)

- Target: an automated bot that trades on behalf of the user — maximum
  successful direction/projection/trade, built simple: few items, accurate, sophisticated.
- Timeframes: M5 and M15 only. Closed candles only, never repaint.
- Each timeframe is read on its own nature (M5 not slaved to M15).
- Safety rails exist but must never block a valid projection; user can override.
- Two trade modes: SCALP (M5, short horizon) and INTRADAY (M15, ~1–1.5 hour horizon —
  choppy market changes the story fast, so not the whole day).

## Build steps tracker

- [x] Step 1 — Trend definition (approved)
- [x] Fundamentals F1–F5 (approved)
- [x] Step 2 — The precision map (approved, final)
- [x] Step 3 — The verdict: scenario-tree forecast (approved)
- [x] Step 4 — Branch execution: detect, re-validate, declare (approved)
- [x] Mi1 UI contract (approved)
- [x] BUILD: Mi1 v2.00 implemented (SmartTrader.mq5) - pending user verification in MT5
- [x] Mi2 Part 1 — Autotrading ORDER PLACEMENT (approved)
- [x] Mi2 Part 2 — FOLLOW-UP open + resting orders (approved)
- [x] Mi2 Part 3 — CLOSING FACTORS (approved; +1R = OPTION A decided in build session)
- [x] Mi2 Panel — autotrading section (approved, section below)
- [x] Mi2 BUILD round 2 — live feedback: header, dual declaration, TrailStop +
      StoplossAtOrder inputs, modify-distance guard (implemented)
- [x] UPG-1 — double-red early exit (implemented)
- [x] UPG-2 — trading timer: placement pause window on PC time (implemented)
- [x] UPG-3 — CSV signal/trade journal + today/all-time scoreboard (implemented)
- [x] UPG-4 — panel style "Midnight Slate" (designed with user, implemented)
- [ ] BUILD: Mi2 autotrading (brain untouched, hands added; +1R = OPTION A
      decided: bank half + BE + structure trail, ratchet never backward)
- [ ] Step 5 — History exam (replay approved rules, honest stats; must also report
      how autotrading functioned) — done AFTER autotrading per user re-ordering
- [ ] Step 6 — Demo forward test (scoreboard)

---

## Mi2 Part 1 — AUTOTRADING: ORDER PLACEMENT (approved)

The hands: a TRANSLATOR, never a thinker. It follows the declaration exactly
(latest living values at order time); zero new calculations, no new decisions.
The brain (Mi1) is untouched - declarations stay forecasts; the hands also act
on them when the switch is on.

**Inputs (UI contract amendment: exactly 7 now):**
- Risk % per trade (1.0), popup alert (true), ShowDetails (false) - unchanged
- **Autotrading (default FALSE)** - the master switch; default-off is the
  real-account guard (user decision, replaces any confirm dialog)
- **Autotrading mode** - BOTH / only-M5 / only-M15 (user tool against
  opposite M5/M15 plans)
- **TrailStop (default FALSE, user live-feedback round)** - gates ONLY
  ladder step 3: true = stop trails under every newest rest step (>=0.3R
  improvement, ratchet never backward); false = stop stays at the lock line
  until target hit or time-left 0. Steps 1-2 (+1R bank half + lock line)
  ALWAYS run regardless.
- **StoplossAtOrder (default TRUE, user live-feedback round)** - true = the
  SL is attached to the order AT THE BROKER from birth (survives terminal /
  PC / internet death). false = the order carries NO broker-side SL; the bot
  holds the stop VIRTUALLY and closes the position itself at market the
  moment the line is crossed (tick watch; brain records the exact ending at
  candle close; panel marks the line "virt"). TP ALWAYS rides broker-side
  either way. Honest trade-off recorded: with false, a dead terminal leaves
  the position without a broker stop (the property "works even with PC off"
  holds only for the TP).
- Status line ALWAYS shows the mode in gold: "AUTOTRADING OFF - forecast
  only" / "AUTOTRADING ON (both TFs)" etc.

**Placement rules:**
1. Orders only while market state OPEN (F3) and only on the TFs the mode allows.
2. Identity: every bot order/position carries a magic-number tag. Manual user
   positions are invisible to the bot - never counted, touched, or closed.
3. Entry following (user's rule, BUY example, plan entry = 5):
   - price still at/better than entry (bid/ask straddles 5) → resting order AT
     the entry price (named limit or stop per side, whichever the broker
     demands; fills naturally at the planned price)
   - fast market crossed past the entry within the plan's BIRTH BAR and the
     gap entry→current ask/bid is <= 25% of the entry→stop distance →
     MARKET order at current price ("don't lose the bar's trade")
   - crossed past beyond 25% → resting order at entry anyway (never deep chase)
   - chase window = birth bar only
4. Protection from birth: every order carries its SL + TP attached from the
   first millisecond (broker-side lines survive disconnect/terminal death).
5. Lot: the 1%-risk formula at the REAL fill price - a chase fill takes a
   smaller lot, money risk stays exactly the budget.
6. Limits: one position per timeframe, max two total; margin/volume pre-flight
   checks; any failure = no order, event logged, forecast stays forecast.
7. Resting-order lifetime + all cancellation = Part 2 (exit design), pending.

**Parked to Mi2 Part 2 (design discussion next, before build):**
- when a resting order is cancelled (order dies with its declaration)
- follow-up/exit of OPEN positions: partial at +1R, BE stop, living TP
  modifications, time-stop, closed-early, supersede handover
- late-fill handover to the caretaker (edge 2)
- netting vs hedging account detection
- terminal-restart recovery (plan persisted to disk, reconcile tagged positions)
- user-interference handling (position closed/changed by hand → step away)

---

## Mi2 Part 2 — AUTOTRADING: FOLLOW-UP (approved items)

The bridge between brain and real orders: the real position/order always
mirrors what the living plan says. SL may only move in the SAFE direction
(BE after +1R, never backward to widen risk); TP may move both ways.

**a. Open (placed) position:**
1. Magic-number tracking survives restarts: positions/orders live at the
   broker; only the brain's memory dies. Active plans persist to a small
   disk file; on startup the bot matches tagged positions to saved plans and
   resumes caretaking where it left off.
2. Brain↔order bridge: trend weakens after several bars while price is away
   from TP → position TP modified to the tightened destination (broker-side
   line follows the living plan).
3. Reversible: strength returns → TP extended further, same bridge.

**b. Resting (limit/stop at entry) order:**
1. Stays alive and follows the brain's status - TP/SL/lot updated to the
   plan's latest values (if the broker refuses a modification: retry on
   later candles, log the refusal, the order is never left without its SL).
2. LIFETIME (user confirmed): the resting order lives exactly as long as its
   declaration lives. The moment the plan ends (timed out / superseded /
   closed early / any of the six endings), the order is cancelled the same
   second - no fills into dead stories.

**Safety rules (user agreed):**
- One captain per ship: if the USER closes a bot position or moves its
  SL/TP by hand, the bot logs "manual override", steps aside, and only
  watches - never reopens, never fights. (Ground rule: user can override.)
- Netting vs hedging (USER DECISION): the hands never merge volumes and never
  implicitly close - one trade per timeframe per symbol; M5 and M15 both
  allowed simultaneously when the mode input allows them. On hedging accounts
  (user's broker) this is physical: side-by-side positions, each with its own
  plan/SL/TP/tag. On netting accounts the BROKER merges by symbol regardless
  of software - there the user's "no merge" rule is enforced by skipping any
  new bot order while a bot position exists on the symbol (logged event),
  because on such accounts sending an order IS a merge.
- Broker-rejection discipline: every placement/modification checked;
  refusals retried, then logged as events - never silent, never half-done.
- Late-fill handover: a filled resting order becomes a tracked position at
  the fill instant - full caretaking from birth (SL/TP already on the order).

**Parked to Mi2 Part 3 (closing factors - next discussion):**
- the six plan endings as real actions (partial close at +1R, BE move,
  time-stop market close, closed-early market close, supersede close,
  SL/TP endings noticed + recorded)
**Parked (separate discussion):**
- autotrading panel section (mode, per-TF state, real SL/TP, P/L in R)

---

## Mi2 Part 3 — AUTOTRADING: CLOSING FACTORS (approved)

LAW: the real position ends at the same second, for the same reason the plan
retires. The plan is the boss; the position obeys.

- **The clock (USER AMENDMENT, applied to the brain):** the plan retires when
  its OWN estimate completes - "3 bars when complete, retire, position
  closed." The doubled time-stop is REMOVED from the panel and from the plan
  (struct field deleted); "time-left N of M bars" is the only clock. A living
  TP extension/tighten refills the runway (durBars = barsAge + run), so an
  extended plan legitimately gets fresh time. At time-left 0: plan retired
  ("timed out - time-left spent") and, once hands exist, the real position
  closes at market. Resting-order lifetime follows the same clock.
- **closed early - move failed** → close the entire position at market.
- **superseded** → close the old position entirely, THEN place the new plan's
  order per Part 1 rules - never flip, never merge.
- **target hit / invalidated** → the broker's own SL/TP lines did it (they
  rode on the order from birth); the bot notices the position is gone and
  records the ending honestly. These two work even with the PC off.
- **+1R reached (tail stop) - USER DECIDED in build session: OPTION A.**
  The researched professional ladder (structure trail - best in backtests;
  fits the bot's natural-pause shelves):
  1. Do NOTHING until +1R (early BE moves get shaken out by noise).
  2. At +1R: close HALF the position for real (cash secured), move the
     stop to the LOCK LINE (USER refinement): entry + 5% OF THE RISK
     DISTANCE into profit (covers spread/costs) when price still leaves
     room (else plain entry) - the trade can no longer lose money.
     MIN-LOT answer (user asked): lot at broker minimum from the start ->
     NO split at all (broker cannot take 0.005); whole position is
     protected at the lock line and trails whole - trailing never skipped;
     panel shows plain "lot 0.01", event says "min lot, no split".
  3. TRAIL (structure, under every rest step): each closed candle after +1R,
     find the newest natural pause BEHIND price; if it sits above the current
     stop with >= 0.3R improvement, move the broker-side stop up to it.
     RATCHET: never moves backward, ever. (GATED by the TrailStop input,
     default FALSE - see Mi2 Part 1 inputs.)
  4. Tail endings: trailed stop hit (memory "trailed out +XR"), living TP
     hit, or time-left 0. Brain outcome bookkeeping extended accordingly
     (trailed stop above entry = profitable exit, not "stopped at BE").
- Resting order endings: unfilled → cancelled when its plan dies (Part 2);
  filled late → becomes a tracked position at the fill instant (Part 2).

**(resolved: the autotrading panel section is approved - see Mi2 Panel below)**

---

## Mi2 Panel — AUTOTRADING SECTION (approved)

Position: BELOW the event line, always visible on the main panel (also when
autotrading is OFF - with "--" rows, so silence never hides a position).

- Header row (gold): "AUTOTRADING OFF - forecast only" / "AUTOTRADING ON
  (mode) [hedging/netting]" - the mode and account type always visible.
- ONE SEPARATE SECTION PER TIMEFRAME (user rule), two physical rows per TF
  (420px width - never truncate):
    M5   BUY 0.08  entry 1.09438
         SL 1.09386 (-4.46)  TP 1.09460 (+3.12)  P/L +1.02
    M15  -- entry --  lot --  sl --  tp --  p/l --
- Money figures (user's language): SL$ = entry->SL distance x lot, TP$ =
  entry->TP distance x lot, via the broker's own tick value - shown in the
  ACCOUNT CURRENCY (honest, not a literal "$").
- Signs: SL always (-), TP always (+), P/L its real sign.
- P/L of a real position = the broker's own realtime position profit
  (BUY valued at bid, SELL at ask); a waiting limit shows P/L "--"
  (nothing earned, nothing pretended); refresh every second.
- Honesty markers: BE armed -> SL row shows the REAL lock line (entry+5% of
  risk, or entry) with its money figure; partials happened -> lot "X of Y",
  plain lot when no split (min lot); limit waiting row shows
  "LIMIT BUY 0.08 @ price (waiting)" with its SL/TP money beneath.
- No order -> all "--" placeholders per TF (user rule).

---

## Step 2 — THE PRECISION MAP (approved, final)

The trader's pencil work in the bot's own working area (panel table, NOT chart
lines). Levels = prices where the market has memory; fights happen there.

**Process:**
1. Level sources (5): swing highs/lows (Step 1 structure), trend lifeline
   (last HL/LH), session extremes (day high/low + Asian range for forex),
   round numbers (grid per symbol type), Fibonacci pause-zones (38.2/50/61.8%
   of last completed leg — measured with structure, never naked).
2. Levels become thin ZONES, thickness scaled by ATR per symbol type.
3. Strength = touches x drama x recency + stack-bonus per independent reason
   (fib overlap, heavy volume node, round number, VWAP touch). Confluence rule:
   a naked level is a coin flip; stacked = setup.
4. Volume-at-price grade per zone (tick volume): fought-over = strong,
   thin = dropped.
5. VWAP session line: intraday control read + confluence reason.
6. IF/THEN plan per zone (bounce-watch / break-watch / lifeline test) decided
   BEFORE price arrives — pre-commitment, no in-the-moment decisions.
7. Risk geometry per zone: "where am I wrong" = just beyond the zone;
   stop skeleton known in advance.
8. Refresh every closed bar: new fights add zones, weak fade, broken zones
   flip role (old resistance -> expected support), fibs re-anchor to newest leg.

**Outcomes:**
- Panel map table: strongest 3-6 zones (price, type, strength, stack reasons,
  IF/THEN expectation).
- Price location classified: at zone / between zones / at lifeline.
  LOCATION IS THE PRIMARY GATE - no candle judged mid-air.
- Risk skeleton per zone, ready before any setup (feeds forecast/SL, Phase 2
  lot sizing).
- The prediction part done in advance: IF/THEN branches ARE the forecast;
  arriving candles only select which branch executes.
- Living map - refreshed continuously like the professional watches.

---

## Step 3 — THE VERDICT (scenario-tree forecast, approved)

After trend + map, on every closed bar the bot formulates the working verdict -
the human's example: "price 1.5, trend up, drawing says next ~4 bars up to 2.5;
if it reverses there -> down to 1; if it keeps going -> 4; other outcomes ->
more IF/THEN branches."

Rules of the verdict:
1. NOT one prediction - a SCENARIO TREE ranked by probability:
   base case / alternate case(s) / stall-timeout branch. Max 3-4 live branches.
2. Every number is SOURCED, never guessed:
   - targets = map zones + fib extensions of the leg (2.5, 4.0)
   - reversal destination = lower zone / lifeline (1.0)
   - time = ATR-based speed ("~4 bars" to target)
   - invalidation per branch = beyond that zone's risk line
3. Every branch is time-boxed: if the deadline passes without the move,
   the branch dies and the tree is rebuilt.
4. Branch selectors: the map's IF/THEN tripwires (zone tests + candle events,
   Step 4) decide which branch becomes reality - the bot keeps watching.
5. The tree refreshes every closed bar - the verdict is a living document.
6. Panel shows the tree: base/alt/stall, each with target, time window and
   invalidation price; the panel highlights which branch price is tracking.
7. NOTE (user): example numbers (1.5 / 2.5 / 4 / 1) were ILLUSTRATIVE ONLY -
   nothing is hardcoded. All values are computed dynamically from the map,
   zones, fibs, ATR speed and symbol-type stats. The tree may hold many
   computed IF/THEN branches; only the top-ranked few stay live/displayed
   (a management discipline, not a numeric limit).
8. Coverage guarantee: up-branches + down-branches + the stall/timeout branch
   together cover ALL outcomes - the market always meets some branch (by
   design, since the tree is rebuilt every closed bar).

---

## Step 4 — BRANCH EXECUTION (approved)

Role: precise WITNESS, not fortune-teller. Step 3 did the heavy work; Step 4
detects which branch the market is making true, verifies, declares.

1. Watch only at live branches' selector zones (no zone = no watch).
2. Detect the selector: the 4 candle events at zones (rejection / dominance
   flip / decisive break / false break) + zone tests decide WHICH branch is
   coming true.
3. Re-validate ("pencil -> ink"): before declaring, re-check the branch's
   Step-3 numbers against the CURRENT refreshed map/tree (zones fade/move,
   ATR regime shifts). Stale -> recompute or demote; never execute stale
   numbers.
4. Declare the order plan from the branch: entry (trigger confirmation),
   SL (zone risk line), TP(s) (branch targets), suggested lot size
   (risk budget / stop distance), expected duration (branch time window),
   management rules (breakeven point, partial-exit level, time-stop).
5. Arriving behavior matches no valid selector -> nothing declared (noise
   filter); timeout branch eventually consumes the scenario, tree rebuilds.
6. Output: declaration panel/alert (branch name, entry/SL/TP/lot/duration,
   management). Placing REAL orders stays Phase 2 (Step 7).

**AMENDMENT (approved after Mi1 live observation, 2025-11):** the user watched
4 hours of live BTCUSDm M5: direction followed, but price kept reversing before
the fixed TP1 — "the TP fixation process is not correct." Redesigned:

- **ONE target only.** TP2 removed entirely. A declaration carries a single TP.
- **Initial target = the NATURAL DESTINATION, planned like a human.** At
  planning the trader states not just the direction but the PORTION the move
  should travel - where it naturally ends: fading/reversing the last leg aims
  at its far end (full retrace = the opposite edge of the range); riding the
  last leg aims at its 1.272 extension (the measured portion the structure
  promises). Fallback when no leg is on the map: nearest minor swing shelf
  (>= 0.8R trending / >= 0.6R choppy, >= 0.2 ATR beyond entry) - never an
  invented price. The destination must still pay for the risk (the minR
  floor) and fit on the road: capped just before the next map zone (any
  strength); if the floor does not fit before that zone, the setup is PASSED
  - "not every setup deserves a trade."
- **The target is LIVING.** After declaration the bot does what the human
  described — keeps checking every closed candle: if the move is still healthy,
  the TP is extended to the next natural pause; if the candles start
  disagreeing, the TP is tightened to the nearest shelf (take what the market
  gives). Health = closing-direction body + retrace giveback (≥50% warning,
  ≥61.8% red) + higher-TF regime against the idea. Every move is logged in the
  event line and the panel shows "(updated Nx by candles)".
- **Management:** partial at +1R (half banked), stop to breakeven, remainder
  rides the living TP.
- **Tighten safety (bugfix after live test):** a tightened target may NEVER
  cross back through the entry (a BUY's TP stays above entry, a SELL's below).
  Tighten only arms once the move has >= 0.5R of substance (before that the SL
  protects and early jitter must not chase the target). If no natural pause
  remains past the entry, the move has failed -> the declaration closes early
  with an honest "closed early" outcome instead of aiming at an impossible
  target. Stopped-at-breakeven is reported as such in memory, not as an
  invalidation.

---

## Mi1 UI CONTRACT (approved)

Milestone Mi1 = Steps 1-4 (the brain). Panel + inputs are part of Mi1.

**MAIN PANEL** (always; sections in this order):
1. STATUS - symbol + type (forex/metals/energy/index/crypto), market state
   OPEN / CLOSED (opens XX:XX server time) / HOLD, spread, bar countdown.
   When market closed: only this section lives, all analysis frozen.
2. TREND READ - one line per timeframe, BOTH always shown (own nature each):
   direction + confidence + age + health (e.g. "M5: UP strong young -
   pullback shallow").
3. (nothing - map lives in details panel)
4. (nothing - verdict lives in details panel)
5. DECLARATION - when a branch executes: entry / SL / TP(s) / suggested lot /
   expected duration / management rules; below: short memory list of recent
   declarations and their outcomes (target hit / invalidated / timed out).
6. EVENT LINE - rolling one-line log of what just happened ("zone B tested -
   rejection", "alt branch died (timeout), tree rebuilt").

**DETAILS PANEL** - secondary, input ShowDetails default FALSE:
- false: engine still computes map/verdict every bar (declarations stay
  valid), but panel does not paint them
- true: renders RIGHT OF the main panel - full zone table (price, type, strength,
  stack reasons, IF/THEN expectation), full branch tree (target, time window,
  invalidation, which branch price is tracking), expanded declaration history
- own summary line on main panel even when hidden (pending user OK):
  "map: 4 zones - verdict: base UP->X (N bars) - tracking: base"
- styling: font hardcoded 10, main panel top-left corner hardcoded; DETAILS
  panel appears IMMEDIATELY RIGHT OF THE MAIN PANEL (x = main panel right
  edge + gap, same top line) - NOT at the chart's right corner (would hide
  candles there). Positioned relative to the main panel so it follows it
  as the main panel width grows with autotrading later; details panel width
  capped so the pair never covers most of the chart; same color language
  (green up / red down / gold attention / gray neutral)

**INPUTS - exactly 3, no others:** (Mi1 contract; Mi2 amendment grows the
list to exactly 7 - see Mi2 Part 1)
- Risk % per trade (default 1.0) - feeds suggested lot size
- Popup alert (default true) - also everything logged to Experts journal
- ShowDetails (default false) - secondary panel toggle (right side of main panel)
Font size = hardcoded 10. Main panel corner = hardcoded top-left. Push/e-mail
alerts dropped for Mi1.

**EVENT CATALOG (what the event line / journal / popup can say):**

Popup + journal + event line (attention events):
1. "DECLARED BUY/SELL [TF] <branch> - <selector event> at zone ..." - a plan
   is born: full entry/SL/TP/lot/duration/time-stop attached.
2. "declaration target hit" - the destination was reached.
3. "declaration invalidated" - the stop line was hit before earning anything.
4. "declaration stopped at breakeven - half was banked" - earned +1R first,
   then came back to entry; scratch exit, half the position booked at +1R.
5. "declaration timed out (time-stop)" - the plan's clock ran out; setup had
   its chance.
6. "declaration closed early - move failed (no pause past entry)" - the
   candles turned against the idea and no honest target remained.
7. "[TF] TP tightened to X (weakening)" - the living target pulled closer.
8. "[TF] TP extended to X (move healthy)" - the living target pushed further.
9. "selector rejected: stop tighter than 2x spread" - a setup was seen but
   the road is too thin to pay spreads.
10. "selector rejected: lot could not be computed" - broker reference data
    missing/broken (rare).

Journal + event line only (calm events - no popup):
11. "[TF] +1R reached - half banked, stop to breakeven"
12. "[TF] selector passed: no room to the next zone (N pts) - not every setup
    deserves a trade"
13. "[TF] old plan superseded - a new selector took over"

Memory-line endings (one word per retired plan): target hit / invalidated /
timed out / superseded / closed early / stopped at BE.

---

## Step 1 — TREND (approved)

The bot reads trend like human eyes, then confirms with tools:

- **Eyes = price structure itself.** Mark swing highs/lows from raw price
  (zig-zag). Sequence decides: HH+HL = UP, LH+LL = DOWN, overlapping = SIDEWAYS.
  Also measure pullback depth (trend health) and trend age (young/old).
- **Tools = confirmation only, never the boss:**
  - EMA 20 + EMA 50 — slope, order, price side
  - Choppiness Index — trend vs box regime (>61.8 box / <38.2 trend)
  - ATR 14 — the ruler; makes swing thresholds, stops, targets, horizons
    symbol-adaptive (same brain on gold and EURUSD)
- **Verdict output:** direction + confidence + age + health
  (e.g. "UP, strong, young" / "UP, weakening, old — pullbacks deepening").
- Momentum oscillators (RSI/MACD/Stochastic…) are NOT trend tools — they may
  appear later only in signal validation, reduced list.

---

## Mi2 BUILD — IMPLEMENTED (spec-first build complete)

Implementation decisions (all within the approved contract):

- **Inputs 5:** Risk% (1.0), popup (true), ShowDetails (false), Autotrading
  (FALSE), Autotrading scope (enum BOTH / M5 only / M15 only).
- **Identity:** MAGIC_BASE 20261126; M5 = BASE+1, M15 = BASE+2. Positions and
  orders found by magic + symbol - manual trades invisible.
- **Engine:** standard CTrade; filling mode auto per symbol; deviation 20 pts.
- **Placement (Part 1):** resting order AT entry (named BUY/SELL STOP when
  price is on the entry's far side, LIMIT when price is beyond entry); chase =
  MARKET only within the birth bar and <= 25% of the risk-distance gap, lot
  recomputed at the real price (same money risk); SL/TP ride on the order from
  birth. Refusals: retry (journal every 5th), suspend after 20.
- **Caretaker (Part 2):** candle cadence. +1R partial close computed from the
  REAL position volume (chase fills may hold smaller lots); min lot -> no
  split, whole rides. Bridge sends SL + living TP in ONE modify; SL = decl.sl
  which becomes the LOCK LINE at arming and then only ratchets (trail).
- **Trail (Option A, brain side):** newest rest step behind price with 0.1R
  pad, gate >= 0.3R improvement, ratchet never backward. New outcome DO_TRAIL
  "trailed out +X.XR" when the trailed stop is hit (profitable exit); DO_BE
  stays for lock-line hits.
- **Closings (Part 3):** plan not active + hand linked -> close at market /
  delete resting, reason = the plan's OutcomeText; supersede handover retires
  the old hand first, the new plan is placed on the next tick.
- **One captain:** position SL/TP differing from what the bot last sent
  (5-pt tolerance) -> "manual override", bot watches only. Position/order
  vanished externally -> "bot stands down" (brain still records the ending).
- **Persistence/recovery:** SmartTrader_Mi2_plans.bin (version 2) stores plan +
  hand state; on init LoadPlans + HandsReconcile re-link by magic; a saved
  plan whose order/position is missing -> stand aside; a never-placed plan
  (autotrading was off) may place once the switch is on. First-ever placement
  attempt sets that plan's chase window (birth-bar rule).
- **Netting:** any bot position on the symbol blocks new orders (logged).
- **Panel:** gold header (mode + hedging/netting + account currency +
  "BLOCKED - enable Algo Trading" flag); per TF two rows: entry/lot and
  SL(price + money) TP(price + money) P/L realtime via tick value, waiting
  limit shows P/L "--", "--" placeholders when idle. Rows show the REAL
  state even with the switch OFF (silence never hides a position).
- **Master-switch semantics (self-review):** the switch gates NEW placements
  only; an already-linked order/position keeps obeying its plan - caretaker,
  bridges and closings run even with the switch OFF (the LAW: same ending,
  same second). Turning the switch OFF never orphans a position.
- **Resting-order bridge (self-review):** SL/TP of a pending order are
  mirrored via OrderModify (Part 2 b.1); the lot of a resting order is fixed
  at placement (the plan's lot cannot change before the fill, so nothing is
  lost). Order cancellations checked - refusal keeps the hand and retries.
- **Shutdown persistence:** plans + hand state saved on OnDeinit too.
- **LIVE-FEEDBACK ROUND 2 (user, 26 Nov - all implemented):**
  - header row is now just "SmartTrader" (stale "Mi1 - no orders" text retired)
  - DECLARATION section shows BOTH timeframes, each labeled (the old code
    rendered only the first active plan - M15 was hidden whenever M5 also
    held a plan; the auto section had proved both traded); idle TF shows
    "[TF] no active declaration - last: <its own memory>"
  - TrailStop + StoplossAtOrder inputs (see Part 1 inputs above)
  - virtual stop: tick watcher in the hands (bid/ask vs the living stop
    line), close at market on cross, brain records the ending at candle
    close, panel shows the line with "virt" tag, persistence layout v3
  - MODIFY-DISTANCE GUARD (same bug family as the placement rejection): a
    modified SL/TP closer to price than the broker's stops level cannot be
    set - the bridge keeps the CURRENT valid line for that side and lets
    the other side update; protection is never lost (ratchet grace), retry
    next candle. Applies to the position bridge and the pending bridge.
  - RESTART CLOCK (user question answered + fixed): recovery already resumes
    the trail (persisted decl.sl/beArmed/risk0/barsAge + broker-side trailed
    SL + magic reconcile, partialDone restored -> no double banking). One
    imprecision found and fixed: lastThink (the once-per-closed-candle gate)
    was RAM-only -> the restart-spanning candle was processed twice ->
    time-left one bar short per restart. Persistence layout v4 stores
    lastThink; loader accepts v2/v3/v4 files (upgrading never orphans a
    live position).
- **At-entry proximity (LIVE CASE, UK100m 26 Nov):** a stop/limit order must
  sit at least SYMBOL_TRADE_STOPS_LEVEL from the current price; when price
  HUGS the declared entry (the natural straddle) the resting order at entry
  is rejected ("sell stop ... [rejected]"). Fix: |price-entry| < max(stops
  level, 10 pts) -> MARKET immediately ("price at plan entry - broker min
  distance"), lot recomputed at the real price - the instant fill IS the
  plan price (user rule 3, straddle case). Confirmed working on the same
  symbol: seconds later the chase path filled MARKET SELL 0.30 @ 10605.91
  with SL/TP attached.

---

# PHASE: UPGRADATION AND ADDITION

## UPG-1 — DOUBLE-RED EARLY EXIT (APPROVED, IMPLEMENTED)

User watched a live trade rot from profit to big loss while the plan stayed
alive on weakened candles. Rule (human sentence: "the market told me twice the
reason is gone - I leave now with what is left"):

- 1st red candle (health = weakening) -> unchanged: tighten the living TP,
  give the move one candle to recover (single-signal exits = noise trading).
- 2nd CONSECUTIVE red candle -> the plan retires IMMEDIATELY: outcome
  "closed early - weakened twice"; the hands close the position at market
  (banks what remains if in profit, caps the damage early if slightly
  negative). The SL stays as the catastrophe net (gap between closes).
- ALWAYS-ON, no input (core exit discipline, not a walking style).
  Fills the real gap: between entry and +1R there is currently zero profit
  protection (lock arms only at +1R). After +1R the lock/trail dominates.
- Timing honest: exit fires at the CLOSE of the 2nd red candle (closed-candle
  law unchanged - never intrabar). Big win = stopping the slow bleeds.
- Placement in the contract: brain = Step 4 health check amendment; hands =
  Mi2 Part 3 closing factor (existing pathway, new retirement reason).
- NOT under TrailStop (user asked): TrailStop gates only ladder step 3 and
  only after +1R; this rule must work before +1R and with TrailStop OFF.

## UPG-2 — TRADING TIMER (APPROVED, IMPLEMENTED)

- Inputs (UI -> 9): Timer (true/false, default false) + TimerWindow text
  ("HH:MM-HH:MM", daily repeating, PC local clock via TimeLocal read fresh;
  may cross midnight; bad format -> behaves OFF + one warning event).
- While Timer ON && Autotrading ON && inside the window: NEW placements
  pause only. Resting orders STAY ALIVE (a 09:25 order may still fill at
  09:40 and gets full caretaking); trail/caretaker/closings/bridges all
  stay active (the LAW). Never closes/modifies anything existing.
- Visibility: status line "AUTOTRADING ON (mode) [acct] CUR - PLACEMENT
  PAUSED until HH:MM"; one popup at pause start and one at resume; pause
  messages always quote PC time (panel event stamps remain server time).
- Market closed during window: moot (F3 already gates).

## UPG-3 — CSV SIGNAL/TRADE JOURNAL + TODAY/ALL-TIME SCOREBOARD (APPROVED, IMPLEMENTED)

All recommendations accepted by the user. As built:
- Files: Common Files -> Files\SmartTrader\<SYMBOL>_<TF>.csv, one per TF,
  appended forever (fresh files get a header row). Columns: pc_time,
  server_time, tf, event, dir, entry, sl, tp, lot, outcome, R, money,
  what (quoted), why (quoted). Text fields CSV-escaped.
- Rows: SIGNAL (declare, what=selector event/zone/strength, why=branch+trend),
  SIGNAL_END (plan retired, R = exit-close based vs original risk),
  PLACED / FILLED / BANKED / TP_TIGHTEN / TP_EXTEND / TRAIL / CANCELLED /
  TRADE_END (hands side; money = realized P/L incl swap+commission via
  HistorySelectByPosition(position id)). Signals logged even with
  Autotrading OFF (the forecasts are the analysis material).
- Scoreboard: W if R > +0.1, L if R < -0.1, BE otherwise (matches the
  panel's language: target hit / trailed out = W; invalidated / timeout /
  weak-exit at loss = L; lock-line exits = BE). Counters live + rebuilt
  from the journals at startup (survives restarts); today = PC date,
  rolls over in OnTimer.
- Panel: one line under the AUTOTRADING header:
  "today: N signals | W L BE   all-time: N signals | W L BE" (combined).
  Per-TF breakdown to the details panel deferred to UPG-4 (panel style).
- Inputs now NINE: + Timer (false), TimerWindow ("HH:MM-HH:MM" PC time).

## UPG-4 — PANEL STYLE "MIDNIGHT SLATE" (APPROVED, IMPLEMENTED)

User designed the structure line-by-line; palette/width/clock from my
recommendations (all confirmed: "rest you said i am agree").

PALETTE (desaturated, equal luminance - eye-friendly for long sessions):
- body C'16,20,28' midnight slate; title strip C'26,32,42'; border C'54,62,76'
- primary text C'203,213,225' soft off-white (never pure white); dim C'122,132,146'
- up/profit C'72,187,133' jade; down/loss C'231,111,92' coral
- attention/labels C'224,168,82' amber; info C'110,168,220' steel blue
- section labels spaced amber caps (T R E N D ...); real 1px divider lines
  C'44,52,64' between sections; title strip behind row 0

STRUCTURE (user's order):
1. Title: "▌ SmartTrader" + live PC clock HH:MM:SS (440px width now)
2. Context: symbol · type · state · spread (+ NO CONNECTION) - NO bar time
3. S E T T I N G S: AUTO/M5/M15/TRAIL/SL@ORD states; TIMER row: OFF, or ON
   window + paused "resumes in M:SS" / "starts in M:SS" (PC clock)
4. T R E N D: "M5 ▲ UP strong·young ch46" per TF (arrows, dir-colored)
5. D E C L A R A T I O N per TF: header row (arrow dir branch time);
   ONE data line "E ... L... SL... TP... 1x 2/4 · bar M:SS" (bar time lives
   HERE per user); "ev:" = last BRAIN event (tighten/extend/trail/endings);
   idle TF: "no active declaration - waiting · bar M:SS" + its ev row
6. A U T O T R A D I N G: header + HISTORY BESIDE IT (user):
   "AUTO ● ON(both) · t:6s 3W1L2BE · a:47s 28W11L8BE" (● jade/amber-paused/○-off)
   per TF ONE row: "M5 SELL 0.15 SL-3.77 TP+3.01 PL+0.79 @bid/ask virt"
   (realtime exit-side quote; PEND row for waiting orders); "ev:" = last
   TRADE event (placed/filled/banked/closed/override - second stream, user
   structure has event rows in both sections; no duplication)
7. bottom: rolling latest event (contract section 6 kept)

Engine: PaintPanel draws title strip + divider rects ("-----" marker rows);
stale dividers cleaned. Width 420 -> 440 (user approved). Version 2.40.

UPG-4b (live feedback, user screenshot BTCUSDm): 440px showed ~52 chars and
long event/price rows clipped -> width 500 (about 60 chars at Consolas 10) +
a Fit() text budget (58 chars + "...") as the safety net on the three
dynamic rows (brain ev, trade ev, rolling event). Width contract: 440 -> 500.
Version 2.41.

UPG-4c (user: "declaration sl/tp showing only price usd missing; autotrading
sl tp showing amount without $ and price missing" - CONFIRMED both): the two
sections had half-swapped their data. As built:
- DECLARATION per active TF: row 1 = E / lot / left N of M / bar time;
  row 2 = SL price ($risk) + TP price ($reward) - money at the plan's lot
- AUTOTRADING per TF: row 1 = dir lot @ fill price + PL + realtime exit-side
  price; row 2 = SL price ($risk) + TP price ($reward) + virt tag; PEND row 1
  = dir lot @ entry (waiting), row 2 = same SL/TP pairing; idle TF = one row
- Two rows instead of cramming 8 numbers into one line (that needed ~640px);
  width stays 500. Version 2.42.

UPG-4e (user screenshot BTCUSDm 14:05 findings, width part fixed):
- FINDING 1 (confirmed, fixed): dynamic width did NOT engage on the user's
  terminal - TextGetSize per-string silently returned 0 -> panel stuck at the
  500 minimum and rows clipped at the edge. Root cause: trusting a single
  runtime measurement. Fix: Consolas is MONOSPACE -> measure per-char px ONCE
  with a 20-char probe; if the probe also returns 0, fall back to
  8.3px x TERMINAL_SCREEN_DPI/96 arithmetic. Width = chars x per-char px,
  cap raised 900 -> 1000. Version 2.44.
- FINDING 2 (reported, awaiting user decision): the M15 plan declared 07:45
  showed 'left 8/8' at 14:05 - six hours / ~26 M15 candles later. Cause: the
  terminal was hard-closed ~08:00 (last plans-file save at order placement,
  barsAge=0) and the plan clock counts only AWAKE candles - candles closed
  while the PC was off do not exist for it. The position itself stayed
  protected (broker SL/TP). DECISION: user chose (a) honest wall-clock -
  implemented in UPG-4f below.

UPG-4f (user approved decision (a) "like always i will go with your
recommendation"): HONEST WALL-CLOCK for plan deadlines.
- The plan clock now re-derives its age from the declaration stamp on EVERY
  closed-candle evaluation: born = iBarShift(_Symbol, tf, decl.tDeclare);
  honest age = born - 2 (the stamp is r[1] of the birth bar, the age counts
  closed candles AFTER it); if that exceeds the saved age the age is
  upgraded - never downgraded (a live plan keeps exactly the runway it
  earned; an outage adds none). Zero new state, zero new persistence: the
  stamp was already saved since persistence v2. After a restart a stale
  plan times out on the FIRST post-restart closed candle ("timed out -
  time-left spent") and the hands close its position at market
  ("position closed - timed out") - the broker SL/TP covered it the whole
  time away.
- DISCLOSED BOUNDARIES (accepted): away candles are history, not relived -
  SL/TP/candle-health events that happened while away are covered by the
  broker-side SL/TP + the existing external-close detection, not replayed
  by the brain; the UPG-1 redRun counter still counts awake candles only
  (a red candle while away + a red candle back = the 2nd - the close still
  fires). Version 2.45 (init log line un-staled: v2.30 text -> v2.45).

UPG-4g (user cosmetics round: "settings header you written on panel SmartTrader
also write in capital SMARTTRADER vxx / auto trading section there is no
header / check all events line i think there is some truncate across panel"):
- TITLE: "SmartTrader" -> "SMARTTRADER v2.46" (caps + version). New STR_VER
  define is the single version source for the panel title AND the init log
  line (kills the stale-text class of bug; #property version stays literal).
- SECTION HEADER: the autotrading divider now carries a proper letterspaced
  header "A U T O   T R A D I N G" (same style as SETTINGS /
  TREND / DECLARATION; user trimmed the H I S T O R Y tail); the AUTO status + scoreboard row below it unchanged.
- TRUNCATION AUDIT (user: "check all events line"): Fit() rewritten from a
  108-CHAR cap to a PIXEL budget (MAIN_MAXW - 40): a line now truncates only
  at the panel's true capacity (~115 chars at 96 DPI) with a "..." tail -
  the full "not every setup deserves a trade" tail now shows. Applied to all
  three dynamic main-panel rows (brain ev / trade ev / rolling event).
  Details panel had NO budget at all -> same Fit applied to its unbounded
  rows (trend line, MAP location line, declaration lines, events list).
- HIDDEN DEFECT FIXED: the details panel sat at a FIXED x=520 while the main
  panel can now grow past 512px -> overlap. PaintPanel records the main
  panel's actual painted width (g_effWMain); the details panel hangs off it.
  Version 2.46.
- CONSISTENCY CATCH: the F1 out-of-range notice (wrong chart TF) still said
  lowercase "SmartTrader" -> now "SMARTTRADER v2.46" from the same STR_VER.

AUDIT-1 (final line-to-line audit before Step 5; user: "make a details line
to line check of full smarttrader and confirm what we discussed and decided
has been built accordingly ... any logic error or conflict"):
- VERDICT: all decided behavior verified built as designed - inputs 9 exact
  with exact defaults, magics 20261127/28, UPG-1/2/3 semantics, Option A
  ladder math (bank from real volume, 5% lock, 0.3R trail gate, ratchet),
  chase sizing, supersede chain, persistence v6, honest wall-clock,
  one-captain, broker-refusal discipline, CSV column pairing. Findings
  below - all fixed in 2.47:
- FIX 1 (panel honesty): HandsPlace set the trade-stream "order placed"
  row OUTSIDE the if(ok) (un-braced if) - on a broker refusal the panel
  said "order placed" while nothing was placed. Braced into if(ok) at both
  sites (market chase + resting).
- FIX 2 (one-captain for virtual stops): override detection required
  sentSL > 0, so with SLAtOrder=false a manual TP edit was silently written
  back next candle. Guard removed (0-vs-0 never trips on its own; any
  user-attached SL trips it). PLUS: on override of a virtual-stop position
  the plan's current stop line is attached broker-side ONCE as the
  catastrophe net before the bot stands aside (disclosed: the net is a
  snapshot - the brain keeps ratcheting the virtual line, the broker line
  stays frozen; the user may change or remove it, they are the captain).
- FIX 3 (restart bank inference): HandsReconcile assumed "banked" from
  beArmed alone - a partial close refused just before a shutdown was never
  retried. Now inferred from the BROKER's truth: banked iff the position
  volume matches the post-bank remainder (remLots) within half a volume
  step; otherwise the bank retries on the first caretaker pass. Min-lot
  (no split) plans infer banked correctly (remLots == lots).
- FIX 4 (stale Mi1-era text): header banner said "Mi1 ... Forecast only,
  NO orders", the description repeated it, a comment said "exactly 5
  inputs", the header list "exactly 3 inputs", the deinit log said
  "Mi1 stopped". All rewritten to brain+hands reality (inputs = 9:
  3 forecast + 6 trading; logs use STR_VER). TRADES_FILE name kept
  ("SmartTrader_Mi2_plans.bin") - renaming would orphan the live file.
- ALSO DISCLOSED (no action): the panel may show a restored plan's saved
  time-left for up to one candle before the honest clock fires (the brain
  judges at candle close); DO_TP2 is an unused legacy label; a user-managed
  position after plan-end stays broker-protected but panel-invisible.
  Version 2.47.

UPG-4h (user ETHUSDm 17:10 screenshot + rules check):
- TRADING RULES VERDICT (user asked whether the open BUY should have closed
  when a bar closed near the top, the next opened below, and direction turned
  sell): NO - no close trigger. Gap-open below a close is not an exit; the
  trend label flipping DOWN never kills a live plan by itself (plans live by
  candle health; the regime warning counts only the OTHER TF trending against
  an M5 plan - M15 was SIDE -> zero warnings); intrabar flips are judged at
  candle CLOSE only (closed-candle cadence law). Giveback was ~27% (< the
  61.8% red threshold) -> zero warnings, position +$1.04, BE+ locked.
  Exits remain: SL lock line, TP, timeout (left 4/13), two consecutive
  qualifying reds, early-close (no shelf past entry), supersede, user close.
- BUG 1 FIXED - PER-TF BAR CLOCK: the declaration/idle rows showed the CHART
  TF's bar countdown for BOTH timeframes (M15 row read 'bar 4:42' on an M5
  chart when the M15 bar was at 9:42) - a leftover from the pre-UPG-4c
  single-row era. Each row now counts its own timeframe's bar.
- BUG 2 FIXED - WIDTH STILL DEAD on the user's PC: panel sat at ~500 with
  event rows cut ('...by use', '...whol') in v2.47 -> root cause: BOTH
  TextGetSize AND TERMINAL_SCREEN_DPI return 0/unknown on the user's machine
  (RDP/VPS-class), so the v2.44 DPI fallback computed 8.3*0/96 = 0 and
  measurement stayed dead (TextPx 0 -> effW stuck 500, Fit never truncates).
  Fix: third measurement-free fallback - safe per-char constant 10.5px when
  both probes fail - plus a never-zero guard (px = chars*10). Consequence:
  at normal 100% DPI the panel may be a little wider than strictly needed;
  truncation becomes impossible. If rows EVER clip past this build, the
  display scaling is >125% - bump the 10.5 constant.
- Version 2.48.

UPG-6 (user's journal-driven findings, both verified true; user: "sideways
was weak as we did not work on previously ... i will rely and accept what
fixes you recommended"):
- FINDING 1 (user's eye, confirmed by the CSVs): in sideways markets the
  bot forecast/declared bar counts that never matched reality - the clock
  divides distance by per-bar speed, but a range does not WALK toward the
  target, it wanders; plans lived on fictional runway.
- FINDING 2 (user's eye, confirmed): trades went profitable in the first
  bars then reversed to loss - all 5 losers were BREAK-type entries in
  sideways/transition (chop 51-57) or against their own trend; both winners
  were FADE-type (rejection/trap) in genuine movement (chop 16-33). Root
  cause: the selector ignored the regime - the bot took break-chases whose
  own scenario tree said "fade the edges".
- FIX-A REGIME-HONEST TRIGGERS (gate sits BEFORE the supersede block - a
  trigger the regime disbelieves can never kill an alive plan; blocked
  selectors pass with an honest panel message, no journal row - journals
  stay for real plans): break/flip (follow) triggers require a REAL trend
  IN AGREEMENT (tRegime == TRG_TREND i.e. chop <= 38.2 AND bestDir ==
  tDir); in a range or against the trend -> "selector passed: no real
  trend - ranges do not follow breaks" / "break against the trend - never
  chase it". Fade triggers (rejection/trap) stay ALWAYS available (the
  range tool AND the pullback tool) except one rule: never fade a STRONG
  trend (tConf == TC_STRONG && dir != tDir).
- FIX-B HONEST RANGE CLOCKS: EstBars discounts progress per bar to 60% in
  non-trending regimes (wander factor) and caps the runway at ONE stall
  window instead of three (M5 ~12-14 bars, M15 ~8-10 bars) - a range plan
  pays within one window or retires and frees the slot.
- REPLAY of the first live day under the final rules: trades 1,2,5,6
  blocked (break in range / against strong trend); trade 7 (the +1.43
  winner) also blocked - it was a break in borderline chop with a SIDEWAYS
  structure read (the honest price of the discipline, refining the earlier
  ~+$2.57 estimate); trade 3 stays (with-trend rejection fade, its loss is
  a legitimate with-trend outcome); both fade winners stay. Day becomes
  +$1.32 on 3 trades instead of -$0.05 on 8.
- UNCHANGED: all exits, quality gates (0.6R chop floor, road room, 2x
  spread), the timer, and the warning machinery. Step 5 will grade
  trigger x regime from the journals and tune thresholds with sample size.
- Version 2.49.

UPG-6b (user: "all events label could you please check and confirm they are
honest and correctly showing? will you make events more proper language?"):
- HONESTY AUDIT: verified every event states what actually happened (the
  AUDIT-1 refusal fix holds; refusal paths say refused/retrying, stand-downs
  say so, UPG-6 passes say why). TWO REAL GAPS FOUND AND FIXED: plan-ending
  events fired as untagged "declaration <note>" and the two selector
  rejections were untagged - none of them reached the per-TF brain event
  stream (the [M5]/[M15] capture) and the rolling line did not name the
  timeframe. All three now tagged: "[M5] plan ended - ...",
  "[M5] selector rejected: ...".
- LANGUAGE PASS (14 templates, zero behavior change): chase jargon ->
  "price already at the entry - filled at market" / "price crossed the
  entry - filled at market to keep the trade"; the duplicated
  "position closed - closed early" form -> "position closed (closed
  early)" / "resting order cancelled (plan ...)"; +1R rows -> "stop moved
  to the lock line", "lots" plural; trail -> "under the newest rest step
  (+0.4R now locked)"; rejections -> full sentences; fill -> "entry order
  filled - position now tracked". OUTCOME VOCABULARY UNCHANGED (target
  hit / invalidated / timed out / closed early / superseded / stopped at
  BE / trailed out) so the CSV data and the future Step 5 reader stay
  stable. Journal what/why texts untouched (they are the exam evidence).
- Version 2.50.

UPG-6c (user: "final one check csv and reconfirm what needed to record csv
is populating like that" + "panel width map the events text length and
then fixed the width of the panel and height as well to cover all text
properly"):
- CSV COVERAGE AUDIT: all 10 real-plan event types verified journaling
  (SIGNAL / PLACED / FILLED / BANKED / TRAIL / TP_TIGHTEN / TP_EXTEND /
  SIGNAL_END x2 / TRADE_END x3 / CANCELLED) - Step-5 grading questions map
  to columns: trigger+zone+strength -> SIGNAL.what; branch+regime+chop ->
  SIGNAL.why (trendLine); bar-count forecast vs reality -> SIGNAL.tp-bars
  vs SIGNAL_END timing; plan R -> SIGNAL_END.R; real money -> TRADE_END
  money (profit+swap+commission); discipline stories -> what/why texts.
  ONE GAP FOUND + FIXED: the UPG-6 pass decisions were panel-only - the
  exam could not ask "how often did the pass-gate save us". New CSV row
  event=PASS (dir + reason + why, no money) at 3 sites: follow-gate,
  fade-vs-strong gate, road-room pass. Scoreboard/LoadStats untouched
  (PASS rows are not counted - confirmed against the reader code).
- PANEL WRAP-NOT-TRUNCATE: Fit() retired. New AddWrapped() word-wraps long
  text onto indented continuation rows at the panel's base width
  (MAIN_W - 30): the panel keeps its comfortable width, and the HEIGHT
  grows (rows x rowH) to cover every word. Applied to all 7 long-text
  rows: brain ev, trade ev, rolling event, details trend line, details MAP
  line, details declaration lines, details events. Row buffers 60 -> 72
  (main) / 60 -> 84 (details) for the continuation rows. No more "..."
  anywhere on the panel - full text, always.
- Version 2.51.

UPG-7 (user watched a BTC M15 fade climb to +$1.77 (=0.45R) and rot back to a
lucky +$0.25 exit - "trailstop did not active"; concept, user's words: the
human and the bot watch the same candle strength, the difference is "the bot
acts after it is active while the human trader remains active all the time";
user approved 2026.11.30). MARKED FOR IMPLEMENTATION - user asked to first
understand the sideways-declaration lackings (see UPG-8 proposal below);
code comes after that answer is delivered and digested:
- SCOPE: non-trending regimes (TRG_BOX / TRG_TRANS) only. Trend trades keep
  today's exact ladder (lock at +1R, trail after) - early nets strangle
  trends' deep pullbacks.
- EARLY SHELF LOCK: in those regimes the Option-A ladder may arm at
  ONE-THIRD of the risk (bestFav >= 0.33R; threshold chosen from the
  watched evidence - the 0.45R peak sat between the naive 0.5R idea and
  +1R): stop steps under the newest minor shelf, but ONLY to a level that
  locks >= +0.2R (never a scratch). Bank-half stays a +1R event. New panel
  ladder stage "· shelf +0.2R" before "BE+ locked".
- THE HUMAN CLOSE (pattern exit; ALL four must hold at one candle close):
  (1) plan HAD real profit (bestFav >= 0.4R); (2) profit GONE (favorable
  now <= 0.1R); (3) reversal confirmed itself - closed candle against the
  plan AND opened beyond the previous candle's close; (4) weak context -
  non-trending regime OR weak birth (zone strength < 55).
  -> DO_CLOSED "human close - the story died"; position obeys via the LAW.
  Not gated by InpTrailStop (it is judging, not trailing). Coexists with
  UPG-1: whichever fires first ends the plan; the other stands down.
- USER'S JOURNAL OBSERVATION (recorded for Step 5): ~10 sideways closes
  watched live, all losses, each declared 11-12 bars and a large target,
  each dead within 2-3 bars of life. To be graded against the CSVs - this
  is the evidence that the DECLARATION itself (not just management) is
  trend-shaped in ranges (see UPG-8 PROPOSAL, not yet approved).
  -> SUPERSEDED by the approved final design below (same day).

UPG-8 PROPOSAL (NOT yet approved - the range-native declaration; presented
to the user with the lackings analysis): in non-trending regimes declare
to the NEAREST HALFWAY shelf (mid-range / nearest opposing minor level),
not the far edge: target ~0.5-0.8R, clock = that half-traverse at the
market's own pace (~4-7 bars typical), far-edge goals stay a TREND-only
shape. Step 5 grades whether fades ever pay full bridges before this is
adopted.

UPG-7/8 FINAL - APPROVED (user's own three-input design, 2026.11.30;
"how is that" round refined, then the user corrected two semantics:
input 1 is an AUTOTRADE gate (declarations always continue), and PROT
default = BOTH "let me see how it works"):
1. InpSideTrade SIDEWAYS TRADING (default TRUE): when OFF, range-born plans
   still DECLARE (entry/TP/SL/bars exactly as normal) but are never traded -
   event at declaration: "[TF] sideways trade off - No trading (forecast
   only)"; the hands silently skip placement (gate beside TradeAllowed).
   Scope frozen at plan birth (bornRange flag, persistence layout v7 -
   loader accepts v2..v7); already-live positions unaffected (master gates
   NEW placements only, the UPG-2 pattern).
2. InpSide3Bar SIDEWAYS 3-BAR (default TRUE, user's core idea): range-born
   declarations run the NORMAL pipeline first, then compress: target pulled
   to the 3-bar traverse (3 x pace x 0.6 range discount), never beyond the
   normal target; clock capped at 3 bars; SL untouched (zone structure);
   if even the 3-bar view cannot pay minR -> PASS, journaled "the range
   cannot pay in 3 bars" (weakest fades die here). OFF = the UPG-6
   discounted clock unchanged (A/B testable for Step 5). SIGNAL why rows
   carry " | 3bar-decl" so the exam can split the two declaration shapes.
3. InpEarlyProt dropdown (default BOTH - user wants to observe): scope of
   the UPG-7 package - EARLY SHELF LOCK (arm at 0.33R, stop under the
   newest minor base, always >= +0.2R locked, ratchet, panel stage
   "shelf +0.xR") + THE HUMAN CLOSE (had >= 0.4R -> gave back to <= 0.1R
   -> candle closed against the plan AND opened past the previous close ->
   weak context (non-trending or TC_WEAK) -> DO_CLOSED "human close - the
   story died"; not gated by TRAIL - it is judging, not trailing;
   coexists with UPG-1, whichever fires first). NONE / BOTH / ONLY
   SIDEWAYS / ONLY TREND; scope read at evaluation time (the human judges
   the market as it is now).
- Inputs 9 -> 12; SETTINGS panel gains a second row: "SIDE x - 3BAR x -
  PROT x". Version 2.52.

COMPILE FIX 2.54.1 (PR #19 merged 0aa48d9): the sideways-off event block
had landed outside DetectAndDeclare (class scope, bare if illegal) - moved
inside after the SIGNAL row. User's compile caught placement, which brace
balance cannot see.

UPG-8 REFINEMENT (user, after live screenshot showed a "the range cannot
pay in 3 bars" pass at 08:00: "for 3 bar allow trade riskfactor will not
check - it will only check the main tp bot proposed, and the 3 bar tp will
be in positive value from entry price"): the reward floor is NO LONGER
re-applied to the compressed 3-bar target. Rationale (user's): the floor
was already vetted on the MAIN target by the normal pipeline; the 3-bar
exit is just a tighter plan and the user ACCEPTS short risky trades. The
only remaining test on the compressed exit: positive from entry in the
trade's direction (defensive check - by construction it always is). The
"range cannot pay in 3 bars" PASS is gone; range fades now trade with
near-TPs. HONEST TRADE-OFFS RECORDED: winners shrink (may be a fraction
of R) while the SL stays 1R - the scalping profile, relying on the fade
hit-rate; ultra-close TPs can be spread-eaten (BTC spread 640pts) - Step
5 grades whether a minimum TP-over-cost line is needed later. minR KEPT
in the normal-pipeline TP candidate selection (main target vetting
untouched). Version 2.55 (title catches up the .1 as well).

UPG-9 (user approved the competitive-analysis adoption 1-2-3: "okay
implement. i will check if it improve our smarttrader quality"):
- 9a IMPULSE-VS-NOISE FILTER (adopted from ICE - Impulse Confirmation
  Engine): before any zone selector runs, the trigger candle must be a
  REAL move - body/wick fraction >= 0.45 of its range (fades are
  wick-driven, follows are body-driven - either qualifies) AND trigger-
  candle volume >= 1.2x the 20-bar average. Failure -> AddEvent "selector
  passed: noise candle - no impulse (vol Nx)" + PASS journal row. Sits
  at the top of DetectAndDeclare - the strongest zone cannot save a
  meaningless trigger. Closed-candle law respected (judges bar 1).
- 9b INSIDE-BAR COMPRESSION BREAK (adopted from Price Action Day Trader /
  OHLCMTF family): 5th selector event. Previous candle fully INSIDE its
  mother (r2 inside r3 - compression resting on the zone), trigger breaks
  the mother's extreme AND closes beyond it -> follow-class entry, mapped
  into the UPG-6 follow gate (needs agreeing trend, exactly like decisive
  breaks). Journaled as "inside-bar compression break".
- 9c SLIPPAGE LOG (adopted from the Smart Trade Assistant neighborhood):
  every MARKET (chase) fill journals a SLIPPAGE row - asked price, got
  price (ResultPrice), gap in POINTS. Step 5 can finally measure what
  fast-market entries cost. Resting-order fills are not chased - no row
  by design (SLIPPAGE only where slippage can exist).
- NOT ADOPTED (recorded): SafeScalperPro (breakout-chaser, out-disciplined
  by UPG-6), VR RSI (lagging oscillator vs structure-first law),
  Autochartist/Trading Central (external heuristic service; in-house
  strength grading covers it), EA31337 (framework without edge), ONNX
  price forecasting (community verdict: naive-guess level; deferred to
  post-Step-5 CLASSIFIER on our own journals). Version 2.56.

INPUT HOUSEKEEPING (user: "organize our inputs into proper group and in
logical order"): the 12 inputs now carry native `input group` sections in
the terminal dialog, in pipeline order: FORECAST & RISK (risk %, popup,
details) -> AUTOTRADING (master, scope) -> SIDEWAYS PLAYBOOK (trade,
3-bar, early protection - the user's trio together) -> ORDER PROTECTION
(SL-at-order, trail stop) -> TRADING TIMER (window, PC time). Pure
cosmetic reorder: .set presets are stored by name, values unchanged.
Version 2.53.

DIALOG REORDER v2 (user's own layout): FORECAST & RISK moved to the BOTTOM;
ORDER PROTECTION group dissolved - SL-at-order + TRAIL STOP now sit inside
AUTOTRADING (4 groups total). DEFAULT CHANGES (user-directed): popup alert
true -> FALSE (popups off by default), TIMER false -> TRUE (window active
out of the box), timer window "09:30-12:00" -> "17:00-09:15" (the
overnight quiet window the user actually runs). Version 2.54.

COMPILE FIX (user F7: 'if' - unexpected token, SmartTrader.mq5 1730): the
sideways-off announcement block had landed OUTSIDE DetectAndDeclare (after
its closing brace - class scope, where a bare if is illegal; my balance
checker counts braces, not statement placement - the user's compile caught
what it cannot). Block moved inside, after the SIGNAL journal row.
No behavior change - the event fires at the same moment as before.
- DYNAMIC WIDTH: PaintPanel now MEASURES every row with TextGetSize
  (Consolas 10) and sizes the panel to the widest row + padding, clamped
  [500 .. 900]. No fixed budget guessing - the panel always fits its text.
  Fit() remains only as a rare 108-char safety cap on the three dynamic
  event rows. Details panel inherits the same engine.
- LADDER STATUS on the position SL/TP row (user approved placement +
  three stages): plan alive & < +1R -> "· await +1R"; armed, no steps ->
  "· BE+ locked" (SL money already positive - the lock); trail steps taken
  -> "· TRAILxN" (N increments per structure step, persisted). Needs a
  trailSteps counter on the plan -> persistence layout v6 (loader still
  accepts v2..v5). PEND/idle rows show no tag (nothing laddering yet).
  Version 2.43.

## PHASE BUILD NOTE

UPG-1 + UPG-2 + UPG-3 were built in ONE code round (one compile for the user),
version 2.30. Persistence layout v5 (adds the redRun counter; loader still
accepts v2..v4 files). Scoreboard is forecast-based (signals + endings); trade
money lives in the CSV TRADE_END rows.
