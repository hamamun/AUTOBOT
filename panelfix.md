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

**The gate law stands:** a fix here is BUILDABLE only on the user's
word (abb.md law, same as checkfix.md).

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
- palette: Midnight Slate (user-approved v2 contract) - amber headers /
  attention, neutral primary text, dim labels, jade up, coral down,
  steel info
- two panels: MAIN AB1_ (x=8), SECONDARY AB2_ right of the main's
  painted width (+12 px gap), secondary only on the "secondary panel"
  input (default false); the out-of-range face is TWO lines and skips
  the secondary (FIX-5 byte law, untouched)

## THE FIX LIST

(blank - awaiting the user's items)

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

Build note for later (composition facts only, no code): header rows
are exactly the rows painted CLR_HEAD (brand row = title-strip row 0),
so a size-11 override keys off that existing marker; row height stays
17 px unless the user says otherwise - an 11 px header may want a
couple of extra pixels on its own row later (user's call at review).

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
