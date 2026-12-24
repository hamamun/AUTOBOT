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

| Ch.5.8 THE MEMORY (persistence law) | **BUILT v5.15, RE-AUDITED v5.16, HARDENED v5.17** (user bug report: a placed forecast/trade is lost when the terminal is closed and reopened, when the bot is removed from the chart and re-attached, or when the timeframe changes). ROOT CAUSE: the v5.05 memory was RAM-only (g_lastDeinit / g_lastSym), and MT5 keeps an EA in memory - globals intact - ONLY on a chart symbol/period change and an input change. Every other door (terminal start, remove, recompile, profile/template, account change) is a FULL reload that zeroes every program global, so the bot woke up with no forecast and no tickets - and the hands' retirement sweep then treated the still-open position as an orphan and closed it. FIX: Modules/State.mqh - one memory file per account+symbol+magic (Common\Files\AUTOBOT\state_<login>_<symbol>_<magic>.csv), written atomically (temp + FileMove) on every change (1s dirty-check) and in OnDeinit for every reason, read back in OnInit. Configure() now ALWAYS runs (a reload must rebuild handles) and carries no memory; the file is applied on top. A snapshot is applied only for the same format + symbol + login + input fingerprint (auto-trade, votes, bypass, magic base - the entry-exclusion TF and the secondary panel deliberately excluded) and only if younger than 7 PC days; a snapshot that can never be read again is erased, while one that merely does not apply (other market/account, changed inputs, older than 7 days) is refused and left on disk - refusing must never cost a good memory - and either way the reason is journaled. BROKER TRUTH OUTRANKS THE FILE: any our-magic position/order the memory does not know is ADOPTED as a 'recovered' forecast (broker entry/lots/SL/TP, no invented duration, row marked '(recovered)') on every heartbeat while connected - the hands may never close what they cannot prove they own; and OpenFor() adopts existing exposure instead of ever sending a second order. New input InpResetState (default false) forgets the memory on attach but still adopts live exposure. VERIFIED: sim_state_check.py 102/102 - format round trip, the restore decision across all lifecycle paths (+foreign symbol/account, changed rules, stale, corrupt, clock-went-backwards), the recovery rules, the four reported scenarios end to end with the OLD build reproduced as the failing case (trade swept) and the new one keeping it (restored / adopted), plus MQL source audits (save=load key symmetry 26+8+3, call order, save-after-read gate, deferred-load retry, every g_* global declared, no blind tick/heartbeat, no old hack); tests/test_state_mqh_cpp.py compiles the real State.mqh with C++ stubs and asserts a field-for-field save/wipe/load round trip (mutation-tested: any dropped field fails); sim_decision_check.py 121/121 (S27 rewritten to 5.8: recovered row has no invented duration, sentinels, declared rows byte-identical); tests/test_state_fingerprint_cpp.py compiles the real fingerprint function; v5.17 DEEP PASS: a poor-man's-compiler audit (sim_source_check.py: balance, ASCII, member resolution, call arity, undeclared identifiers, definition ordering, duplicates, panel row budget) proved clean and is itself mutation-proven 12/12 by tests/test_source_audit.py; it found a latent CRASH - the MAIN panel array was one row short of its own worst case (24/7 symbol on a non-M5/15/30 chart: 27 rows into 26 = "array out of range") - fixed with P_MAXROWS 34 + bounds guards in every composer, and a zero volume-step guard in the lot math) |
| v5.18 THE FIRE LAW (user rule, supersedes ch.4.4 cooldown) | **BUILT v5.18** - the user rejected the 20-bar zone cooldown: it was started by a FIRE, not a TRADE, so a zone paid 20 bars even when the decision refused the fire ("no room to breathe (0.9R < 1R)", the user's screen), and a fixed bar timer is a time prophecy the charter bans elsewhere. Removed `HN_COOL`; the only silence is now the fire bar itself (`iBarShift(fireT)==0` keeps painting FIRED, no second fire inside the same bar). From the next closed bar the zone may fire again, and a new FORECAST is gated by the forecast's own life, verified by reading not by memory: Decision declares only when `!f.live && canDeclare && currentBar != reversalBar && ... && lastFireUsed != fireBar` (202-299), `Terminate()` stamps `reversalBar = iTime(0)` (572-580) so the death bar stays silent and the NEXT candle may declare - exactly "declared, retired by the normal rules, next candle may declare again"; Hands `CanDeclare()` (131-137) refuses while a ticket/position/unconfirmed placement exists (advisor mode returns true, but `!f.live` still holds the line). Journal: one row per firing EPISODE (key `tfName/trig/lvl`, no bar time) and `lastKey=""` when price leaves the zone, so a re-entry journals a new episode instead of spam. Persistence kept and now justified: `hasFire/fireT/fireLvl` + `revbar` still survive a restart, which is what stops a mid-bar restart from firing twice on the same bar; nothing else reads them. sim_hunt_check.py S2 rewritten (fires again next bar, one episode row, no double fire inside the bar, S2c re-entry = new row) - ALL PASS; sim_source_check 0 problems; decision 121/121, state 102/102, unittest 15/15 - pending user F7 |
| v5.19 THE WRAP LAW (the 63-char platform cap) | **BUILT v5.19** - the user's screen showed three rows cut at exactly 63 characters (`M30 last: ... (no story to`, `M30 trade: ... (no saved fore`, `M30 tree: ... no story, bro`) while the panel was ~75% wider than its text. Cause measured, not guessed: MT5 keeps only the first 63 UTF-16 code units of ANY chart object's text and cuts the rest silently (MQL5 article 25236 / forum 55369) - so a wider panel can never help. Fix: Panel_Draw now converts every logical row into physical lines at P_WRAP=60 (break on spaces, 3-char margin under the cap), pads the five heads the user named (M5/M15/M30/TIDE/FLOW) to one body column (P_HEADW=6) so bodies are left-aligned and a wrapped line starts UNDER THE BODY, leaves group headers and headless rows byte-identical, grows the frame from the physical line count, and only cleans the labels it actually used (bounded object churn). Hunt's `need:` row and PLAN's `votes:`/`gates:` rows moved to the same 6-space column. New sim_panel_check.py (78/78 - the three screenshot strings wrap, nothing lost, no line over 60 or 63, boundary 60/61, unbreakable token, M50 is not the M5 head, the whole face re-painted) + tests/test_panel_wrap.py (10 guards on the source) - pending user F7 + a live look |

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
wiring audit before F7) and an S31 sell-pending geometry error in the SIM
(level below bid would execute instantly - corrected to the true side law). |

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
- TP: the NEAREST confirmed swing beyond the entry (v5.27 L5, `TargetSwing`);
  the ATR reach is the fallback when no swing lies beyond the entry, and
  the 1R room gate is armed in both cases.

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

### 5.8 THE MEMORY (persistence law) - v5.15, re-audited in v5.16

**The user's report (the law's reason):** "trade limit/open placed but user close
terminal and reopen, user remove bot from chart and reattach, user change
timeframe - for all cases autobot unable to find out running forecast and trade."
That is a persistence failure, and it was total: after a reload the panel showed
no forecast, the hands held no ticket, and - the dangerous part - the retirement
sweep closed the live position it could no longer recognize.

**Why v5.05 was not enough (the exact MT5 law):** an Expert Advisor does NOT go
through a full reload on a chart symbol/period change or on an input change -
global and static variables keep their values there. It DOES go through a full
reload (fresh globals) on: launching the program, terminal start, template or
profile switch, recompile, account change - and on remove/chart-close. v5.05
kept the memory in RAM (g_lastDeinit + g_lastSym) and therefore covered exactly
the one path where RAM survives. Every other path lost everything.

**The memory (one owner, one file):**
`Common\Files\AUTOBOT\state_<login>_<symbol>_<magic>.csv`, a flat key=value
list (forecast fields per TF, tickets/posId/retry budget per TF, hunt fire
memory, header). Written:
- in `OnDeinit` for EVERY reason (the last moment the bot is alive), and
- every heartbeat when the text changed (dirty check). Writes go to a temp file
  and are moved into place (`FileMove`) so a crash never leaves half a line.

Read once in `OnInit`, AFTER the engines are wired. `Configure()` now always
runs and carries NO memory: a reload must rebuild the indicator handles, so
reset-then-restore is the only order that works on every path.

**The restore decision (5 conditions, all hand-graded):** same file format, same
symbol, same login, same input fingerprint, age <= 7 PC days (a weekend plus a
holiday). The fingerprint is the rules that give a contract its meaning -
`auto-trade`, `votes required`, `risk bypass`, `magic base`. Deliberately NOT in
it: the entry-exclusion TF (it gates new entries only) and the secondary panel
(display only) - changing those never erases memory. A rejected snapshot is
ERASED so it can never be resurrected by a later change of mind, and the reason
is journaled (SYSTEM row) and printed.

**Broker truth outranks the file (never abandon, never destroy):** on every
heartbeat while connected, any position or resting order carrying our magic that
the memory does not know is ADOPTED as a `recovered` forecast - the contract is
what the position already carries (entry, lots, broker SL/TP), the story is
unknown (no duration is invented; the death line is the broker stop), and the
panel row says `(recovered)` exactly like trades say `(real)`, and a position
without a broker stop is journaled as a WARNING (the bot reports it, it does not
invent a stop). The hands then follow it like any live forecast - but with NO
invented judgement: a recovered trade has no story to reverse, so it is never
retired by an opposite opportunity, a trend flip, a sideways score, a
chandelier, a structure line or an invented duration. Only broker truth
(TP/SL/manual close) ends it. `OpenFor()` also adopts existing exposure
before it ever sends an order, so a lost ticket can never become a duplicate.
Disconnected = the bot guesses nothing: no adoption, no sweep.

**New input:** `InpResetState` (default false) - forget the memory on attach
without deleting files by hand; a running trade is still adopted from the
broker.

**The re-audit (same version, second pass - what it found):** the first build
was re-read against the official MQL5 documentation and the source was
re-checked line by line. Four real defects were found and fixed, none of them
visible from the outside until the exact door was walked through:

1. `FileMove(tmp, FILE_COMMON, fn, FILE_REWRITE)` was WRONG and would have
   broken persistence on every single save. In `FileMove` the second argument
   says where the SOURCE lives; the DESTINATION's folder comes from
   `mode_flags`. Without `FILE_COMMON` in the flags the temp file would have
   been moved into the terminal sandbox instead of `Common\Files\AUTOBOT`, so
   the memory would have been written and never found again. Correct call:
   `FileMove(tmp, FILE_COMMON, fn, FILE_COMMON|FILE_REWRITE)` (the documented
   form in the MQL5 reference). Audit E6 now asserts that exact text.
2. SAVE BEFORE READ (a data-loss hazard, not a bug yet): `OnInit` returns early
   when the account is not connected/logged in, and `OnDeinit` then wrote a
   snapshot of an all-zero bot over a perfectly good memory file. A memory is
   now written only after it has been READ this session (`g_memRead`), and
   `OnDeinit` says so plainly instead of pretending it saved.
3. The load was deferred but never retried: a bot attached while the terminal
   was still connecting would run the whole session with a clean start. Now
   `MemoryLoad()` is the single entry point, `OnTimer` retries it on the first
   heartbeat, and only then are exposure and the face reconciled - so the hands
   never act on a half-known world.
4. REFUSE, NEVER DESTROY: a snapshot whose fingerprint had changed, or one
   older than 7 days, used to be erased. A wrong theory about inputs, or a PC
   clock that jumped (a laptop waking up with a bad date), would then have cost
   a real memory. Only a snapshot that can never be read again (empty, or a
   format this version cannot parse) is erased; every other refusal leaves the
   file on disk and just starts clean.

5. A COMPILE-FATAL slip: the save gate was used in five places but the flag was
   never declared (`g_memRead`). Nothing in the source-text checks noticed it -
   a grep "does the guard exist" passes happily on an undeclared name. The
   audit now proves every `g_*` global the program uses has a top-level
   declaration (E35), and that check fails if the declaration is deleted.
6. THE BLIND WINDOW: when the account is unknown at init the load is deferred,
   and a *tick* could arrive before the first heartbeat - a tick that reaches
   the decision engines and the hands with an empty memory, which is exactly
   the sweep that closed the user's trade. `OnTick` now retries the load and
   returns (market read, panel shown, nothing acted on) while the memory is
   still unread; `OnTimer` does the same - no reconcile, no hands, no save
   while blind. Audits E36/E37 pin the order of those statements.

Also removed: an unused `vals` parameter in `State_Find` (real compilers warn;
it is `State_Find(keys, k)` now).

**How the re-audit was checked without MetaEditor:** `tests/test_state_mqh_cpp.py`
compiles the ACTUAL text of `Modules/State.mqh` with g++ behind MQL-shaped stubs
(in-memory file system, broker simulator) and then asserts the memory
field-for-field: every persisted field of the three decisions, the three hands
and the three hunts must come back byte-identical after a save -> wipe -> load,
plus the dirty check, the fingerprint/login/age gates, the refuse-without-
destroy rule, and adoption of a position and of a resting order. The harness was
mutation-tested: deleting any one persisted field in the loader or the builder
(dot.tries, .posid, .recovered, .prev, .firelvl, .death) makes it fail, naming
the key and both values. That is the strongest mechanical proof available
outside MetaEditor - and it is still not a MetaEditor F7 compile (no MQL5
compiler exists in this sandbox), which stays the one check the user must run.

**The second deep pass (v5.17) - what reading and machines each found.**
The v5.16 re-audit was still mostly grep and reading. v5.17 added a real static
audit (5.8b) and turned it on the whole repository. Two findings, one of them a
crash:

1. THE PANEL WAS ONE ROW SHORT - a latent crash, not a cosmetic bug. The MAIN
   face array was `string rows[P_MAXROWS]` with P_MAXROWS = 26, and the worst
   case is exactly 26 rows: brand 1 + market 1 + clock note 1 + 3 dividers +
   TREND 6 + FORECAST 7 + AUTOTRADING 7, plus the "OUT OF RANGE" banner when the
   chart is not M5/M15/M30. So on a 24/7 symbol (whose clock note is always
   "24/7 market") attached to, say, an H1 chart, the panel wrote row 27 into a
   26-row array: "array out of range" - MQL5 stops the EA. That is the user's
   exact symptom ("the bot is gone") arriving by a completely different road
   than the memory bug. Fixed: P_MAXROWS = 34 (worst case plus headroom) and
   every composer now refuses to write past the array (`if(n + 7 > P_MAXROWS)
   return;`), so a full panel drops rows instead of killing the program. The
   audit now checks both invariants (budget + guard) on every run.
2. A ZERO VOLUME-STEP would have divided the lot by zero (`MathFloor(risk /
   lossPerLot / vStep)`) - inf, clamped to a nonsense size. The tick-fact gate
   now also requires vStep > 0 and vMin > 0.

**Known honest corners:** the memory is per account+symbol+magic, so one bot
instance per symbol is the supported layout; a recovered forecast's duration and
grade are genuinely unknown and are shown as unknown, not guessed.

---

### 5.8b THE SOURCE AUDIT - a poor man's compiler (v5.17)

THE PROBLEM IT SOLVES: there is no MQL5 compiler in the agent's sandbox. Every
"verified" claim about the sources rests on ports (sim_*.py), C++ stubs
(tests/*_cpp.py) or grep. All three can green-light a typo: the v5.16 pass found
a flag used in five places and declared in none - a straight compile error - and
the v5.15 pass found a FileMove that wrote to the wrong folder. Both were found
by reading, not by any check.

THE TOOL: `sim_source_check.py` parses the REAL sources in textual include order
(include guards honoured, each module expanded exactly where its `#include`
sits - so ordering bugs are visible) and checks:

| check | what a violation means |
|---|---|
| balance | an unbalanced brace/paren/bracket - the file will not parse |
| ascii | a non-ASCII byte in the file (MetaEditor mangles them silently) |
| member | `x.field` where the class/struct has no such field (typos, renames) |
| arity | a call to our own function/method with the wrong argument count |
| undeclared | an identifier used inside a body that is not a param, local, member, global, macro or known built-in (`slott = a_slot;`) |
| order | our macros/types used before their definition (the preprocessor is textual) or used but never defined at all |
| dupe | the same function defined twice (MQL rejects it) |
| panel | the face's row budget and the bounds guards (the v5.17 crash above) |

NOT A COMPILE, AND THE CHARTER SAYS SO OUT LOUD: it checks names, shapes and
ordering - not types, not the broker API, not runtime behaviour. A clean run
raises confidence; it never replaces the user's F7.

WHY IT CAN BE TRUSTED: a checker nobody has broken on purpose is decoration.
`tests/test_source_audit.py` mutates a throwaway copy of the tree twelve ways -
a renamed struct field, a misspelled access, two arity breaks, two undeclared
identifiers, a macro that never exists, a lost closing brace, a non-ASCII dash,
a duplicated function, a shrunk panel array and a removed bounds guard - and
REQUIRES every one to be reported. If a mutation slips through, the test fails:
the audit went blind where it claimed to see.

CURRENT RESULT on the repository: 0 problems (99 function/method bodies, 63
functions, 48 macros, 8 classes, 19 globals), 12/12 mutations caught.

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
   chop, and not the fire bar itself (v5.18). Coincident levels STACK (round
number + yesterday's low + a swing low = a triple-weighted location) and
upgrade the grade.

### 4.4 THE FIRE LAW (v5.18 - the user's rule, SUPERSEDES the cooldown)

The 20-bar cooldown (`HN_COOL`) is GONE. It was this chapter's original
answer to the autopsy's 7-fades lesson, and the user rejected the shape of
it: the timer was started by a FIRE, not by a TRADE, so a zone paid 20 bars
even when the decision refused its fire ("no room to breathe (0.9R < 1R)" -
the user's own screen). A fixed timer is also a time prophecy, which the
rest of the charter bans.

The law now: an opportunity is re-read from scratch on every closed bar.
The ONLY silence is the fire bar itself - inside the bar that just fired,
the hunt keeps painting FIRED and does not fire again (a tick stream would
otherwise fire hundreds of times per bar). From the next closed bar the
zone may fire again, and whether a NEW forecast is born is decided by the
forecast's own life, not by a zone timer:

- a LIVE forecast blocks every new declaration (Decision gate `!f.live`,
  Hands `CanDeclare` = no open position/pending/unconfirmed ticket);
- a forecast that RETIRES (EXPIRED / DEAD / REVERSED / STOPPED / TP /
  trade closed) stamps `reversalBar` = the bar it died on, so that bar
  stays silent and the NEXT candle may declare a fresh forecast.

That is exactly the user's rule: declared -> runs -> retired by the normal
rules -> the next candle may declare again. No timer, no memory of "how
many times this zone spoke". The journal keeps ONE row per firing EPISODE
(key `tfName|trig|lvl`), and the episode ends when price leaves the zone,
so a re-entry is journaled as a new episode rather than spam.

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
  FIRED rows for M5, M15, M30) live ONLY there.
- The MAIN panel contract (Ch1.5 + Ch3.3) is UNCHANGED: brand header,
  live row, TREND section.
- Rendered rows (values illustrative):

  O P P O R T U N I T Y
  M5    watching: HL line 5990.40 (UP, intact)
        need: rejection / engulfing / inside-break / tweezer
  M15   skip: spread blown out (950 pts)
  M30   FIRED: hammer @ HL line 6032.70 [B]

- FIRED rows carry the grade ([A] = 2+ stacked locations, [B] = single)
  and every fire is journaled with the full 3-TF verdict snapshot.

### 4.7 Sources & the new module

New module: Modules/Hunt.mqh - the WATCHMAN. Reads Perception (map +
verdict), Clock (open?), Identity (spread facts); modifies nothing; owns
the trigger detectors, the location map, the fire memory (one bar), the
OPPORTUNITY journal rows (with the full 3-TF verdict snapshot - evidence
law). Architecture rules Ch2 unchanged: orchestrator stays wiring-only.


### 4.8 THE WRAP LAW (v5.19 - the user's rule, measured on a live screen)

MetaTrader keeps ONLY the first 63 characters of a chart object's text and
cuts the rest silently - no error, no ellipsis (MQL5 article 25236, measured
on build 6230: OBJ_LABEL, OBJ_TEXT, OBJ_EDIT, OBJ_BUTTON and
OBJ_RECTANGLE_LABEL all keep 63 UTF-16 code units). The user's v5.18 screen
proved it: three rows cut at exactly 63 while the panel was ~75% wider than
its text - width can never fix this, only wrapping can.

The law:
- Every logical row is split into 1..k physical lines at P_WRAP = 60
  (a 3-character margin under the platform cap), breaking on spaces.
- M5 / M15 / M30 / TIDE / FLOW are the ROW HEADS. A head is padded to
  P_HEADW = 6 so every body is left aligned at one column, and a wrapped
  line starts under the BODY column (6 spaces), never under the head.
- Group headers (T R E N D, F O R E C A S T, A U T O T R A D I N G,
  O P P O R T U N I T Y, P L A N) and headless rows are painted exactly as
  the composer wrote them - the wrap never re-indents them.
- The panel background and height follow the PHYSICAL line count
  (P_MAXLINES = 80 caps a panel), so the frame grows with the text.
- The hunt's "need:" row and the PLAN "votes:"/"gates:" rows moved from a
  3-space to the 6-space body column so they sit under their own body.

*This ledger is the gate: a chapter only becomes BUILDABLE when the user
writes APPROVED next to it.*

### 4.9 THE FACE (v5.20 - the user's picture, the user's rows)

The user supplied a screenshot (image-3.png) and one order: make the face
LOOK like it, and make the two live rows say exactly what they listed.

PALETTE (sampled from the picture, not guessed):
- background C'0,43,54' (a darker title strip C'7,54,66', border C'30,70,84');
- ALL text one grey, C'131,148,150' - every row, no second grey;
- group headers keep their amber C'224,168,82' (text AND colour untouched);
- "Buy" is green C'72,187,133', "Sell" is red C'231,111,92';
- a money amount is green when it is >= 0, red when it is < 0.
One font size for the whole face: Consolas 10 pt. No hierarchy.

THE TWO CONTRACT ROWS (field order fixed by the user, never reordered):
  FORECAST     grade | Buy/sell [Open/Limit] | E: x | L: x | SL: x | TP: x |
               P/L: $x | ~nBar
  AUTOTRADING  grade | Buy/sell [Open/Limit] | E: x | L: x | SL: x | TP: x |
               P/L: $x | ~n/nBar | Ask|Bid: x real time
- grade is the letter A/B/C; a RECOVERED position says R (it has no grade,
  and no invented one is allowed) - the "(recovered)" suffix is gone from
  the row because the grade slot now carries the honesty;
- [Open] = a filled position, [Limit] = a resting order;
- E/L/SL/TP/P/L come from the broker for a trade and from the forecast for
  a declaration; a resting order earns nothing, so its P/L is +$0.00;
- the forecast P/L is LIVE: recomputed from the last close against the
  entry and one R (it used to be frozen at declaration);
- AUTOTRADING ends with the quote the trade would fill at - Ask for a buy,
  Bid for a sell; FORECAST has no quote because nothing is placed.

THE PIPE RULE: a row built from "|" fields is cut AT THE PIPE, so the row
breaks into its own fields and every continuation line starts at the body
column with "|". A plain sentence still breaks on its last space.

THE SEGMENTS (how colour inside one line is possible): an MT5 label has ONE
colour, so a coloured word would need a label of its own. A row therefore
carries invisible markers - CharToString(1) = green, (2) = red, (3) = back
to the row colour - which the wrap does not count, the painter never draws,
and Panel_Clean() strips for the journal, the memory file and any other
reader. The painter splits a line into runs and draws each run at its own
pixel column, exact because Consolas is monospaced.

THE MEASURE BUG (found while doing this, the reason the old panel was ~75%
too wide): TextGetSize measures the font set by TextSetFont, NOT the font
of the first label. The old code never called TextSetFont, so it sized a
Consolas 10 row in the terminal's default font. It now sets the font first
and keeps the sub-pixel advance for the columns.

### 4.10 THE COLOUR MUST BE APPLIED, NOT INHERITED (v5.21)

An object on the chart keeps the colour it was given. v5.20 set the panel
background colour only in the "create it if it does not exist" branch, so a
rectangle left behind by an older build kept the OLD palette - the text
changed, the background did not. Now every colour (background, title strip,
divider) is set on every draw, and OnInit calls Panel_Wipe() so a fresh
attach always starts from an empty face.

### 4.11 THE WIDTH IS 63 CHARACTERS, NOT "AS WIDE AS THE TEXT" (v5.22)

The user's v5.21 screen showed a panel ~1500 px wide with its text ending at
~480 px: the box covered the chart. Cause: the width was "the longest row
times the measured character advance", and MT5's TextGetSize measured ~27 px
per character while the labels were drawing at ~9 - a lie, three times over.
The panel was therefore always as wide as the chart allowed.

The law now: the platform keeps 63 characters of a chart object, so the panel
is exactly 63 characters wide - `w = 63 * charwidth + 22`. The measured
advance is used only when it is believable for a 10 pt monospace font
(5..13 px); otherwise the 10 pt estimate (9 px) stands. The same decision
drives the segment advance, so a coloured word cannot drift away from its
line. The run is printed once at startup: `AUTOBOT panel: char N px, width M`
- that line is the first thing to ask for if the face ever looks wrong again.

### 4.12 THE FORECAST SHOWS THE TARGET, THE TRADE SHOWS THE REALITY (v5.23)

The user read "TP: 81.258 | P/L: -$1.92" as "the bot sets a TP that loses
money". The number was the floating P/L (last closed bar vs entry), but a
row that puts an amount right after TP invites exactly that reading - and
the forecast carried no money of its own any more since v5.20.

The law now:
- FORECAST carries `Profit: $x` = what the TP is worth for this lot
  (tp - entry in money, the stored tpMoney, with the R arithmetic as a
  fallback). It is a fact of the contract: never signed, never negative,
  and it does not move with the market.
- The floating money lives ONLY on the AUTOTRADING row, where it is the
  broker's own P/L - green above zero, red below.
- The trade row's live quote lost its words: `| Ask: 80.259`, not
  `| Ask: 80.259 real time`. The user asked for the phrase gone.

### 4.13 ONE LAW, TWO CLOCKS, NO GUARD IN FRONT OF THE CLOSE (v5.24)

The user reported the forecast sitting at `~8/8Bar` with the trade still open.
The duration law existed and worked - but three things kept it from ever
acting, and each one alone was enough to hide it:

1. THE SIMULATION NEVER RAN IT. The port of `RunLive` in the checks had no
   duration branch at all, so 136 green checks proved nothing about it. Fixed
   first (S32), before touching the EA - the missing test WAS the bug report.
2. TWO CLOCKS, ONE LAW. Aging happened only in `OnTick`, while the `~n/nBar`
   on the row is computed from history at paint time. A quiet chart could
   therefore display `8/8` while the decision was still live: the row said
   done, the law had never been asked. The law now lives in ONE method,
   `CDecision::ExpireByDuration()`, called from `RunLive` (tick path) AND from
   the new `Tick()` (the 1-second heartbeat), which `OnTimer` runs for all
   three timeframes before the hands.
3. THE CLOSE STOOD BEHIND FOUR GUARDS. The retirement sweep was the `else` of
   `if(dec.f.live)` inside `Hands::Update`, i.e. behind `!enabled`,
   `!hedgeOK`, `!TerminalInfoInteger(TERMINAL_CONNECTED)` and `clk != CS_CLOSED`.
   Advisor mode, a netting account, one dropped connection or a closed market
   all meant "do nothing" - including nothing about a trade the bot already
   owned. Those guards may stop a NEW entry; they may never stop a close. The
   sweep now runs at the very top of `Update` (`SweepRetired`), right after the
   life-sign bookkeeping and before every guard, and the row keeps the truth
   while the broker is uncooperative: `trade: closing (retry N) ...`.
   The retry journal is throttled (first attempt, then once a minute): a
   heartbeat that retries every second must not write a line every second -
   the row already says it.

The sweep reads only this instance's magic and symbol, so M5, M15 and M30 run
the same code with no special case - and a test asserts exactly that (no
`PERIOD_`, no `tf ==`, no `enabled` inside it). The doubled `trade: trade:`
prefix is gone: the composer strips a prefix the event already carries.

### 4.14 THE TRAIL: BREAKEVEN + SPREAD, THEN A STEP PER CLOSED BAR (v5.25)

The user's design, in his words: the stop sleeps until the trade is in profit;
at breakeven + 0.35 ATR of profit it goes to breakeven **+ spread**; then, at
every bar close, if the score is still strong and the profit is another step
ahead, it climbs one more step. It never goes backward.

What the recheck found first: the *instruments* refresh every tick
(`ReadInstruments`), but the **score of a live forecast did not** — `f.votes`
and `f.grade` were written only in `TryDeclare`, so the "votes: ... -> A 4/5"
row was a photograph of the declaration moment. The trail needed a live score,
so `RescoreLive()` now re-reads the same five votes (volume, ADX, ER, EMA,
RSI) at every closed bar and stores them in `f.trailVotes` / `f.trailGrade`.

The law, one implementation for M5/M15/M30 (`CDecision::Trail`):
- one judgement per closed bar of that timeframe's own clock (`iTime(tf,1)`
  compared with `f.trailBar`) - never per tick;
- arm: profit >= 0.35 ATR -> stop = entry + spread (buy) / entry - spread
  (sell), so costs are covered;
- step: while the close is a full step beyond the stop, move it one step
  (0.35 ATR), keeping one step of air; gaps may burn several steps at once;
- freeze, never loosen: a collapsed live score (`InpTrailMinVotes`, default
  2 - the user's floor, the same as the declaration's minimum) or a broken
  story (chandelier / structure) stops the climb where it is;
- hard rails: never below the plan stop, never within `SYMBOL_TRADE_STOPS_LEVEL`
  of price, never at or past the TP (an SL equal to the TP is an invalid pair),
  never a value the price has already passed (`SyncStops` refuses to send it).

The FORECAST row still prints the plan's `SL:` - the trail lives in `f.trailSl`
and is what the broker gets, so the AUTOTRADING row (the broker's own SL) shows
it, and the event row says `trade: TRAIL stop x (score 4/5 A) | TP y`. The trail
is saved in the state file, so a restart does not snap the stop back.

### 4.15 THE LOG'S THREE LESSONS: USABLE STOP, HONEST R, OPEN-BAR LAW (v5.26)

Eleven days of terminal logs (2026.12.08 - 12.22) were matched against the EA
journals: 116 round trips on the account, **59 of them certainly AUTOBOT's**.
The verdict was blunt - 4 reached the 5xATR target, 8 died on the stop for
**-12.19R** in total, 47 were closed by the bot in between for -6.65R, and the
wins together were only +8.35R. Three of the causes were laws the bot was
missing, not markets being unfair.

**B - the usable stop (the biggest hole: -5.5R of the -10.5R).**
Two USOIL sells carried stops **4.8 and 25 points wide on an $81 price** - about
one spread - and were walked through for -3.0R and -2.6R; the same class of
stop was also rejected outright as `[Invalid stops]`. The cause is structural:
`death` is the swing high/low *or the signal bar's own extreme*, so it can sit
AT the entry, and then the 0.30-ATR buffer alone leaves a stop inside the noise.
`TryDeclare` now floors the distance at
`max(0.35 ATR, 3 x live spread, SYMBOL_TRADE_STOPS_LEVEL + 1 point)`; a stop
already wider than the floor is left exactly as the structure put it, and the
widen only ever goes **outward**. The widened distance is the risk the lot is
sized from and the `room ... R` gate is measured against, so a trade whose
target is now cramped is refused rather than shrunk. The gate row says
`| stop: usable floor`.

**A - the R that was printed backwards.**
`curR` was `(entry - c1) * dirn / risk`: on a buy, a price **below** entry scored
positive. The journals show the result - `+0.42R` printed on a trade that lost
$1.02, eight of eight meaningful cases inverted - which is exactly why the early
cuts were invisible. It is now `(c1 - entry) * dirn / risk`, the same convention
the trail already used. Reporting only: no trading behaviour changes.

**C - the open-bar law: the candle that filled the trade cannot judge it.**
The logs hold same-second round trips (XAU 20:44:59 in at 3627.944, out at
3627.699 for +$0.18) because the structure/chandelier test ran on the very bar
the position was opened on, where the declaring bar's own extreme *is* the
"broken" structure. While the trade's own open bar is still forming, the bot
now runs **no** discretionary exit: no death cross, no structure/chandelier
exit, no duration expiry, no reversal (`opposite opportunity`, `opposite trend`,
sideways). The broker's SL and TP are facts, not judgements, and stay armed
exactly as before - so the trade keeps its protection and gains its one candle.
The duration door keeps its guard *inside* `ExpireByDuration`, because the
1-second `Tick()` heartbeat calls that function directly and never computes an
open bar of its own (found in the v5.26 recheck - the first draft guarded only
the `RunLive` call site, and the heartbeat would have walked straight past it).

The fill time comes from the broker (`POSITION_TIME`, in `AdoptPosition` and
`SyncStops`) and is saved in the memory as `f.openT`, so a restart neither
loses the law nor invents it. One rule, no tuning knob, no new input.

What the user discarded: "never reverse a profitable trade" (option D). The
reversal doors stay as they are, now behind the open-bar law.

### 4.16 THE WOUND ITSELF: TIDE VETO, STRUCTURAL REVERSAL, WINNER'S LAW, HONEST CLOCK (v5.27)

The 48-hour v5.26 run on a live demo ended with the account below zero. The
first analysis blamed position size - it explained why the account *died*, not
why the trades were wrong. The user said so, and the logs agree with him. Three
measurements from those two days name the wound:

1. **The target was fiction.** Planned TP median **3.12R** (mean 5.5R); the
   bot's own structure exits realised **+0.09R** median. Targets hit: **2 in
   167 declarations**. Duration expiries: **4 in 167**. The TP is the first
   *favourable* swing, the exit is a close past the first *opposing* swing -
   the second always arrives first, so the plan cancelled its own target by
   construction, and the clock derived from it (2 x ceil(|TP-entry|/ATR)) was
   fiction too.
2. **Patterns judged trades.** 52 reversal cuts; **32 of them closed a trade
   whose own H4 tide was still with it** - a candle pattern on one timeframe
   overruling the structure and the tide the bot had already printed.
3. **The filter never filtered.** **26 of 59 stop-outs were taken against an
   already-opposite, intact H4 tide** - every single one lost ($106 of planned
   risk). The flow gate vetoed momentum triggers only; the rejection triggers
   were allowed to fire against the tide as "the pullback play".

The four laws that answer it (the user: "build all what you find should do"):

**L1 - THE TIDE VETOES EVERY FIRE (`Hunt`).** The rejection exception is gone.
An intact H4 tide against the fire refuses it, whatever the trigger. A *broken*
tide is still workable - that is the turn the bot is meant to hunt. The tide is
read once per tick from `g_eye[3]` and handed to all three decisions
(`CDecision::SetTide`), so no timeframe can invent its own idea of the flow.

**L2 - THE REVERSAL LAW (`CDecision::Update`).** A candle pattern may no longer
end a trade. An opposite fire is still consumed (`lastFireUsed`) and its bar
still blocked, but a trade is retired early only by a fact:
- its own falsifier closed through (the DEATH line, judged in `RunLive`), or
- **the structure broke AND the tide (or the trade's own trend) turned against
  it.** The sideways score is journaled as a witness and closes nothing on its
  own.

**L3 - THE WINNER'S LAW (`RunLive`, `TryDeclare`).** Once the trail is armed the
stop sits at breakeven + spread, so the trade cannot turn into a loss - from
that moment the structure/chandelier door is **closed**: it may only steal the
winner (median +0.09R in the log while the stops took a full 1R). The trail owns
the exit and the target gets its chance. And at declaration the falsifier must
sit at least `DC_MINDEATH` (0.5) ATR from the entry - a story line inside the
noise is a trade judged before it can work, so it is refused.

**L5 - THE REACHABLE TARGET (`TargetSwing`).** Wound 1 has an arithmetic
cause as well as a structural one: the swing arrays are stored *newest first*,
so "the first swing beyond the entry" could be a distant, older line while a
nearer obstacle stood between the price and it - a target that price has to
break *through* to reach is not a target. The target is now the **nearest**
confirmed swing beyond the entry; the measured-pace reach is used only when no
swing lies beyond the entry at all, and the 1R room gate stays armed in both
cases (a cramped setup is refused, never laundered into a reach trade).

**L4 - THE HONEST CLOCK (`ExpireByDuration`).** The plan's budget is counted from
a target that never happens. A trade that is *working* - the trail has armed, a
stored fact, no market read of its own - gets one extension (`durBars*2`); an
idle trade keeps the original budget. The open-bar guard (v5.26 C) still lives
inside this function, so the `Tick()` heartbeat obeys it too.

**Why the target law is the STRICT one (decision, 19 Dec).** Three more
measurements from the same 48 hours settled the open question - "nearest
structure, or keep the first swing when it is nearer?":

1. The plans claimed a **median 3.10R** of room; **100 of 167** claimed more
   than 2R, **65** more than 5R, the worst **39.9R**.
2. What the market actually gave: of **131 positions**, only **36** ever
   armed the trail (i.e. ever reached ~0.35 ATR of profit at all). The best
   locked distance on those 36 had a **median of 0.05R**, a 90th percentile
   of **0.27R**, and a maximum of **1.04R** - exactly **one** position ever
   locked a full 1R.
3. The positions were short-lived: **median life 1 bar**, 89% closed within
   four bars, 92% within six. (Caveat: those are the *old* doors' numbers -
   a trade was cut in a bar or two, which is the wound L2/L3 treat - so this
   must be re-measured on the next run.)

A 3.10R target in a population that locks 0.05R and lives one bar is not a
target; it is a number printed on the panel. Therefore the target is the
**nearest** structure, and when that nearest structure is closer than the
loss the trade is **refused** - the room gate is a selection law ("do not
trade when the space cannot pay for the loss"), not a reachability claim.
The rejected alternative (skip the near line and take the next swing out)
would re-create the same fiction whenever the near line is minor: it would
put the target back at 2-6R and call it structure.

What would change the decision: if the next run shows the refusals eating
almost every fire *and* the surviving trades reaching their (now near)
targets, the law is too strict and the variant to try is the ATR-reach cap
(`min(nearest swing, entry + 5*ATR)`) - an existing number in the system,
not a new one. The journal already prints the room in R and the refusal
reason, so this is a measurement, not an opinion.

**The recheck of 19 Dec changed four things.** (a) L3 protected a winning
trade from the *structure* door but not from the *reversal* door - the same
judgement, two doors - so `WinnerProtected()` is now one function used by both.
(b) L5 did not exist yet: the target was still the first swing in a
newest-first array (`TryDeclare` had no change at all for wound 1). (c) the
expiry event printed `completed/durBars`, so an extended clock could read
"30/15" - it now prints the budget it actually used. (d) the live journal of
24 Dec 05:00:31 shows `+-0.00R`: a hair below zero picked up the "+" of the
sign branch before the "-0.00" of the number; the value is rounded first now.
The Python twin (`sim_decision_check.py`) had drifted behind the code as well
(it still carried v5.26 A's inverted R and had no v5.27 law at all) - it is
ported and now exercises S41-S45 for L5, L3's room gate, L4's extension, L3's
winner door and the open-bar guard; 197 checks.

What this does NOT promise: that the entry pattern has an edge. It removes
trades whose own machinery guaranteed a tiny win against a full loss, and it
stops the bot judging structure with a candle. Whether anything is left to trade
is the next measurement, not an assumption.
