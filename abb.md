# AUTOBOT - Build Document (abb.md)

> AUTOBOT - the rebuild. New charter, new knowledge, new document.
> Old law kept: **user learns → user asks → agent advises → user approves → agent builds.**
> Everything in this file is KNOWLEDGE + DESIGN until the user marks it APPROVED.
> Nothing is built before that mark.

---

## Chapter 0 - What AUTOBOT inherits (the lessons, paid in full)

**THE EXACT-TEXT LAW (v3.18, paid for dearly):** when the user reports a
compiler error, GET THE EXACT TEXT FIRST - the compiler's own quoted
built-in signature outranks memory, docs, and every audit. The true
error history: v3.10-v3.15 failed on ONE real bug (the stale agePrevDir
assignment - undeclared identifier, fixed v3.16); v3.17 then MISSED
nothing and BROKE something - the agent misremembered
SymbolInfoSessionTrade as taking MqlDateTime& and 'fixed' a CORRECT
datetime& call, creating 'cannot convert parameter MqlDateTime to
datetime&'. Five audit methods passed v3.17 because they all checked
the code against the same wrong memory. Audits verify consistency;
the compiler verifies truth - and its exact words are the only ground
truth to code against. The user's one paste ended in a minute what
five audit rounds could not.

## Chapter 1 - Market Identity & Market Clock (FIRST, as the user directs)

> AUTOBOT must first know: WHAT market is this, and IS it open - and if closed,
> WHEN does it open? This chapter records HOW, WITH WHAT ELEMENTS, and FROM WHERE.

### 1.1 Market identity - what the instrument IS

**From where:** the symbol name string itself + the broker's own symbol
properties (no external service, no web call - everything the broker already
tells MT5, FREE and reliable, available at OnInit and refreshable).

**The elements (each is one broker API call):**

| Element | API (source) | What it tells AUTOBOT |
|---|---|---|
| Symbol name | `_Symbol` | the raw string to classify |
| Trade mode | `SymbolInfoInteger(SYMBOL_TRADE_MODE)` | FULL / DISABLED / CLOSEONLY → tradable at all? |
| Sessions | `SymbolInfoSessionTrade()` per weekday | the trading-week timetable (see 1.2) |
| Digits / point | `_Digits`, `_Point` | price grid of this instrument |
| Tick size / value | `SYMBOL_TRADE_TICK_SIZE / _VALUE` | what one point of move is worth in money |
| Volume min/step/max | `SYMBOL_VOLUME_*` | smallest tradable size → risk granularity |
| Spread | `SYMBOL_SPREAD` | the toll booth - measured live, per symbol |
| Contract size | `SYMBOL_TRADE_CONTRACT_SIZE` | units per 1.0 lot |

**The classification logic (v2 engine, already proven - reused):** the symbol
string maps to an identity: crypto (BTC/ETH/SOL…), metals (XAU/XAG…),
energy (OIL/GAS…), index (US30/UK100/GER40…), forex (6-letter pair), other.
Each identity carries its own profile: typical session shape, typical spread
class, tick size behavior, weekend behavior.

**What AUTOBOT will know as a result:** "I am XAUUSD - metals, USD-quoted gold,
tradeable FULL, 3 digits, tick $0.01, min lot 0.01, sessions Mon–Fri with a
daily break, spread currently 640 points."

### 1.2 The market clock - open / closed / opens-when

**From where:** `SymbolInfoSessionTrade()` - the broker's per-weekday session
book - crossed with the **server clock** `TimeCurrent()`. NOT the PC clock:
the sessions live in server time, and confusing the two was a historic bug
class (v2 kept them strictly separate; AUTOBOT inherits that law).

**The elements:**
- The quoted sessions for all 7 weekdays are read once at init and cached
  (a small timetable in memory: Mon–Sun, each with a list of [from, to]
  windows in server time).
- Overnight sessions (window crossing midnight) handled as one continuous
  span, not two.
- "No sessions at all" = a 24/7 instrument (crypto) → always OPEN.
- A quoted session that never matches → broker schedule unavailable → the
  honest state UNKNOWN (AUTOBOT says so; it does not guess).

**The three states AUTOBOT announces (and what each ALLOWS):**
- **OPEN** - normal operation (observe → maybe act).
- **CLOSED** - forecasting paused, positions still protected by the broker
  (SL/TP live at the server regardless). The clock keeps computing.
- **OPENS IN** - a computed countdown to the next session start, stated in
  server time AND translated to the user's PC time for display.

The v2 session-matching engine (weekday loop + overnight handling + next-open
search) is proven in live trading and will be carried into AUTOBOT nearly
unchanged - this is inherited knowledge, not new risk.

**Edge honesty (recorded now, tested at exam time):** quoted sessions are the
BROKER's schedule - real liquidity can differ (holidays, thin Fridays,
rolldaily breaks). The clock answers "is the broker's gate open," never
"is the market truly liquid." AUTOBOT will say OPEN only when the broker's
gate is open, and the exam harness will grade whether OPEN-state behavior
matched reality.

### 1.3 What Chapter 1 produces (the contract)

One structure, computed at init and re-checked on every tick:

```
IDENTITY  : {type, name, digits, tickSize, tickValue, volMin, volMax, volStep, contract}
CLOCK     : {state: OPEN|CLOSED|UNKNOWN, nextOpenServerTime, opensInSec, note}
TIMETABLE : Mon..Sun -> list of server-time windows (cached at init)
```

Journals record: identity once per day (config fingerprint), clock-state
transitions (OPEN↔CLOSED with timestamps) - so the exam can later ask
"did AUTOBOT ever act while closed?" and get a data answer.

### 1.5 PANEL CONTRACT for Chapter 1 (user-specified, FINAL after correction)

**The HEADER is always the brand - every state, no exceptions:**
```
AUTOBOT vxx
```
The identity line is NOT the header (user correction: "this is not correct,
header will have only AUTOBOT vxx").

**Working timeframes - the F1 guard, AUTOBOT edition:**
AUTOBOT operates on **M5 / M15 / M30 only**. Attached to anything else:
```
AUTOBOT vxx
OUT OF RANGE - return to M5 / M15 / M30
```
(the EA stays attached and self-restores when the chart returns -
v2-proven pattern). NOTE for later chapters: M30 is a THIRD working
timeframe; Ch1 is TF-independent, but the perception chapter must design
for 3 TFs (v2 had 2).

**OPEN-state panel (Chapter-1 scope):**
```
AUTOBOT vxx                                              <- header (brand only)
XAUUSDm | metals | OPEN | spread 640 pts | sv 14:07:29   <- one live row
```
The single live row carries ALL realtime facts: symbol, type, open/closed,
live spread, LIVE SERVER CLOCK (sv-owned by MarketClock - Clock Law: one
owner). Identity details (min lot, digits, tick) live in the identity card
/journal - the panel row stays one honest line.

**CLOSED-state panel (minimal, user-specified):**
```
AUTOBOT vxx
market is closed | will open on <date sv time> (~ PC hh:mm)
```
The whole panel collapses to these two lines while closed - no forecast
rows, no noise. (v2 pattern, carried: broker SL/TP keep guarding positions
even while the panel sleeps.)

**What Ch1 does NOT yet show:** trend, declarations, trading rows - those
belong to their own future chapters. The Ch1 panel is header + identity/clock
row only.

### 1.4 CLOCK DISCIPLINE (the user's warning, made law)

The user is right: clocks were the most-patched area of the old build. The
v2 clock failure record, kept here as the list of sins never to repeat:

- **The awake clock:** plan age counted only candles seen while the terminal
  was awake - a restart granted a dead plan a full fresh runway. Fixed late
  (honest wall-clock re-derivation), patched after the fact.
- **The borrowed clock:** both timeframes displayed the CHART's bar countdown
  (M15 row reading the M5 chart's bar). A display sharing one variable that
  should have been per-owner. Caught by the user's own screenshot.
- **The stale text clock:** the version string drifted (log said v2.30 for
  months). One fact, many owners = drift.

THE LAW (every AUTOBOT clock must satisfy all five):

1. **One written definition before code** - what the clock measures, in which
   timezone, and exactly when it ticks - recorded in abb.md, not in the
   coder's head.
2. **One owner** - each clock is computed in exactly ONE function in ONE
   module; everything else reads it. No display re-derives a clock.
3. **Timezone named in the name** - every time variable/event carries its
   origin suffix (`sv` = server, `pc` = PC, `srv-open` etc.). "Time" is
   banned as a bare name.
4. **Clocks are journaled** - transitions (open/closed, plan age jumps) are
   recorded, so the exam can audit every clock's claims against reality.
5. **The exam tests clocks first** - before any strategy grading, the harness
   verifies clock semantics: after a simulated restart, ages stay honest;
   state flips match the timetable; no plan acts while CLOSED.

---

## STATUS LEDGER

| Item | State |
|---|---|
| Ch.1 Market identity + clock (incl. 1.4 Clock Discipline, 1.5 Panel contract FINAL) | **APPROVED + BUILT v3.00** - pending user F7 + live verification |
| Ch.2 ARCHITECTURE (module layout) | **APPROVED (Ch1 scope) + BUILT v3.00** - orchestrator + 6 modules live; Hands/Perception/Protection/Exam arrive with their chapters |
| BUILT v3.00: AUTOBOT.mq5 + Modules/{AutoVer, Journal, Identity, MarketClock, Panel}.mqh | balance OK, Clock Law checks PASS, 6 files ~580 lines |
| v3 charter (Honesty Law, reactive exits, chart map, exam-first) | PROPOSED - user has not ruled |
| Engine reuse decision (hands/protection carried) | PROPOSED - will be re-admitted module-by-module with their chapters |
| EMA50/20 confirm vote | **KEPT** (user decision: "keep it") - confirm-only, can never overrule; the exam may re-measure it later |
| Ch.3 TREND READING | **APPROVED + BUILT v3.18** (all 6 steps AS TAUGHT incl. the H4 tide; error saga CLOSED: v3.10-v3.15 carried one real bug - stale agePrevDir assignment, undeclared identifier, fixed v3.16; v3.17's 'MqlDateTime fix' was a MISDIAGNOSIS that CREATED a conversion error - the compiler's own quoted built-in (datetime&, datetime&) proved the original datetime& call correct; reverted v3.18. EXACT-TEXT LAW added to Ch0) - pending user F7 + live verification |
| Ch.4 THE HUNT | **APPROVED + BUILT v4.02** (independent scenario simulation of the hunt logic, 15 checks: found and fixed 3 real defects - the FLOW-gate refusal message was clobbered by the watching branch, FIRED flashed to cooldown mid-bar on the fire bar, T5 wording doubled the level 'break of LL @ LL'; S1-S12 scenarios all pass, journal rows exact) (recheck fixes: T3 window completed to the full 3 closed bars with cross-close no-repeat, FLOW gate added per 4.3, H4 tide wired into all hunts) (Hunt.mqh: 6 triggers x 5 locations, combination + cooldown + no-promise laws, advisor-only; SECONDARY panel per user contract, input default false) - pending user F7 + live verification |
| Ch4 polish v4.03 (from the user's FIRST LIVE SCREENSHOT) | **BUILT** - (1) WIDTH LAW upgraded: per-char width MEASURED once via TextGetSize (v2-proven API) with safe fallback to 10px - the fixed 8px guess cut real text on DPI-scaled Windows; cap 900->1100. (2) FLOW wording: a RANGE eye is now 'M15 flat while M5 ^' - 'against' is reserved for true opposition. |
| Ch.5 THE DECISION | **APPROVED (7-amendment panel contract) + BUILT v5.00** (scenario-tree law per the user's model; validation gates; arsenal FINAL: house + ADX(14) + ER(12) + role-locked RSI(14) + Chandelier trail 12/2.2; contract SL/TP/lot/duration; PLAN section on the secondary panel; advisor-only)  - RECHECKED (different-way law): capture verified (every consumed Perception/Hunt field exact); law-vs-code audit fixed 9 deviations (row format "B sell ..." per 5.5-FINAL, ADX>25 strict per 5.2, chop veto added per 5.2 "kills momentum", HORIZON ENDED removed per 5.4 "no time prophecy" - live contracts end reactive only, PLAN words-not-numbers per amendment 1, SL-before-TP touch order per No-Promise, 5.3(b) session sanity note via Clock_SecondsLeft, dead code removed); behavioral sim (sim_decision_check.py, 66/66 PASS) found 2 more MQL bugs - fixed: money sign in TP/STOPPED events per the 5.5-FINAL format line, chandelier exit was dead code (trail seeded with the judging bar itself -> trail now the 12 bars BEFORE the judging close, bars 2..13); F7-oracle compile fix (post-merge): fireBar was a local of Update() but TryDeclare() read it - f.born now reads hunt.fireT (same value, proven by the call-site guard fireT==fireBar); a scope-aware per-function identifier check joins the standing verification set (the pooled-locals audit masked this error class) - v5.01 (user screen finding, approved): PLAN votes row names each instrument PASS/FAIL explicitly, and votes+grade are stored at vote time so REFUSED attempts show their true count (the user's gold screen caught a refused M30 displaying a false 0/5) - v5.02 (user approved): new input InpBypassRisk default false; when true it unhooks ONLY the min-lot money gate - the forecast declares at the broker minimum, PLAN/journal mark it loud ("RISK BYPASSED - min 0.01 = 2.3% of equity (user override)") so the exam can grade bypassed forecasts separately; the jury, chop veto, zero-distance sanity and the room gate are NOT bypassable; sim 78/78 - DEEP CHECK v5.02 (all green): bypass proven to touch ONLY the money gate (3 identifier occurrences; jury/veto/room segments clean), input default false, wiring arity + include order verified, versions synced, journal carries the bypass marking, balance/ASCII 10 files, sim 78/78; checker lesson recorded: literal-scan audits must strip comments but KEEP strings (the old strip dropped literals and could silently green-light string checks) - v5.03 (user approved after the FIRST LIVE forecast: a bypassed C 2/5 gold forecast ran and STOPPED -1R -$3.32): bypass wording shortened to fit the 1100px cap on high-DPI screens -> "BYPASSED min 0.01 = 6.8% eq (user)"; declare last-event now carries the grade + short bypass note; open items reported to the user: 5-PASS votes row (64 chars) clips 1 char, ALT tree row (74 chars) clips - proposals pending approval - v5.04 (user chose the format, not the shortening: "i liked above" on the full votes row): WIDTH LAW v2 - the panel caps to the real chart pixel width (ChartGetInteger CHART_WIDTH_IN_PIXELS, x0-aware for the secondary column, fallback 1100) instead of the fixed 1100 cap; every string byte-identical, votes 62ch=1115px and tree 73ch=1308px both fit a ~1900px chart - v5.05 PERSISTENCE LAW (user bug report: the forecast vanished on any chart-TF switch, even after returning): root cause = OnInit blindly re-Configured all engines on every chart change (MT5 keeps the EA loaded on REASON_CHARTCHANGE - globals survive, so we were erasing our own memory) + the out-of-range face dropped the forecast rows. Fix: OnDeinit records reason+symbol; OnInit restores (skips ALL Configure wipes) when reason==REASON_CHARTCHANGE && same symbol - symbol switches/input changes/fresh attaches still start clean; the OUT OF RANGE banner now sits ON TOP of the full live face (the engines run on their own clocks - only the chart moved); identity/clock moved before the TFAllowed gate so the banner face carries identity; restore is journaled (SYSTEM tag); fresh CLOCK row stays a birth record - RECONFIRMED (different-way): final code re-read line-by-line (OnDeinit records reason+symbol, OnInit consumes once, restore guard exact); the restore DECISION ported to the sim as an 8-case hand-computed truth table (TF switch same symbol = restore; symbol switch/input change/fresh attach/recompile/chart-close = clean) - 87/87 PASS; known honest corners: a fire in the exact second of a switch is not re-declared (one-bar cooldown), an input change deliberately re-reads the rules (forecast contracts belong to the inputs that made them) - v5.06 (USER CHALLENGE -> law amendment: "a forecast with entry/lot/SL/duration but no TP is a half-contract - if we know the duration the data must tell the target"): every forecast now carries a target. STRUCTURE stays first and boss (found swing wins, unmarked); when price has left all confirmed structure behind, the target is the ATR REACH - DC_REACH 5 x measured pace (5.3: the forecastable part is HOW FAST), falsifiable like any line, marked "target: ATR reach" on the PLAN so the exam grades structure-targets vs reach-targets separately; the ROOM GATE is armed in BOTH cases (S29: a reach vs wide 12.6 risk = 0.8R -> refused - no laundering); duration is now always true arithmetic (reach = exactly 2x5 = 10 - the ~10b lie becomes a computed truth); TP-react removed from the vocabulary; sim 94/94 (S28 sell-reach full hand numbers, S29 reach-vs-room refusal)

### 5.7 THE HANDS (user asked; approved with corrections) - v5.07

THE COUPLING LAW (the user's own words, now code): the trade fully connects
with the forecast - it OPENS when the forecast says (BASE market at the close,
ALT as the pending limit at the re-kiss; if price is already at/beyond the
re-kiss, market is the honest execution), FOLLOWS its stops while it runs
(the sync wire: if the forecast's TP changes, the trade's TP follows - SL
synced symmetrically; silence when equal), and CLOSES/CANCELS when the
forecast retires through ANY door (TP REACHED/STOPPED broker-executed and
verified from deal history incl. DEAL_REASON; DEAD/EXITED closed at market
by the hands; pending canceled on retirement/expiry). No live forecast ->
no order, forever (amendment 7 as code).

SAFETY: InpAutoTrade default FALSE; InpMagicBase (per-TF magic base+0/1/2);
HEDGING ACCOUNT REQUIRED - netting refuses loudly forever (one price per row
law: ask for buys, bid for sells at the row end); SL/TP attached broker-side
on every order (no naked position); one attempt per closed bar, HD_MAXTRY 5
then honest surrender (forecast stays live, exam sees it); close-only
symbols refuse opens, always allow closes; every action/failure journaled
TRADE; real fills vs forecast honestly labeled "(real)".
ORPHAN SAFETY: positions/pending re-adopted by magic on clean starts (a
recompile mid-trade does not orphan a position); chart TF switch keeps
tickets (persistence law); input change = clean start by law.
PANEL: new main section A U T O T R A D I N G - 3 real-trade rows (filled
price, lots, broker SL/TP, floating $, one live price) + 3 event rows
(last trade's fate); blank rows when not trading; P_MAXROWS 20 -> 26.
NEW MODULE Modules/Hands.mqh (CTrade std lib); brain (Decision) still has
zero order code - the hands never think.
VERIFICATION: sim 111/111 - S30-S38 the coupling state machine against a
FAKE BROKER (open/no-duplicate, ALT pending->fill->adopt, retire->close,
TP-sync follows + silence when equal, no forecast->no order, netting refuse,
hands off, broker TP close read from history honestly, 5-attempt surrender);
caught during build: a double-else in OnInit (my own edit - caught by the - DEEP RECHECK (user demanded an error hunt before F7) found 4 REAL bugs in Hands.mqh, all fixed: (1) Update called OnRetire() never defined in the MQL class (only the sim port had it) - a guaranteed undeclared-identifier halt, caught by the line-by-line read; (2) CTrade::BuyLimit/SellLimit 6th parameter is ENUM_ORDER_TYPE_TIME, not the comment string - now ORDER_TIME_GTC, 0, cmt; (3) a broker SL/TP close on the same beat as forecast retirement left lastEvent stale with history unread - fixed by THE RETIREMENT SWEEP: with no live forecast ALL same-magic positions/pendings are swept (S40 untracked orphans die, S40b other magics untouched) and a broker-beat-us close is caught by the found-flag and reported from deal history (S39 "CLOSED SL -0.50 (real)"); (4) volume float fuzz normalized (no broker 10014); CloseFor/CancelPending/OnRetire removed - ONE retirement path; unused justRetired removed (0-warnings standard); sim mirrored: 115/115

### 5.8 THE EXAM AMENDMENTS (v5.08 - from the user's journal analysis, approved "apply the fixes very carefully")

The journal autopsy (252 rows, 13 forecasts, 10 trades, 4 closes net -$1.12)
found: all 8-9 premature deaths were 0-1 bar lives vs advised 4-22 bars; the
exit line (freshest micro-swing) sat INSIDE the spread/noise band on fast
TFs (pullback entries are born at a swing); churn re-declarations paid the
spread 4x in 35 minutes; 9 of 13 forecasts were minimum-jury C 2/5; the
only A 4/5 vanished silently at an input change; M30 (control) had ZERO
premature deaths and its trades float positive - per-TF proof the weakness
is TF-scale, not the calculation core.

LAWS ENACTED:
1. JURY FLOOR: M5/M15 declarations need >= 3 votes (DC_FASTVOTES); M30
   keeps the 2-vote door (evidence-based). Grade still stores at vote time
   (refused attempts keep their true count+grade, v5.01 law).
2. BREATH GATE: risk/ATR >= 2 measured bars (DC_BREATH) - an exit line
   inside the noise band cannot be born. NOTE: the advertised strict
   half-of-duration consistency form was TESTED AND REJECTED (it would
   have refused the journal's only A 4/5); the breath form kills the
   0-bar class and keeps every surviving specimen.
3. COVER GATE: tpMoney >= 3x round-trip spread cost (DC_COVER, the
   user's "must cover" as law; spread read live broker-side).
4. CHURN LAW: DC_COOL 5 bars re-entry cooldown after any retirement on
   the same TF (wasLive/lastRetireBar watch in Update).
5. STORY-ANCHORED EXITS: the freshest-micro-swing reactive exit is
   REMOVED - the structure door is DEATH (the buffered story falsifier,
   checked first as always), the trail is the chandelier alone. The
   0-bar gallows cannot exist; min-life is now real.
6. EXAM INTEGRITY: clean starts journal what they dismissed (SYSTEM rows:
   live forecasts + open hands tickets) - no more silent vanishing.
7. THE HONEST R SIGN: SR() helper - "+0.87R"/"-0.50R"/"0.00R"; the
   journal's "+-0.00R" (negative-zero from exit-at-exact-entry) is dead.

SIM: 121/121 - S8/S8b jury floor (M5 refuse, M30 door), S18 rewritten as
the proof the micro-swing gallows is gone (RUNNING where the old code
died), S41/S41b cooldown, S42 breath (hand-calc corrected: the SL buffer
scales with ATR - risk 4.9 not 4.6), S43 cover (spread injected; MQL
reads the live broker spread). Sweep + scope audit clean; v5.08 both
sites. NATURE: a stricter decision law - fewer, longer-lived forecasts;
no new inputs; panel layouts unchanged.

### 5.9 THE CORRECTION (v5.09 - the user rejected two v5.08 patches; his screenshot broke the case open)

THE USER'S REJECTION WAS CORRECT: (1) his LIVE trade - an ALT sell C 2/5,
now +$18.17 - is a counter-example the jury floor would have refused; (2)
the floor's evidence was CONTAMINATED: the premature deaths it was built on
were caused by the exit-geometry flaw, not by weak juries. CLEARED: the
jury floor (DC_FASTVOTES) and the churn cooldown (DC_COOL) - members,
gates, constants, all gone; C 2/5 declarations and instant re-entry are
legal again. KEPT (evidence independent of the contamination): the
story-anchored exit, the breath gate, the cover gate, SR, the dismissal
journaling.

AND THE SCREENSHOT EXPOSED THE ROOT BUG (found by the user, not by the 121
sim checks): the panel said -1.21R while the terminal said +$18.17 on the
SAME trade - curR = (entry - c1)*dirn/riskDist had the OPERANDS INVERTED
SINCE v5.00; every displayed R number (running/EXITED) was sign-flipped;
the PRICE doors (SL/TP/DEAD/chandelier) were never affected. The sim had
MIRRORED the bug (121 passing checks could not see it; four old sim
expectations ENCODED the inversion as correct and now flip to honest
minus). Fixed: curR = (c1 - entry)*dirn/riskDist. NEW LAW: the sim must
cross-check signs against an INDEPENDENT profit model (S44: the user's
exact screenshot numbers - a winning sell now reads +1.53R).

THE COUPLING DOOR (second journal hole, 12:18-12:20): the broker fired a
forecast's SL but the forecast lived 2 more minutes and the hands tried to
re-open (order 10016). LAW: the position's death retires its live forecast
immediately - CDecision::ForceRetire(ev), called by Hands::OnPositionGone(dec)
after reading the deal history; no window, no re-open on the same story
(S45).

DURATION ADVISE (the user asked: should the clock close trades?): NO -
the 5.4 no-time-prophecy law stands. The 12/10b trade was +$18: a clock
close would have exited a winning story at an arbitrary moment. The
duration is a pace MODEL graded by the exam (overshoot = data), the only
clock death remains the ALT pending expiry (nothing risked).

SIM 123/123 (S8 reverted to declaration - the floor is gone; S41 re-entry
free; S12/S18/S19/S20 sign-flips - the old expectations encoded the bug;
S44 the screenshot proof; S45 the door). Sweeps + scope clean. v5.09.

### 5.10 TRAIL-FOLLOW (v5.10 - the user liked the refinement, approved the design)

THE USER'S OWN REPLAY (now the law): the forecast decision remains the
main factor; the broker SL is SET ALONG WITH it; once set ahead it never
goes behind - same as the forecast's stop. One input: InpTrailFollow,
default FALSE (byte-identical behavior when off: stops born fixed).

MECHANICS: on every closed bar of a live forecast (after the chandelier
exit door - so a valid stop is always beyond price by construction):
cand = chandelier + DC_TRLBUF 0.30 x ATR (the breath, the SL-buffer
philosophy - hair-thin wicks do not ring the bell); adopt ONLY if it
IMPROVES the stop (sell: lower, buy: higher) - never widens risk, never
behind its best stop; the walk starts only when the trail beats the birth
stop (until the story earns distance, the original structural SL stands).
The v5.07 SYNC WIRE carries it to the broker the same tick (zero hands-side
code needed - the wire was built for exactly this). The broker then guards
tick-by-tick (protection survives terminal death); a broker trail-SL fire
retires the forecast through the COUPLING DOOR (v5.09) and journals the
truth. TRADE-OFF (approved with eyes open): the broker answers WICKS in
tick time that the closed-bar law would pardon - the exam will grade both
regimes; the never-behind rule lives WITHIN a trade's life (a new forecast
starts with its own contract).

SIM 132/132 - S46a-d hand-computed walk (3692.9 -> 3673.0 -> 3669.0 ->
3663.0, then a worse trail IGNORED), S46e trail-OFF byte-identical,
S47 the full chain (forecast walks -> the wire pushes the broker SL ->
"stops synced" journaled). Sweeps + scope clean; v5.10 both sites.

### 5.11 THE THREE DOORS (v5.11 - the user's two live findings, all three approved)

FINDING 1 (the user's chart, v5.07): manual close -> the forecast STAYED
live (21/10b, same entry/SL/TP) and the hands RE-OPENED instantly on the
same story. Root cause: the chart ran v5.07; the v5.09 coupling door
(already on the branch) is the cure. FINDING 2 (the same picture): the
eye flipped against the sell just after 08:20 but the forecast lived -
amendment 5's "revised while conditions change" was never implemented.

LAWS ENACTED (all three user-approved):
1. THE WITHDRAWN DOOR: when the same-TF eye FLIPS against a live forecast
   DURING its life (a NEW flip - lastEyeDir member, set at declaration,
   compared every closed bar), the forecast retires: "WITHDRAWN: the eye
   turned DOWN vs buy" and the hands close the trade (coupling law). A
   fade born against the eye is NOT murdered by birth opposition; a flip
   to agreement is welcome news. Neutral (0) never fires. Placement: after
   the touch doors (real money events keep their truthful names), before
   the chandelier.
2. THE HONEST MANUAL WORDING: DEAL_REASON_CLIENT -> "manual (user)" in
   both history readers; the door says "STOPPED by the user (manual
   close) - the story follows its trade" instead of blaming the broker.
3. THE PENDING-DELETE SYMMETRY: a deleted pending (user/broker) no longer
   gets re-placed - if no position was adopted after the order vanished,
   the forecast retires: "the pending was removed (user or broker) - the
   story follows its order". Positions and pendings now obey ONE law:
   the user's hand ends the story.

PLUS a 4th compile-class bug caught during the pre-build anchor check:
the v5.09 coupling door read rTxt AFTER its declaring block closed
(MQL block scoping = guaranteed 'undeclared identifier' F7 error, never
seen by the user's v5.07 chart). profit/rTxt now declared before the
history block. Standing rule strengthened: signature/scope changes audit
EVERY reference, not just call sites.

SIM 145/145 - S48 the picture scenario (eye flips -> WITHDRAWN, message
names both sides), S48b the fade nuance (born-opposing lives; flip to
agreement welcomes), S49 the honest manual close, S50/S50b the deleted
pending retires with no re-place. Sweeps + scope clean; v5.11 both sites.
wiring audit before F7) and an S31 sell-pending geometry error in the SIM
(level below bid would execute instantly - corrected to the true side law). |

### 5.12 THE CYCLE (v5.12 - the exam's findings become the user's laws)

EXAM (the user's 24h, three journals Dec 1-4, XAU/EUR/USOIL): 30 opens,
25 closed pairs: 20 losses -125.59, 5 wins +98.71, net ~-27. THE TIMELINE
CORRECTION (honest, from the journals): the window ran THREE binaries -
v5.07 until Dec 3 ~17:00 (8 instant deaths: the OLD micro-swing chandelier
killed pullback entries at birth - ALREADY CURED by v5.08's 12-bar
redesign; the journals' 06:25 and earlier instant deaths are all its
era), v5.10 from Dec 3 ~17:00 (the trail walked: 80 synced steps, never
once behind - the user's design verified in the field), v5.11 from
Dec 4 ~02:00 (the "manual (user)" wording proves it). The ONE opposing
eye flip (M15 16:45 Dec 3) happened ~15 minutes BEFORE the v5.10 deploy -
the WITHDRAWN door did not exist yet. VERDICT: the door was never deaf -
it was never tested. The agent's earlier "deaf door" diagnosis is
withdrawn; the door's first true field test ships instrumented instead.

LAWS ENACTED (user-approved, his words):
1. TIME UP - the n-bar close: "bar duration meet trade close on closing
   of last bar ... 10/10 bar complete order closed. not go over o,p,q
   bar." A trigged contract ends at the close of its n-th bar - the same
   counter the panel already shows in the running x/Nb line (bar 1 = the
   birth bar): "TIME UP n/nb - the cycle turns over". This REVERSES the
   old no-time-prophecy law for live contracts (the ~Nb never-retire
   rule), spoken by the same voice that set it. Placement: after the
   touch doors and the chandelier (SL/TP/DEATH/withdrawal/exit all
   outrank the clock); the UNTRIGGERED pending keeps its EXPIRED
   (10 bars). Price tag (honest, from the exam week): saves ~$50-60
   (the M15 -31 fade, the M30 the user closed by hand), costs ~$25-35
   of dream runs - and buys the fresh cycle the user asked for.
2. THE NEAR TP: "one tp panel show at forecast and it will be near
   achievable. no far tp no second tp nothing required." The target
   never rides farther than the pace line (the v5.06 reach: 5 ATR) -
   a far structure target yields to the pace; a nearer structure keeps
   the wheel (ties go to structure). ONE TP on the panel at forecast -
   the line format is unchanged. Side effect (honest): a capped target
   nearer than 1R of risk is refused by the room gate - cramped setups
   now die at the door, not in the trade (the exam's S29 law holds).
3. THE WITNESS: every flip of the eye while a trade is live is journaled
   - "M5 WITNESS: eye UP vs sell (memory FLAT) - <verdict line>" - one
   line per bar (a stuck door cannot flood the journal). The withdrawal
   door's first field test ships measured; the next exam grades it with
   data, not theory.

HYGIENE FINDINGS DISSOLVED under inspection: the duplicate XAU journal
files are the user's own repeated copies (progressive prefixes, one
birth second), not a leak; the "+-0.00R" lines are v5.07-era output
(SR() fixed that class in v5.09); the 3x EXITED re-declares are the
v5.07 binary under the clean-start law (dismissal journaling already
announces it). A doubled-words grep found none. Nothing to fix.

SIM 158/158 - S1 re-proven under the cap (tp 3644, room 2.2R, ~10b: the
user's cycle by arithmetic), S3/S5/S26/S42 keep their structure targets
(nearer wins), S28 reach unchanged, S43 cover numbers updated (210.00 <
3x630.00), S20 now TIME UP (10/10 closes; the old NO-time-prophecy check
reversed by the same voice that set it), S44 walked to bar 9 (a running
12/10b line can no longer exist), S51/S51b the tie-goes-to-structure
case vs the capped case (tp 3649 both, the reach marker decides),
S52/S52b the SL and the TP outrank the clock, S53/S53b the witness
(names all three values + the verdict; the agreeing flip witnessed, not
withdrawn; one line per bar - no flood). Hunt sim 17/17. v5.12 both
sites. DC_REACH (5) now serves twice - fallback (5.4) and cap (the near
law); no new constants.

### 5.13 THE SEVEN FIXES (v5.13 - the checkfix.md audit becomes the build)

THE GATE: checkfix.md delivered complete at a878b38 (FIX-1..7 + the
expert-view note + the audit records + THE LINES + the corrected
replay); the user's recheck word - "recheck again our decision reflect
perfectly at checkfix.md and if no problem found. yes implement plz
all itmes" - is the build word. Sim first (the F7 oracle has no MQL
compiler), MQL mirrored line-for-line, then the F7 line audit. One
commit: e304857 (7 files, +1038/-56).

THE SEVEN, each on its law:
1. THE ZONE'S OWN CLOCK (FIX-1): the cooldown IS the forecast's own n
   bars, from the fire bar - the TIME UP law's sibling for the zone
   (HN_COOL 20 retired). A REFUSED fire notes nothing, silences
   nothing (RESOLVED by the user's own swap-discussion words). A swap
   overwrites the slot: each fresh forecast carries its own zone and
   its own n. The FIRED row's "- 20 bars" tail is retired - the n is
   unknown at fire time, and the row must not lie.
2. THE SWAP DOOR (FIX-2, the user's law "a REAL reversal"): Update's
   first gate - a live forecast of age >= 3 (DC_MINAGE) facing a fresh
   opposite full-pipeline fire is REVERSED: declare FIRST, retire only
   on success (a refused reversal was never real - the old face is
   restored byte-exact). All three TFs by construction (each decision
   owns its gate; the swap supersedes the cooldown slot). The hands'
   BORN-GUARD makes it atomic: the old order closes/deletes BEFORE the
   fresh opens (the SyncStops-contamination path is dead); a failed
   close retries next update - the fresh open waits (the atomic order).
3. THE PENDING WIRE + THE HALF-LIFE (FIX-3, the coupling law reaches
   the resting order): SyncPending carries entry/SL/TP to the pending
   the same bar (silence when equal); the untriggered pending dies at
   HALF its own plan (EXPIRED half-life n/2 - the fixed 10 retired);
   the SL/TP touch doors are trigged-guarded - the phantom
   "TP REACHED" on a resting pending is dead.
4. THE RESTART MEMORY (FIX-4, the user's law: "a running order keeps
   its forecast alive across terminal close / MT5 reopen / PC
   restart"): the decision's fields and the hands' tickets live in
   terminal GlobalVariables (namespaced AB_<symbol>_<TF>_*), refreshed
   every heartbeat. A fresh start reads the memory FIRST: a running
   order is RE-ADOPTED (never re-opened, never swept); a close that
   happened offline is read from the deal history ("closed while the
   terminal was off" - the truth is never lost); memory without an
   order is dismissed (nothing to save - ZeroF first, it opens
   nothing). A dead forecast deletes its memory the same second.
   TF-switch survival (v5.05) untouched.
5. THE TWO-LINE FACE (FIX-5, the user chose option A): outside
   M5/M15/M30 the face is the Ch1.5 contract restored byte-exact -
   brand + "OUT OF RANGE - return to M5 / M15 / M30", nothing else;
   the "(state kept)" suffix is retired; the engines keep their own
   clocks underneath and the full face returns on return.
6. THE HEALTH SLIDER (FIX-6, the user's third ruling: "flexible and
   work gradually ... follow forecast watching like human do and back
   and forth between above current profit to birth tp"): score 0-100
   = confidence 100/50/0 + pullback 100/50/0 + intact 100/0 + age
   100x(1-age/n), equal weights, EVERY closed bar (no activation
   point - user-confirmed); TP = floor + (birthTp - floor) x score/100,
   floor = water-mark + 0.3 x ATR (DC_WH_RAIL), ceiling = the birth
   TP; tpMoney recomputed every slide (the panel +$ matches the
   target); journal only on actual moves ("target eased: score N -
   TP X (was Y)"); input Health Monitoring default TRUE (false = the
   v5.12 byte-exact frozen TP); TIME UP and WITHDRAWN untouched; the
   slider never closes anything.
7. THE PROFIT RATCHET (FIX-7, the user accepted "+1R profit-ratchet"
   and delegated the design: "fraction of the highest price seen ...
   the price is it can be caught by ordinary noise"): the water mark =
   the best favorable extreme of CLOSED bars (never retreats); armed
   ONCE at curR >= +1R (DC_RAT_AT) with THE LINES' exact row; the wall
   = the water mark -/+ 1.0 x ATR (DC_RAT_K) competing per bar with
   the chandelier candidate - the better wall wins; never-behind
   holds for both stages; no new input (InpTrailFollow governs both).

THE LINES CONTRACT HELD: armed row once ("RATCHET armed at +1.01R -
the wall follows the best price (1.0 x ATR room)" form), the sync
wording untouched ("stops synced: SL ... TP ...", WIDTH LAW - the
stages are told apart by the armed row + the wall level), the close
wording untouched ("CLOSED ... (real)" / "EXITED chandelier ..."),
the forecast row recomposes with the CURRENT wall; PLAN rows keep the
birth words. THE CLOSING RULES UNCHANGED: the slider never closes,
the ratchet's wall is a stop level not a door; REVERSED retires
through the hands' born-guard plus the fresh declare; the broker's
SL/TP and the user's hand still clear the forecast the same second.

PRE-COMMIT CATCHES (the F7 line audit - the compiler-less build's
honesty): (a) the born-guard's failed close would have orphaned the
old order and stacked the fresh one - the atomic retry added; (b) the
dismissal path called DiscardGV without ZeroF - a dismissed forecast
would have opened a fresh order against the user's law - fixed;
(c) removing HN_COOL left the FIRED tail referencing it - would not
compile - the tail retired with the law; (d) the score rounding made
deterministic half-away on both sides (int(score+0.5) in sim and MQL
- DoubleToString(x,0) at .5 is implementation-defined); (e) the swap
door's fireBar used before declaration - caught and fixed in the same
breath it was written.

SIM: decision 221/221 - S14 rewritten under the half-life (dies at 5/
10b, survives at 4); S54 the spec's worked example exact (95 -> 3742.46,
62.5 -> 3732.45, 5 -> 3714.74, recovery to strong age 6 -> 85 ->
3739.38, intact lost alone -> 70 -> 3734.76, score 100 pins the birth
TP with no row, OFF freezes at birth, TIME UP outranks the slider);
S55 the ratchet showcase (armed at +1.2R once, wall 3704.50 -> 3710.00
following the best price, the collapse caught at the wall - +2.0R
locked where the chandelier sat at ~3648); S56 the swap door
(REVERSED with the fresh zone clock; the refused reversal keeps the
old face; ages 1-2 protected, the fire waits unconsumed); S57 the
born-guard (the old order gone, the fresh order wears the FRESH stops,
same update; the pending swapped atomically); S58 SyncPending + the
silence law; S59 the restart memory (persist/restore field-exact, the
staleness door, the dead forecast's memory cleared, the offline TP and
manual closes read from history, memory without an order = nothing to
save, the re-adopt never re-opens); S60 the zone's own clock (the
declared forecast notes its zone with its own n; the refused fire
notes nothing). Hunt 22 checks (S2 note-driven, S2b a refused fire
re-fires, S2c a short plan's silence ends at its own n). All files
pure ASCII, braces balanced, every grep anchor verified in place.

---

## Chapter 5 - THE DECISION (scenario trees, validated plans)

> The user's question: "after the panel info, what does a human trader do?"
> The agent taught the 3 questions (where / invalidation / risk); the user
> then CORRECTED and enriched the method with the SCENARIO TREE model:
> the expert first sees the future AS BRANCHES ("if within N bars the
> candle becomes this, then up to N bars it goes there; if not, the other
> direction or the other path"), THEN validates with the necessary
> indicators which branch is live, and only then contracts the trade
> (TP within the horizon, SL from the branch's death, lot from risk %,
> entry now or as a pending limit). The user's own words: "I know no one
> can see what will happen, but it's working can guide us to chose path."
> This model is ADOPTED as the chapter's law. It is the honest form of
> forecasting - branches, each falsifiable - and it directly repairs
> v2's sin (single-line declarations, 16% hit, promised lifetimes).

### 5.1 THE SCENARIO TREE LAW (the user's model, exact)

From a FIRED opportunity the decision engine builds exactly 3 branches:
- BASE: the trigger's story. IF [price holds/breaks X within N bars]
  THEN path toward T1 (nearest opposing structure) within ~M bars.
- ALT: the improving pullback. IF [price retraces to Z within N bars]
  THEN the same story from a better entry (the pending-limit form).
- DEATH: the falsifier. IF price crosses the story-death line, the tree
  is dead - no trade; the opposite side may become a NEW hunt (never a
  revenge trade).
Every branch is falsifiable BY CONSTRUCTION. A branch with no death
condition may not exist. (No-Promise Law preserved: banned is certainty-
without-expiry; required is forecast-with-falsifier.)

### 5.2 THE VALIDATION GATES (the necessary minimum, no new indicators)

The house instruments cross-check each branch - which of the 3 findings
do they support?
- the trend verdicts (M5/M15/M30/H4) and the FLOW line,
- ATR pace (the horizon arithmetic, 5.3),
- tick volume (conviction on the trigger bar),
- jitter (chop kills every momentum branch).
A branch is GRADED by agreement count; the panel names the working
branch and its grade. The taught 7 gates remain mandatory on top:
level quality, side agreement, candle conviction, freshness, context,
entry technique, room-to-target (nearest opposing structure must be
further than 1R, else the gate refuses its own fire).

### 5.2-EXPANDED THE ADOPTED ARSENAL (web-evidence review; FINAL - the user delegated the instrument decision to the agent as the researcher)

The user demanded a deep web analysis per validation job. Evidence-driven
adoptions - every instrument ROLE-LOCKED as a vote or a ruler, none a
decider (structure stays the boss):

JOB 1 - VALIDATE THE TREND (is what traders see real?):
- ADX(14) - strength VOTE. Evidence: trend systems work in trend regimes
  and fail in ranges; ADX as a GATE improves selectivity (fewer, better
  trades; win-rate gaps of ~19pt reported between sub-20 and above-25
  regimes; 14 period holds out-of-sample). Rule: ADX > 25 validates
  momentum branches; ADX < 20 favors fade/range branches; between =
  neutral. It is doubly smoothed (lag ~13 bars) - a vote, never a trigger.
- Kaufman Efficiency Ratio ER(12) - the noise meter, pure price math:
  net move / path length, 0 = chop, 1 = clean trend (Kaufman's own
  framework for choosing trend vs mean-reversion). Rule: high ER
  validates clean-trend BASE branches; low ER flags chop - fade
  branches or stand aside. Pairs with ADX as the independent second
  axis (strength vs efficiency) - regime engines require BOTH to agree.
  (House jitter remains the bar-level chop veto; ER is the regime vote.)

JOB 2 - VALIDATE THE ENTRY (are the candles telling the truth?):
- house: candle conviction, tick-volume conviction (>=1.2x avg), EMA
  anchor confirm-only, the 7 gates, room-to-target >= 1R.
- RSI(14) - exhaustion VOTE at edge locations ONLY, weight on M15/M30/
  H4 reads, and only with the confirmation-candle discipline. Evidence:
  24 backtests (2014-2025) show RSI divergence STANDALONE is weak
  (5/24 profitable, none passed all robustness checks; intraday 15m
  lost everywhere); confirmation + edge context is what makes it
  marginal-positive (Springer FX study risk ratio ~1.69 with EMA
  context). Standard 30/70 thresholds lose - we use divergence/exhaustion
  readings, never the naive thresholds. Never standalone, never a gate.

JOB 3 - WALK-FORWARD N-BAR + TP REACHABILITY:
- ATR pace (house): the horizon arithmetic stays. Honest because
  volatility clusters - the forecastable part of markets is HOW FAST,
  not WHERE TO. ATR is the practical gauge for stop sizing, target
  projection and trailing distance.
- Chandelier-style trail ADOPTED as the reactive-exit scaffolding:
  trail = HighestHigh(12) - 2.2 x ATR (shorts mirrored). Evidence:
  ATR-adaptive trails beat fixed trails decisively (PF 1.61 vs 1.28 vs
  1.09 on the BTC daily comparison); the 22/3.0 default is daily
  geometry - for intraday horizons the evidence-backed calibration is
  ~10-14 lookback with 2.0-2.5x. Our reactive exit law keeps BOTH
  anchors: the structure line (the stairs) OR the chandelier - whichever
  says the story died first. SL itself stays pure structure + 0.3 ATR
  (the user's words: a behind-calculation from entry - no indicator).
- TP: structure-first within ATR-projected reach (house).

REJECTED (with evidence, the anti-soup discipline):
- Supertrend as an instrument: 4,052-trade backtest says NOT profitable
  standalone (43% win, expectancy ~0.2); its useful parts (ATR-banded
  trail) are already ours via structure + Chandelier.
- RSI divergence standalone (the 24-backtest verdict above).
- MACD/Stochastic (redundant with EMA+RSI axes), Bollinger (ATR+jitter
  already cover regime), Ichimoku (far-promise machine), Fibonacci tools
  (the 38/62 rhythm already lives in health/PB zone).

### 5.3 THE HORIZON ARITHMETIC (bars-to-target, honestly)

M = ceil(distance-to-target / ATR) x 2  (pace measured, buffer doubled).
The horizon (a) expires stale plans (not triggered within N bars ->
dead), (b) sanity-checks room vs the Clock's remaining session time,
(c) gives the exam a measurable schedule. Displayed only as "about M
bars at the measured pace" - never as certainty.

### 5.4 THE CONTRACT (SL / TP / lot / duration - the user's list)

- ENTRY: on close of the trigger bar (working branch) or a PENDING
  level (alt branch) valid N bars - the user's "limit order or wait".
- SL: the branch's death line + 0.3 ATR buffer (structure, never
  round pips).
- TP: first target at real structure within the horizon; the exit
  stays reactive - the trail follows the line in the sand; no far
  promises.
- LOT: fixed-fractional 1% of equity (user may re-rule); lot = risk$ /
  (SL-distance x value-per-unit-per-lot) - every input already in the
  Identity card. MIN-LOT GATE: if the broker's minimum lot forces risk
  above the chosen %, the gate refuses the trade (the BTC lesson).
- DURATION: plan expiry N bars (default 10); trade lifetime reactive
  (no time prophecy).

### 5.5 Panel + journal + law

- The P L A N section lives on the SECONDARY panel below OPPORTUNITY
  (still working progress, not an executed decision; the main panel
  contract is untouched). Rows in words: working branch + grade, entry
  (now / pending level + validity), SL, 1R, about-M-bars, TP-or-
  reactive.
- Every declared plan is journaled (PLAN rows) with the full tree, the
  validation grades, and the fire snapshot - the exam will measure
  scenario hit rates, bars-to-target accuracy, and which indicator
  combinations validated best.
- STILL ADVISOR-ONLY: no orders. The hands remain a future chapter,
  built only on user approval.

### 5.5-FINAL PANEL CONTRACT (the user's 7 amendments - LAW)

1. SECONDARY panel: the P L A N section = HOW it decided, in detail
   (tree, votes, gates) - the reasoning, NOT the entry/SL/TP numbers.
2. MAIN panel: new F O R E C A S T section - 3 lines, one per TF, in
   the exact order ENTRY > LOT > SL > TP price + $amount > duration.
3. Three timeframes -> three independent forecasts, declared separately.
4. No forecast on a TF -> the line stays, blank ("M5  -").
5. THE FORECAST IS NEVER ONE-SHOT: it stays live like the trader's eye -
   updated every closed bar, touched events tracked real time, withdrawn
   on death, revised while conditions change.
6. THREE MORE LINES under the same group: the LAST EVENT of each TF
   (real-time): declared / running (bar x of y) / TP REACHED +$ /
   STOPPED -1R / EXITED (structure or chandelier) / DEAD / EXPIRED.
7. THE FORECAST IS THE CORE OF THE PROJECT: the future hands chapter
   may place orders ONLY on a live declared FORECAST - nothing else.
   (This is the single source of truth for auto-trading.)

Main FORECAST row format (illustrative):
  M5  B sell 3655.00 0.05 SL3657.80 TP3642.60 +$9.80 ~6b
Last-event row format:
  M5  last: TP REACHED +$9.80 in 5 bars (forecast ~6)

### 5.6 Defaults pending user override

risk 1% | plan expiry N=10 bars | SL buffer 0.3 ATR | horizon x2 |
entry-on-close for the working branch, pending for the alt branch.
| Chapters 4+ (to be named by the user's learning path) | EMPTY - will be written one question at a time |

---

## Chapter 2 - ARCHITECTURE: one brain, many files (the module decision)

**The user's question:** one big file (v2 was a single 3,100-line .mq5) or
separate .mqh files per core item? **The expert call: separate modules.**

**Why modular (the honest reasons):**
- v2's single file grew by accretion across 21 PRs - the compile-placement
  bug (a block landing outside its function) is exactly what file boundaries
  prevent: a module must expose clean functions, it cannot silently reach
  into everything.
- The user WANTS to learn the system: "the protection module" is learnable;
  "line 1,914 of a 3,100-line file" is not.
- Commits and reviews become local: a clock fix touches Clock.mqh only.
- The F7 compiler reports errors per file - smaller files localize errors.

**The module map (each file = one core item, one owner):**

```
AUTOBOT.mq5              orchestrator: event handlers + wiring ONLY (~200 lines)
Modules/
  Identity.mqh           Ch1  - what the instrument is (classification + profile)
  MarketClock.mqh        Ch1  - the timetable, OPEN/CLOSED/OPENS-IN (CLOCK LAW 1-5)
  Journal.mqh            evidence - CSV engine (v2-proven, carried)
  Panel.mqh              display - the readable face (v2 layout, evolved)
  Perception.mqh         reading - zones/map structure, REACTIVE (no promises)
  Hands.mqh              execution - placement, chase, reconciliation (v2-proven)
  Protection.mqh         safety - locks, ladder, human close (v2-proven, scoped)
  Exam.mqh               the judge - evidence grading, clock tests, hit rates
```

**The wiring rules (so modules stay clean):**
1. Each module owns its globals/structs INSIDE its file; nothing else reaches
   into module internals - communication only through exposed functions
   (`Clock_GetState()`, `Journal_Log(...)`, `Protection_Scope()`...).
2. The orchestrator (AUTOBOT.mq5) contains no logic - only the event loop
   calling module entry points in the defined order.
3. Include order is fixed and declared here; every module compiles standalone
   (a module that needs another declares it - no hidden chains).
4. The Journal module is callable from all; the Exam module may read all
   journals but may not modify behavior - it GRADES, it does not drive.
5. Clock law applies module-wide: only MarketClock.mqh may compute time
   semantics (Ch1.4 - one owner).

**Status: APPROVED (Ch1 scope) + BUILT v3.00.**

---

## Chapter 3 - TREND READING (the eyes)

> User question that opened this chapter: "next what a human trader do first?
> look at the chart and try to find the market trend - how does an expert do it?"
> The method below was taught, the user agreed ("i agreed with above 6 and 3
> qualifiers"), then specified the panel. This chapter = that agreement.

### 3.1 The method - the expert's 6-step eye (all broker data, zero external)

1. **Zoom out before judging** - the last candles are meaningless without the
   recent story. (v2 carried: 420-bar working window.)
2. **Trace the staircase** - swing pivots: HH+HL = up, LH+LL = down, equal =
   range. THE primary read. (v2-proven swing engine carried: ATR-adaptive,
   alternation-enforced.)
3. **Is the staircase intact?** - the last Higher Low (up) / Lower High (down)
   is the line in the sand; broken = the stairs cracked. NEW as an explicit
   panel flag (v2 implied it, never said it).
4. **Candle character** - big bodies/small pullbacks = conviction; overlap +
   both-sided wicks = chop. (v2 body/speed/chop measures carried.)
5. **One reference line, never a signal** - a 50 EMA as sanity anchor only.
   (v2 law kept: structure is the boss, EMA confirms.)
6. **Bigger flow agrees?** - AS TAUGHT: zoom to the higher timeframe
   (H4/D1) - is this staircase happening inside a bigger flow, or against
   it? The expert does not swim against the larger tide. BUILD (v3.13):
   a 4th eye reads the H4 tide (internal, journaled like the others);
   the panel shows it as the TIDE line and the FLOW consequence uses it.
   (The agent's earlier narrowing to the three working TFs was challenged
   by the user and corrected - lesson: when the taught method names a
   timeframe, the build matches it exactly or says so openly.)

**THE VERDICT = direction + 3 qualifiers + the intact flag** (user-approved):
direction (UP/DOWN/RANGE), confidence (strong/moderate/weak - VOTING:
strong = staircase + EMA anchor + decisive candles ALL agree; moderate =
staircase + one supporter; weak = staircase alone or none; chop caps the
read), age (young/mature/old - bars since the staircase last flipped),
health (pullback shallow/normal/deep - retracement depth into the last
leg), intact (line in the sand unbroken or not).

**CLOSED-BAR LAW (user confirmed):** every verdict number reads the last
CLOSED bar only - the forming candle is watched, never judged. Swing
confirmation too: a pivot needs two CLOSED bars behind it.

### 3.2 THE NO-PROMISE LAW (this chapter's constitution)

The trend read may QUALIFY setups but may NEVER PROMISE prices: no target,
no bar count, no journey ever leaves the trend section. v2's death was the
promise layer (16% target-hit on far bridges); the eyes were never the
problem (the journals showed no trend-read failures). `broken` is the
section's honesty alarm - it says the stairs cracked before anyone asks.

### 3.3 Panel contract (user-specified format, values illustrative)

```
TREND
M5   ^ UP   strong | young  | intact | pullback shallow
M15  ^ UP   strong | mature | intact | pullback shallow
M30  v DOWN weak   | old    | broken | pullback deep
```
RANGE state names the edges (the two lines the human eye draws):
```
M5   - RANGE   floor 5989.4 | ceiling 6032.7 | 3 touches
```
Cross-timeframe flow line (the expert's "big picture agrees?"):
```
TIDE:  H4 v down-flow - intact
FLOW:  H4 tide v against | M15/M5 ^ with-tide - trade pullbacks only
```

**ENCODING LAW (v3.12):** every AUTOBOT source file and panel string is
pure ASCII - MT5/MetaEditor encoding safety (the UTF-8 glyphs first used
garble on some codepages). On the panel: ^ up, v down, | separator,
~ approximately. Width law uses ASCII char counts, so it stays exact.

### 3.4 Evidence law

Every future signal row journals the full verdict of ALL THREE timeframes
at declaration time - the exam can then ask "when the eyes said
strong-young-intact, did it win more than weak-old-broken?" The qualifiers
become measurable, never decorative.

### 3.5 Sources & elements

- Candles -> swing pivots (v2 engine: ATR-adaptive significance, 2-bar
  confirmation each side, alternation enforcement, newest-first)
- Staircase -> direction + age bars; intact check -> last HL/LH vs closes
- Character -> body fraction, overlap, choppiness index (v2 chop carried),
  per-bar speed
- Anchor -> EMA50 vs price and EMA20 vs EMA50 (confirm only)
- Tide (step 6 AS TAUGHT) -> a 4th eye on H4, journaled like the others;
  a D1 tide is a later-chapter option
- Flow -> the working TFs' directions crossed WITH the H4 tide;
  consequence text on the panel
- Range edges -> recent swing floor/ceiling prices + touch counts

### 3.6 WHY the tide matters (the user's question - the natural reasoning)

The user asked the deep one: "the LOWER frame changes first, so why watch
the higher one?" The expert's three answers, now part of the chapter:

1. WHOSE money moves. Big players cannot work on M5 - their size needs
   hours; their real position lives on H4/D1. The tide = the big money.
   An M5 reversal against the tide is usually small money taking profit,
   not the big money turning.
2. WHICH lines matter. An M5 swing low can break and mean nothing; an H4
   swing low has days of real orders defending it. Same flag, different
   weight.
3. THE FILTER. The slow frame sees fewer things but truer things - it
   selects, it does not predict. PROOF FROM THE USER'S OWN MONEY
   (autopsy): M5 bled -27.4, M15 earned +18.3. Trading lower-frame
   signals only WITH the tide discards roughly the losing half.

And the resolution of the apparent contradiction: lower frames DO change
first - that is their job. They detect change early (fast, noisy); the
higher frame confirms whether the change is real (slow, honest). Most
M5 flips against the tide die within hours (pullbacks) - and the
pullback against the tide is where the tide trader joins at a discount.
Chain of truth: fast eyes find it, slow eyes bless it.

---

## Chapter 4 - THE HUNT (locations + triggers)

> User question that opened this chapter: "next, candle watching for trade
> opportunity - how does an expert look for an entry and what does he look
> for?" The agent taught the 4-stage hunt (WHERE -> WAIT -> disqualifiers ->
> trigger); the user then correctly demanded the full quarry list FIRST
> ("if autobot does not know what to look for and where, he has nothing to
> do"). The agent gave the full zoo and its collapse; the user APPROVED:
> "6 triggers, 5 locations ... the whole working set of a professional
> intraday eye."

### 4.1 THE WHAT - six triggers (objective rules, CLOSED-BAR only)

T1 PIN BAR (rejection): body <= 1/3 of the bar's range; one wick >= 2x the
   body; the long wick names the rejected side (lower wick = buyers defended
   below; upper wick = sellers defended above).
T2 ENGULFING: this body completely swallows the previous body (opposite
   colors); the closing direction names who took over.
T3 INSIDE-BAR BREAK: a bar fully contained in the previous bar's range
   (compression), then a close beyond the mother's high/low within the next
   3 closed bars (pressure released).
T4 DECISIVE CONTINUATION: body >= 0.60 of range, wicks each <= 0.15 of
   range, in the trend direction, after a shallow/normal pullback (health).
   (UPG-9's impulse filter - body + volume surge - is the v2-proven seed.)
T5 STRUCTURE BREAK: a close beyond the last opposing swing (above the last
   Lower High in a downtrend / below the last Higher Low in an uptrend), or
   beyond the range ceiling/floor. The breakout entry family.
T6 TWEEZER (double test): two of the last ~6 bars reject the SAME level
   within 0.2 ATR of each other - the level is proven, not lucky.

### 4.2 THE WHERE - five locations (all from data we already own)

L1 THE LINE IN THE SAND: the last Higher Low (uptrend) / Lower High
   (downtrend) - already detected by the eyes (Ch3).
L2 THE PULLBACK ZONE: 38.2-61.8% depth of the last leg - already computed
   (health).
L3 THE RANGE EDGES: floor and ceiling with touch counts - already computed.
L4 ROUND NUMBERS: the 00/50 price levels within 0.5 ATR of price - human
   order clusters (NEW).
L5 YESTERDAY'S HIGH/LOW: the daily boundaries (NEW; daily traders' anchors).
"AT a location" = within 0.5 ATR of the level, closed-bar basis.

### 4.3 THE COMBINATION LAW (what an opportunity IS)

OPPORTUNITY = (price AT a watched location) x (one of the 6 triggers) x
(context clean). Context = the Ch3 verdict agrees per the FLOW rules
   (BUILD v4.01 gate: momentum triggers - inside-break, decisive,
   structure break - are refused while the H4 tide is against them;
   rejection triggers - pin, engulfing, tweezer - stay allowed, they
   ARE the pullback play the FLOW line recommends against the tide),
   spread sane vs the Identity facts, market open (Clock), jitter not
   chop, zone not cooling. Coincident levels STACK (round number + yesterday's low
+ a swing low = a triple-weighted location) and upgrade the grade.

### 4.4 THE COOLDOWN LAW (the autopsy's 7-fades lesson)

A level that FIRES an opportunity goes silent for 20 closed bars on that
TF (journaled). If price re-enters a cooling zone, AUTOBOT says so instead
of re-arming: "that zone already spoke - cooldown". The same-zone-faded-
7-times killer is banned by construction.

### 4.5 THE NO-PROMISE EXTENSION + ADVISOR-ONLY LAW

An opportunity is a CONDITION, never a promise: no target, no quantity, no
ETA ever leaves the hunt (No-Promise Law extends word for word). Chapter 4
NEVER places orders - advisor only. Placing, sizing, protecting = the later
"hands" chapter, built only on user approval.

### 4.6 Panel contract (FINAL, user-specified)

THE HUNT LIVES ON A SECONDARY PANEL - the user's amendment: the hunt is
calculation and working progress, NOT a decision, so it never sits on the
main panel. Contract:
- SECONDARY panel opens RIGHT OF the main panel (placed after the main's
  painted width).
- NEW INPUT: "secondary panel" (bool, DEFAULT FALSE) - the user opts in.
- The OPPORTUNITY header and its details (watching / need / skip /
  cooldown / FIRED rows for M5, M15, M30) live ONLY there.
- The MAIN panel contract (Ch1.5 + Ch3.3) is UNCHANGED: brand header,
  live row, TREND section.
- Rendered rows (values illustrative):

  O P P O R T U N I T Y
  M5  watching: HL line 5990.40 (UP, intact)
      need: rejection / engulfing / inside-break / tweezer
  M15 skip: spread blown out (950 pts)
  M30 cooldown: 6032.70 - 12 bars left

- FIRED rows carry the grade ([A] = 2+ stacked locations, [B] = single)
  and every fire is journaled with the full 3-TF verdict snapshot.

### 4.7 Sources & the new module

New module: Modules/Hunt.mqh - the WATCHMAN. Reads Perception (map +
verdict), Clock (open?), Identity (spread facts); modifies nothing; owns
the trigger detectors, the location map, the cooldown memory, the
OPPORTUNITY journal rows (with the full 3-TF verdict snapshot - evidence
law). Architecture rules Ch2 unchanged: orchestrator stays wiring-only.


*This ledger is the gate: a chapter only becomes BUILDABLE when the user
writes APPROVED next to it.*
