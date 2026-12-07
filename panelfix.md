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

### P-9 THE FIELD REPORT (the user's screenshot, 2026-11-24 - the user's order: "find out what need to fix" - FIXED AND RECORDED)
The user compiled the merged chapter and sent the chart screenshot.
The merged code PROVABLY contains the dim sweep (AUTOBOT.mq5 :137) and
the fixed widths (Panel.mqh :107) - but reading the painter with the
screenshot in mind found 4 REAL defects + 1 field tool, ALL FIXED:
1. THE SEGMENT-STORE LEAK (real, latent): Panel_ResetSegs() ran ONLY in
   UpdateFace; the secondary's paint (Panel_Draw) reads the SAME store -
   whenever a forecast/trade row was live, the MAIN's registered segment
   texts would have painted OVER the secondary's FIRED/PLAN rows (ghost
   contract text). FIX: Panel_ResetSegs() at UpdateSecondary's start.
2. THE P-4 ENFORCEMENT LIVED IN THE CALLER (fragile): the dim sweep sat
   in UpdateSecondary; ANY future caller path could skip it (the class
   of "how is it still colored" confusion). MOVED INTO THE PAINTER:
   Panel_Paint2 itself dims every non-header row. One enforcement point,
   un-skippable. (Hunt.mqh stays byte-untouched.)
3. THE CHART-WIDTH CAP COULD STARVE THE BACKGROUND (real, latent): the
   old WIDTH-LAW cap (w = min(w, chartW - x0 - 8)) could cut the
   background BELOW its own rows on a chart too narrow for the budgets
   -> text floating over the candles (the spill class). FIX: the
   background is never narrower than its own rows (w = max(budget,
   content) - the budget IS the worst-row width, so it never breathes
   back down) and the cap is RETIRED; the chart window edge clips now.
4. THE FONT MEASURE TRUSTED A SILENT FAILURE (real, latent): TextSetFont
   returns bool - on a Windows WITHOUT "Cascadia Mono" it fails silently,
   TextGetSize then measures the wrong font, and every budget lands in
   the wrong pixels (rows hug or spill the background). FIX: the font is
   RESOLVED ONCE (g_font): if the set fails, fall back to Consolas
   (present on every Windows); the painter uses g_font everywhere, so
   the labels render exactly what was measured.
5. THE FIELD TOOL (the version bump): the panel header read "v5.13"
   both before and after the chapter - a screenshot could not tell us
   WHICH binary ran (this diagnosis cost real time). AB_VER + #property
   bumped to 5.14: the header now identifies the build on sight.
DIAGNOSIS NOTE (honest): the merged code already dimmed the FIRED rows
   and fixed the widths - the colored FIRED rows in the screenshot
   cannot come from it. With 5.14 on the header the user will KNOW
   which build the panel is; recompile recipe: copy ALL touched files
   (AUTOBOT.mq5, Modules/*.mqh) into MQL5/Experts, recompile, confirm
   the header reads v5.14. If the FIRED rows still show color on a
   v5.14 header - send the screenshot and the hunt continues.
POST-FIX VERDICT: 291/291 decision checks + hunt ALL PASS (new checks:
   the painter enforcement mirror, the leak reset, the no-spill guard,
   the cap retirement, the font fallback, the 5.14 version); balance +
   ASCII clean.

### P-10 THE SECONDARY SPILL (the user's v5.14 screenshot, 2026-11-24 - the user's order: "measure the longest width row and set the secondary panel width and height if necessary" - BUILT)
The v5.14 header proved the right binary; the picture proved the color
law works (all dim but headers) AND exposed the last defect: the
secondary's text ran past its background.
- THE MEASUREMENT (from the code + the picture): the secondary bg was
  ~434 px = 101 chars x ~4 px/char - that is what TextGetSize REPORTED.
  The rendered rows (~60-char votes rows) visibly drew at ~7.5-8.8
  px/char. THE METRICS API REPORTED ROUGHLY HALF THE TRUE RENDER WIDTH
  on the field machine - the DPI-scaled-chart mismatch (MT5 renders
  chart objects at physical pixels; the API answers unscaled). Every
  budget landed at half its pixels; the main only looked fine because
  its everyday rows are short, and the dash rows actually overflowed
  UNDER the secondary's background. The longest secondary row TODAY is
  the ~62-char votes row (indent incl.); the spec-worst is the
  101-char gates wording - the 101 BUDGET was never wrong; the MEASURE
  was.
- THE FIX (root cause): Panel_MeasureChar now measures the RENDERER
  itself - the probe becomes a real off-screen OBJ_LABEL in the panel
  font and the advance is read from its OBJPROP_XSIZE (the same
  pipeline that paints the rows -> the measure and the render can
  never disagree, on any machine, any DPI, any font substitution).
  Fallback chain: label measure -> TextGetSize scaled by
  TERMINAL_SCREEN_DPI -> the safe constant.
- THE FIT RULE (honest consequence, disclosed to the user): with the
  TRUE advance the faithful budgets need roughly a 1700-2050 px wide
  chart side by side. On a narrower chart the secondary would sit past
  the window edge and VANISH - so the placement now has a fit rule:
  side by side when the chart is wide enough, otherwise the secondary
  paints BELOW the main (left-aligned). The budgets are honored either
  way; only the position adapts. (Panel_Draw gained a y0 origin;
  g_mainH feeds the decision.)
- THE HEIGHT (the user asked "if necessary"): NO change needed - the
  height is content-driven by construction (h = rows x 17 px + 14,
  max 27 x 17 + 14 = 473 px) and always covers its own rows; verified
  from the painter, not assumed.
- THE FIELD TOOL: the version advanced 5.14 -> 5.15 (the header
  identifies the build on sight).
- status: BUILT on the user's word. 299/299 decision + hunt ALL PASS
  (new S66 checks: the renderer measure, the fallback chain, the fit
  rule, g_mainH, the y0 origin, the height law, the version). Balance
  + ASCII clean.

### P-11 THE TF COLUMN (the user's order, 2026-11-24 - "make left indent correct", scope confirmed 1&2 as advised - BUILT)
The user's finding: M5 rows sit one character left of M15/M30 rows
(the TF names are different lengths: "M5" is 2 chars, "M15"/"M30" are
3) - the text after the label is jagged in TREND, FORECAST and
AUTOTRADING. THE RULINGS: (1) the SECONDARY panel too, (2) the rule =
pad the label column to 3 chars (the longest TF) + 1 space, uniformly;
the P-2 row's 67 characters are the ROW FORMAT and stay untouched (the
pad is the DISPLAY JOIN).
- THE FIX (display-only, at exactly two paint doors): TfAlign()/AlignRows()
  in AUTOBOT.mq5 - every TF-led row is normalized to the table law
  (text lands at index 4: "M5  X" / "M15 X" / "M30 X"); the pipe-
  formatted fact rows (status/identity "X | y") are guarded (never TF
  rows); already-aligned rows pass through (idempotent); the sub-rows
  (votes:/gates:) align under the tree text. Applied: AlignRows before
  Panel_Paint (face) and before Panel_Paint2 (secondary), and TfAlign
  on the two segment-registered rows (the forecast + trade rows - the
  colored words paint from the registered texts, so they ride the pad
  BEFORE registration). Decision/Hands/Hunt stay BYTE-UNTOUCHED.
- THE BUILD RECORD (honest, the mirrors earned their keep twice):
  (a) the first collapse was off by one (substr(4) kept one of the two
      spaces - "M15  -" stayed unchanged); the Python mirror caught it
      and the collapse became a space-run walk (robust for 1/2/3-space
      joins); (b) an edit that reported success had NOT landed in the
      forecast call - the grep habit caught it; (c) the mirror's own
      final return was swallowed by that edit's replacement - caught on
      the next run. All three corrected the same turn.
- MQL5 NOTE: TfAlign is defined after its first call site - MQL5 is
  two-pass, order is free (the pre-existing code already relies on
  this everywhere).
- VERSION: P-11 rides the SAME 5.15 build as P-10 (one compile proves
  both). 307/307 decision + hunt ALL PASS (the S67 mirror: 23 cases +
  the table-law property + the wiring + the byte-untouched proofs).

### P-12 THE STATUS LABEL (the user's word, 2026-11-24 - "just this, no functions or nothing will change" - BUILT)
The AUTOTRADING status row's first label "Place SL:" becomes
"TrailStop:" - THE WORD ONLY. The mapping is untouched: it still reads
the SAME InpTrailFollow input (trail-follow), on/off logic unchanged,
position/order/length unchanged. No function moves.
- status: BUILT on the user's word; verified by the S68 check + the
  unchanged S65 P-5 wiring checks (the live-input wiring assertions
  updated to the new label word).

### P-13 THE INPUT LABELS (the user's word, 2026-11-24 - "i just need to change the label of the input. no function change" - BUILT)
The six Inputs-dialog labels, replaced byte-exact as dictated (the
dialog shows the comment after each input line):
  Show Secondary Panel / Bypass Risk Enable: / Auto Trading Enable: /
  TrailStop Enable: / TP slide with forecast health: / Base Magic No.
- THE WORD ONLY: variable names untouched (InpSecondaryPanel etc.),
  defaults untouched (false/false/false/false/true/865001), no logic
  line moves. HONEST NOTE on the ledger: the old labels carried
  DANGER suffixes on the two real-money switches - the user's word
  retires them; the protections remain real (defaults false, the
  panel banner "HANDS ON" when trading, the journaled config).
- BUILD RECORD: the first label edit reported success but never
  landed (the third such ghost) - the S69 checks caught it and the
  edit was reapplied with the exact on-disk text.
- THE FIELD TOOL: the version advanced 5.15 -> 5.16 (the dialog title
  + the header identify the build on sight).
- status: BUILT; 316/316 decision + hunt ALL PASS (the S69 checks:
  six new labels byte-exact, six old texts retired, names untouched,
  defaults untouched, P-12's panel row intact, the 5.16 version).

### P-14 THE RESOLUTION LAW (the user's v5.16 screenshots, 2026-11-24 - "still getting text out of panel background... set that no matter what is the resolution of the monitor it will properly show" - BUILT)
The v5.16 header proved the build, and the text STILL spilled: the bg
was 118x~4+30 = ~505 px while the rows visibly rendered ~7.1-7.6
px/char. THE PATTERN ACROSS BOTH FIELD MACHINES: the raw reports (the
P-10 label XSIZE measure AND TextGetSize) come back in NOMINAL-96
units, while MT5 renders object text at the SYSTEM scale - the 200%
machine rendered ~1.8-2x the report; the 96-dpi machine renders 1x
(= the report). THE v5.16 DEFECT (precise): the label-XSIZE path
returned its raw report EARLY - the DPI factor existed only on the
TextGetSize fallback path, which never ran.
- THE FIX: Panel_MeasureChar unified - the raw report is collected
  from BOTH sources (label XSIZE first, then TextGetSize), then ONE
  DPI factor is applied to it: g_charw = ceil(raw x dpi/96). On the
  200% machine: ~4 x 2 = ~8 px/char = the true render. On 96-dpi
  machines: 8 x 1 = 8 (identity - nothing changes). The factor makes
  the budgets land in TRUE rendered pixels on ANY monitor - the
  user's resolution order, implemented.
- HONEST SCOPE NOTE: the budgets (118/101) stay the user's word; with
  the TRUE advance (~8 px/char) the two panels need ~1850 px side by
  side - on narrower windows the P-10 fit rule stacks the secondary
  BELOW the main (designed, disclosed). The row HEIGHT is untouched
  (the screenshots show the glyphs fitting their 17 px rows on the
  scaled machine too - only the WIDTH math was lying).
- THE FIELD TOOL: the version advanced 5.16 -> 5.17.
- status: BUILT; 320/320 decision + hunt ALL PASS (the S70 checks: the
  unified raw report, the factor-before-scale order, the dead v5.16
  early-return leak, the 5.17 version). Balance + ASCII clean.
- THE VERIFICATION AMENDMENT (the user's order: "check what you
  applied is correct... and it will now solve properly"): the math
  re-derived per monitor (96/125/150/200% - all COVER, the per-char
  ceil over-rounds safely) - AND the pass caught one more real
  defect: the SEGMENT ADVANCE still used the raw unscaled API, so on
  the 200% machine the colored words ([SELL] + the money) would have
  OVERLAPPED once a forecast/trade row went live, even with the
  backgrounds fixed. FIXED: g_dpiF is stored at measure time (before
  every return incl. the no-measure path) and the segment advance
  rides the same factor - one law everywhere (widths, dashes,
  segments all speak rendered pixels). 322/322 + hunt ALL PASS (two
  new S70 checks).

### P-15 PROPOSED (2026-11-24 - the user's order: "completely refactor and refresh code by checking each line of panel section" + their three audit questions - RECORDED, NOT BUILT)
The v5.17 field proof: the header ran, the text STILL spilled (~4.25
px/char bg vs ~8.6 px/char render) - TERMINAL_SCREEN_DPI returns 96 on
the user's machine despite the ~2x render (the API itself lies there;
RDP/remote and some display configs are known for it). The agent's
law trusted an API's absolute units - the mistake. THE AUDIT (the
user's three questions, answered from the full line-by-line re-read):
  (1) COLOR CODE: INNOCENT - OBJPROP_COLOR carries no geometry; the
      colored and the uncolored rows spill identically in the field
      screenshot. The only color-keyed logic is the size-11 header
      rule (font size, not position).
  (2) DUPLICATES/CONFLICTS: none rendering twice - the old solid-line
      objects, stale segments and the probe are cleaned per index on
      every paint, and OnDeinit wipes ALL panel objects on every
      rebuild reason (recompile/re-attach/TF). FOUND: the file header
      still describes the RETIRED width law (stale doc, contradicts
      the body); the two measure paths are field-proven equally
      untrustworthy (both report ~half on the user's machine).
  (3) COMPLEXITY: HONEST YES - Panel_Draw carries six jobs in one
      ~170-line function + two measure paths + placement logic. That
      complexity is the soil the last three field bugs grew in.
THE REFACTOR (5 points, net SIMPLER than today):
  1. THE SCALE INPUT "Panel Scale" (double, default 1.0) - multiplies
     the measured advance everywhere (widths, dashes, segments). The
     user sets 2.0 on the lying machine ONCE - arithmetic, not an
     API, decides. Saved in the chart template forever. THE CERTAIN
     CURE for the user's monitor.
  2. THE MEASURE SIMPLIFIED: ONE source - TextGetSize x (the DPI law
     x the user's Scale). The label probe is DROPPED (field-proven
     untrustworthy, pure complexity).
  3. THE PAINTER DECOMPOSED: Measure / Geometry / DrawRows - three
     small functions; Panel_Draw's six jobs separated; the stale
     header rewritten to describe the CURRENT law.
  4. THE INIT SELF-REPORT: one journal line at init - dpi, scale,
     raw report, charw, main px, secondary px - every future
     screenshot SELF-PROVES its numbers (ends version/measure
     guessing forever).
  5. THE LINE-BY-LINE RE-AUDIT rides the refactor (the third full
     painter pass), incl. the vertical check (rows x 17 px stays
     unless the field proves otherwise - the user's screenshots show
     the vertical healthy).
- status: PROPOSED -> BUILT (the user's word: "now proceed", with their
  amendments: the panel size = cover the counted worst row, NO
  auto-sizing code; fix what was found; check the align region for
  duplicates; NO functional change).
THE P-15 BUILD RECORD:
  1. THE WIDTH: Panel_WidthFor() = budget x advance + 30, floor 300 -
     the budgets 118/101 ARE the counted worst rows; the cwMax
     content-guard is REMOVED (the user's no-auto-sizing word) - the
     width never reads the current rows.
  2. THE SCALE: input InpPanelScale (default 1.0, label "Panel Scale:")
     -> Panel_SetScale() (clamps 0.5..4.0, re-measure on change) ->
     g_dpiF = (dpi/96) x scale - ONE factor for widths, dashes and
     segment advances. THE USER SETS 2.0 ON THE LYING MACHINE ONCE.
  3. ONE MEASURE SOURCE: TextGetSize only; the P-10 probe DROPPED
     (field-proven equally untrustworthy). The P-9 font resolve +
     Consolas fallback stay.
  4. THE PAINTER DECOMPOSED: Measure / SetScale / Report / DropSegs /
     WidthFor / BuildDash / DrawRows / Draw - each small; the file
     header rewritten to the CURRENT law (the stale doc fixed).
  5. THE DEDUP: Panel_DropSegs() replaces the three copied cleanup
     loops (the user's duplicate-code suspicion confirmed there).
  6. THE SELF-REPORT: OnInit logs (both clean start AND TF switch):
     dpi / user scale / total factor / raw / charw / main w /
     secondary w - every screenshot now self-proves its numbers.
  7. NO FUNCTIONAL CHANGE: Decision/Hands/Hunt/Perception/
     MarketClock/Identity/Journal byte-untouched; the row loop logic
     (dash/segment/plain + cleanups) carried verbatim into DrawRows;
     the defaults untouched (Scale 1.0 = today's behavior on honest
     machines); the inputs' semantics unchanged.
  8. THE FIELD RECIPE: compile v5.18 -> the journal's first SYSTEM
     line shows the measure -> on the lying machine set Panel Scale
     to 2.0 -> the bg lands at ~1092/939 px -> done. If the text
     still spills with factor 2, the journal line says so with
     numbers - no more guessing.
- VERIFICATION: 333/333 decision + hunt ALL PASS (S66/S70 rewritten
  for the refactor + the new S71 block: the input, the setter, the
  clamps, the self-report, the decomposition, the dedup, the stale
  header, the row-loop logic intact, the budgets, the byte-untouched
  modules, the 5.18 version). Balance + ASCII clean.

### P-16 THE TWO-ROW CONTRACT SPLIT (the user's word, 2026-11-24 - BUILT)
The user's v5.18 field report: at Panel Scale 2.0 the panel grows huge
(the width law works - but the window clips the long rows), and 1.9
garbles. THE USER'S RULING: keep the panel at the standard size (ratio
1, Scale 1.0) and make the long contract rows TWO rows each:
  - FORECAST (M5/M15/M30): row 1 = TF to SL; row 2 = TP to the rest
  - AUTOTRADING (M5/M15/M30): same as forecast (open AND pending)
- THE BUILD (display-only, at the two compose doors): the display
  string is TfAlign-ed first (the P-11 law), then split at the fixed
  " TP:" marker of OUR OWN format; row 2 = a 4-space indent (the
  TF-column law) + the TP tail. Row 1 keeps the colored [word]
  segment (SegMoneyRow - no money on row 1); row 2's money is colored
  by the NEW SegTailRow (green P: / sign-based P/L:, the dim tail,
  the dim TP-distance pair). Decision/Hands stay BYTE-UNTOUCHED - the
  split reads their fixed lines. The degenerate fallback (no TP
  found) keeps the old one-row path.
- THE CAP: the worst face (3 live forecasts + 3 open trades + all
  events) = 31 rows -> P_MAXROWS 27 -> 32 (disclosed; the user's
  split implies the room). The vertical worst = 31 x 17 + 14 = 541 px.
- HONEST SCOPE NOTE: the OTHER long rows (the last:/trade: event
  wordings up to 118 chars, FLOW 67, the secondary's gates/votes up
  to 101) are NOT in the user's listed split - they can still run
  past the standard bg on the lying machine. Offered as the optional
  follow-up (the same 2-row treatment), the user's word pending.
- THE WIDTH: unchanged budgets (118/101) - the user keeps the panel
  size standard. THE SCALE INPUT STAYS (their choice per machine).
- status: BUILT; 346/346 decision + hunt ALL PASS (the S72 mirror:
  the aligned-then-split rows byte-exact, all six split rows fit the
  ~54-visible-char budget at scale 1 on the lying machine, the
  TF-column law holds, the cap, the SegTailRow law, the byte-untouched
  composers, the 5.19 version). Balance + ASCII clean.

- AMENDMENT (the user's word, same day): "under autotrading the events
  for each 3 time frame also allocate 2 row space" - the AUTOTRADING
  trade: events get TWO rows each, like the contract rows. Built as
  EventTwoRows (display-only): a wording over the row-1 budget (50)
  wraps at the word boundary nearest its middle, never past the budget;
  a short wording leaves row 2 blank - the space is allocated regardless
  (stable layout). Row 2 = the 4-space indent (the P-11 law); both rows
  plain dim; Hands keeps byte-owning every wording (none hardcoded in
  AUTOBOT). The forecast-side last: rows stay ONE row (the user scoped
  autotrading only - they can still run long; follow-up on their word).
  THE RECOUNT HONESTY: the P-16 cap of 32 was ONE ROW SHORT of the true
  worst face - the clock-note row (g_clkNote coexists with the status
  row: "24/7 market") was missed, true prior worst 33. With the events
  doubled the true worst is 36 (header + status/closed + clock note +
  3 dividers + trend 6 + forecast 10 + auto 14), so the cap is 37 =
  worst + 1 headroom. The longest real wording (86 chars, the swapped-
  out one) wraps to 37 + 52 - both inside the ~54-visible budget on the
  lying machine. status: BUILT; 357/357 decision + hunt ALL PASS (the
  S73 mirror). Still ONE version: 5.19 (P-16 is one chapter, unshipped).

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
