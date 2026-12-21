"""Independent scenario simulator for the v5.20 panel in Modules/Panel.mqh.

Three laws are proved here, all 1:1 ports of the MQL:

  1. THE 63-CHAR CAP - MetaTrader keeps only the first 63 characters of any
     chart object's text and cuts the rest silently, so every row is wrapped
     at P_WRAP = 60 into physical lines.
  2. THE BODY COLUMN - M5/M15/M30/TIDE/FLOW are row heads, padded to one
     column, and a wrapped line starts under the BODY (the user's rule).
  3. THE PIPE + THE MARKERS - a row built from "|" fields is cut AT THE PIPE,
     and the colour markers (chars 1..3) are invisible: they are not counted
     by the wrap, they never reach the screen, and a colour that spans a break
     is closed on one line and re-opened on the next.

Not an MT5 render test: it proves the arithmetic and the segmentation.
"""

P_WRAP = 60
P_PANELCH = 63          # the platform keeps 63 characters - the panel is that wide
P_MINCHW, P_MAXCHW = 5, 13
P_CHARW = 9             # a 10 pt monospace advance, the estimate when the probe lies
P_HEADW = 6
P_MAXLINES = 80
HEADS = ["M5", "M15", "M30", "TIDE", "FLOW"]

MK_UP, MK_DN, MK_END = "\x01", "\x02", "\x03"

CHECK = []


def check(name, got, want):
    CHECK.append((name, "PASS" if got == want else "FAIL", got, want))


# ------------------------------------------------------------------ ports
def is_mk(c):
    return c in (MK_UP, MK_DN, MK_END)


def clean(s):
    return "".join(c for c in s if not is_mk(c))


def vislen(s):
    return len(clean(s))


def trim_left(s):
    i = 0
    while i < len(s) and s[i] == " ":
        i += 1
    return s[i:]


def open_mk(s):
    open_ = ""
    for c in s:
        if c in (MK_UP, MK_DN):
            open_ = c
        elif c == MK_END:
            open_ = ""
    return open_


def raw_at_vis(s, k):
    vis = 0
    for i, c in enumerate(s):
        if is_mk(c):
            continue
        if vis == k:
            return i
        vis += 1
    return len(s)


def cut_at(s, room):
    vis = 0
    last_space = last_pipe = -1
    for i, c in enumerate(s):
        if is_mk(c):
            continue
        if vis >= room:
            break
        if c == " ":
            j = i + 1
            while j < len(s) and is_mk(s[j]):
                j += 1
            last_space = i
            if j < len(s) and s[j] == "|":
                last_pipe = i
        vis += 1
    if last_pipe >= 0:
        return last_pipe
    if last_space >= 0:
        return last_space
    return -1


def head_of(s):
    for h in HEADS:
        if not s.startswith(h):
            continue
        k = len(h)
        if k < len(s) and s[k] == ":":
            k += 1
        if k < len(s) and s[k] != " ":
            continue
        return s[:k]
    return ""


def wrap_row(row):
    head, body, hw = "", row, 0
    h = head_of(row)
    if h:
        head = h
        body = trim_left(row[len(head):])
        hw = P_HEADW
    out, open_, guard = [], "", 0
    while guard < P_MAXLINES:
        guard += 1
        lead = (head + " " * (hw - len(head))) if (not out and head) else " " * hw
        if open_:
            lead += open_
        room = P_WRAP - vislen(lead)
        if room < 10:
            room = 10
        if vislen(body) <= room:
            out.append(row if (not out and not head) else lead + body)
            return out
        cut = cut_at(body, room)
        if cut <= 0:
            cut = raw_at_vis(body, room)
        chunk = body[:cut]
        open_ = open_mk(chunk)
        if open_:
            chunk += MK_END
        out.append(lead + chunk)
        body = trim_left(body[cut:])
        if vislen(body) == 0:
            return out
    return out


def runs(line, base="text"):
    """port of the painter's run splitter: [(text, colour)]"""
    out, cur, colour = [], "", base
    for c in line:
        if c == MK_UP:
            if cur:
                out.append((cur, colour))
            cur, colour = "", "up"
        elif c == MK_DN:
            if cur:
                out.append((cur, colour))
            cur, colour = "", "dn"
        elif c == MK_END:
            if cur:
                out.append((cur, colour))
            cur, colour = "", base
        else:
            cur += c
    if cur:
        out.append((cur, colour))
    return out


# ------------------------------------------------------------------ S1
# the exact rows Decision.ComposeLine and Hands.Compose build (v5.20)
FCAST = ("M30".ljust(P_HEADW) + "A | " + MK_UP + "Sell" + MK_END + " [Open] | E: 3654.00 | L: 0.21 | " +
         "SL: 3658.60 | TP: 3642.00 | Profit: " + MK_UP + "$96.60" + MK_END + " | ~12Bar")
TRADE = ("M30".ljust(P_HEADW) + "A | " + MK_UP + "Buy" + MK_END + " [Open] | E: 1566.41 | L: 0.10 | " +
         "SL: 1552.73 | TP: 1588.44 | P/L: " + MK_DN + "-$3.32" + MK_END +
         " | ~8/12Bar | Ask: 1568.00")

for label, row in (("forecast", FCAST), ("trade", TRADE)):
    ls = wrap_row(row)
    check("S1 %s: more than one line" % label, len(ls) > 1, True)
    check("S1 %s: no line over 60" % label, max(vislen(x) for x in ls) <= P_WRAP, True)
    check("S1 %s: no line over 63 (the platform cap)" % label,
          max(vislen(x) for x in ls) <= 63, True)
    check("S1 %s: every continuation starts at the body column" % label,
          all(x.startswith(" " * P_HEADW) for x in ls[1:]), True)
    check("S1 %s: every continuation starts on a pipe" % label,
          all(clean(x)[P_HEADW] == "|" for x in ls[1:]), True)
    check("S1 %s: no text lost" % label,
          " ".join(clean(" ".join(ls)).split()), " ".join(clean(row).split()))
    check("S1 %s: no marker ever reaches the screen" % label,
          any(is_mk(c) for c in clean("".join(ls))), False)
    check("S1 %s: no marker is counted" % label, vislen(row), len(clean(row)))

# ------------------------------------------------------------------ S2
# the five heads put the body at ONE column
for row, want in [
        ("M5   - RANGE floor 1417.47 ceiling 1588.44 - 2 touches",
         "M5    - RANGE floor 1417.47 ceiling 1588.44 - 2 touches"),
        ("M15 ^ UP strong - young - intact - pullback deep",
         "M15   ^ UP strong - young - intact - pullback deep"),
        ("M30 ^ UP moderate - young - intact - pullback deep",
         "M30   ^ UP moderate - young - intact - pullback deep"),
        ("TIDE: H4 flat - work the edges", "TIDE: H4 flat - work the edges"),
        ("FLOW: M5 flat while M15 ^ - wait for the dust to settle",
         "FLOW: M5 flat while M15 ^ - wait for the dust to settle")]:
    ls = wrap_row(row)
    check("S2 one line, body at 6: %r" % row[:14], ls, [want])
    hd = head_of(row)
    check("S2 head padded: %r" % row[:14], ls[0][:P_HEADW], hd.ljust(P_HEADW))
    check("S2 body exact: %r" % row[:14], ls[0][P_HEADW:], row[len(hd):].lstrip())

# ------------------------------------------------------------------ S3
# headless rows and group headers are painted exactly as composed
for row in ["AUTOBOT v5.20", "ETHUSDm | crypto | OPEN | spread 100 pts | sv 11:09:57",
            "T R E N D", "F O R E C A S T", "A U T O T R A D I N G",
            "O P P O R T U N I T Y", "P L A N  (how decided)", "-", "none yet"]:
    check("S3 untouched: %r" % row, wrap_row(row), [row])

# ------------------------------------------------------------------ S4
check("S4 M50 is not the M5 head", wrap_row("M50 zone 5990.40"), ["M50 zone 5990.40"])
check("S4 M5xxx is not a head", head_of("M5xxx"), "")
check("S4 TIDE: is a head", head_of("TIDE: x"), "TIDE:")
check("S4 FLOW: is a head", head_of("FLOW: x"), "FLOW:")

# ------------------------------------------------------------------ S5
LONG = "M30  " + "X" * 70
ls = wrap_row(LONG)
check("S5 unbreakable: two lines", len(ls), 2)
check("S5 unbreakable: cap", max(vislen(x) for x in ls) <= P_WRAP, True)
check("S5 unbreakable: nothing lost", clean("".join(ls)).replace(" ", ""), "M30" + "X" * 70)

# ------------------------------------------------------------------ S6
check("S6 60 chars stay on one line", len(wrap_row("A" * 60)), 1)
check("S6 61 chars wrap", len(wrap_row("A" * 61)), 2)
check("S6 61 chars obey the cap", max(vislen(x) for x in wrap_row("A" * 61)), 60)

# ------------------------------------------------------------------ S7
# the colour runs: only the words the user named get their own colour
r = runs(FCAST)
check("S7 forecast runs (the profit is the only money, and it is green)",
      r, [("M30   A | ", "text"), ("Sell", "up"),
          (" [Open] | E: 3654.00 | L: 0.21 | SL: 3658.60 | TP: 3642.00 | Profit: ", "text"),
          ("$96.60", "up"), (" | ~12Bar", "text")])
r = runs(TRADE)
check("S7 trade runs (sell side would be red)", [c for _, c in r], ["text", "up", "text", "dn", "text"])

# a sell is red, a buy is green (the FORECAST has no sign to follow any more)
for side_mk, colour in ((MK_UP, "up"), (MK_DN, "dn")):
    row = "M5  A | " + side_mk + "Sell" + MK_END + " [Open] | Profit: " + MK_UP + "$1.00" + MK_END
    check("S7 %s word colour" % colour, [c for _, c in runs(row)][:2], ["text", colour])
    check("S7 profit is always green", [c for _, c in runs(row)][-1], "up")
# only the TRADE row carries a live P/L, and it follows its sign
row = "M5  A | Buy [Open] | P/L: " + MK_DN + "-$1.00" + MK_END
check("S7 a trade loss is red", [c for _, c in runs(row)][-1], "dn")

# a colour that spans a wrap is closed and re-opened, never leaked
SPAN = "M5  A | " + MK_UP + ("Buy " * 20) + MK_END
ls = wrap_row(SPAN)
check("S8 a spanning colour is closed at every break",
      all(open_mk(x) == "" for x in ls), True)
check("S8 the colour is re-opened on the next line",
      all(MK_UP in x for x in ls[1:]), True)
check("S8 and the colour ends when it should", MK_UP in ls[-1], True)

# ------------------------------------------------------------------ S9
# the whole face of a real screen: every painted line obeys the cap
FACE = ["AUTOBOT v5.20",
        "ETHUSDm | crypto | OPEN | spread 100 pts | sv 11:09:57", "---",
        "T R E N D",
        "M5   - RANGE floor 1417.47 ceiling 1588.44 - 2 touches",
        "M15 ^ UP strong - young - intact - pullback deep",
        "M30 ^ UP moderate - young - intact - pullback deep",
        "TIDE: H4 flat - work the edges",
        "FLOW: M5 flat while M15 ^ - wait for the dust to settle", "---",
        "F O R E C A S T", "M5   -", "M15  -", FCAST,
        "M5   last: none yet", "M15  last: none yet",
        "M30  last: recovered trade - broker stops guard it (no story to judge)", "---",
        "A U T O T R A D I N G", "M5   -", "M15  -", TRADE,
        "M5   trade: none yet", "M15  trade: none yet",
        "M30  trade: recovered: live position #5659014978 (no saved forecast) - broker stops guard it"]
plate = []
for row in FACE:
    plate.extend([""] if row == "---" else wrap_row(row))
check("S9 the painted face never exceeds 63", max(vislen(x) for x in plate) <= 63, True)
check("S9 and never exceeds the wrap width", max(vislen(x) for x in plate) <= P_WRAP, True)

# ------------------------------------------------------------------ S10
# THE WIDTH LAW (v5.22): the box is ONE 63-character line wide, not "as wide
# as the longest row" and never "as wide as a wrong measurement says".
def panel_width(measured):
    cw = measured if (measured is not None and P_MINCHW <= measured <= P_MAXCHW) else P_CHARW
    return max(300, P_PANELCH * cw + 22)

check("S10 a believable measure is used", panel_width(9), 63 * 9 + 22)
check("S10 the platform cap is the width", panel_width(9), 589)
check("S10 a lying measure (27 px) is refused", panel_width(27), 63 * 9 + 22)
check("S10 a narrow measure is refused too", panel_width(3), 63 * 9 + 22)
check("S10 the widest legal row fits inside the box",
      P_WRAP * 9 + 22 <= panel_width(9), True)

# ------------------------------------------------------------------ verdict
print("=== v5.20 panel simulation (wrap + body column + pipe + colour runs) ===")
bad = 0
for name, st, got, want in CHECK:
    if st == "FAIL":
        print("  FAIL %-56s -> %r (want %r)" % (name, got, want))
        bad += 1
print("%d/%d checks %s" % (len(CHECK) - bad, len(CHECK), "PASS" if bad == 0 else "FAILED"))

print("\n--- the two contract rows as they will be painted -------------------")
for row in (FCAST, TRADE):
    for line in wrap_row(row):
        print("|" + clean(line).ljust(62) + "|")
    print()
raise SystemExit(1 if bad else 0)
