# AUTOBOT — Build Document (abb.md)

> AUTOBOT — the rebuild. New charter, new knowledge, new document.
> Old law kept: **user learns → user asks → agent advises → user approves → agent builds.**
> Everything in this file is KNOWLEDGE + DESIGN until the user marks it APPROVED.
> Nothing is built before that mark.

---

## Chapter 0 — What AUTOBOT inherits (the lessons, paid in full)

The 21-PR SmartTrader history is not code to copy — it is *knowledge*. The paid-for
truths that shape everything below:

1. **Prediction is the first failure.** 45 long declarations (12–16 bars, ~$6
   bridges) hit their target 16% of the time. A forecast the engine cannot prove
   is a guess, and guesses must never carry money.
2. **Frequency is a cost.** M5 across six symbols bled ~$27; M15 earned ~$18.
   More trades = more spread, more mistakes, more churn.
3. **Win/loss asymmetry decides survival.** 48% hit rate with −1R losses and
   ~+0.2R wins was arithmetic death (needed 53%). Any exit profile must pass
   this arithmetic BEFORE going live.
4. **The same wound repeats without memory.** One gold zone ate 7+ entries.
   Systems need memory of where they were wrong.
5. **Plumbing was never the problem.** SL/TP obeyed, locks fired, the human
   close cut rotting trades, journals captured everything, and a broker-side
   symbol rescale was survived safely. The hands are trustworthy; the promises
   above them were not.
6. **Exam before deployment.** Step 5 was always "later"; it should have been
   "first." AUTOBOT inverts this: nothing trades live until the exam harness
   has graded it on recorded evidence.

---

## Chapter 1 — Market Identity & Market Clock (FIRST, as the user directs)

> AUTOBOT must first know: WHAT market is this, and IS it open — and if closed,
> WHEN does it open? This chapter records HOW, WITH WHAT ELEMENTS, and FROM WHERE.

### 1.1 Market identity — what the instrument IS

**From where:** the symbol name string itself + the broker's own symbol
properties (no external service, no web call — everything the broker already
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
| Spread | `SYMBOL_SPREAD` | the toll booth — measured live, per symbol |
| Contract size | `SYMBOL_TRADE_CONTRACT_SIZE` | units per 1.0 lot |

**The classification logic (v2 engine, already proven — reused):** the symbol
string maps to an identity: crypto (BTC/ETH/SOL…), metals (XAU/XAG…),
energy (OIL/GAS…), index (US30/UK100/GER40…), forex (6-letter pair), other.
Each identity carries its own profile: typical session shape, typical spread
class, tick size behavior, weekend behavior.

**What AUTOBOT will know as a result:** "I am XAUUSD — metals, USD-quoted gold,
tradeable FULL, 3 digits, tick $0.01, min lot 0.01, sessions Mon–Fri with a
daily break, spread currently 640 points."

### 1.2 The market clock — open / closed / opens-when

**From where:** `SymbolInfoSessionTrade()` — the broker's per-weekday session
book — crossed with the **server clock** `TimeCurrent()`. NOT the PC clock:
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
- **OPEN** — normal operation (observe → maybe act).
- **CLOSED** — forecasting paused, positions still protected by the broker
  (SL/TP live at the server regardless). The clock keeps computing.
- **OPENS IN** — a computed countdown to the next session start, stated in
  server time AND translated to the user's PC time for display.

The v2 session-matching engine (weekday loop + overnight handling + next-open
search) is proven in live trading and will be carried into AUTOBOT nearly
unchanged — this is inherited knowledge, not new risk.

**Edge honesty (recorded now, tested at exam time):** quoted sessions are the
BROKER's schedule — real liquidity can differ (holidays, thin Fridays,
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

Panel shows: identity line + clock line (exactly the v2 proven layout).
Journals record: identity once per day (config fingerprint), clock-state
transitions (OPEN↔CLOSED with timestamps) — so the exam can later ask
"did AUTOBOT ever act while closed?" and get a data answer.

---

## STATUS LEDGER

| Item | State |
|---|---|
| Ch.1 Market identity + clock | KNOWLEDGE COMPLETE — awaiting user APPROVED mark |
| v3 charter (Honesty Law, reactive exits, chart map, exam-first) | PROPOSED — user has not ruled |
| Engine reuse decision (hands/journals/protection) | PROPOSED — user has not ruled |
| Chapters 2+ (to be named by the user's learning path) | EMPTY — will be written one question at a time |

*This ledger is the gate: a chapter only becomes BUILDABLE when the user
writes APPROVED next to it.*
