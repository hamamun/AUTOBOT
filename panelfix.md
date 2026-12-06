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

---

*This file is the gate: a cosmetic fix here is BUILDABLE only on the user's word.*
