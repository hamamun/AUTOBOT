# checkfix.md - the check-and-fix working document

> Born from the Q&A session of Dec 5 (v5.12 deployed, exam pending).
> A fix enters this file FIRST (spec, anchors, acceptance); it becomes
> code only on the user's build word. The ledger (abb.md) records it
> as law when built.

---

## FIX-1 (Q1, user-ordered): THE COOLDOWN IS THE FORECAST'S OWN N BARS

**The user's law (his words):** "cooldown zone should be that forecasted
bar, not fixed 20 bars" - a zone fired and DECLARED stays silent for the
forecast's own ~Nb (the same counter the panel shows in the running x/Nb
line and that TIME UP now closes at). A 10-bar story silences its zone
for 10 bars, not 20.

**Current behavior (code, read Dec 5):**
- `HN_COOL 20` (Hunt.mqh:28) - a fired zone stays silent 20 CLOSED bars,
  every TF, every zone, regardless of what the jury did with the fire.
- Record: Hunt.mqh:289-291 (`hasFire = true; fireT = bar1.time; fireLvl = lvl`).
- Silence check: Hunt.mqh:281-286 (within 1 ATR of the fired level and
  shift <= 20 -> "cooldown: <level> - N bars left" instead of FIRED).
- Auto-expiry: Hunt.mqh:271-273.
- Known hole the fix also closes: the cooldown starts even when the jury
  REFUSES the fire - then there is no forecast, no ~Nb, and the zone is
  still silenced for 20 bars with nothing running.

**New behavior:**
1. Fire + jury DECLARES (BASE or ALT) -> that zone (the level) goes
   silent for exactly n = f.durBars bars, counted from the fire bar.
   The cooldown and TIME UP now share one clock: at bar n the contract
   ends (TIME UP) and the zone reopens on the same bar - the user's
   cycle: forecast -> order -> clock -> fresh forecast, same place
   allowed again.
2. Fire + jury REFUSES -> NO cooldown (proposal - the watchman may ask
   again whenever the market re-presents a trigger; the jury answers
   honestly every time). Decision point marked for the user; default
   until his word: no cooldown on refusals.
3. Early retirement (WITHDRAWN / DEAD / SL / TP before bar n) does NOT
   shorten the silence - the law is literal: n bars from the fire bar.
4. Opposite-side trigger at the same zone inside the window: still
   silent (the user confirmed: "same zone same type fire so not again"
   - and an opposite fire at a live forecast's own place "should not
   supposed to be"; the zone is quiet to BOTH sides while the story
   lives).
5. Per-TF as today: M5 zones count M5 bars, M15 counts M15, M30 counts
   M30. Different TF zones never block each other.

**Code plan (on the build word):**
- Hunt.mqh: gains `NoteForecast(double lvl, int bars)` - Decision calls
  it right after a successful TryDeclare (Decision.mqh, after f.live =
  true). Hunt stores coolLvl/coolUntil instead of the fixed HN_COOL
  shift; the silence check compares the same 1-ATR proximity with
  `coolBarsLeft` instead of `HN_COOL - shift`. HN_COOL remains only as
  the refused-fire default IF the user orders one.
- Decision.mqh: one call added after declaration; ALT declared-then-
  pending cools from the fire bar (the contract's clock starts at birth,
  not at the re-kiss - TIME UP already counts this way via f.born).
- sim_decision_check.py: mirror + scenarios (declared 10b zone silent
  10, reopens at 11; refused fire leaves no silence; early WITHDRAWN
  does not shorten; opposite side silenced in-window; per-TF
  independence).
- F7 = the oracle. v5.13 both sites. PR only on the user's word.

**Acceptance:** sim all-PASS -> F7 0 errors v5.13 -> user runs it -> the
journal shows "cooldown: <level> - N bars left" with N = the forecast's
own n on every declared zone.

---

## Q2 (expert view, NO code - awaiting the exam data): THE REVERSAL THAT COMES LATE

**The user's scenario:** the forecast is born, the market does not go as
expected, and after some bars a REAL reversal appears. "In such cases we
have to work." (He also graded the engine: M30 fine, M15 soso, M5 the
weakest - carried here for the evidence plan.)

**What the code ALREADY does, door by door (RunLive order, verified):**
1. **The reversal crosses the story line** -> DEAD same bar (close-cross
   of bar/swing extreme, Decision.mqh:374) -> hands close.
2. **The reversal is strong enough to flip the same-TF eye** ->
   WITHDRAWN instant close (v5.11; Decision.mqh:417) - this is the
   "real reversal" door; the v5.12 WITNESS lines now measure every flip
   so the next exam grades it with data.
3. **The reversal runs to the stop** -> SL fires broker-side: -1R, the
   maximum loss by design (SL checked before TP, Decision.mqh:381).
4. **The reversal comes AFTER profit** -> the chandelier trail (2.2 x
   ATR from the 12-bar extreme) has walked the SL behind price; the
   cross closes with profit locked (Decision.mqh:433 + the v5.10 wire).
5. **The reversal is slow - nothing fires** -> TIME UP ends the stale
   contract at bar n (v5.12, Decision.mqh:449); the next bar's fresh
   jury re-reads the market and may take the reversal as a NEW forecast.
6. An opposite trigger firing at a DIFFERENT level while the forecast
   lives is journaled (OPPORTUNITY) but cannot declare - one contract
   per TF (Decision.mqh:151, !f.live).

**The honest gap (found while checking, no code without the user):**
a fire lives only on its own bar. If the opposite trigger fires on bar k
while the old forecast is still alive, and the old forecast closes on
bar k+1 (TIME UP / WITHDRAWN), the opportunity is GONE - the market must
present a fresh trigger. Usually fine (real reversals re-present
hammer/star/engulf for bars), but a sharp V can leave us flat for a few
bars. Candidate law: a missed-fire window (an unconsumed fire stays
declarable for K bars after a retirement) - touches the closed-bar
consumption rule, needs the user's word + exam evidence before building.

**The unwired whisper (verified Dec 5):** the eye's health/intact/conf
fields are read by NO door - only v.dir. The Dec 1-4 exam showed the eye
weakening (strong -> moderate, pullback deep) 3.5 hours before the flip
it never acted on. Candidate law (the whisper door) stays in the drawer
until the WITNESS data proves it - one signal never closes, per the
user's "not false" rule.

**The M5 weakness (the user's grading, carried):** candidates for the
next exam's data read - M5's eye flips fastest (whipsaw), M5 spread is
the largest fraction of 1R, M5 churn is the highest. Possible future
laws: parent-agreement (M5 forecasts only with the M15 eye), a higher
vote floor on M5 only, or a wider room gate on M5. EVIDENCE FIRST: the
v5.12 run's WITNESS + FORECAST + REFUSED rows decide - no law from
theory (the Dec 1-5 lesson).

*This file is the gate: a fix here is BUILDABLE only on the user's word.*
