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
2. Fire + jury REFUSES -> NO cooldown - RESOLVED by the user's own
   words in the swap-door discussion ("this is for existing forecast,
   when no forecast exist then as usual no cooldown zone and nothing"):
   the watchman may ask again whenever the market re-presents a
   trigger; the jury answers honestly every time.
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

## FIX-2 (user-designed, all pins confirmed): THE SWAP DOOR - a real reversal retires the old story and opens the fresh one

**The user's law, his example (buy forecast ~10b):**
- bar 2 close: opposite reversal appears, even with every watchman door
  passed -> NOTHING. The buy continues (protection).
- bar 3 close: a REAL reversal - all watchman doors passed AND the fresh
  jury DECLARES the sell -> in that one bar close: (1) the buy forecast
  is dead, (2) the running buy order is closed, (3) the fresh sell
  forecast opens at bar 4 and autotrade follows. The cycle turns.
- "refused" is NOT a branch: if the fresh jury refuses, that reversal
  was not a real reversal - nothing happens, the buy keeps running
  under its own doors. One rule, no special cases.

**The confirmed pins:**
1. ELIGIBILITY: protection during ages 1-2; first swap chance at the
   close of bar 3 (age >= 3, the birth bar counted as bar 1 - the same
   counter the panel shows).
2. TIMEFRAMES: ALL THREE - M5, M15, M30, same rules (the user overrode
   the agent's M30-exclusion advice).
3. ZONE COOLDOWN ON SWAP: each fresh forecast carries its own zone and
   its own n, counted the same way. The swapped-out story's zone
   cooldown is superseded - Hunt keeps ONE cooldown slot per TF (the
   live forecast's zone + until); a swap overwrites it. No lingering
   "old bar" is tracked.
4. WITHDRAWN stays separate and instant (the v5.11 eye-flip law - no
   age guard, unchanged). The 3-bar guard belongs to THIS door only.
5. No live forecast -> everything as usual (FIX-1 rules; nothing new).

**"Real reversal" = the FULL pipeline (no new detector):** opposite
trigger at a valid level, H4 tide respected, spread sane, not on
cooldown (the swap's own zone check), and the fresh jury votes its
gates and DECLARES. Everything reuses the existing watchman + jury.

**The bug the check found (mandatory fix, already designed):** a
same-bar swap makes the hands see the NEW story while holding the OLD
ticket - Hands.mqh:108-111 would SyncStops the old position with the
new story's SL/TP. Fix: the hands remember the forecast's birth bar
(f.born); if it changed, the story changed -> close the tracked trade
FIRST, then open fresh. Swap-race scenario goes into the sim.

**The atomic order (protects the user's rule):** on an opposite fire
with age >= 3: capture the old story's identity (branch/grade/entry) ->
run TryDeclare on the fresh fire -> ONLY if it declares: journal
"REVERSED: <old branch/grade> retires - the fresh <new> takes the
story" and let the born-guard swap the ticket. A refused fire leaves
the old forecast untouched (TryDeclare writes contract fields only
after every gate passes - verified in code). The old forecast is never
murdered by a weak counter-signal.

**Code plan (on the build word):**
- Decision.mqh Update: the swap branch before the current declaration
  gate (opposite fire + age >= 3 -> the atomic sequence above). New
  constant DC_MINAGE 3.
- Hands.mqh: the born-guard (tracked f.born vs dec.f.born -> close
  then open; ALSO clears a tracked pendTicket - the swap must kill
  the old pending too, see FIX-3 law 4).
- Hunt.mqh (with FIX-1): NoteForecast replaces the slot on swap.
- sim_decision_check.py: mirror + scenarios - bar-2 fire impotent,
  bar-3 swap (old retired REVERSED, new declared, journal order),
  refused fire leaves the old alive untouched, born-guard swaps the
  ticket without SyncStops contamination, M30 swap legal, WITHDRAWN
  unaffected by age, cooldown slot overwritten on swap.
- F7 = the oracle. v5.13 both sites (builds together with FIX-1).
  PR only on the user's word.

**Acceptance:** sim all-PASS -> F7 0 errors v5.13 -> user runs it ->
the journal shows REVERSED rows only at age >= 3 with a fresh declared
forecast, and never a refused-fire retirement.

---

## FIX-3 (user-ordered, four laws): THE ALT PENDING - BORN OF THE FORECAST, DIES WITH IT

**Law 1 + 3 - the coupled half-life (replaces the fixed 10):** the
pending's life belongs to the forecast's own n, NOT the constant
DC_EXPIRY 10 (Decision.mqh:37, used only at :480 - retired by this
fix). "passing 50% bar still remain pending then alt pending order
will be dismissed/closed/cleared": at the close of the bar where HALF
the plan has passed (age*2 >= n) with NO re-kiss, the pending is
cancelled and the forecast retires: "EXPIRED half-life (m/nb
untriggered)". n=10 -> dismiss at bar 5; n=3 -> bar 2 (2*age >= n).
A filled pending is a position and obeys TIME UP at n as built.

**Law 2 - PERFECT SYNC, the gap the check found (real bug):** the
user's law: "forecast tp change then it will change. forecast entry
updated or tp updated - all reflect at the pending by refreshing it."
CODE TODAY (verified): the hands sync ONLY a filled position
(Hands.mqh:112, SyncStops when ticket > 0); a resting pending is
placed once (with its stops) and NEVER modified again - the trail's
walking SL never reaches the pending until fill, and no wire exists
for entry/TP changes. FIX: SyncPending(dec) - every closed bar with
pendTicket > 0: if the forecast's entry/sl/tp differ from the resting
order's, OrderModify price/SL/TP (same wire + journal wording as
SyncStops: "stops synced (pending)"). Honest note for the build: TODAY
no code mutates f.entry/f.tp after declaration (only f.sl walks via
the trail) - the law makes the wire exist so ANY future update
reflects the same bar, and the trail reaches the pending immediately.

**Law 4 - reversal kills the pending too (already true, made
explicit):** the retirement sweep deletes any pending when the
forecast dies (Hands.mqh:145-160, proven by S32/S50). The swap's
born-guard must clear BOTH the old ticket AND the old pendTicket
before opening fresh - a pending waiting at the re-kiss when the
REVERSED fire declares dies that same bar close.

**BONUS FINDING (the check, must fix with this batch): the touch
doors have NO trigged guard.** RunLive's SL/TP touch doors
(Decision.mqh:381-390) fire for an UNTRIGGERED ALT pending: price
reaching TP without ever re-kissing retires the paper trade as
"TP REACHED" with NO POSITION (a phantom exam win), and a pre-re-kiss
stop touch reads "STOPPED -1R" with no money lost. FIX: the touch
doors require f.trigged (paper trades die honestly: DEATH close-cross,
WITHDRAWN, the re-kiss itself, the half-life expiry - never a phantom
money claim). No-Promise Law enforced.

**sim additions:** half-life dismiss at n/2 (n=10 -> bar 5), filled
pending still lives to TIME UP at n, SyncPending refreshes SL/TP/entry
on the resting order (FakeBroker OrderModify), the swap deletes the
old pending same bar, untrigged TP touch does NOT claim "TP REACHED"
(dies honest instead), untrigged DEATH still retires.
F7 = the oracle. v5.13 = FIX-1 + FIX-2 + FIX-3 + FIX-4 + FIX-5. PR only
on the user's word.

---

## FIX-4 (user-ordered persistence amendment): THE ORDER KEEPS ITS FORECAST ALIVE ACROSS RESTARTS

**The user's law (his words):** "if for any forecast order is running
then possible to have persistence. if no order running against any
forecast then it is fine to be cleared. change timeframe survival must
remain." Three clauses:
1. forecast WITH a running order (position or pending) -> survives
   terminal close / MT5 reopen / PC restart: the forecast and its
   order are reunited after restart.
2. forecast WITHOUT an order -> cleared, as today (clean start).
3. chart TF switch survival -> UNCHANGED (the v5.05 law stands).

**Mechanism (terminal GlobalVariables - survive terminal close AND PC
restart, flushed to disk by MT5):** on every contract change
(declare / retire / stop-walk / swap) Decision writes its forecast to
namespaced GVs - "AB_<symbol>_<tf>_<field>": live, dirn, branch code,
votes, entry, sl, tp, lots, riskDist, oneRmoney, tpMoney, death, born,
durBars, trigged, lastEyeDir, tracked ticket. Retirement deletes the
TF's GVs. Panel banner: "(restored with order)".

**Restore rules (OnInit):** FIRST read the tracked ticket's history
(GV carries it): the broker already CLOSED it while the terminal was
off (SL/TP fired, or the user closed from elsewhere) -> the honest
close is recorded from the deal history ("CLOSED SL/TP ... (real) -
closed while the terminal was off") and the forecast retires through
the normal coupling door - a true record, never a bare dismissal.
Order still RUNNING -> adopt and let the doors decide:
- story still valid -> resumes exactly where it was (panel "(restored
  with order)").
- story already expired/changed while offline (age past n -> TIME UP;
  death line crossed -> DEAD; the eye flipped -> WITHDRAWN; the trail
  crossed -> EXITED) -> the first closed bar retires it under the
  NORMAL rules, the trade closes, all journaled with their true names.
GVs found but NO order AND no closed deal in history (advisor mode,
given-up opens) -> clear, journal the dismissal, the orphan sweep
handles anything unclaimed (today's net). Stale GVs (age >= n, wrong
symbol/magic) -> clear, journal.

**Honest crash gap (no-promise law):** MT5 flushes GVs periodically
and on clean close; a hard crash (power loss) can lose the last
minutes -> GV gone but order alive -> the orphan sweep closes it.
The safety net always exists; the worst case is a swept trade, never
an unsupervised one.

**sim additions:** restore truth table (REASON_CHARTCHANGE keep as
today; terminal reopen + GV + running order -> restore+adopt; GV +
offline death in history -> honest close recorded, normal retirement;
GV without order -> clear + sweep; stale age -> clear; advisor mode ->
clear), adopt-does-not-reopen, SL/TP verify-and-sync on restore,
retirement deletes GVs.

---

## FIX-5 (user-ordered, option A): THE OUT-OF-RANGE FACE RESTORED - TWO LINES ONLY, STATE KEPT

**The user's law:** the Ch1.5 panel contract returns byte-exact - on any
chart outside M5/M15/M30 the face shows ONLY:
```
AUTOBOT vxx
OUT OF RANGE - return to M5 / M15 / M30
```
(the v5.05 additive form - banner on top of the full live face, with the
"(state kept)" suffix - is retired). AND: "our current forecast will
remain persist once get back to m5/m15/m30" - the excursion must not
erase anything.

**What already exists (verified, v5.05 chain - no new mechanism needed):**
- leaving the range: OnDeinit(REASON_CHARTCHANGE) records reason+symbol;
  OnInit on the foreign TF restores (skips every wipe) and stays
  attached with the 1-second heartbeat (AUTOBOT.mq5:313-319).
- while out of range: the engines keep their OWN clocks - OnTimer runs
  clock+hands every second, OnTick runs eyes+hunt+decision on their
  configured TFs (never the chart's). The live forecast's doors, trail,
  TIME UP, WITHDRAWN all keep working; orders stay supervised.
- returning to M5/M15/M30: REASON_CHARTCHANGE + same symbol -> restore
  chain fires again -> full face repaints with the SAME state.
- FIX-4 adds the terminal-restart layer on top (GVs + re-adopt); the
  two fixes compose without touching each other.

**The change (small, face-only):** UpdateFace - when !TFAllowed, paint
the two contract lines and STOP (no clock row, no trend, no forecast
rows, no auto row) and skip UpdateSecondary (the secondary panel is
part of the full face). The banner text returns to the exact Ch1
wording - no suffix. Panel/persistence code untouched.

**One flagged decision - RESOLVED (user's word, Dec 5): as built.**
While out of range, NEW fires keep declaring (v5.05: the engines never
sleep) - with hands ON, an order can open while the screen shows only
two lines. No guard line. The journal records everything; the LIVE
forecast is always managed either way.

**sim additions:** out-of-range face = exactly 2 rows (header+banner,
no clock/trend/forecast rows), return repaints the full face, the
restore decision table unchanged (8 cases), the banner text byte-check.
F7 = the oracle. v5.13 = FIX-1 + FIX-2 + FIX-3 + FIX-4 + FIX-5. PR
only on the user's word.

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
SUPERSEDED by FIX-2 - the swap door IS the fresh-entry path (the
reversal declares directly at the swap; no missed-fire window needed).
Kept here for the record of how the design evolved.

**The unwired whisper (verified Dec 5):** the eye's health/intact/conf
fields were read by NO door - only v.dir. The Dec 1-4 exam showed the
eye weakening (strong -> moderate, pullback deep) 3.5 hours before the
flip it never acted on. SUPERSEDED: the user ordered the whisper heard
(FIX-6) - not as a closer (his "one signal never closes" rule stands;
only the flip closes) but as a TARGET-TIGHTENER. See FIX-6.

**The M5 weakness (the user's grading, carried):** candidates for the
next exam's data read - M5's eye flips fastest (whipsaw), M5 spread is
the largest fraction of 1R, M5 churn is the highest. Possible future
laws: parent-agreement (M5 forecasts only with the M15 eye), a higher
vote floor on M5 only, or a wider room gate on M5. EVIDENCE FIRST: the
v5.12 run's WITNESS + FORECAST + REFUSED rows decide - no law from
theory (the Dec 1-5 lesson).

---

## FIX-6 (user-ordered): THE WHISPER DOOR - DETERIORATION TIGHTENS THE TARGET

**The user's law (his words):** the whisper must be listened to - "when
in these cases (signals deteriorating, pullback going deep but flip not
done) then tp should be tightened considering bars progress. order has
x amount profit, tp still faraway, whisper telling -> tp should fetch
nearer." The MECHANISM of bringing it nearer is the agent's to design
(his word). WITHDRAWN stays untouched (a flip = instant close, higher
law than any whisper).

**What the whisper IS (all computed today, read by no door - the fix
wires them):** the same-TF eye's SVerdict - conf (strong/moderate/weak),
health (pullback shallow/normal/deep), intact (the line in the sand).
Stored at declaration: birthConf, birthHealth (new f fields).

**THE USER'S INPUT LAW (Dec 5): new input "Health Monitoring",
DEFAULT TRUE.** FALSE = the score is never computed - the TP stays
exactly the birth target (v5.12 behavior byte-exact); every door,
the trail, TIME UP unchanged. TRUE = the slider governs the target.

**NO ACTIVE POINT (user confirmed): the slider is TIED TO THE
FORECAST - it evaluates every closed bar from birth to death; there
is no threshold to cross, no activation event. The score's own
continuity IS the mechanism (a healthy young plan slides ~nothing;
an aging plan drifts nearer continuously).**

**THE CODE CHECK (Dec 5, user-ordered - the audit and its verdicts):**
- NO slider-like functionality exists today: outside Perception's own
  composition, v.health is read only by Hunt's DECISIVE trigger filter
  (:169-171, a birth-time quality gate) and v.intact only in the
  journal snapshot wording (:321). Neither manages a live contract.
- f.tp is written EXACTLY TWICE in the whole codebase: ZeroF (0) and
  the declaration (:333). No runtime mutation exists - the slider is
  genuinely new ground.
- The sync wire ALREADY carries TP changes: SyncStops reads dec.f.tp
  live and PositionModify's whenever it differs (journal: "stops
  synced"). A slid TP needs zero new plumbing on the position side;
  the pending side rides FIX-3's SyncPending.
- The trail writes ONLY f.sl (:464) - fields disjoint, no interference.
- CONFLICT TABLE - all clean: TIME UP (the slider reads age, never
  writes it) / WITHDRAWN (:417 precedes; a flip still closes instantly)
  / REVERSED (a declared reversal still retires - the slider is not a
  closer) / near-TP cap (ceiling = birth TP, already <= the v5.12 cap)
  / room+cover+breath gates (birth-time entry gates; the slider
  governs a LIVE contract's target - it cannot re-launder an entry)
  / half-life (the pending dies at n/2 regardless of its stored TP)
  / broker execution (a slid TP fills normally - "CLOSED TP (real)" -
  the coupling door retires; no new exit vocabulary) / WIDTH LAW (the
  line format shape unchanged, only its numbers move).
- HONESTY GAP the audit forced (must-fix with FIX-6): f.tpMoney is
  computed ONLY at declaration (:334) but displayed in the live row
  (:509) and in TP REACHED (:384) - every slide MUST recompute it with
  the declaration arithmetic, or the panel and the exam would lie
  about the target's money.
- Two more spec consequences: the water-mark uses CLOSED-bar extremes
  (r[1] high/low - the closed-bar law; it never retreats), and FIX-4's
  GVs must carry birthTP + birthConf/birthHealth + the water-mark so a
  restored forecast slides correctly.
- PLACEMENT: a management step AFTER the trail walk, BEFORE the ALT
  trigger (after every door; a bar ended by TIME UP slides nothing).

**THE SCORE'S INPUTS (per closed bar, same-TF) - there is NO activation
event (user-confirmed: the slider is tied to the forecast); these three
readings, all relative to BIRTH, feed the score:**
- confidence: strong/moderate/weak (birth baseline stored)
- pullback: shallow/normal/deep (birth baseline stored)
- intact: the line in the sand (holds/lost).
Relative to BIRTH, not absolute - a trade born moderate starts from its
own baseline; only CHANGE from its own birth moves the score.

**The tightening ladder - REPLACED by the user's third ruling (Dec 5):
THE HEALTH SLIDER - gradual, both directions, no fixed snap points.**
"you are fixing with fixed terms - i am asking it will be flexible and
work gradually ... follow forecast watching like human do and back and
forth between above current profit to birth tp." Per closed bar:
1. THE HEALTH SCORE (0-100, equal weights, all relative to BIRTH):
   conf strong/moderate/weak = 100/50/0; pullback shallow/normal/deep =
   100/50/0; intact = 100/0; age = 100 x (1 - age/n) - the older the
   plan without results, the closer the exit (the user's bars-progress
   clause, now continuous).
2. THE SLIDER: TP = floor + (birthTP - floor) x score/100, where
   floor = water-mark (best favorable price seen) + 0.3 x ATR breathing
   margin. Healthy+young -> TP ~ birth TP; deteriorating -> the TP
   eases toward the floor (just above the best price); recovering ->
   the TP eases back out - the same loop a human trader walks, back and
   forth, never crossing the birth TP (the forecast's own ceiling) and
   never behind price (the floor only rises - the water mark never
   retreats). TIME UP at bar n stands untouched.
3. The trail and the walked-SL law are untouched (the realized floor);
   DEATH/SL/WITHDRAWN unchanged. A slid TP fills by the broker's
   normal TP execution - "CLOSED TP (real)", no new exit vocabulary;
   after that there is nothing to slide (coupling law).
4. Every actual move rides the sync wire the same bar (position +
   pending via FIX-3) and is journaled with its cause ("target eased:
   score 62 - TP 3732.5 (was 3744.0)"), so the panel always shows the
   forecast's CURRENT contract. The order never abandons the forecast:
   the forecast is the master, TP/SL/trail are its instruments; the
   forecast's own doors remain the only autobot closes (REVERSED/TIME
   UP/DEAD/WITHDRAWN/chandelier + the broker's and the user's own
   actions).

**Journal (the exam grades the slider):** every ACTUAL move is
journaled with its cause - "target eased: score 62 - TP 3732.5 (was
3744.0)" (SYSTEM tag) + the usual "stops synced" TRADE row from the
wire; unchanged scores write nothing (no per-bar noise). The WITNESS
rows (v5.12) keep recording flips; slider rows join them, so the next
run's data decides whether the living target earns its keep.

**Honest edges (specced, not silent):**
- born-deep trades: the pullback term sits at 0 from birth (a birth
  baseline, not deterioration) - the score just starts lower; no false
  positive from a birth condition.
- an ALT pending untouched by the slider (no fill) still dies by the
  half-life (FIX-3) - moving a paper target cannot create a fill.
- TP already near the floor (the near-TP law's tight targets): the
  slider's range floor..birthTP is simply small - it eases within it;
  the ceiling law (never beyond birth TP) bounds every case.
- WITHDRAWN dominates: flip closes instantly regardless of any score.

**New constants:** DC_WH_RAIL 0.3 (x ATR - the breathing margin above
the water mark). Score weights are equal by law (no constants); the
slider's ceiling IS the birth TP (no new number).

**sim additions (slider, hand-computed: entry 3700, birthTP 3744,
water-mark 3712, rail 1.2 -> floor 3713.2):** Health Monitoring FALSE
-> the TP never moves from birth (the v5.12 anchor byte-exact); every
slide recomputes tpMoney honestly (the panel +$ matches the target); strong/shallow/intact
age 2 -> score 95 -> TP 3742.5; moderate/normal age 5 -> score 62.5 ->
TP 3732.5; weak/deep/broken age 8 -> score 5 -> TP 3714.7; recovery to
strong age 6 -> score 85 -> TP 3739.4 (the slide back out); the floor
never falls (water-mark monotonic); the ceiling never crossed (score
100 clamps at 3744); TIME UP still ends at n; intact lost alone moves
the score; SyncPending refreshes the resting order; a flip is still
WITHDRAWN instantly (higher law than any slider); the forecast ROW
recomposes with the current TP (ComposeLine re-run on every actual
move - the 5.5-FINAL format byte-identical, only the values live).
F7 = the oracle. v5.13 = FIX-1..7. PR only on the user's word.

---

## FIX-7 (user-ordered): THE PROFIT RATCHET - THE TRAIL'S SECOND STAGE (the SL part)

**The root cause, re-verified in code (Dec 5):** the wall = the 12-bar
window's extreme + DC_CH_K 2.2 ATR, walked at ch + DC_TRLBUF 0.3 ATR -
~2.5 ATR behind a window that, in a young trade, still contains
PRE-ENTRY bars. Journal evidence: all four walked losers kept their
peak wall BELOW entry (locked nothing; -58.28 total), the two winners
were rescued by TPs, not the wall. The trail worked; its geometry is
too far back to protect a winner the user's size.

**The user's acceptance (his words):** "once the trade is +1R, start
walking the wall to a fraction of the highest price seen instead of
the 12-bar low - much closer, locks much more; the price is it can be
caught by ordinary noise." The design is the agent's, per his word.

**The ratchet stage (alongside the chandelier, not replacing it):**
- THE WATER MARK W: the best favorable extreme of CLOSED bars since
  birth (buy: max of r[1].high each closed bar; sell: min of r[1].low)
  - monotonic, never retreats (the closed-bar law).
- ARMED when curR >= +1.0R (DC_RAT_AT 1.0) - before that, protection
  is exactly today's wall (birth/chandelier), unchanged.
- CANDIDATE: wall = W -/+ DC_RAT_K x ATR (DC_RAT_K 1.0 - ~1 ATR of
  room behind the best price, vs today's 2.5 ATR + window lag).
  Both candidates compete every bar; the better (higher for a buy)
  is adopted - the never-behind law is untouched (a wall is only
  ever improved, never widened).
- No new user input: InpTrailFollow governs BOTH stages (off = stops
  born fixed, v5.00 law). Constants only.
- The EXITED fallback door stays on the chandelier line (conservative:
  the broker wall may be tighter than the fallback - correct order).

**The honest replay CORRECTION (found while answering "from when is
it active", Dec 5):** the M15 loser peaked at only ~+0.75R (entry
3749.5, risk 34 -> +1R = 3783.5; peak ~3775) - BELOW the +1R arming
law the user chose - so the ratchet never arms on that trade and an
earlier "+$21 locked" replay is WITHDRAWN. That trade's save belongs
to FIX-6's slider (the age term eases the birth TP toward ~3732;
price passes it on the way up -> filled ~+0.6R instead of -31.02).
FIX-7's true showcase is a trade that PASSES +1R and then collapses:
entry 3749.5, risk 34, price 3784 (+1.01R) -> ratchet wall 3780,
adopted; price 3790 -> wall 3786 (never behind); the collapse fires
it at ~+1.1R banked - where the as-built wall (2.5 ATR + window lag)
would still sit near 3720 and the give-back would surrender ~2R. The
exam will measure which instrument actually saves which trade - the
journals decide, as always.

**THE LINES (FIX-7 produces exactly these - nothing else):**
- ONCE per contract, on the first bar the +1R law arms: SYSTEM row
  "RATCHET armed at +1.01R - the wall follows the best price (1.0 x
  ATR room)" (arming is monotonic - one row, never repeated).
- THE MOVES: the EXISTING "stops synced: SL ... TP ..." wording is
  UNTOUCHED (WIDTH LAW - text the user liked; the wire is shared by
  both trail stages; the exam tells the stages apart by the armed row
  and the wall level, not by new words).
- THE CLOSES: unchanged - the broker's "CLOSED SL ... (real)" or the
  fallback "EXITED chandelier at ... (xR)".
- THE FORECAST ROW: recomposes with the CURRENT wall (same law as
  FIX-6's current target - the 5.5-FINAL format byte-identical, the
  values live; the PLAN rows keep the birth words).

**Conflict table (all clean):** the TP slider (FIX-6) is INTENT, the
ratchet is the REALIZED floor - independent instruments of one
forecast; a tighter wall may fire before a slid TP (normal broker SL
close, honest) / TIME UP unchanged / WITHDRAWN unchanged / never-
behind unchanged / trail OFF = no ratchet / FIX-4's GVs carry W and
the birth fields so a restored forecast ratchets correctly.

**sim additions (hand-computed, entry 3700, risk 11.2, ATR 4):**
below +1R the ratchet is silent (chandelier candidate decides);
c1 3715 (+1.34R), W from closed highs 3715.8 -> ratchet wall 3711.8
adopted over the worse chandelier candidate; price falls, W static ->
candidate static (never behind); the corrected showcase (passes +1R -> arms -> locks;
a peak BELOW +1R leaves the ratchet silent - that case belongs to the
FIX-6 slider); a noise catch fires the walked wall (EXITED SL,
honest row); trail OFF -> no ratchet at all (byte-exact v5.12).
F7 = the oracle. v5.13 = FIX-1..7. PR only on the user's word.

---

*This file is the gate: a fix here is BUILDABLE only on the user's word.*




---

## FIX-P21 (user-ordered, built 2026-12-07): THE OFF-SIDE RAIL + THE TRIGGER RESEED (v5.14)

**The user's law (his words, 2026-12-07):** "at the order placement sl will be
set by autobot as per forecast declared sl price. fine. then price goes to
profit ... and after certain point sl move to closer to profit it might be
over open price cause price already move ahead and such way each closing
bar it should forward not backward to guard the profit."

**Found in the functional check (both F-1/F-2 from the trail-follow audit):**

F-1 (the rail was missing). The ratchet/chandelier adoption was
`cand > f.sl` (buy) / `cand < f.sl` (sell) - nothing stopped the
candidate from landing OFF the trade's side of price after a >=1-ATR
give-back from the water mark (buy: wall ABOVE price; sell: wall BELOW
price) or closer than the broker's minimum stop distance. The wire then
gets SL>ask / SL<bid -> broker rejects -> f.sl kept the impossible
level -> the next tick's touch door fired -> the forecast recorded
"STOPPED at the wall" while the broker position was still open -> the
retirement sweep closed at market. Wall-stop claim vs real fill
diverged - the displayed-R-lies class.

F-2 (the stale seed). The water mark seeded at DECLARATION
(eye.r[1]'s extreme) and never re-seeded at the ALT trigger - the
spec's own law ("the mark starts walking at the trigger") was not
implemented. Paper extremes of a resting pending were carried into the
trade's life.

**The build (Modules/Decision.mqh, both order doors untouched):**
1. THE OFF-SIDE RAIL (in THE TRAIL WALK, right before adoption):
   pxSide = BID (buy) / ASK (sell); rail = SYMBOL_TRADE_STOPS_LEVEL * _Point
   (clamped >= 0). A candidate with cand >= pxSide - rail (buy) /
   cand <= pxSide + rail (sell) is REFUSED - not adopted, not composed,
   never reaches the wire. Never-behind is not violated by refusing:
   the old (legal, resting) wall stands; the touch door exits at the
   wall that exists.
2. THE TRIGGER RESEED (ALT trigger block): f.waterMark = f.entry
   (was: the stale fire-bar extreme). ratchetOn is untouched
   (one arm row per trade, unchanged law).

**SIM mirror (sim_decision_check.py):** the ported run_live carries the
same rail (pxSide = the forming bar's close; stops level modelled 0) and
the same trigger reseed. NEW S66 coverage:
  S66a buy, deep same-bar give-back -> off-side ratchet candidate
        REFUSED, f.sl keeps the birth stop, the ratchet still arms;
  S66b sell mirror (atr 7.0: candR = wm+ATR beats the chandelier cand,
        still refused), f.sl keeps the birth stop, result RUNNING;
  S66c ALT re-kiss -> f.waterMark == f.entry after TRIGGERED (was the
        stale 3705.0);
  S66 pins: "THE OFF-SIDE RAIL (v5.14" and "f.waterMark = f.entry;"
        present in Decision.mqh.

**GATES:** sim 296/296 (287 prior + S66); hunt ALL PASS; grammar 0
errors; ASCII/LF.

**NOT IN THIS CHANGE:** the health slider's TP has the SAME off-side
shape (want can ease below ask for a buy / above bid for a sell on a
>0.3-ATR new-high bar while the score is ~0) - found during the build,
NOT fixed; reported to the user for a ruling. Journal wording
untouched; no door order changed; trail-OFF path byte-identical
(the rail only refuses adoptions).

---

## FIX-P22 (user-ordered, 2026-12-07): THE SCALED RUNNER

User approved the +0.5R break-even lock and 1 ATR guard after the worked
example. The threshold remains based on the forecast entry and birth risk:
a triggered trade must have a closed bar at >= +0.5R. TrailFollow must be
on. Once armed, the existing persisted ratchetOn flag keeps the guard active
through a pullback below +0.5R and across a restored forecast. The guard
uses the best favorable CLOSED-bar extreme minus/plus the current ATR.

The lock uses the matched tracked position's actual open price, not the
forecast entry. Hands checks ticket, symbol, magic, direction and birth
before providing that price each decision tick. Auto mode without a matched
position does not invent a fill; advisor-only mode uses forecast entry.
Lock and guard compete with the existing chandelier wall, never loosen the
SL, and the lock is checked independently against the quote/minimum stop
distance (so an invalid guard cannot block an otherwise valid lock).
Nonpositive quotes refuse candidates on both sides. An unavailable or
invalid lock may be retried while armed. Existing exit-door order and
journal/panel wording are unchanged. The off-side TP finding remains out
of scope, pending a separate ruling.

The decision sim mirrors these rules with a modeled quote and configurable
stop distance; S67 covers threshold, actual-fill lock, buy/sell, pullback,
restore, delayed fill, invalid candidates, minimum distance and trail OFF.
Decision sim 313/313, hunt ALL PASS, Decision and Hands tree-sitter C++
grammar 0 errors, ASCII/LF, diff check clean. AUTOBOT.mq5 has the same five
pre-existing tree-sitter errors for MQL input syntax; this is not an MQL
compiler. Sim is not a broker execution test. MetaEditor F7 and a terminal
restart after merge remain required; no live result is claimed. Broker
rejections, freeze rules, spreads, fees and slippage can defeat a desired
break-even result. AB_VER is not changed.

---

## FIX-P23 (user-ordered, 2026-12-07): NEW-ORDER FILTERS

Two inputs: timeframe dropdown None (default), M5, M15, M30; and score
threshold dropdown 1..5 (default 1). The hands refuse new market and
pending orders if the slot matches the timeframe or the declaration's
votes are <= the threshold. Forecasts are still produced. The existing
forecast gate already refuses below 2/5, so default 1 adds no effective
score restriction. Each blocked forecast/reason is journaled once while
running, without spending a broker order attempt.

On either filter change, all AUTOBOT pending orders for this account,
symbol and the three configured magic numbers are cancelled, not manual or
other-symbol orders. Existing positions are not cancelled by the filter;
they continue on the normal forecast management path. A deleted pending's
forecast birth is persisted as suppressed, so it cannot be re-placed. The
change/cancel marker survives restarts, retries failures, checks server
retcode and order disappearance, and blocks new orders while unresolved.
It handles tracked full/partial fill races by position identifier and
continues to manage a found position. An unfilled forecast is paused while
cancellation is unresolved; a tracked position continues normal lifecycle
management. Parameter-change deinitialization persists forecasts and
tickets before reinitialization. Initial setup assumes the earlier defaults
None/1; invalid score or unavailable filter memory fails initialization.

Gates: independent filter behavior model 73/73, decision mirror 313/313,
hunt ALL PASS, diff check clean. C++ tree-sitter reports 0 errors on changed
MQL modules and on the main file after stripping MQL's input keyword; this
is not MetaEditor. No MT5 compiler or broker integration was available.
Cancellation can fail, or a pending can fill during cancellation; a live
terminal test is required. The earlier two TrailStop findings (historic
forming-bar extreme after SL walk; PositionModify retcode handling) remain
unfixed and PR #46 must not be treated as merge-ready on these gates.

---

## FIX-P24 (user-ordered, 2026-12-07): SECONDARY TRADING HISTORY

At the bottom of the secondary panel add Today and All rows: S, T, W, L,
BE and P/L in the account's currency. S counts declared M5/M15/M30 signals
in the existing symbol journal. The journal is shared across accounts and
installations, not account-tagged: a note identifies this limitation. No
journal -> S:--, not a fabricated zero. Historical journal PC dates are
those actually recorded, including any old PC time-zone settings.

T/W/L/BE/P/L use the currently logged-in account's available MT5 history,
for this symbol and the configured three entry magic numbers. Group entry
and exit deals by position ID, including manual exits whose deal magic can
be zero. A position counts once only when fully closed; partial closes of
an open position are excluded. P/L includes available deal profit, swap,
commission and fee attached to the position; account-level unassociated
charges and archived/missing trades are not invented. Result classification
uses account-currency precision; T=W+L+BE. Today attributes an entire
position to its final close date, so a cross-day partial close can differ
from an app which counts closing fills separately. All means available
history, not guaranteed complete historical data.

The user checked the mobile app and requested the MT5 PC's local calendar
for Today, without a separate time-zone input. Journal signals use pc_time.
MT5 trade-deal timestamps are server time: MarketClock derives a local-day
window from TimeLocal and estimated TimeTradeServer. No connected clock ->
Today trade fields show --. DST changes within the day, a wrong PC clock,
a VPS in another zone, or mobile-specific display settings may differ. The
mobile app's exact aggregation and timezone boundary were not verified;
no exact Exness-match claim is made. The cache refreshes at most every ten
seconds (and on day or connectivity change); the history is read-only and
not used to make trading decisions. Secondary panel body rows remain dim.

Gates: history model 19/19, filter model 73/73, decision mirror 313/313,
hunt ALL PASS; grammar gate is not an MQL compiler. Live MetaEditor F7 and
terminal/mobile comparison remain required. The two previously identified
TrailStop blockers and separate TP-side issue remain unresolved. PR #46 is
not merge-ready and no merge is authorized by this request.

---

## FIX-P25 (user-approved, 2026-12-07): STRUCTURED SYMBOL JOURNAL — PROVISIONAL

New Common Files path: `AUTOBOT/Autobot <symbol>.csv`, one 69-column CSV
for the three timeframes. Legacy event/what/why records remain, with extra
structured records: forecast/settings, per-closed-bar observations, health
components and TP proposals, SL proposals/refusals, order attempts and
pending/position modifications with broker retcodes and readback, candidate
position links, executable-quote observations, and available position deals
and summaries. Record timestamps differ from the broker deal time. Blank
means not recorded/unknown; quote ranges are observations while running,
not a tick-complete high/low. File header mismatches are not overwritten;
no old CSV is deleted. The user controls when to clear old files.

Panel scope supersedes P24: account login AND server, chart symbol, M5/M15/
M30, forecasts in the new CSV and positions whose linked forecast and
recorded order match an entry deal. Orphan/re-adopted candidates without
that proof are excluded. A saved pending may be recovered as a candidate
from broker history on restart; its association must still pass the same
order/entry test. All means available linked history, not all broker or
manual trades. Each fully closed position is counted once; ambiguous
reversals and currently open/partial positions are excluded. The local-day,
DST, broker archival, cost association and mobile aggregation limitations
in P24 still apply. Older unlinked positions are intentionally excluded.

Important limitations: this is not a lossless event store. The retry queue
is in RAM (512 rows), so a crash, full queue, or shutdown with unwritten
rows can lose records. Short writes and incomplete tails stop further
writing rather than blindly retrying; a corrupted file needs manual review.
A crash exactly after an embedded newline may evade the tail check. Disk
flush durability cannot be guaranteed. An unavailable/contended ID lock,
expired/reset terminal globals, cloned terminal identity, or reused birth
times can prevent or undermine uniqueness; unknown IDs make history show
unavailable. Same-symbol instances must be tested for locking and ordering.
The file is rescanned periodically; large histories may affect performance.
Deals that appear late, missing/archived entry deals, a fill and close before
the order or position was saved, partial fills and restart races can leave
links or summaries missing. Actual commissions or fees without position IDs
are not invented. Recovery can produce duplicate deal/summary rows; event
keys permit downstream deduplication. Stop request acceptance is not the
same as confirmed broker values; compare confirmation and actual fields.

Gates at this revision: journal model/static checks 33/33, history model
21/21, filter 73/73, decision 313/313, hunt ALL PASS; C++ grammar parsing
reported no errors after preprocessing MQL input declarations. These are
not MetaEditor compilation or broker/MT5 integration. Test file sharing,
encoding and quote/newline handling, fills/partial fills, offline closes,
restarts, broker rejection/readback, panel totals and long histories in a
terminal. The previously reproduced forming-bar false stop, unchecked
CTrade stop-sync behavior and separate TP-side issue remain unfixed. This
is not a merge-ready or live-trading verification.

### P25 recheck (still provisional)

The swap journal instrumentation had added an unconditional legacy CLOSED
message on the CTrade Boolean, even when the broker had not confirmed a
close. It now records available structured deals and observations without
adding that unsupported close claim; this does not change the existing swap
execution behavior. The file writer now distinguishes an unavailable tail
check from a genuinely incomplete tail and checks seek results; history
also rejects an incomplete tail. Bar guards include the forecast sequence,
bar calculations are labeled as pre-exit rather than confirmed changes,
missing quotes are blank and the one-point ATR fallback is identified.
Unused helper parameters were removed.

Recheck: journal static/model 41/41, history 21/21, filter 73/73, decision
313/313, hunt ALL PASS. A C++ shim compiled the journal/history with
stubbed MQL APIs and checked scope/types; selected actual CSV function bodies
also passed 2,000 ASCII roundtrips and malformed-record tests under a mocked
file API. Grammar parsing was also rerun. These checks are not a MetaEditor
compile and do not run real MQL APIs or broker behavior. F7 output and
demo/terminal checks are still required; the prior limitations and blockers
remain, and no merge is authorized.

---

## FIX-P26 (2026-12-07): METAEDITOR HISTORY PARSER RETURN

The user supplied the MetaEditor diagnostic: `'}' - not all control paths
return a value`, `TradeHistory.mqh`, line 82 (1 error, 0 warnings). The
CSV parser's `while(true)` already returns from its record/EOF/error paths,
but MetaEditor requires an explicit return after the loop. Added a final
`return(-1)` so that any fall-through fails closed. No trading logic or
panel wording changed.

Recheck: journal model/static checks 42/42, history 21/21, filter 73/73,
decision 313/313, hunt ALL PASS; stubbed C++ scope/type check and 2,000
source-function ASCII CSV roundtrips passed. C++ grammar parsing reported
zero errors on TradeHistory. None is MetaEditor: the user must rerun F7
and supply its output to confirm the compiler error is gone. The earlier
TrailStop and TP-side blockers remain unresolved.

---

## FIX-P27 (user-ordered, 2026-12-10): THE PLAIN-WORD PLAN + THE TERMINAL LINK
## + THE STALE-IDENTITY RELEASE (v5.15)

**The user's three findings (his words, 2026-12-10):**

1. *"see the plan it says ALT buy what is that"* - the PLAN printed an
   internal branch CODE. The user should never have to ask what his own
   panel means.
2. *"the autotrading should connect directly to mt5 terminal trading section
   from where real time data it should get not from anywhere else"* - the
   hands must trade on the TERMINAL's own live trading section.
3. The picture still read `M5 trade: recovery identity uncertain - manual
   review required` - a permanent freeze with no live forecast and no M5
   object held by the broker.

**BUILT:**

- **PLAN IN PLAIN WORDS.** `Decision_BranchWords()` (Decision.mqh) is the
  ONE owner of what a branch means in words: BASE = "enter now at the
  trigger close - market order", ALT = "enter only on a pullback - a limit
  waits at the entry". The PLAN rows now read
  `plan: ALT buy - death: above ... | enter only on a pullback - a limit
  waits at the entry (waiting)`. The branch name is kept (the exam grades
  BASE vs ALT) but can never travel alone again. No numbers added; the
  words-not-numbers law stands.
- **THE TERMINAL LINK.** Every price the hands act on now passes
  `TerminalQuote()` - the terminal's own `SymbolInfoTick` for this symbol,
  validated (present, connected, numeric, bid <= ask, not EMPTY) AND
  *fresh* (older than `HD_QUOTE_MAX_AGE` = 60 s against `TimeCurrent()` is
  a frozen price, not a market). `TerminalTradingAllowed()` reads the
  terminal's own permission switches (`TERMINAL_TRADE_ALLOWED`,
  `MQL_TRADE_ALLOWED`, `ACCOUNT_TRADE_EXPERT`). `TerminalReady()` combines
  both and gates EVERY money action (open, close, cancel, stop sync) at
  one point in `Update()` immediately before the coupling. Read-only broker
  reconciliation is deliberately NOT gated - a dead link must still be able
  to REPORT what the broker holds. `OpenFor()` re-proves the same gate at
  the order. `ObservePosition()` uses the same door. Nothing is cached and
  no other source exists.
- **THE TERMINAL ROW.** The AUTOTRADING section carries one new dim line
  (`TerminalLinkText()`, rendered live every paint):
  `Terminal: connected | Algo on | tick HH:MM:SS | XAUUSDm bid ... ask ...`
  and names the exact fault when it is broken ("stale (n s old)",
  "Algo Trading is off in the Trade tab", "DISCONNECTED").
- **THE WAITING ROW.** A live forecast with no ticket is no longer a bare
  "-": an untriggered ALT reads
  `waiting: the pullback has not reached E:3800.00`; a live forecast with
  the hands off reads `(forecast live, auto trading off)`; a netting
  account reads `(netting account - hedging required)`.
- **THE STALE-IDENTITY RELEASE.** `recoveryBlocked` keeps its full meaning
  for a RUNNING order (manual review, never a guess). It now releases -
  with a `SYSTEM` journal row - only when it protects nothing: no tracked
  ticket, no live forecast, and no broker object of our own symbol+magic
  (`AnyOwnBrokerObject()`). The row then reads
  `trade: stale identity memory cleared - hands free` instead of freezing
  the timeframe forever.

**Recheck (all green):** decision model 329/329 (S68 pins all three fixes),
filter 73/73, history 21/21, journal model 42/42, hunt ALL PASS; sim_deepfix
7/7; the two C++ scope/type shims (Hands, Decision); the real-order quote
gate sim now ALSO exercises the terminal link (live tick accepted, frozen
tick refused, tick-ahead skew refused, disconnect refused); and the NEW
`sim_recovery_release_source_check.py` compiles the ACTUAL release + terminal
row methods and drives six cases - the user's screenshot frees itself, a
live-but-unopened forecast frees itself, a TRIGGED story stays manual, our
own live position/order protects the block, a foreign magic never releases
it, and the terminal row names every fault while quoting no frozen price.
25 check scripts pass. These are not a MetaEditor compile: the user must
rerun F7 and supply its output.

---

## FIX-P28 (user-ordered, 2026-12-10): THE FROZEN FORECAST - ROOT CAUSE
## (v5.16)

**The user's order:** "recheck what you write you did it correctly and also
check more deeply for this stale old forecast remain at forecast whereas
autotrading section has no trading left as well as terminal."

**The v5.15 answer was INCOMPLETE, and the user was right to push.** v5.15
released only ONE of the states that can freeze a timeframe (an ambiguous
memory with nothing tracked). The deeper audit found the structural cause.

**ROOT CAUSE (proven from the code):** `AUTOBOT.mq5` called
`g_dec[i].Update(...)` ONLY inside `if(g_hands[i].DecisionReady(...))`, and
`DecisionReady()` returns false while any broker identity is unresolved
(`recoveryBlocked`, disconnected, a stuck open-intent memory, an
unreconciled pending, a tracked ticket that will not select). `Update()` is
the ONLY place that contains DEATH, WITHDRAWN, the chandelier exit, TIME UP
and the half-life EXPIRY. So while the money side was unresolved the
forecast stopped aging, stopped expiring and stopped dying - it kept its
last painted row forever, exactly the user's picture (FORECAST live,
AUTOTRADING empty, terminal flat). The old gate also called
`CancelFilterPendings()`/`ReconcilePending()`, which SEND broker requests -
once per state per tick.

**BUILT:**

1. **THE FORECAST IS NEVER GATED.** `Update()` now runs unconditionally in
   its own loop; `IdentityResolved()` (the money-side question, renamed from
   `DecisionReady`) is read ONCE per tick and gates only the adaptive stop.
   A forecast is an opinion - it lives and dies on its own clock.
2. **NEW STORIES STILL WAIT FOR IDENTITY.** The loosening is closed
   precisely: `CDecision::allowNew` (set from `IdentityResolved()` by the
   orchestrator) gates the birth declaration and the swap door only. No
   order is ever sent on a guess, and `allowNew` appears nowhere inside
   `RunLive()` - the exits are untouched.
3. **HANDS OFF IS NOT EYES OFF.** Turning Auto Trading off returned before
   any reconciliation, so a position the broker closed (SL/TP/manual) was
   never noticed and its forecast stayed live beside an empty trade row. The
   `!enabled` path now READS the broker (`OnPositionGone`) - it sends
   nothing - and reports what is still held.
4. **THE PHANTOM TICKET.** A restored tracked ticket that is not a live
   position and whose history the terminal will not produce was retried
   silently forever: that timeframe could never trade again. It now counts
   (`goneWaits`) and, when clearly not a settle-in-progress (`HD_GONE_WAITS`
   = 20 updates) and no live forecast owes it, the phantom identity is
   dropped WITH a journal row and its memory rewritten. A proven-foreign
   history still blocks for manual review; ownership is never guessed.
5. **THE TERMINAL GATE SPLIT BY RISK (a defect found in MY OWN v5.15).**
   v5.15 gated the whole coupling with `TerminalReady()`, which demands a
   FRESH quote - so on a quiet symbol the bot would have REFUSED to close a
   retired forecast's position and refused to sync a protective stop. That
   is worse than no gate. Now: `TerminalCanSend()` (connection + the three
   permission switches) gates close / cancel / stop-sync; `TerminalReady()`
   (permission + a fresh verified quote) gates NEW risk only, and `OpenFor()`
   re-proves both. A refused close is journaled once per bar ("CLOSE OWED
   but the terminal refuses") so a blocked close can never look quiet.
6. **THE PANEL ALWAYS ANSWERS "why is there no trade?"** - the empty
   AUTOTRADING row now names: the pullback not reached, auto trading off,
   netting account, identity under review, terminal link down, the hands
   gave up, a phantom dropped, or a vanished ticket being read.

**VERIFICATION (all green, 26 scripts):** decision 345/345 (S68-S70 pin all
of the above), filter 73/73, history 21/21, journal 42/42, hunt ALL PASS,
deepfix 7/7, both C++ scope/type shims, quote-gate and recovery-release
sims (now also driving the risk-split gates), and the NEW
`sim_frozen_forecast_check.py`: 36 hand-computed checks that port the
shipped control flow and prove - among six scenario groups - that a
`recoveryBlocked`, a disconnect or a stuck open-intent memory can no longer
stop the forecast aging/expiring (and that the OLD gate provably left it
frozen, so the test can fail), that the adaptive stop still refuses to run
blind, that a phantom ticket is dropped at the limit but never while a live
forecast owes it, and that every no-trade row explains itself. Brace/paren
balance re-verified. **Still not a MetaEditor compile: F7 output required.**

---

## FIX-P29 (v5.17) - THE AUDIT'S NINE: two were refuted, seven were fixed

**Trigger.** A full line-by-line audit of all 6,255 lines (12 files), reported
in `audit_v5.16.md`, then re-verified claim by claim before any edit. Two of
the reported items did **not** survive verification and were deliberately
**not** "fixed" - fixing a non-bug is how a codebase acquires new bugs.

### REFUTED (no code change, and the reason on record)
- **B-4 "CS_UNKNOWN is treated as open".** `CS_UNKNOWN` is **unreachable**.
  The `best==0` branch needs every weekday's `count == 0`; but `anyFound` is
  set on the same line that increments `count`, so `g_tt247 == false` implies
  at least one day has a session - and `d==1` always yields
  `cand = dayStart + 86400 + f > svNow`. Contradiction. No state machine was
  touched.
- **B-7 "truncated 2^53 literal".** Misread: the ternary's else-branch is a
  bare `0`. Every limit literal in the tree is exactly `9007199254740991`.
  No change.

### FIXED

1. **A-1 THE WEDGE (the dangerous one).** `ResolveOpenIntent()` required
   `dec.f.live && dec.f.born == bornAt`, but the intent is written *before*
   the send. Any result that was neither "accepted" nor in a short hard-coded
   reject list left `open` set - and once the forecast retired by any door the
   condition became **permanently false**. `Update()` then returned at the
   resolver every tick, for the rest of the session, and `IdentityResolved()`
   kept `allowNew == false`, so that timeframe could neither trade nor declare
   again. Only deleting the global by hand revived it.
   Fixed three ways: (a) the resolver is scoped to the intent's **own** birth
   and no longer needs the live forecast to exist; (b) `TRADE_RETCODE_REQUOTE`,
   `TIMEOUT`, `PRICE_CHANGED`, `PRICE_OFF`, `POSITION_CLOSED`, `LIMIT_ORDERS`,
   `LIMIT_VOLUME`, `SHORT_ONLY`, `LONG_ONLY`, `CLOSE_ONLY` and
   `INVALID_EXPIRATION` now join the terminal-result list (they carry no order
   and no deal, so they cannot have produced a position); (c) a **bounded**
   abandonment - `HD_INTENT_MS`, measured on the terminal clock, not on ticks -
   releases an intent that outlives its story with a journal row. A live story
   keeps the strict wait indefinitely; a genuinely unknown result still fails
   **closed**.
2. **A-2 attempt budget.** `tries` reset only on the `prevLive` edge, which the
   swap door never produces (it declares in place). Five refusals could
   accumulate across a whole chain of stories and then "give up" on a forecast
   never tried once. Budget is now keyed to the **birth** (`triesBorn`).
3. **A-3 sync journal flood.** `SyncStops`/`SyncPending` journalled every
   unconfirmed call; `Update()` runs twice per tick plus once a second, each
   row doing a synchronous file round-trip. Now one row per bar, only when the
   retcode changed. The panel line still updates every call.
4. **C-1 double send.** Every close/delete was written as if `Update()` ran
   once. The second call of the same tick hit an already-closing position and
   overwrote `lastEvent` with "close unconfirmed", **reporting failure for a
   close that had just succeeded**. Guarded by a per-tick generation
   (`g_tickGen`, bumped in `OnTick`), one attempt per tick per object; the next
   tick retries freely, so risk-reducing closes are never throttled beyond it.
5. **B-1 negative age.** `iBarShift` returns `-1` when `f.born` predates the
   loaded history (M5 holds ~420 bars). That silently disabled **both** clocks
   - TIME UP (`-1 >= n` never) and the half-life EXPIRY (`-2 >= n` never) - and
   pushed the health slider's age component above 100. Doors now read
   `ageClock` (aged out = past every horizon); the journal keeps the honest
   raw `-1`; the dead "age unavailable" branch is gone.
6. **B-3 wrong side of the book.** An ALT whose planned entry drifted to the
   wrong side sends a **market** order ("re-kiss is NOW") but its TP was
   validated against the friendlier side. Now ask for buys, bid for sells -
   the price it actually pays.
7. **B-5 two different walls.** Refusing to weaken a broker stop is right;
   leaving `dec.f.sl` divergent was not - two numbers both labelled `SL:` for
   the life of the position. The refusal now **adopts** the wall the broker
   really holds (journaled), so the next walk starts from reality. Only a stop
   the broker already holds is adopted: nothing is loosened.
8. **B-6 two definitions of "a price".** The advisor path accepted any sane
   bid/ask while the money path rejects quotes older than 60 s, so a frozen
   feed could fire a simulated stop on evidence the hands would refuse.
   `ObservePaperTick` now applies the same age and skew rules.

### VERIFICATION
- **27 scripts, all green** (the 26 that existed + `sim_audit_v517_check.py`).
- `sim_audit_v517_check.py` is **36 checks** covering all eight fixes, including
  an **executed** proof of the wedge release: the real `ResolveOpenIntent` and
  `AbandonOpenIntent` run in a C++ shim and assert that a story-less intent is
  released after the bound while a live story waits forever. It **fails on the
  v5.16 tree** (stash-verified) and passes here - so it pins the fix, not the
  symptom.
- Four existing shims were extended rather than weakened: the sync sim now also
  asserts B-5 adoption, the broker sim asserts no duplicate send within a tick
  and a free retry on the next, the intent sim asserts the release, and the
  deepfix shim asserts the stale-quote refusal.
- Brace/paren/bracket balance re-verified on all 12 files (string- and
  comment-aware tokenizer).
- **Still not a MetaEditor compile: F7 output required.**
