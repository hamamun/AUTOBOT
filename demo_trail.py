#!/usr/bin/env python3
# demo_trail.py - a narrated replay of v5.10 TRAIL-FOLLOW
# (illustration using the same formulas the 132-check simulation verifies;
#  the sim_decision_check.py suite remains the proof, this is the movie)

ATTR = 2.0      # the measured pace (gold M5, calm evening)
BREATH = 0.30   # x ATR - the fence around the trail line

print("=" * 68)
print("THE REPLAY: one sell @ 3665.00, InpTrailFollow = true")
print("birth contract: SL 3692.90 (structure+buffer, fixed until the")
print("story earns distance), trail = 12-bar high + 2.2 x ATR + breath")
print("=" * 68)

entry = 3665.0
sl = 3692.9                       # the birth stop - the walk starts only
                                  # when the trail beats THIS
lots = 0.01
money_per_1pt = lots / 0.01 * 1.0  # $1.00 per 1.00 of price on 0.01 gold

def chandelier(highs):
    ext = max(highs)
    return ext + 2.2 * ATTR

def walk(closes_high, label, tick_note=""):
    global sl
    trail = chandelier(closes_high)
    cand = trail + BREATH * ATTR
    print("\n%s a bar CLOSES at %s%s" % (label, closes_high[-1], tick_note))
    print("   forecast: trail %.1f + breath %.1f = candidate %.1f" %
          (trail, BREATH * ATTR, cand))
    if cand < sl:                                  # a sell: lower = better
        print("   IMPROVES the stop (%.1f -> %.1f) -> ADOPTED" % (sl, cand))
        print("   SYNC WIRE -> broker SL pushed to %.1f the same tick" % cand)
        sl = cand
    else:
        print("   WORSE than the best stop (%.1f) -> IGNORED (never behind)" % sl)
    print("   broker now guards at %.1f, tick by tick" % sl)

walk([3660, 3668, 3666], "20:05")
walk([3664, 3664, 3663], "20:10")
walk([3658, 3658, 3657], "20:15")

print("\n" + "-" * 68)
print("20:17:22  INSIDE the next bar - the tick the forecast never sees:")
print("          price spikes to 3657.9 and touches the broker stop %.1f" % sl)
print("          THE BROKER FIRES (tick time - no bar close needed)")
profit = (entry - sl) * money_per_1pt
print("          trade closed @ %.1f  ->  %+.2f (real, in the journal)" % (sl, profit))
print("          COUPLING DOOR: the forecast retires the SAME SECOND")
print("          panel:  last: STOPPED by the broker (SL fired) - the story follows its trade")
print("          journal: TRADE row (real) + EVENT row - the exam sees both")
print("-" * 68)

print("""
20:17:31  nine seconds later, next tick:
          the slot is empty -> the NEXT fire meets a FRESH jury
          (5 votes re-judged, gates re-run - nothing carried over)
          the hunt fires a bearish engulfing -> jury says 4/5, room 2.4R
          -> declared:  B sell 3657.00 0.01 SL3661.90 TP3641.00 +$16.00 ~8b
          -> the hands open it immediately, and ITS OWN trail begins:
             birth stop 3661.90, walking only when ITS bars close better

THE THREE LAWS YOU JUST WATCHED:
  1. the forecast decided every stop level (once per closed bar)
  2. the broker set it along, and once ahead it never went behind
     (3692.9 -> 3673.0 -> 3669.0 -> 3663.0 - one direction only)
  3. the trade and the forecast died together - and the market's next
     honest offer was re-examined from zero, not continued
""")
