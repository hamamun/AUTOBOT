# AUTOBOT v5.16 — line-by-line anomaly / bug / logic-conflict audit

**Scope:** every line of `AUTOBOT.mq5` (777) + 11 modules (5,478) = **6,255 lines**.
**Method:** full read, then a second adversarial pass over the money path (`Hands.mqh`),
the clock, and the persistence layer. Structural sanity re-checked with a
comment/string-aware tokenizer (braces, parens, brackets: **all 12 files balanced**);
journal schema re-verified (**J_N=69 = header columns = enum members**).
**Constraint honoured: no code was changed. Nothing below is fixed — this is a report only.**

Legend for confidence:
- **[PROVEN]** — provable from the source alone; no terminal needed.
- **[LIKELY]** — mechanism is certain, but the trigger frequency depends on broker/account behaviour.
- **[NEEDS LIVE]** — needs F7 / a live terminal (or a recorded journal) to confirm.

---

## 0. Verdict in one paragraph

The architecture is sound and the v5.16 split is correctly implemented — the forecast
really does run on its own clock, and the split gates are used at the right call sites.
The danger is **not** in the strategy; it is in the **failure bookkeeping of the order
intent**. There is one defect that permanently and silently disables a timeframe's
trading *and* all future declarations after a single ordinary requote, and there is no
path in the code that ever clears it. That is finding **A-1**. Everything else is either
a bounded retry problem, a stale-state problem, or cosmetics.

---

## 1. CONFIRMED BUGS — severity A (stop trading / lose money / unrecoverable)

### A-1. A single non-listed order result wedges the timeframe **forever**. [PROVEN]

**Where:** `Modules/Hands.mqh` `OpenFor()` L1445–1523, `ResolveOpenIntent()` L161–208,
`Update()` L816–817, `IdentityResolved()` L598–607.

**Mechanism.**

1. L1449–1451 writes the durable intent *before* sending:
   `GlobalVariableSet(TrackKey("open"), (double)dec.f.born)`.
2. After the send there are exactly three outcomes (L1497–1523):
   - **accepted** (DONE / DONE_PARTIAL / PLACED) → store `reqorder` or `deal`, then
     `ResolveOpenIntent`. If `stored` fails *or* resolve returns false, `open` **stays**.
   - **explicit reject** (a hard-coded 9-code list, L1505–1513) → `open` is deleted.
   - **everything else** → "open outcome unknown … no automatic retry", and `open`
     is **left set**.
3. The only two places in the entire codebase that clear `open` are **L200**
   (inside `ResolveOpenIntent`) and **L1512** (the reject list). Grep-verified.
4. `ResolveOpenIntent` L166–167 requires
   `(datetime)savedBorn == bornAt` **and** `dec.f.live && dec.f.born == bornAt`.
   The moment the forecast retires by any door (DEATH, WITHDRAWN, chandelier, TIME UP,
   half-life, swap), that condition is **permanently false** → `open` can never be
   resolved → can never be cleared.
5. From then on, every `Update()` returns at L816–817
   (`"trade: open outcome unconfirmed - waiting for broker"`) **for the rest of the
   terminal session**, and `IdentityResolved` L601 returns false because of
   `GlobalVariableCheck(TrackKey("open"))`, which sets `g_dec[i].allowNew = false`
   (`AUTOBOT.mq5` L759) — so **no new forecast can ever be declared on that timeframe
   either**.
6. The v5.15 stale-identity release (L797–806) does **not** save it: that path requires
   `recoveryBlocked`, and this path never sets it.

**How easy is it to trigger?** The reject list omits the most common non-fill results:

| Retcode | Name | In the list? |
|---|---|---|
| 10004 | `TRADE_RETCODE_REQUOTE` | **no** |
| 10006 | `TRADE_RETCODE_REJECT` (generic) | yes (10007 is INVALID; 10006 absent) |
| 10008 | `TRADE_RETCODE_PLACED` | n/a |
| 10012 | `TRADE_RETCODE_TIMEOUT` | **no** |
| 10020 | `TRADE_RETCODE_PRICE_CHANGED` | **no** |
| 10021 | `TRADE_RETCODE_PRICE_OFF` | **no** |
| 10031 | `TRADE_RETCODE_CONNECTION` | **no** |
| 10041 / 10040 | `TRADE_RETCODE_LIMIT_ORDERS` / `LIMIT_VOLUME` | **no** |
| 10036 | `TRADE_RETCODE_POSITION_CLOSED` | **no** |

One requote, one 5-second network timeout, or one "price changed" on a market-execution
account is enough. On a live account with `HD_DEV = 50` points slippage this is not an
exotic path — it is Tuesday.

**Consequence:** silent, total, permanent loss of that timeframe's autonomy, with a panel
line that promises "waiting for broker" and a journal that never says otherwise. Only
deleting the `AF_<login>_<symbol>_<magic>_r<hash>_open` global by hand restores it. This is
the same class of failure the user reported in v5.16 ("live forecast, no trade, forever") —
v5.16 fixed the *forecast* side of it but left this *intent* side open.

**Also note:** the intent is keyed per magic (per TF), so one wedge takes down one
timeframe, not all three — which makes it harder to notice.

### A-2. `tries` / `lastTryBar` never reset across a swap → "gave up" after 5 attempts *for the whole chain*. [PROVEN, low frequency]

**Where:** `Hands.mqh` L821–823 (`bool justBorn = (!prevLive && dec.f.live); if(justBorn) tries = 0;`)
vs `Decision.mqh` `Update()` L296–320 (the swap door declares **in place** — `f.live`
is never observed false by the hands).

**Mechanism.** `justBorn` is true only on a not-live → live *transition*. The swap door
retires the old story and declares the new one inside the same `Decision::Update`, so the
hands see `prevLive == true` on both sides. `tries` (L1421: `if(tries >= HD_MAXTRY)`) is
therefore **cumulative across every swapped forecast**, not per forecast as the comment
claims ("5 attempts **per forecast**"). After five total attempts in a session, `OpenFor`
returns at L1421 and journals "hands gave up" — on a chain of stories that were never
given five chances each.

**Consequence:** bounded, but it silently disables trading for the rest of the session
after enough swaps; and the documented law is violated.

### A-3. Stops-sync failure floods the journal and never backs off. [PROVEN]

**Where:** `Hands.mqh` `SyncStops()` L1628–1636 and `SyncPending()` L1164–1170.

Both write `Journal_Log("TRADE", tfName + " sync unconfirmed: …")` on **every call** where
the modify is not confirmed, with no per-bar / per-state guard. Contrast the disciplined
siblings in `Decision.mqh`: `SL_REFUSED` is once-per-bar (L1049–1056), `TP_REFUSED`
once-per-bar-and-reason (L1119), `SL_PROPOSAL` only on a real change (L1068).

**Amplifier:** `Hands::Update` runs **twice per tick** (`AUTOBOT.mq5` L663 and L773) and
again once per second in `OnTimer` (L644–647). And `Journal_Emit` calls `Journal_Flush`
synchronously — a file open / seek / header read / append / flush / close **per record**.

**Consequence:** a persistently unplaceable stop (invalid stops on a widening spread, a
frozen symbol, a broker that keeps answering 10021) produces several records per tick,
each with its own disk round-trip. `J_QUEUE_MAX = 512` will be hit → `"structured journal
queue full - record lost"`, and the secondary panel's `History_Signals` bails out on
`ArraySize(g_journalQueue) > 0` (L88) so the history section goes dark as collateral.
[LIKELY] as to frequency; [PROVEN] as to mechanism.

---

## 2. CONFIRMED BUGS — severity B (wrong state / wrong decision)

### B-1. A forecast restored with `f.born` older than the loaded history **never expires**. [PROVEN]

**Where:** `Decision.mqh` `RunLive()` L923–924, L998–1001, L1158–1160.

```mql5
int age = iBarShift(_Symbol, tf, f.born);
```

`iBarShift` returns **-1** when the requested time is older than the oldest loaded bar.
On M5 the eye loads `PC_BARS_WANT = 420` bars ≈ 1.5 days. So a forecast restored after a
weekend (or any gap > 420 bars) gets `age = -1`, and then:

- **TIME UP** (L998) `age >= f.durBars` → `-1 >= n` → false. Never fires.
- **half-life** (L1158) `age*2 >= f.durBars` → false. Never fires.
- **health slider** (L1113) `ageL = (age < durBars ? age : durBars)` → `-1` →
  `ageT = 100*(1 - (-1)/durBars)` → **> 100**, so the score is inflated above its 0–100
  range and the TP walks toward the birth target on corrupt math.
- `JournalBarData` records `age_bars = -1` for the exam.

**Consequence:** a stale restored forecast can run indefinitely with two of its five doors
permanently disabled. This is precisely the "stale forecast that never ends" class the user
has reported twice. Only DEATH / WITHDRAWN / chandelier can end it. [PROVEN from source;
needs live confirmation only of how often a restore lands that far back.]

### B-2. The swap door's refusal-restore is complete, but `lastFireUsed` is consumed before the attempt. [PROVEN, benign — recorded for completeness]

`Decision.mqh` L295–320: `lastFireUsed = fireBar;` is set *before* `TryDeclare`. On refusal
the story is restored faithfully (`lastEvent`, `voteTxt`, `gateTxt`, `treeTxt`, `votes`,
`grade`, `branch` — all seven fields `TryDeclare` can touch before failing). Verified field
by field. **No bug** — but note the *fire* is consumed, so the refused reversal cannot be
re-attempted on the same bar. That is the documented intent ("a refusal cannot close its own
story"), and I confirm it is implemented correctly.

### B-3. The market-order target check uses the wrong side of the book for a "re-kiss is NOW" ALT. [PROVEN, low frequency]

**Where:** `Hands.mqh` L1408 vs L1453–1465.

```mql5
bool limitPending=(dec.f.branch=="ALT" && !dec.f.trigged &&
                  (dec.f.dirn>0 ? plannedEntry<quote.ask : plannedEntry>quote.bid));
double targetSide=(limitPending ? plannedEntry : (dec.f.dirn>0 ? quote.bid : quote.ask));
```

If an ALT buy's planned entry has drifted to **at or above** the ask, `limitPending` is
false, so the TP is validated against **bid**. But the order form at L1456 then sends a
**market Buy** ("re-kiss is NOW"), whose TP must clear the **ask**. With a spread wider than
the stops level, the guard passes and the broker answers `10016 INVALID_STOPS` — burning an
attempt (feeding A-2) and journalling "sync/order rejected" noise. Symmetric for sells.

### B-4. `CS_UNKNOWN` is treated as tradeable everywhere. [PROVEN]

`MarketClock::Clock_Update` can leave the state at `CS_UNKNOWN` (L205–208 and, via
`g_tt247 = !anyFound` at L100, permanently for any symbol whose
`SymbolInfoSessionTrade` returns nothing). Every consumer compares **only** against
`CS_CLOSED`:

```
AUTOBOT.mq5:205  if(g_clkState == CS_CLOSED)
AUTOBOT.mq5:681  if(!InpReversalUpgrade || g_clkState==CS_CLOSED) continue;
AUTOBOT.mq5:750  bool idOK = (g_clkState != CS_CLOSED) && …
Decision.mqh:241 if(clk == CS_CLOSED) return;
Hunt.mqh:86      if(clk == CS_CLOSED)
Hands.mqh:862    if(clk != CS_CLOSED && …)
Hands.mqh:967    if(clk != CS_CLOSED)
Reversal.mqh:187 … || clk==CS_CLOSED || …
```

So "I don't know whether the market is open" publicly displays as UNKNOWN but
**internally behaves as OPEN**: the hunt fires, the decision declares, the hands open.
A fail-open on the one module whose entire charter is "is the broker's gate open?".

### B-5. `f.sl` on the panel can be permanently weaker than the broker's real stop. [PROVEN]

`Decision` walks `f.sl` on closed bars (L1060–1080) with no knowledge of the broker.
`SyncStops` correctly refuses to weaken a broker stop (L1548–1552) — and then **does
nothing further**. The only reconciliation back into `f.sl` is the `INVALID_STOPS` branch
(L1633–1639). So after a refusal, the FORECAST row shows one wall and the AUTOTRADING row
shows another, both labelled `SL:`, indefinitely. Safe for the money (broker wall is
stronger), dishonest for the exam and for the human reading the panel.

### B-6. The paper (advisor) path accepts a quote the money path rejects. [PROVEN, small]

`AUTOBOT.mq5` L666–670 → `Decision::ObservePaperTick` L881–889 validates bid/ask sanity but
**not age**. `Hands::TerminalQuote` (L680–703) rejects a quote older than `HD_QUOTE_MAX_AGE`
= 60 s. So on a frozen feed a 10-minute-old tick can still `Terminate("SIMULATED stop
observed …")` a live forecast in advisor mode, while the identical tick would be refused
for a real order. Two definitions of "a price" inside one build.

---

## 3. LOGIC CONFLICTS (not crashes, but laws contradicting themselves)

### C-1. `Hands::Update` is invoked twice per tick; the file is written as if it were invoked once. [PROVEN]

`AUTOBOT.mq5` L663 (`reconcile-before-decision`) and L773 (`hands act on the decision`),
plus `OnTimer` L644–647. The comments in `Hands.mqh` repeatedly assert "send once per
update" (L995, L1018) and "one action" discipline — true per *call*, false per tick.
Non-idempotent sends that therefore run twice per tick:

- L994 `trade.PositionClose(ticket)` in the swap path,
- L1019 `trade.OrderDelete(pendTicket)` in the swap path,
- L1091 `trade.PositionClose(ticket)` on a retired forecast — the second call lands on an
  already-closing position and overwrites `lastEvent` with `"close unconfirmed <retcode>"`,
  so the **panel reports failure for a close that just succeeded**.

`OpenFor` is protected by the `lastTryBar` guard (L1420); `CancelFilterPendings` is
protected by a 1-second throttle (L385). `SyncStops` / `SyncPending` are protected by
nothing — see A-3.

### C-2. "Every action is journaled once" vs. a double-invoked, unguarded writer. [PROVEN]

Direct consequence of C-1 + A-3. Also `Journal_PositionDeals` (L222) is called from
`OnPositionGone`, `JournalClosed`, `JournalPendingRecovery` and re-emits every deal of the
position each time; the `event_key` is built for dedup (L246) but **nothing on the write
side dedups**. Repeated `BROKER_DEAL` rows accumulate for the same deal. `TradeHistory`
tolerates it; the CSV grows and the exam will double-count if it ever sums those rows.

### C-3. Identity gates the *birth* of every future opinion, even though v5.16 forbids identity gating an opinion. [PROVEN]

v5.16's shipped law: *"a forecast is an opinion that must live and die on its own clock;
only the ACT of moving a real stop waits for identity."* The lifecycle is now correctly
ungated (`AUTOBOT.mq5` L755–760). But `allowNew = idOK` (L759) means the **declaration**
of every *new* opinion is gated by broker identity — and with A-1 outstanding, that gate
latches closed permanently. The law is honoured for the dying and violated for the being
born. Whether that is intended is a design question, but the *unrecoverable* form of it
(A-1) is not.

### C-4. A fire that lands while `allowNew` is false is lost with no journal row. [PROVEN]

`Decision::Update` L325 requires `allowNew`; if false, nothing is consumed and nothing is
logged. `hunt.fireNow` is reset on the next `Hunt::Update` (L82). If identity resolves
within the same bar the fire is still consumable (good); if the bar closes first, the
opportunity disappears **silently** — no `REFUSED` row, no `SKIPPED` row. The whole
journal discipline exists to make these auditable.

### C-5. `Clock_SecondsLeft` "0 = unknown or unconstrained" is used as a boolean threshold. [PROVEN, benign]

`Decision.mqh` L643: `if(svLeft > 0 && dur*PeriodSeconds(tf) > svLeft)`. 0 means both
"24/7 — no closing time exists" and "not in session". Both correctly suppress the horizon
note, so no bug — recorded only because the overload is the kind of thing that breaks the
next time someone edits it.

---

## 4. PERFORMANCE (real, measured by inspection)

### P-1. While an eye is not ready, the **entire** pipeline re-runs every tick. [PROVEN]

`Perception.mqh` L279: `if(!newBar && v.ready) return(false);` — the guard only skips when
`v.ready`. On a symbol with fewer than `PC_BARS_MIN = 260` bars, or while any of the four
`CopyBuffer` calls is short, `v.ready` is false **forever** (L288–293 set it false and
return), so every tick does: `Bars()`, `CopyRates(420)`, three `CopyBuffer(n)` of 420
values, `DetectSwings()` (a 414-iteration scan with 6 comparisons each), and `Compute()`.
×4 eyes, ×every tick.

### P-2. `Reversal::Update` has the same shape. [PROVEN]

L96: `if(lastBar==eye.r[1].time && v.dataReady && v.momentumReady) return;` — if the MACD
handle never materialises (`ReadMomentum` retries only once per closed bar, L65), the
`RV_LOOKBACK` × swing-pair scan and the 120-element EMA loop run on **every tick**, ×3 TFs.

### P-3. Synchronous journal I/O in the hot path. [PROVEN]

`Journal_Emit` → `Journal_Flush` → open/`FileSeek`/`FileReadString`/append/`FileFlush`/close,
per record. Combined with A-3 this is the single largest avoidable cost in the EA.

### P-4. `Clock_Update()` re-reads the whole weekly timetable (`SymbolInfoSessionTrade` × 7
days × up to 8 sessions) on **every tick** and **every timer second**. That is deliberate
("no stale cache") and cheap enough, but it is 56 broker calls per tick ×2. Noted, not
proposed for change.

### P-5. Panel repaint per tick. `UpdateFace()` → full delete/recreate of up to 96 label
segments. Mitigated by MT5 object reuse, but `Panel_Draw` deletes and re-creates labels for
every index ≥ `p_total` on every paint (L388–397). On a busy symbol this is thousands of
`ObjectDelete` calls per second. Worth measuring before optimising.

---

## 5. DEAD CODE, MISLABELS, READABILITY

| Item | Location | Note |
|---|---|---|
| `DecisionReady()` never called | `Hands.mqh` L609 | superseded by the inline `idOK` |
| `DC_EXPIRY` never used | `Decision.mqh` L38 | retired by the half-life (L1158) |
| `CHunt::slot` set, never read | `Hunt.mqh` L38/L56 | harmless |
| `SVerdict::ageBars` mislabels after a range | `Perception.mqh` L198–207 | `lastDir = sdir` stores 0 during a range, so a **resumption of the same direction** resets `ageBars = 1` → the row says "young" for an old trend. Cosmetic but visible on the TREND row. |
| `g_tt247` conflates "24/7" and "unreadable" | `MarketClock.mqh` L100 | see B-4 |
| `Identity_Classify` builds `letters` only to take its length | `Identity.mqh` L76–85 | works, wasteful |
| `id.point` / `id.digits` shadow `_Point` / `_Digits` | `Identity.mqh` L41–42 | confusing, unused |
| `Panel_Plan` clamps at `P_TOKS = 96` and `P_MAXROWS = 96` **silently** | `Panel.mqh` L223/L238, L149 | contradicts the P-17 "NEVER truncated" claim on overflow; unreachable in practice today |
| `Panel_Budgets` can yield a negative `secB` on a very narrow chart | `Panel.mqh` L126–127 | both panels then collapse to the 300 px floor and **overlap** |
| `rows2hdr` guard `n >= P_MAXROWS-9` for 10 rows written | `AUTOBOT.mq5` L277 | **correct** (last index = n+9 ≤ P_MAXROWS-1) — verified, not a bug |
| `ComposeAuto` "why" ladder order | `AUTOBOT.mq5` L347–355 | `!InpAutoTrade` is tested before `recoveryBlocked`, so in advisor mode a recovery block is never shown |
| `OnPositionGone` takes the **last** out-deal's reason | `Hands.mqh` L1655–1663 | a partial TP followed by an SL reports "SL" only |
| `FinishPendingFill` clears `pendTicket` even when `bornAt != dec.f.born` | `Hands.mqh` L279 | a pending belonging to a previous story is silently forgotten |
| `TradeHistory::History_ReadRecord` returns -1 unless exactly `J_N` fields | `TradeHistory.mqh` L48/L56 | one malformed row disables the whole history panel (fail-closed, but brittle) |

---

## 6. THINGS I CHECKED AND FOUND **CORRECT** (so they don't get "fixed")

Worth recording, because several of these look like bugs on a first read:

1. **The `Clock` overnight arithmetic is right.** `t > 0` in the yesterday-tail tests
   (L123, L155) is not a bug for `22:00→00:00` windows — the tail is only meaningful when
   `t > 0`, and `f == 0 && t == 0` is correctly mapped to a full-day `t = 86400` (L93).
   I checked `20:00→00:00`, `22:00→02:00`, `23:00→00:00`, `00:00→00:00` and the
   weekend edges.
2. **`DetectSwings` alternation cannot index `seqP[-1]`.** The `lastType == 0` first branch
   makes the `else` dereference unreachable at `cnt == 0`.
3. **Journal schema is exactly consistent:** `J_N = 69`, header = 69 columns, enum = 69
   members, `J_SCHEMA_FIELD = 68`. Verified programmatically.
4. **`Persist()` / `DiscardGV()` / `RestoreFromGV()` are complete and symmetric** — 34 keys
   each; nothing persisted is unrestored, nothing discarded is unpersisted.
5. **`ShowSetup`'s `SegMoneyRow` sign parsing is correct** for both `P:$+12.34` and
   `P/L:$-3.20`, and the forecast row is correctly pinned green (`signByResult = false`).
6. **`OpenFor`'s TP-vs-price check is on the correct side** for a normal limit and for a
   plain market order; only the "re-kiss is NOW" corner is wrong (B-3).
7. **`Hands::Update`'s born-guard seeding is correct:** `bornAt = 0` on a fresh hands
   instance is exactly how `bornAt` gets seeded at L1027 before the first `OpenFor`.
8. **The v5.16 split itself is correct at every call site** — close/cancel/stop-sync use
   `TerminalCanSend()` (permission only), `OpenFor` re-proves both, and the read-only
   reconciliation is gated by neither.
9. **All 12 files are brace/paren/bracket balanced** (string- and comment-aware tokenizer).
10. **`g_reversal[i].Configure()` is called on every `OnInit`, including the TF-switch
    restore path** (L573) — so handles are not leaked on a chart change.

---

## 7. WHAT I COULD NOT SETTLE WITHOUT THE TERMINAL

- **[NEEDS LIVE]** Whether `trade.ResultOrder()` is non-zero on a requote on this broker.
  If it *is* non-zero, A-1's trigger narrows sharply (the `reqorder` path would let
  `ResolveOpenIntent` succeed). If it is zero — the documented MT5 behaviour on requote —
  A-1 is the most dangerous defect in the build.
- **[NEEDS LIVE]** How often `iBarShift` returns -1 for a restored forecast on this
  broker's M5 history depth (B-1).
- **[NEEDS LIVE]** Retcode distribution from the journal: if `open outcome unknown` ever
  appears in a real CSV, A-1 has already fired in production and the timeframe is dead.
- **[NEEDS F7]** Nothing in this report depends on compilation; the tokenizer check says the
  tree compiles structurally. Three findings (A-1, A-2, B-1) are the ones I would pin with
  new `sim_*` checks before touching the code.

---

## 8. SUGGESTED ORDER OF ATTACK (for a later, approved pass — not done now)

1. **A-1** — the intent must be resolvable after the forecast dies, and every non-fill
   retcode must terminate the intent. This is a correctness *and* availability bug.
2. **B-1** — `age` must never be negative; a born-time older than loaded history should be
   an explicit "aged out" door, not a silently disabled one.
3. **A-3 + C-1** — one journal row per bar per state, and a single `Hands::Update` call site
   per tick (or strict idempotence guards on every send).
4. **A-2** — reset `tries` on `bornAt` change, not on `prevLive`.
5. **B-4** — make `CS_UNKNOWN` fail *closed* for new risk.
6. **B-3, B-5, B-6** — the three truth-divergences.

---

*No files were modified. `git status` is clean on branch `arena/c1109777-autobot`
(HEAD `66794d6`). This document is the only artifact.*
