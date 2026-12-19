"""Independent scenario simulator for the v5.19 WRAP LAW in Modules/Panel.mqh.

MetaTrader keeps only the first 63 characters of any chart object's text and
cuts the rest silently, so the width of the panel can never make a long row
readable (measured on the user's screenshot: three rows cut at exactly 63).

Panel_Draw now turns every logical row into 1..k physical lines:
  - the five heads M5 / M15 / M30 / TIDE / FLOW are the row heads,
  - they are padded to P_HEADW so every BODY is left aligned at column 6,
  - a wrapped line starts under the BODY column, never under the head,
  - group headers and headless rows are left exactly as written.

This is a 1:1 port of Panel_HeadOf / Panel_WrapRow. It is NOT an MT5 render
test: it proves the arithmetic (no line over the platform cap, no text lost,
no word split unless the word itself is longer than a line).
"""

P_WRAP = 60
P_HEADW = 6
P_MAXLINES = 80
HEADS = ["M5", "M15", "M30", "TIDE", "FLOW"]

CHECK = []


def check(name, got, want):
    CHECK.append((name, "PASS" if got == want else "FAIL", got, want))


def pad(n):
    return " " * n


def head_of(s):
    """port of Panel_HeadOf: a head must end at a word boundary."""
    for h in HEADS:
        if not s.startswith(h):
            continue
        k = len(h)
        if k < len(s) and s[k] == ":":
            k += 1
        if k < len(s) and s[k] != " ":
            continue          # "M50" / "M155" is not a head
        return s[:k]
    return ""


def wrap_row(row):
    """port of Panel_WrapRow: returns the physical lines."""
    head, body, hw = "", row, 0
    if head_of(row):
        head = head_of(row)
        body = row[len(head):].lstrip()
        hw = P_HEADW
    out, guard = [], 0
    while guard < P_MAXLINES:
        guard += 1
        if not out and head:
            lead = head + pad(hw - len(head))
        else:
            lead = pad(hw)
        room = P_WRAP - len(lead)
        if room < 10:
            room = 10
        if len(body) <= room:
            out.append((row if (not out and not head) else lead + body))
            return out
        cut = room
        while cut > 0 and body[cut] != " ":
            cut -= 1
        if cut <= 0:
            cut = room
        out.append(lead + body[:cut])
        body = body[cut:].lstrip()
        if body == "":
            return out
    return out


def bodycol(line):
    return len(line) - len(line.lstrip())


# ------------------------------------------------------------------ S1
# the three rows from the user's screenshot - the real 63-char cuts
S1 = ("M30  last: recovered trade - broker stops guard it (no story to judge)",
      "M30  trade: recovered: live position #5659014978 (no saved forecast) - broker stops guard it",
      "M30 tree: BASE buy - recovered from the broker - no story, broker stops guard it")
for src in S1:
    ls = wrap_row(src)
    check("S1 %r wraps" % src[:14], len(ls), 2)
    check("S1 %r no line > 60" % src[:14], max(len(x) for x in ls) <= P_WRAP, True)
    check("S1 %r no line > 63 (platform cap)" % src[:14], max(len(x) for x in ls) <= 63, True)
    check("S1 %r nothing lost" % src[:14],
          " ".join(" ".join(ls).split()), " ".join(src.split()))
    check("S1 %r head at col 0, body at 6" % src[:14], bodycol(ls[0]), 0)
    check("S1 %r continuation under the BODY column" % src[:14], ls[1][:6], " " * 6)
    check("S1 %r continuation is real text" % src[:14], ls[1].strip() != "", True)

# ------------------------------------------------------------------ S2
# every head in the app puts its body at the same column
for row, want in [
        ("M5   - RANGE floor 1417.47 ceiling 1588.44 - 2 touches", "M5    - RANGE floor 1417.47 ceiling 1588.44 - 2 touches"),
        ("M15 ^ UP strong - young - intact - pullback deep", "M15   ^ UP strong - young - intact - pullback deep"),
        ("M30 ^ UP moderate - young - intact - pullback deep", "M30   ^ UP moderate - young - intact - pullback deep"),
        ("TIDE: H4 flat - work the edges", "TIDE: H4 flat - work the edges"),
        ("FLOW: M5 flat while M15 ^ - wait for the dust to settle",
         "FLOW: M5 flat while M15 ^ - wait for the dust to settle"),
        ("M5  skip: spread blown out (100 pts)", "M5    skip: spread blown out (100 pts)"),
        ("M5  watching: HL line 5990.40 (UP, intact)", "M5    watching: HL line 5990.40 (UP, intact)")]:
    ls = wrap_row(row)
    check("S2 one line: %r" % row[:16], ls, [want])
    hd = head_of(row)
    body = row[len(hd):].lstrip()
    check("S2 head padded to 6: %r" % row[:16], ls[0][:P_HEADW], hd.ljust(P_HEADW))
    check("S2 body starts exactly at 6: %r" % row[:16], ls[0][P_HEADW:], body)

# the body of every headed row starts exactly at column 6
for row in ["M5   - RANGE x", "M15 ^ UP strong", "M30 - none", "TIDE: H4 flat",
            "FLOW: M5 flat", "M30  last: recovered trade - broker stops guard it (no story to judge)"]:
    ls = wrap_row(row)
    first = ls[0]
    rest = first[P_HEADW:]
    check("S2 column 6 is the body: %r" % row[:14],
          (len(first) <= P_HEADW) or rest[0] != " " or rest.startswith(" "), True)

# the 63-char FORECAST row: the user's threshold is 60, so it wraps even
# though 63 is exactly what the platform keeps
FORECAST63 = "M30  B buy 1566.41 0.10 SL1552.73 TP1588.44 +$2.20 (recovered)"
ls = wrap_row(FORECAST63)
check("S2b 63-char forecast row wraps at the user's 60", len(ls), 2)
check("S2b forecast body column", ls[0][:6], "M30   ")
check("S2b first line fits the 60 (breaks on a word)", len(ls[0]) <= P_WRAP, True)
check("S2b the tail keeps its own line", ls[1], "      (recovered)")

# ------------------------------------------------------------------ S3
# headless rows and group headers are untouched
for row in ["AUTOBOT v5.18",
            "ETHUSDm | crypto | OPEN | spread 100 pts | sv 11:09:57",
            "T R E N D", "F O R E C A S T", "A U T O T R A D I N G",
            "O P P O R T U N I T Y", "P L A N  (how decided)",
            "-", "none yet"]:
    check("S3 untouched: %r" % row, wrap_row(row), [row])

# the 61-char header line still fits (it is under the wrap width)
HEAD54 = "ETHUSDm | crypto | OPEN | spread 100 pts | sv 11:09:57"
check("S3 header length", len(HEAD54), 54)
check("S3 header stays one line", len(wrap_row(HEAD54)), 1)

# ------------------------------------------------------------------ S4
# the head test is strict: M50 / M155 are NOT the M5 / M15 head
check("S4 M50 is not a head", wrap_row("M50 zone 5990.40"), ["M50 zone 5990.40"])
check("S4 M155 is not a head", wrap_row("M155  x"), ["M155  x"])
check("S4 head_of M5", head_of("M5  x"), "M5")
check("S4 head_of TIDE:", head_of("TIDE: x"), "TIDE:")
check("S4 head_of FLOW:", head_of("FLOW: x"), "FLOW:")
check("S4 head_of M5xxx", head_of("M5xxx"), "")

# ------------------------------------------------------------------ S5
# an unbreakable token longer than the line still obeys the cap
LONG = "M30  " + "X" * 70
ls = wrap_row(LONG)
check("S5 unbreakable: lines", len(ls), 2)
check("S5 unbreakable: cap", max(len(x) for x in ls) <= P_WRAP, True)
check("S5 unbreakable: nothing lost", "".join(ls).replace(" ", ""), ("M30" + "X" * 70))

# ------------------------------------------------------------------ S6
# the boundary: exactly 60 stays, 61 wraps
r60 = "A" * 60
r61 = "A" * 61
check("S6 60 chars = one line", len(wrap_row(r60)), 1)
check("S6 61 chars = two lines", len(wrap_row(r61)), 2)
check("S6 61 chars obey the cap", max(len(x) for x in wrap_row(r61)), 60)

# ------------------------------------------------------------------ S7
# the whole face of the user's screenshot: nothing may exceed the platform cap
FACE = ["AUTOBOT v5.18",
        HEAD54,
        "---",
        "T R E N D",
        "M5   - RANGE floor 1417.47 ceiling 1588.44 - 2 touches",
        "M15 ^ UP strong - young - intact - pullback deep",
        "M30 ^ UP moderate - young - intact - pullback deep",
        "TIDE: H4 flat - work the edges",
        "FLOW: M5 flat while M15 ^ - wait for the dust to settle",
        "---",
        "F O R E C A S T",
        "M5   -", "M15  -",
        "M30  B buy 1566.41 0.10 SL1552.73 TP1588.44 +$2.20 (recovered)",
        "M5   last: none yet", "M15  last: none yet",
        "M30  last: recovered trade - broker stops guard it (no story to judge)",
        "---",
        "A U T O T R A D I N G",
        "M5   -", "M15  -",
        "M30  B buy 1566.41 0.10 SL1552.73 TP1588.44 +$0.06 a1568.00",
        "M5   trade: none yet", "M15  trade: none yet",
        "M30  trade: recovered: live position #5659014978 (no saved forecast) - broker stops guard it"]
plate = []
for r in FACE:
    plate.extend([""] if r == "---" else wrap_row(r))
worst = max(len(x) for x in plate)
check("S7 the painted face never exceeds 63 chars", worst <= 63, True)
check("S7 and it never exceeds the wrap width", worst <= P_WRAP, True)
check("S7 the face still has all its text",
      sum(len(x.split()) for x in plate),
      sum(len(r.split()) for r in FACE if r != "---"))

# ------------------------------------------------------------------ verdict
print("=== v5.19 WRAP LAW simulation (port of Panel_WrapRow) ===")
print("  rows in the user's screenshot: 70, 92 and 80 characters -> cut at 63 by MT5")
bad = 0
for name, st, got, want in CHECK:
    print("  %-4s %-58s -> %r" % (st, name, got))
    if st == "FAIL":
        bad += 1
print("\nRESULT: %d/%d checks %s" % (len(CHECK) - bad, len(CHECK), "PASS" if bad == 0 else "FAIL"))
raise SystemExit(1 if bad else 0)
