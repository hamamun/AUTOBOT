# panelfix.md - the panel cosmetics gate

**THE SCOPE LAW (the user's word, recorded):** from now on, this working
document covers ONLY:
- panel cosmetics (design / layout)
- text length
- some modifications at panel data SHOWING

NO functional or logical work is involved or touched while doing this.
The functional/logical modules (Perception, Hunt, Decision, Hands,
MarketClock, Identity, Journal) and the orchestration event handlers
stay byte-exact: any change that would alter behavior, decisions,
orders, or journals is OUT OF SCOPE here and needs its own gate.

Panel code IN SCOPE for this gate: Modules/Panel.mqh (the painter) +
the row-composition regions of AUTOBOT.mq5 (UpdateFace / ComposeTrend /
ComposeForecast / ComposeAuto / rows2hdr / UpdateSecondary) -
composition WORDS and FORMAT only, never the data they read.
(Region added for P-2: Modules/Decision.mqh ComposeLine() - the
forecast row's words/format ONLY.)

**The gate law stands:** a fix here is BUILDABLE only on the user's
word (abb.md law, same as checkfix.md).

**THE STANDING ASSURANCE (the user asked 2026-11-24: "confirm all are
cosmetics you are not hard coding any data shown from the picture.
that was for example" - the agent's word on record):** everything in
this gate is COSMETICS/SHOWING only. NO data from any screenshot is
or will be hardcoded - the picture numbers were demonstration (the
user's own ruling, P-2 item 4). Every value the panel shows is read
LIVE at runtime from the same sources as today (the inputs, the
forecast, the trades, the market). The only fixed words are the
user's own format labels (E:/L:/SL:/TP:/P:/D:, [BUY]/[SELL], PENDING,
BID:/ASK:, and the status row's "Place SL:"/"Auto Trading:"/"Health
Trail:"/"on"/"off") - format, not data.

## THE BASELINE (read from the code - the facts the cosmetics work starts from)

- row height: P_ROWH = P_FONT + 7 = 17 px (font size 10); row i's text
  sits at y = 12 + i*17, x = x0 + 10
- max rows: P_MAXROWS 26 -> tallest possible face = 26*17 + 14 = 456 px
- panel width: longest row * g_charw + 30, minimum 300, capped to the
  chart width (fallback 1100 when the chart width cannot be read);
  g_charw is measured once via TextGetSize (DPI-aware), safe fallback
  10 px/char
- the nuance on record: the BACKGROUND rectangle shrinks to the chart
  cap but the LABEL TEXT is not truncated - an over-long row would
  visually spill past the panel edge (no clip, no wrap). No composed
  row is near that today.
- THE WIDTH PLANNING FACT (measured from the code, 2026-11-24, for the
  later width+height pass - the user asked which row is longest):
  post-implementation leaderboard (chars):
  118  declared last: row, worst legal words (reach + broker-minimum
       lot + horizon - Decision.mqh :387-394); 103 reach+horizon;
       ~54 typical
  101  PLAN gates row (secondary) - same gate words, worst
  93   swap event row (Hands)
  88-90 P-3 OPEN row - the longest NEW fixed-format row (3-dec gold;
       84 in the 2-dec template)
  83/81/80 broker-stop / stops-synced / pending-removed wordings
  74   P-3 PENDING (gold); 70/67 P-2 (gold / template); FLOW ties 67
  NOTE: the user's 67-char P-2 ruling is the TEMPLATE count; on the
  user's 3-decimal gold the code renders 70 (8-char prices). The
  auto-fit never cuts a row today; a FIXED width at ~120 covers all
  wordings, ~90 covers the everyday rows but the rare 103-118
  wordings would spill (no-truncate nuance). The user decides at the
  width pass; trimming wordings would be a text change needing its
  own spec word.
- palette: Midnight Slate (user-approved v2 contract) - amber headers /
  attention, neutral primary text, dim labels, jade up, coral down,
  steel info
- THE ROW-COLOR MAP (verified from the code, the font-color work's
  base - Panel.mqh :31-38 + the AUTOBOT.mq5 col[] assignments):
  CLR_TITLE  #E0A852 amber - the brand row (size 11 per P-1)
  CLR_HEAD   #E0A852 amber - section headers (user: keep gold)
  CLR_ATT    #E0A852 amber - attention rows (clock/spread warnings)
  CLR_NEUT   #CBD5E1 - status row + PLAN "tree:" rows
  CLR_DIM    #7A8492 - trade:/last:/blank "-"/warming up/votes:/gates:
             /--- idle rows (THE bottom "M30 trade: none yet" row is
             CLR_DIM - the user's 2026-11-24 question)
  CLR_UP     #48BB85 jade - trend/forecast/trade lines when up/buy
  CLR_DN     #E76F5C coral - trend/forecast/trade lines when down/sell
  CLR_INFO   #6EA8DC steel - TIDE + FLOW rows (the user's old 5.07
             screenshot shows gold there; v5.13 code says steel)
- two panels: MAIN AB1_ (x=8), SECONDARY AB2_ right of the main's
  painted width (+12 px gap), secondary only on the "secondary panel"
  input (default false); the out-of-range face is TWO lines and skips
  the secondary (FIX-5 byte law, untouched)

## THE FIX LIST

**BUILT 2026-11-24, on the user's word ("include that and implement
panelfix.md") - the full cosmetic chapter is in the code. Sim verdict:
271/271 decision checks PASS (256 updated + 15 new S64 source-lint and
width checks) + the hunt suite ALL PASS. Awaiting the user's F7.**

(the item sections below carry the full discussion history; THE FINAL
SPEC block here under is the consolidated source of truth for the
build - where a draft above disagrees with it, THE FINAL SPEC wins)

### THE FINAL SPEC (consolidated 2026-11-24, every ruling verified against the user's words in chat)
P-1 THEME: background #003847 BOTH panels; font Cascadia Mono;
    size 10 ALL text; size 11 the brand "AUTOBOT vXX" + size 11 ALL
    section headers (main: TREND / FORECAST / AUTOTRADING; secondary:
    OPPORTUNITY / PLAN (how decided)); section titles KEEP gold
    amber; repaint cadence KEEP tick + 1s; everything else unchanged.
P-2 FORECAST ROW (live rows only; blank stays blank when none live):
    M5 -A [SELL] E:XXXX.XX L:X.XX SL:XXXX.XX TP:XXXX.XX P:$XX.XX D:~XXB
    (-A/-B dynamic branch join; ":" separators; P- never negative;
    67 chars template / 70 rendered on 3-dec gold)
P-3 TRADE ROWS (blank stays blank when flat):
    OPEN:    M5 B [SELL] E:XXXX.XX L:X.XX SL:XXXX.XX TP:XXXX.XX P/L:$+XX.XX (-$XX.XX) BID:XXXX.XX
    PENDING: M5 B [SELL] PENDING E:XXXX.XX L:X.XX SL:XXXX.XX TP:XXXX.XX BID:XXXX.XX
    (B dynamic bare; the parenthetical = floating P/L minus the
    profit-at-CURRENT-TP, painted DIM; BID:/ASK: per side - sell to
    bid, buy to ask, the code law unchanged; P/L signs BOTH ways here
    - the real trade; tpMoney/branch pass-through into the show =
    the only seam, display wiring only)
P-4 COLOR LAW: EVERY row on BOTH panels is #7A8492 dim - no multi
    color - EXCEPT: (a) brand + section headers amber (gold);
    (b) the direction WORD [SELL] red / [BUY] green - word only,
    rest of the row dim - in the FORECAST row AND the AUTOTRADING
    rows; (c) profit green / loss red - jade #48BB85 / coral
    #E76F5C - the forecast P: is always green (never negative), the
    trade P/L: signs both ways; (d) warning rows DIM (the user's
    word over the agent's amber advice); (e) the (-$..) TP-distance
    figure DIM. Word-colored rows are painted as side-by-side label
    segments (one MT5 label = one color; monospace x-math).
P-5 STATUS ROW: ONE dim row immediately below the "A U T O T R A D I
    N G" header, before the trade rows, the user's fixed order, all
    dim incl. the on/off words (no red/green):
    Place SL: on/off | Auto Trading: on/off | Health Trail: on/off
    (live input states read every paint: InpTrailFollow /
    InpAutoTrade / InpHealthMonitor - confirmed by the user 1-3 all
    yes; one row for all 3 TFs)
P-6 FIXED WIDTHS: MAIN panel = a constant 118-character budget;
    SECONDARY = a constant 101-character budget; pixels = budget x
    measured char width + 30 pad (NO hardcoded pixels, DPI-safe);
    the measure bug is fixed at build (TextSetFont(P_FONTNAME,
    P_FONT) before TextGetSize); constant every frame - no
    breathing; the chart-width cap stays as off-screen safety;
    quiet-day right space is BY DESIGN (the user's chosen tradeoff).
P-7 SECTION VIEW: DROPPED by the user ("none. forget that") - the
    current dividers stay - AND THEN AMENDED the same day (the user's
    word): the separators become DASHES "- - - - -" instead of the
    solid 1-px line (recorded as P-8 below). Nothing else of P-7.
BUILDER NOTE (approved by the user, "okay", 2026-11-24): with P-5 the
    OPEN face = 26 rows = the P_MAXROWS cap, and 27 when the
    session-note row shows -> P_MAXROWS raised 26->27 at build.
    DONE (Panel.mqh).
P-8 THE DASHED SEPARATORS (the user's word, 2026-11-24 - BUILT):
    every "---" divider row now paints a text row of "- - - - " glyphs
    (dim, Cascadia, sized to the panel's character budget: 59 pairs on
    the main, 50 on the secondary) instead of the solid 1-px
    rectangle. The old rectangle form is deleted; the text form is
    per-row (pfx+"DS"+i) and self-cleans.
BUILD RECORD (what the oracle forced, on record honestly):
    (a) the first Hands compose used the full branch word ("BASE") -
        the sim caught it ("M5 BASE [BUY]...") and it was fixed to the
        branch LETTER per the user's confirmed ruling #1 (B = branch
        letter, dynamic). The row now reads "M5 B [BUY]..." / "M5 A
        [SELL]...".
    (b) the P-2 width note ("70 rendered on 3-dec gold") was WRONG -
        the compose keeps today's 2-decimal prices (%.2f, like the
        old row), so the P-2 row is 67 characters on EVERY symbol,
        exactly the user's ruling. The Hands rows keep _Digits prices
        (today's behavior) - the ~88-90 P-3 width stands.
THE SYNTAX RECHECK (2026-11-24, on the user's order; METHOD = a
    structural parse - comment/string-aware tokenizer walk - plus a
    line-by-line scope/palette audit; a DIFFERENT method than the
    sim's byte-lint; a pre-build control run proved the walker's
    per-type flags are an artifact - the meaningful verdicts are
    total balance + no unterminated strings, which are CLEAN on all
    10 files). The audit found 5 REAL defects, all fixed the same
    turn, all verified in source after:
    (1) COMPILE-BLOCKER - Hands.mqh: the branch letter "bl" was
        declared inside the OPEN branch but used in the PENDING
        branch (undeclared identifier). Moved to the top of Compose().
    (2) COMPILE-BLOCKER - Panel.mqh: TextGetSize was called with 2
        args; the one true signature is (text, width, height). Fixed.
    (3) COMPILE-BLOCKER - AUTOBOT.mq5: SegMoneyRow wrote rows[n]/
        cols[n] - the CALLER'S LOCAL arrays - without receiving them.
        Fixed: the arrays now pass by reference (string &r[], color
        &c[]) and both call sites carry them. (A grep-lint cannot see
        this; a compile would have. Recorded honestly.)
    (4) COSMETIC DEFECT - dash rows never cleaned stale segment
        labels (rows shift when the session note appears -> ghost
        text). Cleanup loop added to the dash branch.
    (5) COSMETIC DEFECT - CLR_ATT shared the exact amber value with
        CLR_HEAD/CLR_TITLE: the size-11 rule and the secondary dim
        sweep key off that value, so Hunt's CLR_ATT "paused - market
        closed" row would render amber + size 11 - violating P-4
        (warnings dim). CLR_ATT now has its own value C'212,158,72'
        (it paints nowhere since P-4 dims every attention row).
    POST-FIX VERDICT: balance clean on all files, ASCII pure,
    271/271 decision + hunt ALL PASS.
THE LEDGER RECONCILIATION (2026-11-24, the user's order: "compare
    with panelfix.md and ensure all captured written perfectly";
    METHOD = spec-vs-code: every FINAL SPEC line asserted against the
    sources as 16 new S65 checks + the keep-rulings; the sim rose to
    287/287 + hunt ALL PASS). VERDICT: every captured ruling is in
    the code - P-1 (bg both panels via one painter, Cascadia only,
    size 10/11 with an EXPLICIT brand+header rule, gold kept,
    cadence call sites unchanged at 4 = the pre-build count, border +
    title strip kept per the keep-ruling), P-2 (blank row byte-exact,
    P: has NO sign logic), P-3 (parenthetical in the dim trailing
    segment, SELL red/BUY green jade-coral, forecast always-green vs
    trade by-result), P-4 (ZERO stray palette colors left on the main
    face; Hunt.mqh byte-untouched - the sweep dims the secondary),
    P-5 (order verified INSIDE ComposeAuto: header -> status ->
    trade rows), P-6 (secondary offset formula unchanged), P-8
    (dashes paint dim), THE STANDING ASSURANCE (no screenshot number
    in any MQL file). 3 check-side corrections during the pass (the
    code needed none): the S64 font grep still expected the
    pre-explicit rule; the cadence check guessed 2 call sites (the
    true pre/post count is 4); the P-5 order check measured
    file-globally (the first SegMoneyRow call is the FORECAST one,
    legitimately earlier in the file - the spec order lives inside
    ComposeAuto). One code improvement rode the pass: the size-11
    rule now names CLR_TITLE and CLR_HEAD explicitly (no value-
    sharing luck).

### P-1 THE SPEC (the user's word, 2026-11-24 - RECORDED, NOT BUILT)
This is the spec of record for the panel cosmetics. Per the gate law:
BUILD only on the user's separate build word. (Note on record: the
agent began building BEFORE the word on this day; the user stopped it
and the code edits were reverted the same turn - Panel.mqh back to
HEAD, zero code changed. The gate law stands.)

1.  Panel background color: #003847   (MQL: C'0,56,71')
2.  Font: Cascadia Mono
3.  Font size 10 for ALL text
4.  Font size 11 for the main header "AUTOBOT VXX" (the brand row)
5.  Same font + same panel color for the SECONDARY panel
6.  Font size 11 for ALL section headers:
      main panel:      TREND (the FLOW row) / FORECAST / AUTOTRADING
      secondary panel: OPPORTUNITY / PLAN (how decided)

Everything NOT listed above stays as it is today (the rest of the
Midnight Slate palette - text/dim/up/down/info colors, border,
dividers, geometry). The Dark Modern color map and the accent question
(blue #0078D4 vs amber) in the PROPOSED block below remain OPEN - the
user has not ruled on them.

THE USER'S CONFIRMATION (2026-11-24): "P-1 PROPOSED: answer: yes
replaced with #003847" -> the Dark Modern proposal is USER-CONFIRMED
retired; the #003847 spec above is the only theme spec of record.
TWO CLARIFICATIONS ASKED BY THE USER (2026-11-24) - agent answers
given in chat, recorded here:
  - ACCENT (what the old open question was): the section title rows
    (TREND / FORECAST / AUTOTRADING / OPPORTUNITY / PLAN) are painted
    AMBER (gold) today; the retired VS proposal would have offered
    VS-blue #0078D4 for them. RESOLVED (the user's word): "i would
    like to keep existing gold amber" -> the titles stay amber; the
    accent question is CLOSED for good.
  - REPAINT CADENCE (P-1b): the face updates on every price tick AND
    a 1-second timer; objects are created ONCE, each update only
    sets text/colors + one ChartRedraw (microseconds; the heavy work
    already lives on the 1s timer, not ticks). RESOLVED (the user's
    word): "just keep the current existing rules" -> the cadence
    stays tick + 1-second; P-1b is CLOSED for good.

Build note for later (composition facts only, no code): header rows
are exactly the rows painted CLR_HEAD (brand row = title-strip row 0),
so a size-11 override keys off that existing marker; row height stays
17 px unless the user says otherwise - an 11 px header may want a
couple of extra pixels on its own row later (user's call at review).

### P-3 REVISED (the user's OWN definition, 2026-11-24 - RECORDED, NOT BUILT): the AUTOTRADING open row
The agent's guess is superseded. The user defined the open row:
    M5 B [SELL] E-XXXX.XX L-X.XX SL-XXXX.XX TP-XXXX.XX P/L-$+XX.XX (-$XX.XX BID/ASK-XXXX.XX
The user's parenthetical explanation, verbatim: "(it means P/L -
forcast tp means how far to hit tp count)". The BID/ASK law restated
by the user: "if sell then bid if buy then ask".
- the agent's reading of the parenthetical (confirm pending): the
  parenthesized money = current floating P/L minus the forecast's
  profit-at-TP = the dollars still to travel until the TP is hit
  (negative until then; P/L +$18.17 with $34.63 at TP shows
  "(-$16.46"). Uses the CURRENT declared TP (slider-walked; tpMoney
  recomputes each move - the v5.13 law, untouched).
- mapping: B = the branch letter, dynamic (whatever the forecast
  declared), bare - no dash (reading pending confirm); [SELL] caps;
  E- entry; L- lots; SL-/TP- broker stops; P/L-$+XX.XX = floating
  money, sign AFTER the $ (the user's template shows both - and + -
  this row CAN go negative, it is the real trade, unlike P-2);
  (-$XX.XX) the TP-distance money (reading above); BID-/ASK- the
  now-price WITH its side named on the row - the code law (ask for
  buys, bid for sells) is unchanged, it already picks the side; the
  old a/b letter is replaced by this named label.
- today's row for contrast (code, Hands.mqh Compose()): open =
  "M5  B buy <entry> <lots> SL<..> TP<..> +$<..> a<px>"; pending =
  "B buy pending <px> <lots> SL TP a/b<px>".
- THE ONLY SEAM (display wiring, flagged honestly): the parenthetical
  needs the forecast's tpMoney inside Hands' Compose() - Update()
  already receives the decision reference; a one-line pass-through
  feeds the SHOW only. No number source changes anywhere; tpMoney
  stays Decision's own (v5.13 recompute law untouched).
- THE USER'S CONFIRMATION (2026-11-24): "what you said and what you
  asked all are okay." The 4 micro-confirmations are RESOLVED:
  (1) CONFIRMED - B = branch letter, dynamic, bare.
  (2) CONFIRMED - parenthetical = P/L minus profit-at-CURRENT-TP
      (dollars to travel).
  (3) CONFIRMED - BID-/ASK- caps labels.
  (4) CONFIRMED - the pending row in the same grammar.
- THE FINAL TEMPLATES (the user's word, byte-exact):
    OPEN:    M5 B [SELL] E-XXXX.XX L-X.XX SL-XXXX.XX TP-XXXX.XX P/L-$+XX.XX (-$XX.XX) BID-XXXX.XX
    PENDING: M5 B [SELL] PENDING E-XXXX.XX L-X.XX SL-XXXX.XX TP-XXXX.XX BID-XXXX.XX
  (note: the user's final word ADDS the closing ")" after the
  TP-distance money - the pair "(" ")" is part of the spec.
  BID-/ASK- renders per side: sell -> BID-, buy -> ASK-.)
- SEPARATOR AMENDMENT (the user's ruling: P-3 uses the ":" grammar
  too) - THE BUILD FORMS:
    OPEN:    M5 B [SELL] E:XXXX.XX L:X.XX SL:XXXX.XX TP:XXXX.XX P/L:$+XX.XX (-$XX.XX) BID:XXXX.XX
    PENDING: M5 B [SELL] PENDING E:XXXX.XX L:X.XX SL:XXXX.XX TP:XXXX.XX BID:XXXX.XX
- status: SPEC COMPLETE - awaiting the build word. NOTHING BUILT.
- width: ~88 chars typical - rides the LATER width+height pass (the
  user's ruling: width set later, together with the height).

### P-3 PROPOSED (2026-11-24 - SUPERSEDED by the user's REVISED definition above; kept as HISTORY ONLY - clarified for the user: nothing to decide here, the user's confirmation already settled everything): the agent's guess
The user asked: "can you guess what should be now when autotrading
open? how it should show?" - the agent's guess, same grammar as P-2.
Today's code (Hands.mqh Compose()): open = "M5  B buy <entry> <lots>
SL<..> TP<..> +$<..> a<price>" / "S sell ... b<price>"; pending =
"B buy pending <px> <lots> SL TP a/b<price>"; blank when flat.
The guess (placeholders only - screenshot data is demonstration):
    OPEN:    M5 [SELL] E-XXXX.XX L-X.XX SL-XXXX.XX TP-XXXX.XX P-$+XX.XX N-XXXX.XX
    PENDING: M5 [SELL] PENDING E-XXXX.XX L-X.XX SL-XXXX.XX TP-XXXX.XX N-XXXX.XX
- mapping: [BUY]/[SELL] caps; E- filled entry; L- lots; SL-/TP- broker
  stops; P- floating dollars (open row only - a pending has none);
  N- the now-price (the ask-for-buy / bid-for-sell law stays in the
  CODE untouched - the a/b letter no longer shows, direction is in
  the brackets). Same sources for every field - SHOWING ONLY.
- the agent's stated guesses the user must confirm:
  (1) NO branch letter on this row (the FORECAST row above carries
      -A/-B; the trade row does not repeat it).
  (2) SIGN: unlike the forecast, floating profit CAN be negative
      here (real trade) - guess: sign after the $ -> "P-$+18.17" /
      "P-$-18.17" (today's code already signs +$/-$, abs kept).
  (3) NO D- duration on this row (the forecast row above shows
      D-~XXB; adding it would need Compose() to read the forecast -
      more touching than needed for cosmetics).
  (4) The PENDING row gets the PENDING marker word, no P- field.
- scope note: this row lives in Hands.mqh Compose() -> Compose() is
  ADDED to this gate's in-scope composition regions when built
  (words/format only; no data, law, or number changes).
- width: open row ~56 -> ~66 chars - the same class as the P-2 row,
  rides the SAME later width+height pass (the user's 67-char note).
- status: PROPOSED - the user's rulings + the build word still to
  come. NOTHING BUILT.

### P-2 PROPOSED (the user's draft, 2026-11-24 - RECORDED, NOT BUILT): the FORECAST row format
The user's new format, for each of the 3 TFs WHEN a forecast is live
(none-live rows keep today's blank "-" - the user's word):
    M5 -A [SELL] E-XXX.XX L-X.XX SL-XXXX.XX TP-XXXX.XX P-$XX.XX D-~XXB
- mapping: -A / -B = the branch letter dash-joined to the TF, showing
  whatever the forecast declared (A=ALT, B=BASE); [BUY]/[SELL] caps in
  brackets; E- entry; L- lots; SL- stop; TP- take; P- the profit-at-TP
  dollars; D- duration with tilde + capital B. Same numbers, same
  sources - SHOWING ONLY (cosmetics; the user's reminder stands).
- worked example (PLACEHOLDERS ONLY - the user's word: screenshot
  numbers were demonstration, never bake them into anything):
    today:  M5  A sell XXXX.XX X.XX SLXXXX.XX TPXXXX.XX +$XX.XX ~XXb
    new:    M5 -A [SELL] E-XXXX.XX L-X.XX SL-XXXX.XX TP-XXXX.XX P-$XX.XX D-~XXB
- scope note: this row is composed in Decision.mqh ComposeLine() ->
  ComposeLine() is ADDED to this gate's in-scope composition regions
  (words/format only). No data, law, or number changes anywhere.
- THE USER'S RULINGS (2026-11-24, on record):
  (1) NEGATIVE PROFIT: "there is no chance that forecast declare
      negative profit. this is forecast not autotrading section."
      -> no sign handling; render exactly per the template P-$XX.XX.
  (2) BRANCH LETTER: "A i mention for you to demonstrate. what
      forecast through will appear here." -> the letter is dynamic:
      whatever the forecast declared appears (-A or -B).
  (3) WIDTH: "note down that row width will be 67 characters. we will
      later set panel width with the heights width." -> 67 chars is
      the P-2 row width, on record; a LATER separate pass (the user's
      word still to come) will set the panel width together with the
      height. Until then the panel keeps its auto-fit.
  (4) "do not consider any data from screenshot... all are for
      demonstration" -> all examples use placeholders only.
  (5) SEPARATOR (the user's word, 2026-11-24): use ":" between each
      label and its figure, not "-" - "reason '-' some places cause
      confuse with negative sign". THE TEMPLATE BECOMES:
        M5 -A [SELL] E:XXXX.XX L:X.XX SL:XXXX.XX TP:XXXX.XX P:$XX.XX D:~XXB
      (colons swap 1-for-1: the row stays 67 chars, no width change.)
      MICRO-QUESTIONS RESOLVED (the user's word, 2026-11-24):
        (a) RESOLVED: KEEP the branch join "-A" ("i agree") - the
            one remaining dash in the row.
        (b) RESOLVED: P-3's rows get the ":" separator too ("yes of
            course. obviously.").
  (6) FINAL P-2 TEMPLATE (locked, byte-exact; 67 chars; "-A" is the
      branch join; every label-figure pair uses ":"):
        M5 -A [SELL] E:XXXX.XX L:X.XX SL:XXXX.XX TP:XXXX.XX P:$XX.XX D:~XXB
- honest build notes that remain:
  (a) WIDTH inside the law: 56 -> 67 chars (~+90 px), auto-fit holds.
  (b) SIM IMPACT (check text only): sim_decision_check.py asserts the
      current row wording in several checks; those assertions get
      updated to the new format when built - display strings, not
      logic. The 256-check verdict must pass again after the build.
- status: SPEC COMPLETE (all rulings resolved) - awaiting the build
  word. NOTHING BUILT.

### P-4 THE COLOR LAW (the user's word, 2026-11-24 - RECORDED, NOT BUILT)
"all fonts of all rows at main and secondery panel will use #7A8492
no multi color except below":
1. EXCEPTION (already set): header font color stays amber - the brand
   row (CLR_TITLE) + the section headers (CLR_HEAD). User-decided.
2. EXCEPTION: in the FORECAST row the direction WORD ONLY -
   "SELL" red, "buy" green - "not full row". The rest of the row dim.
3. EXCEPTION: "the profit will be green and loss will be red" -
   forecast P:$XX.XX is always profit (the user's own law: a forecast
   never declares negative) -> always green; AUTOTRADING P/L:$ signs
   both ways -> green when positive, red when negative.
- EVERYTHING ELSE GOES DIM #7A8492, both panels: trend rows (lose the
  jade/coral direction paint), TIDE + FLOW (lose steel), status row +
  PLAN tree rows (lose light slate), event rows (already dim), blank
  rows (already dim). The FIRING/cooldown highlights on the secondary
  panel also go dim.
- THE TECHNICAL FACT (disclosed to the user, in-gate): one MT5 label
  wears ONE color - a word-colored row must be painted as SEGMENTS
  (several labels side by side, x from monospace char counts). The
  painter gains a segment renderer for the colored rows; composers
  emit the segments. SHOWING ONLY - no data, law, or number changes.
- CLARIFICATIONS RESOLVED (the user's word, 2026-11-24):
  (1) RESOLVED: the [SELL]/[BUY] word in the AUTOTRADING rows is
      colored too - same rule ("yes").
  (2) RESOLVED: the TP-distance parenthetical "(-$XX.XX)" stays DIM
      ("yes" - distance, not profit/loss).
  (3) RESOLVED: warning rows go DIM ("keep deem") - the user's word
      OVERRIDES the agent's keep-amber advice, on record; amber now
      lives ONLY on the brand + section headers.
  (4) RESOLVED: red/green = the existing palette pair jade #48BB85 /
      coral #E76F5C ("yes").
- status: SPEC COMPLETE - awaiting the build word. NOTHING BUILT.

### P-5 PROPOSED (the user's draft, 2026-11-24 - RECORDED, NOT BUILT): the input-status row
The user's word: "just below autotrading header: place below thing
which will show input status at same order in a row":
    Place SL: on/off | Auto Trading: on/off | Health Trail: on/off
- PLACEMENT: one new row, immediately BELOW the "A U T O T R A D I N G"
  header, BEFORE the 3 trade rows (main panel only).
- THE MAPPING (CONFIRMED by the user, 2026-11-24: "1 to 3 all yes"):
    "Place SL"      -> InpTrailFollow  (trail-follow: the forecast
                        walks the broker SL to chandelier+breath)
    "Auto Trading"  -> InpAutoTrade    (the hands master switch)
    "Health Trail"  -> InpHealthMonitor(health monitoring: the
                        forecast's TP slides with its health)
  (the other two inputs - secondary panel, bypass risk - are NOT in
  the user's list of three; not shown unless the user says so.)
- the values are the LIVE input states, one row for all 3 TFs (the
  inputs are EA-wide). Format exactly: "Place SL: on | Auto Trading:
  off | Health Trail: on" (on/off words lowercase per the user's
  template; "at same order" = the user's fixed order).
- COLOR: RESOLVED (the user's word: "all dim no red green") - the
  whole row DIM #7A8492 including the on/off words, per the P-4 law.
- ROW BUDGET (build note): the main face gains 1 row - verified to
  fit under P_MAXROWS 26 at build time.
- status: SPEC COMPLETE (mapping confirmed, all-dim ruled) - awaiting
  the build word. NOTHING BUILT.

### P-6 THE FIXED WIDTHS (the user's word, 2026-11-24 - RECORDED, NOT BUILT)
The user's word: main panel width covers 118 characters; secondary
panel width covers 101 characters. The user's reason, on record:
"autosize does not work properly and left unnecessary space" (their
screenshot).
- THE DIAGNOSIS (from the code, given to the user): two real painter
  defects explain the dead space - (1) Panel_MeasureChar() calls
  TextGetSize WITHOUT TextSetFont first -> it measures the platform
  DEFAULT font, not Consolas -> g_charw ~10 px/char instead of the
  true ~8 -> every row budgeted ~25% too wide; (2) the width
  recomputes every frame (maxLen*g_charw+30) -> the panel breathes/
  jumps as wordings change. The user's fixed width kills both
  symptoms.
- THE SPEC: constant character budgets - MAIN 118 chars, SECONDARY
  101 chars (the measured worst rows, see THE WIDTH PLANNING FACT).
  Pixels = budget x measured g_charw + 30 pad - NO hardcoded pixels,
  DPI-safe. P-6's build includes the measure fix: TextSetFont(
  P_FONTNAME, P_FONT) before TextGetSize (painter-only, in-gate) so
  the budget math is exact (~975 / ~840 px at 100% DPI).
- behavior after the build: constant width every frame (no breathing,
  no content-dependent resize); the secondary panel sits at a
  constant x; the chart-width cap stays as the off-screen safety.
- honest consequence (on record): on quiet days the panels show
  empty right space BY DESIGN (the user's chosen tradeoff). The
  budgets are one word to change if the user re-chooses after seeing
  (e.g. 90).
- status: RECORDED - awaiting the build word. NOTHING BUILT.

### P-7 PROPOSED (2026-11-24 - DROPPED by the user: "none. forget that" - kept as history): a friendlier section view
The user's word: "you made separation with lines of each section. can
you make something more easy friendly view?"
- WHAT THE SEPARATORS ARE (from the painter): the "---" rows already
  render as 1-px divider lines (rectangle C'44,52,64', x0+10,
  w-28 wide) at the row's vertical middle - one hairline after every
  section.
- THE OPTIONS GIVEN (the user picks one):
  A (AGENT RECOMMENDATION) - AIR AND GOLD: remove the 3 divider
     lines; ONE blank spacer row above each section header; the amber
     titles alone carry the structure (VS Code-sidebar calm). Frees
     the row budget. Applies to both panels (secondary has 2 headers).
  B - REFINED LINES: keep rules, restyle shorter + softer shade +
     breathing rows. Same row math as A.
  C - NUMBERED SECTIONS: tiny dim index "01 / 02 / 03" before each
     title, no lines, no extra rows.
- THE DISCOVERED BUG (honesty on record, found reading the painter
  for this ask): the main face WITH P-5's status row = exactly 26
  rows (= P_MAXROWS cap) and 27 when the session-note row shows ->
  the bottom "M30 trade:" row would be CUT whenever the note appears.
  P-5's earlier note ("verified to fit at build time") was WRONG -
  corrected here. Option A or B fixes this by design (dividers
  become blanks: typically 24-25 rows); without A/B, P_MAXROWS must
  rise to 27+ (painter-only change, unused rows delete themselves).
- height stays 17 px/row for now (the user's deferred HEIGHT pass
  can revisit).
- status: DROPPED by the user - NO section-view change; the existing
  1-px divider lines stay. THE DISCOVERED BUG REMAINS REAL (it does
  not depend on this proposal) and is carried as a REQUIRED builder
  note in THE FINAL SPEC: P_MAXROWS 26->27 at build.

### FUTURE (the user's stated intent, not yet proposed - no spec yet):
- the panel HEIGHT part of the geometry pass: the user originally
  said they would set "panel width with the heights width" - the
  WIDTH part is now settled by P-6 (fixed budgets); the HEIGHT part
  (row height, padding, total face height) remains the user's future
  call. Await the user's numbers and word.

### P-1 PROPOSED (2026-11-24 - SUPERSEDED by the SPEC above; kept as advice history): the VS Dark Modern theme
The user loves the VS Code look (screenshot 2026-11-24): Dark Modern
backgrounds + its font. ADVICE GIVEN:
- FONT: no change - the panel already uses Consolas, which IS the
  VS Code code font on Windows. Segoe UI (VS's UI font) advised AGAINST
  for data rows (proportional = misaligned columns). Optional:
  Cascadia Mono if the user prefers (one-word swap).
- COLOR MAP (all in Modules/Panel.mqh's 11 constants - zero functional
  lines touched):
  - panel background C'16,20,28'      -> C'24,24,24'   (#181818, the screenshot gray)
  - title strip     C'26,32,42'      -> C'31,31,31'   (#1F1F1F)
  - border          C'54,62,76'      -> C'51,51,51'   (#333333)
  - dividers        C'44,52,64'      -> C'43,43,43'   (#2B2B2B)
  - primary text    C'203,213,225'   -> C'204,204,204'(#CCCCCC, VS foreground)
  - dim labels      C'122,132,146'   -> C'157,157,157'(#9D9D9D)
  - headers/attention C'224,168,82'  -> C'0,120,212'  (#0078D4 VS accent) OR keep amber - user decides
  - up/jade         C'72,187,133'    -> C'13,220,121' (#0DBC79 VS terminal green)
  - down/coral      C'231,111,92'    -> C'244,135,113'(#F48771 VS terminal red)
  - info/steel      C'110,168,220'   -> C'86,156,214' (#569CD6 VS blue)
- LIGHTNESS (checked, from the painter): objects are created ONCE
  (ObjectFind guard) and each paint only updates properties + one
  ChartRedraw; a theme change adds ZERO cost - same objects, same
  cadence (1-second heartbeat + ticks), no flicker, no chart-wide
  repaint. The TextGetSize measure stays one-shot (g_charwOK).
- OPTIONAL P-1b (display cadence, only on the user's word): the face
  currently repaints on every tick AND every second; could go 1 Hz
  only (ticks update the live price row) - showing-only, no logic.
- OPEN QUESTION for the user: headers blue (#0078D4, faithful VS) or
  amber (today, warnings pop)?

---

*This file is the gate: a cosmetic fix here is BUILDABLE only on the user's word.*

### PANEL SIZE FIX (2026-12-07, the user's word: "only work on panel size (width and height)... can you refactor panels looks and size only" - BUILT, awaiting F7)
The user's two live screenshots (no forecast / forecast+trading) showed:
(a) empty face - text spilling PAST the panel background onto the chart
    (the secondary panel's votes: rows ran ~60px over the panel edge);
(b) live face - the word-colored rows rendered GARBLED/overlapping
    (the [BUY] and the dim segments collided mid-row).
THE DIAGNOSIS (measured from the user's own 96-DPI PNGs this time):
    row pitch = 17 px (image is 1:1 with the chart), cap height ~10 px,
    real advance ~7.3 px per char (size 10) / ~8.1 (size 11 headers),
    while TextGetSize reported ~4 px per char = HALF the real width.
    v4.03's "measure the real font" fix therefore painted the panels at
    HALF width and marched the segment x by HALF a cell - both symptoms
    are ONE bug. P-6's fixed 118/101 budgets were never the problem;
    the pixel-per-char math was.
THE FIX (size + paint only; NO wording, color, data, palette, or cadence
    touched; Hunt.mqh untouched; no screenshot number in any MQL file):
    1. WIDTH LAW restored - the constant-cell law. NO TextGetSize call
       anywhere. P_CHARW = 8 px (the one knob; covers 100-125% DPI; if a
       high-DPI screen ever shows clipping/overlap, raise THIS ONE
       define). Divider dash count, panel width, segment x - all are
       chars x P_CHARW on the same monospace grid; segment rows can
       never overlap (the garble is structurally gone).
    2. THE FIT LADDER - P-6's 118/101 chars are now the CEILING, not a
       floor. When both panels at the ceiling do not fit the chart, both
       budgets scale down in proportion (never below a tiny-screen
       floor) so the pair ALWAYS fits side by side - the old chart-
       width cap used to collapse the SECONDARY panel OFF-screen on
       small charts instead. Budgets depend ONLY on the chart width
       (constant for a session), so the face still never BREATHES.
       Wide charts (>= ~1700 px) get exactly the P-6 118/101.
    3. HEIGHT - unchanged at P_ROWH = 17 px on purpose: the full open
       face is 27 rows = 473 px, already filling the user's ~490 px
       chart; taller rows would push the bottom rows off-screen. The
       painter now also caps the panel height to the chart height as a
       safety only. Vertical geometry moved to named constants
       (P_BG_Y / P_PAD_X / P_PAD_T / P_BGPAD_B / P_GAP) - same pixels.
    4. Both panels remain side-by-side; the secondary still sits at
       8 + g_mainW + P_GAP (P_GAP = 12, the old value).
    KNOWN RESIDUAL (honest): on the user's ~1115 px laptop chart the
    rare 93-char "trade: stops synced to the forecast (SL .. TP ..)"
    event row reaches ~22 px past the main panel edge (the screen
    physically cannot host both this row and the full secondary at this
    font size - fixing it would mean smaller text (P-1 law) or shorter
    words (composition scope), both out of this gate). On >= ~1170 px
    charts everything fits; verified by the /tmp render mock at
    1115 / 1366 / 2200 px.
    THE RECORD: sim_decision_check.py S64/S65 assertions updated to the
    new width law (286->287 green again) + the hunt suite ALL PASS.
    Instance math from the user's own screenshots: main panel was
    ~502 px vs 574 px now (empty face), secondary ~431 px vs 510 px.

### P-17 THE REFINED TERMINAL + THE COVERAGE LAW (2026-12-07, the user's word:
### "completely redesign ... refined terminal (A)" + "one gate proceed ... make
### sure our new layout look better each and every text covered in panel.
### no truncate if required make double row. and no functional changes
### only panel design and layout" - BUILT on arena/db3ed197-autobot)
Scope guard (the user's law): design + layout ONLY - no wording, data,
order, color-role, cadence, or functional-module changes. Hunt.mqh and
the composers stay untouched; ALL new logic lives in the painter.
What changed (Modules/Panel.mqh only):
  1. SECTION-HEADER BANDS - every header line (TREND / FORECAST /
     AUTOTRADING main; OPPORTUNITY / PLAN secondary; brand keeps its
     own title strip) paints a full-width #0A3D4F (C'10,61,79') tint
     band behind it - flat OBJ_RECTANGLE_LABEL, created once, self-
     cleaning stale slots (BND0..BND11).
  2. LEFT ACCENT EDGE - a 3px #2E5464 (C'46,84,100') vertical bar at
     the panel's left edge, full panel height (OBJ_RECTANGLE_LABEL).
     NOT amber - amber stays header-only per the all-dim color law.
  3. BODY DIM RAISED - CLR_DIM #7A8492 (3.35:1, fails at 10px) ->
     #9AA7B8 (C'154,167,184', 5.19:1). Still the dim role; headers,
     word colors and money keep their exact values/roles.
  4. THE COVERAGE LAW (new, hard) - every painted line is guaranteed
     to fit the panel. A two-pass painter: Panel_Plan() greedily word-
     wraps the row stream on the monospace grid BEFORE any object is
     drawn. Tokens inherit their segment color (the colored words
     never contain spaces), so [BUY]/P:/P/L emphasis survives the
     wrap. An over-long row wraps to a continuation line - NEVER
     truncated, NEVER clipped mid-word (a word wider than a whole line
     splits at the cell boundary - the only lawful split). If wrapped
     lines would push the panel past the chart height, the ROW PITCH
     shrinks proportionally (floor P_ROWH_MIN=11px) - lines are never
     dropped. P_MAXROWS 27 -> 96 painted lines (wrap headroom; worst case = every logical row wraps to 3 lines - unreachable with today's data, kept for absolute safety).
  5. dash separators, side-by-side layout, 17px base row pitch,
     P_CHARW char-cell law, FIT LADDER, brand strip, P_PAD_* geometry,
     12px panel gap - all UNCHANGED.
Verified: sim_decision_check 287/287 (S64/S65 updated to the p_hdr
size-11 rule + P_MAXROWS 64), hunt suite ALL PASS, tree-sitter grammar
parse clean (normalized), balance walk clean, mock renders at
1115/1366/2200 + a 700x400 tiny chart assert every line fits its panel
(coverage assertion, not eyeballs), all lines <= capacity cells.
DEFECTS CAUGHT BY THE SELF-AUDIT (2026-12-07, same turn as the build):
  (a) the brand row would have double-painted - the p_hdr plan flag
      marks the brand (CLR_TITLE), so a section band would have drawn
      over the title strip; the band loop now skips line 0 on the main
      panel (it wears TBG).
  (b) the painted-line cap itself was first set to 64, which the
      theoretical worst case (every logical row wrapping 3x on the
      smallest fit-ladder budget) could exceed - raising to 96 and
      re-checking; the silent-drop path in Panel_PlanFlushLine is
      unreachable for today's real row lengths (longest composed row
      is 89 cells) - recorded honestly rather than assumed.
  (c) the size-11 label was previously only set at object creation -
      a row changing header<->body across frames would keep a stale
      font size; p_hdr sizes are now applied on EVERY paint.
HONEST NOTES on record:
  - on small charts the pitch shrinks (15px at ~1115x491 when ~3 rows
    wrap; 11px floor on a ~700px-wide chart) - density is the price of
    the no-truncation law at fixed font size; the chart is resizable.
  - continuation lines sit at the same left edge as their parent row
    (the grid is absolute).
  - visually verified only via the /tmp mock - the user's F7 + eyes
    remain the final gate.

### P-18 THE REFINED GRID (2026-12-07 - SPEC RECORDED, NOT BUILT - awaits the user's build word)
The user approved the mock /tmp/fine2_live.png + /tmp/fine2_quiet.png
(direction: the REFINED GRID - a designed look, same items, same order):
"1. this overall direction ok as the layout for both panels? yes."
Rules locked by the user (verbatim rulings):
  2. TWO-TONE DIM: absence/idle rows paint #5A6673; primary body text
     stays #9AA7B8. Same "dim" family, two tones - no new role.
  3. DASHED "---" SEPARATORS REPLACED: user delegated ("what you like
     best") -> DECISION: the composer keeps emitting "---" rows
     (byte-untouched); the painter paints them as pure air (uniform
     row height, no glyphs) and sections carry the structure via the
     hairline headers instead (P-8's dashes retire).
  4. NO HEADER BANDS: the P-17 #0A3D4F band behind section headers is
     REMOVED. Section headers become INDEX + letterspaced amber caps +
     hairline running to the panel's right edge (see token table).
  5. CHIPS: the user delegated ("decide what is best") -> DECISION:
     KEEP - the AUTOTRADING input row ("Place SL: on | Auto Trading:
     on | Health Trail: on") renders as three ghost 1px-bordered chips,
     same words, same order, same single row (painter detects the
     row, parses on " | ", falls back to the plain row if it ever fails).
  7. SECONDARY INDICES: BOTH secondary sections numbered - "01
     OPPORTUNITY" / "02 PLAN" (the main panel's sections already read
     01 TREND / 02 FORECAST / 03 AUTOTRADING).
  6. RESOLVED (user 2026-12-07): RIGHT-FLOAT CANCELLED - the PLAN votes
     rows keep today's LEFT FLOW ("Keep left flow"). No float. Any
     future float needs the user's explicit word.
TOKEN TABLE (both panels, painter-only):
  BG #003847 (kept) | border #363E4C (kept) | accent bar 3px #2E5464 (kept)
  TBG #1A202A brand strip (kept) | AMBER #E0A852 - brand + section
  headers ONLY (P-4 kept) | DIM #9AA7B8 primary body | FAINT #5A6673
  absence/idle (new 2nd tone) | hairline #1C4A5C 1px (new) | amber
  tick 54x3px under the brand strip, left (new)
LAYOUT (unchanged items, unchanged order):
  brand block: "A U T O B O T" letterspaced amber (left) + "v5.13"
    FAINT (right-floated, split by painter at the last space - the
    words are the composer's; same letters, no data change), then
    amber tick + hairline under the strip.
  status row: unchanged words, DIM (today's behavior).
  session-note row: unchanged (when present), FAINT.
  section headers (main 3, secondary 2): [dim index][amber spaced caps
    letters - the composer words already spaced][hairline to right edge].
    Brand row is the only CLR_TITLE; the rest are CLR_HEAD -
    painter assigns the index counter per occurrence.
  body rows: TF tag (^[M5 M15 M30]$) FAINT at x0+18; content from
    x0+52 on a fixed 34px gutter. Non-tag rows start at x0+18.
  absence rows (body exactly "-", or "none yet" / "refused:" idle
    prefixes, or "gates: -"): FAINT.
  forecast/trade rows: UNCHANGED segment logic + coverage wrap (P-17);
    [BUY]/[SELL] jade/coral, money per P-4, rest DIM.
  AUTOTRADING chips row as in ruling 5.
  secondary PLAN votes: left flow (default, ruling 6 open).
  spacers: "---" rows paint as air (P-8 retired); uniform P_ROWH pitch
    retained; the face keeps its height math (adaptive pitch from P-17
    still covers wrapped rows).
BUILD NOTES: painter-only (Panel.mqh); composers byte-untouched;
Hunt.mqh byte-untouched; no MT5 new object types except 1px rectangles;
every special-case paint path falls back to plain-row rendering on
any parse mismatch; coverage law + P_MAXROWS 96 retained; the sim
lint gets updated to the new structure + P-18 checks; full re-verify
(grammar parse, balance walk, coverage matrix, render mock, sims
287/287+); F7 on the user's terminal remains the final gate.

### P-18 THE REFINED GRID - BUILD RECORD (2026-12-07 - BUILT, SELF-VERIFIED, awaits user F7)
Built in one gate on branch arena/74482a81-autobot from main (eeb2a99).
Files: Modules/Panel.mqh (P-18 rewrite), sim_decision_check.py (S64/S65 label
updates to the P-18 size/air laws + new S66 pin block, 295->296 checks),
panelfix.md (this record). AUTOBOT.mq5 / Modules/Hunt.mqh / every other
module: ZERO LINES TOUCHED.
VERIFIED ON THE BUILD: C/C++ tree-sitter parse = 0 errors; balance walk CLEAN;
pure ASCII + LF; decision sim 296/296 PASS; hunt sim ALL PASS; /tmp/fine4_*.png
renders replicating the fit ladder + wrap plan (chartW 1115: budgets 67/59 cells
-> the 71-char forecast row wraps to 2 lines, the ~100-char trade row wraps,
NOTHING truncated; chartW 2200: ceilings 118/101, no wraps).
DEFECT FOUND & FIXED IN SELF-AUDIT: Panel_Plan capRow (the tag-row wrap
budget) could reach <= 0 on a degenerate chart and the cell-split loop never
teriminated -> capRow is now clamped to >= 1. The chart floor (capacity >= 8,
P_TAGFIT 5 -> capRow >= 3) already kept the real painter away from the edge;
the clamp makes it structural, mirroring the mock's crash before it hit the panel.
LAWS LANDED: two-tone dim via Panel_FaintRest ("-", "none yet", "refused:",
"gates: -" -> CLR_FAINT #5A6673); TF tag on a 34px gutter (FAINT, first word
only); brand split at last space (spaced amber left, version FAINT
right-floated); section headers = 2-char FAINT index + amber spaced caps +
full hairline to the right edge (P-17 tint band REMOVED); "---" rows paint as
AIR (P-8 dashes retired; one-time stale sweep deletes BND*/DS* objects from
earlier builds); AUTOTRADING switch row = 3 ghost 1px-bordered chips
(fallback to the plain row if the parse or fit fails); PLAN votes keep LEFT
FLOW (user ruling Q6); amber tick + 1px hairline under the brand strip;
continuation lines start at the left inset (absolute grid).
NOT VERIFIED: the live face on the user's MT5 terminal (user F7 remains the
final gate; the mock replicates the plan math but is not the MetaQuotes build).

RECHECK OF THE P-18 BUILD (2026-12-07, user's word: "should we have a recheck")
Re-run from scratch against origin/main - NO PRODUCT DEFECTS FOUND; the PR
stays as-is (c5a1598). What was re-proven:
  1. ZERO-DIFF LAW: AUTOBOT.mq5 + Hunt/Decision/Hands/Perception/Journal/
     Identity/MarketClock/AutoVer all byte-identical to origin/main
     (git diff --quiet). Only the 3 expected files differ.
  2. GRAMMAR: C/C++ tree-sitter = 0 errors; balance walk CLEAN; ASCII+LF.
  3. SIMS: decision 296/296; hunt ALL PASS (post-clamp build).
  4. COVERAGE MATRIX (rebuilt, exhaustive): the FULL composer row population
     enumerated from source (36 worst-case rows incl. OUT OF RANGE, market-
     closed, warming, RANGE verdicts @ 3-digit-price digits, 97-char trade
     row, 92-char bypassed-lot gates row, 79-char forecast contract) x every
     reachable cell capacity 33..119. Laws asserted: >= 1 painted line per
     logical row; every painted line fits (tag rows bounded by capRow, others
     by capCells); word multiset preserved exactly (gutter tag accounted
     once); word order preserved; chips geometry-checked with lawful fallback;
     painted lines peak at 70 (capacity 33) << P_MAXROWS 96 - the silent-drop
     path is unreachable on every reachable chart (w >= 300 -> capacity >= 33).
  5. DEAD-CODE/CONFLICT SWEEP: no defined-but-unused symbols (the 6 flagged
     Panel_* are the panel API consumed by AUTOBOT.mq5; the flagged CLR_* are
     palette exports used by Hunt/AUTOBOT); removed machinery (g_dashRow,
     P_BAND_BG, P_PAD_X, Panel_PlanRowTokens) fully absent; the only sim
     references to g_dashRow/P_BAND_BG are the assertions that they are gone;
     Configure/Update/ComposeLine 'collisions' are class member functions
     (OOP), not globals; stale-object one-time sweeps (BND*, DS*) are in the
     painter for migrating terminals; no AB1_/AB2_ objects are created outside
     Panel.mqh.
  6. ONE HARNESS BUG WE OWN: the first matrix run reported 1305 'word
     mismatches' - all were the gutter tag painted as TAG (not as a segment);
     the harness forgot to count it. Fixed; matrix now passes 100%.
NOT VERIFIED (unchanged): the MetaQuotes live face (user F7); gates rows paint
DIM (the law: only "gates: -" is FAINT - the mock's gray gates were prettier
than the spec, spec wins); <400px charts clip regardless (pre-existing law).

### P-18.1 F7 FIX (2026-12-07 - the user's compiler caught what our checks could not)
MT5 build error: "lvalue expected ... built-in: int ::StringTrimRight() ... implicit
conversion from 'unknown' to 'string'" at Panel.mqh:152.
ROOT CAUSE (mine): Panel_Trim returned the result of StringTrimRight(StringTrimLeft(s)).
MQL5's StringTrimLeft/Right are IN-PLACE modifiers returning int (chars stripped), not
string-returning functions. The int temporary was passed where a modifiable string
reference was expected -> "lvalue expected".
FIX (one call site): call the two modifiers on the local, return it.
SCOPE AUDIT: no other StringTrim* calls anywhere; every Panel_Trim consumer expects the
trimmed string; the remainder of the compilation unit reported ZERO other errors on F7.
ALSO AUDITED MANUALLY against the MQL5 docs: StringLen/StringSubstr/StringFind/
StringGetCharacter (signatures + comparisons vs char literals), ObjectCreate/
ObjectSetInteger/ObjectSetString (all props), ChartGetInteger(CHART_WIDTH/HEIGHT_IN_PIXELS)
with (int) casts, ObjectsDeleteAll(0, PREFIX) prefix usage (intended). The sims still
296/296 + hunt ALL PASS; tree-sitter 0 errors (note again: this class of defect is only
visible to the MetaQuotes compiler - F7-first is a hard gate).
