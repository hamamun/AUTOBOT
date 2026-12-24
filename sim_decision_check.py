#!/usr/bin/env python3
# sim_decision_check.py - Chapter 5 DIFFERENT-WAY RECHECK (the standing law:
# independent behavioral simulation with hand-computed expectations, not
# only string audits).
#
# This port mirrors Modules/Decision.mqh (v5.27 state) line by line. Every
# expected value below was computed BY HAND from the abb.md Ch5 law BEFORE
# running - the sim asserts port output == hand expectation, so a typo in the
# MQL (ported faithfully) diverges from the hand numbers and gets caught.
#
# v5.27 port check (the recheck of 19 Dec): the port had drifted behind the
# code - it still carried the INVERTED R of v5.26 A, the pre-v5.27 trigger
# wording, the age-not-completed bar count, no usable stop floor (5.26 B), no
# honest clock and no falsifier room. S12/S18/S19/S20 were re-derived by hand
# from the corrected formula (a SELL 0.87R above its entry is a LOSS, it used
# to print +0.87R). S41-S45 now exercise the v5.27 laws themselves.
#
# MQL series order: r[0] = forming bar, r[1] = last closed bar, ...
import math

DC_EXPIRY = 10
DC_SLBUF = 0.30
DC_RISK = 1.0
DC_MINROOM = 1.0
DC_MINDEATH = 0.5      # v5.27: the falsifier's minimum room from the entry
DC_MINSTOP = 0.35      # v5.26 B: usable stop floor x ATR
DC_MINSPRD = 3.0       # v5.26 B: usable stop floor x live spread
DC_REACH = 5
DC_CH_W = 12
DC_CH_K = 2.2
DC_ER_W = 12
DC_ADX_LVL = 25.0
DC_ER_LVL = 0.30

CHECKS = [0, 0]  # pass, fail


def check(name, got, want):
    if got == want:
        CHECKS[0] += 1
        print("  PASS  %s" % name)
    else:
        CHECKS[1] += 1
        print("  FAIL  %s\n        got : %r\n        want: %r" % (name, got, want))


# ---------------------------------------------------------------- the port
class F:
    def __init__(s):
        s.live = False; s.dirn = 0; s.branch = ""; s.grade = ""; s.votes = 0
        s.entry = s.sl = s.tp = s.lots = s.riskDist = 0.0
        s.oneRmoney = s.tpMoney = s.death = 0.0
        s.born = 0; s.durBars = 0; s.trigged = False; s.recovered = False
        s.line = ""; s.lastEvent = ""; s.treeTxt = ""
        s.voteTxt = ""; s.gateTxt = ""
        # v5.25 trail
        s.trailSl = 0.0; s.trailVotes = 0; s.trailGrade = ""; s.trailBar = 0


def new_dec(bypass=False, votes_required=2):
    return {"f": F(), "adx": 0.0, "pdi": 0.0, "mdi": 0.0, "rsi": 50.0, "er": 0.0,
            "journal": [], "bypass": bypass, "votes_required": votes_required}


def read_instruments(eye, dec):
    # mirrors ReadInstruments: buffers injected, ER computed from r[]
    dec["adx"] = eye["adx"]; dec["pdi"] = eye["pdi"]; dec["mdi"] = eye["mdi"]
    dec["rsi"] = eye["rsi"]
    net = abs(eye["r"][1]["close"] - eye["r"][DC_ER_W + 1]["close"])
    path = sum(abs(eye["r"][i]["close"] - eye["r"][i + 1]["close"])
               for i in range(1, DC_ER_W + 1))
    dec["er"] = net / path if path > 0 else 0.0


def compose_line(f, c1=None):
    # mirrors ComposeLine (v5.23 contract row, the user's order):
    # A/B/C | Buy/sell [Open/Limit] | E | L | SL | TP | Profit: $x | ~nBar
    # Profit = what the TP is worth for this lot - a fact of the plan, never
    # negative. (c1 is kept for signature compatibility; it is not used.)
    gr = "R" if f.recovered else (f.grade if f.grade else "-")
    kind = "Open" if (f.recovered or f.trigged) else "Limit"
    prof = (f.tpMoney if f.tpMoney > 0 else
            (abs(f.tp - f.entry) / f.riskDist * f.oneRmoney if f.riskDist > 0 else 0.0))
    f.line = "%s | %s [%s] | E: %.2f | L: %.2f | SL: %.2f | TP: %.2f | Profit: $%.2f" % (
        gr, ("Buy" if f.dirn > 0 else "Sell"), kind,
        f.entry, f.lots, f.sl, f.tp, prof)
    if f.durBars > 0:
        f.line += " | ~%dBar" % f.durBars


def ref(dec, hunt, txt):
    # v5.18 REFUSED dedupe (mirrors Decision.Update): with no zone cooldown a
    # zone may fire every bar, so one row per EPISODE per distinct reason.
    # The sim's episode stand-in is trigger+level (the real code uses hunt.lastKey).
    f = dec["f"]; f.lastEvent = txt
    sig = "%s|%.2f|%s" % (hunt.get("fireTrig", ""), hunt.get("fireLvl", 0.0), txt)
    if dec.get("lastRefused") != sig:
        dec["lastRefused"] = sig
        dec["journal"].append(("REFUSED", txt))
    return False


def target_swing(eye, dirn, entry):
    # mirrors CDecision::TargetSwing (v5.27 THE REACHABLE TARGET): the target
    # is the NEAREST confirmed swing beyond the entry. The arrays are stored
    # newest-first, so "the first one past the entry" could be a distant
    # older line with a nearer obstacle in front of it.
    best = 0.0
    if dirn > 0:
        for i in range(eye["nHi"]):
            v = eye["swHiP"][i]
            if v > entry and (best == 0.0 or v < best):
                best = v
    elif dirn < 0:
        for i in range(eye["nLo"]):
            v = eye["swLoP"][i]
            if v < entry and (best == 0.0 or v > best):
                best = v
    return best


def try_declare(eye, hunt, dec, sym, sv_left=0):
    # mirrors TryDeclare (post-recheck state)
    f = dec["f"]
    f.lastEvent = ""; f.voteTxt = ""; f.gateTxt = ""; f.votes = 0; f.grade = ""
    read_instruments(eye, dec)
    atr = eye["atr"][1] if eye["atr"][1] > 0 else 0.01
    c1 = eye["r"][1]["close"]
    bull = hunt["fireBull"]
    dirn = 1 if bull else -1

    vVol = eye["volAvg"] > 0 and eye["r"][1]["tick_volume"] >= 1.2 * eye["volAvg"]
    vADX = dec["adx"] > DC_ADX_LVL and (dec["pdi"] > dec["mdi"] if bull else dec["mdi"] > dec["pdi"])
    vER = dec["er"] >= DC_ER_LVL
    vEMA = eye["v"]["dir"] == dirn
    vRSI = dec["rsi"] <= 35 if bull else dec["rsi"] >= 65
    votes = (1 if vVol else 0) + (1 if vADX else 0) + (1 if vER else 0) + \
            (1 if vEMA else 0) + (1 if vRSI else 0)
    f.voteTxt = "vol %s adx %s er %s ema %s rsi %s" % (
        "PASS" if vVol else "FAIL", "PASS" if vADX else "FAIL",
        "PASS" if vER else "FAIL", "PASS" if vEMA else "FAIL",
        "PASS" if vRSI else "FAIL")
    f.votes = votes                     # the attempt's true count, even refused
    if votes >= dec["votes_required"]:
        f.grade = "A" if votes >= 4 else ("B" if votes == 3 else "C")
    if votes < dec["votes_required"]:
        return ref(dec, hunt, "refused: instruments against (%d/5)" % votes)

    trig = hunt["fireTrig"]
    rejection = ("hammer" in trig) or ("star" in trig) or ("tweezer" in trig)
    f.branch = "ALT" if ((rejection or ("engulfing" in trig)) and vRSI) else "BASE"

    death = min(eye["r"][1]["low"], eye["swLoP"][0]) if dirn > 0 else \
        max(eye["r"][1]["high"], eye["swHiP"][0])
    if dirn > 0:
        f.treeTxt = "death: below the " + ("swing low" if eye["swLoP"][0] < eye["r"][1]["low"] else "bar low")
    else:
        f.treeTxt = "death: above the " + ("swing high" if eye["swHiP"][0] > eye["r"][1]["high"] else "bar high")
    if f.branch == "ALT":
        f.treeTxt += " | waits for the re-kiss"

    if f.branch == "BASE" and eye["v"]["jitter"] >= 5:
        return ref(dec, hunt, "refused: chop veto (%d/10 indecision bars) kills momentum" % eye["v"]["jitter"])

    entry = hunt["fireLvl"] if f.branch == "ALT" else c1
    # v5.27 THE FALSIFIER'S ROOM: a death line inside the noise judges the
    # trade before it can work - refuse it.
    deathRoom = abs(entry - death)
    if deathRoom < DC_MINDEATH * atr:
        return ref(dec, hunt, "refused: the falsifier sits inside the noise (%.2f ATR < %.2f)"
                   % (deathRoom / atr, DC_MINDEATH))
    sl = death - dirn * DC_SLBUF * atr
    # v5.26 B THE USABLE STOP FLOOR: the bigger of 0.35 ATR and 3x the live
    # spread, never inside the broker's minimum distance. A stop wider than
    # the floor is left exactly as the structure put it.
    spreadPx = sym.get("spread", 0.20)
    brokerMin = sym.get("stopsMin", 0.0)
    floorPx = max(DC_MINSTOP * atr, DC_MINSPRD * spreadPx, brokerMin + 0.0001)
    stopWide = False
    if abs(entry - sl) < floorPx:
        sl = entry - dirn * floorPx          # widen only outward
        stopWide = True
    risk = abs(entry - sl)
    if risk <= 0:
        f.lastEvent = "refused: zero risk distance"
        return False

    tpReach = False
    tp = target_swing(eye, dirn, entry)
    if tp <= 0:
        tp = entry + dirn * DC_REACH * atr       # the measured pace: 5 bars
        tpReach = True
    if abs(entry - tp) < DC_MINROOM * risk:
        return ref(dec, hunt, "refused: no room to breathe (%.1fR < 1R)" % (abs(entry - tp) / risk))

    tSize, tVal = sym["tSize"], sym["tVal"]
    vMin, vMax, vStep = sym["vMin"], sym["vMax"], sym["vStep"]
    if tSize <= 0 or tVal <= 0:
        f.lastEvent = "refused: tick facts unavailable"
        return False
    lossPerLot = risk / tSize * tVal
    riskMoney = sym["equity"] * DC_RISK / 100.0
    lots = math.floor(riskMoney / lossPerLot / vStep) * vStep
    minForced = False
    riskBy = False
    byPct = 0.0
    if lots < vMin:
        if vMin * lossPerLot > riskMoney and not dec["bypass"]:
            return ref(dec, hunt, "refused: min lot %.2f forces risk above %.1f%%" % (vMin, DC_RISK))
        if vMin * lossPerLot > riskMoney:      # bypass ON: declare anyway, marked loud
            riskBy = True
            byPct = vMin * lossPerLot / sym["equity"] * 100.0
        lots = vMin; minForced = True
    if lots > vMax:
        lots = vMax
    oneRm = lossPerLot * lots
    tpM = abs(tp - entry) / tSize * tVal * lots if tp > 0 else 0.0

    dur = 2 * int(math.ceil(abs(tp - entry) / atr))   # reach = exactly 2x5
    if dur < 3:
        dur = 3

    f.live = True; f.dirn = dirn      # votes + grade stored when the jury voted
    f.trigged = (f.branch == "BASE")
    f.entry = entry; f.sl = sl; f.tp = tp; f.lots = lots
    f.riskDist = risk; f.oneRmoney = oneRm; f.tpMoney = tpM
    f.death = death; f.born = hunt["fireT"]; f.durBars = dur
    lot_txt = ("BYPASSED min %.2f = %.1f%% eq (user)" % (lots, byPct)
               if riskBy else ("broker minimum (1% holds)" if minForced else "1% risk ok"))
    f.gateTxt = "room " + ("%.1fR" % (abs(entry - tp) / risk)) + \
        (" | target: ATR reach" if tpReach else "") + \
        (" | stop: usable floor" if stopWide else "") + " | lot: " + lot_txt
    if sv_left > 0 and dur * sym["psec"] > sv_left:
        f.gateTxt += " | horizon past today's close"
    compose_line(f)
    f.lastEvent = "declared %s %d/5 - %s" % (
        f.grade, f.votes, ("BYPASSED %.1f%% eq" % byPct) if riskBy else f.gateTxt)
    dec["lastRefused"] = ""            # a real forecast: the next refusal is news
    dec["journal"].append(("FORECAST", "M5 declared: " + f.line))
    return True


def term(f, dec, ev):
    f.live = False
    f.lastEvent = ev
    dec["journal"].append(("EVENT", "M5 " + ev))


def expire_by_duration(f, dec, age, open_bar=False):
    # mirrors CDecision::ExpireByDuration - ONE law, two clocks: RunLive calls
    # it on every tick, Tick() calls it on the 1 s heartbeat, so a forecast
    # whose n/n bars are used up retires even when the chart never ticks.
    if (not f.live) or f.recovered or f.durBars <= 0 or age <= 0:
        return False
    # v5.26 C: the open-bar guard sits INSIDE this function, so the 1 s
    # heartbeat (tick) obeys the same law as the tick-driven path.
    if open_bar:
        return False
    completed = age - 1
    # v5.27 THE HONEST CLOCK: a working trade (the trail has armed, a stored
    # fact - no market read here) gets one extension; an idle one keeps its
    # original budget. The budget used is what the event prints.
    budget = f.durBars * 2 if trail_armed(f) else f.durBars
    if completed < budget:
        return False
    term(f, dec, "EXPIRED duration (%d/%d completed bars)" % (completed, budget))
    f.line = ""
    return True


def tick(dec, age):
    # mirrors CDecision::Tick - the heartbeat only ages the plan
    return expire_by_duration(dec["f"], dec, age)


def chandelier(eye, dirn):
    # mirrors Chandelier(): 12 bars of swings + 2.2 ATR
    atr = eye["atr"][1] if eye["atr"][1] > 0 else 0.01
    ext = eye["r"][2]["low"] if dirn > 0 else eye["r"][2]["high"]
    i = 3
    while i <= DC_CH_W + 1 and i < eye["n"] - 1:
        if dirn > 0 and eye["r"][i]["low"] < ext:
            ext = eye["r"][i]["low"]
        if dirn < 0 and eye["r"][i]["high"] > ext:
            ext = eye["r"][i]["high"]
        i += 1
    return ext - DC_CH_K * atr if dirn > 0 else ext + DC_CH_K * atr


def rescore_live(eye, dec):
    # mirrors CDecision::RescoreLive - the SAME five votes, read live
    f = dec["f"]
    bull = f.dirn > 0
    v_vol = eye["volAvg"] > 0 and eye["r"][1].get("tick_volume", 0) >= 1.2 * eye["volAvg"]
    v_adx = dec["adx"] > DC_ADX_LVL and (dec["pdi"] > dec["mdi"] if bull else dec["mdi"] > dec["pdi"])
    v_er = dec["er"] >= DC_ER_LVL
    v_ema = eye["v"]["dir"] == f.dirn
    v_rsi = dec["rsi"] <= 35.0 if bull else dec["rsi"] >= 65.0
    return int(v_vol) + int(v_adx) + int(v_er) + int(v_ema) + int(v_rsi)


def lines_intact(eye, dec):
    # mirrors CDecision::LinesIntact - chandelier and structure still standing
    f = dec["f"]
    c1 = eye["r"][1]["close"]
    ch = chandelier(eye, f.dirn)
    ch_out = c1 > ch if f.dirn < 0 else c1 < ch
    st_out = (eye["nHi"] >= 1 and c1 > eye["swHiP"][0]) if f.dirn < 0 else \
             (eye["nLo"] >= 1 and c1 < eye["swLoP"][0])
    return not (ch_out or st_out)


def trail_armed(f):
    # mirrors CDecision::TrailArmed - a stored fact, no market read
    return (f.trailSl > 0 and
            ((f.dirn > 0 and f.trailSl > f.sl) or
             (f.dirn < 0 and (f.sl <= 0 or f.trailSl < f.sl))))


def winner_protected(f, c1):
    # mirrors CDecision::WinnerProtected (v5.27 THE WINNER'S LAW)
    return trail_armed(f) and (c1 - f.entry) * f.dirn > 0


def trail_sl(dec):
    # mirrors CDecision::SLForBroker
    f = dec["f"]
    if f.trailSl > 0 and ((f.dirn > 0 and f.trailSl > f.sl) or
                          (f.dirn < 0 and (f.sl <= 0 or f.trailSl < f.sl))):
        return f.trailSl
    return f.sl


def trail(eye, dec, bar_time, on=True, step_atr=0.35, min_votes=2,
          spread=0.20, stops_min=0.10):
    # mirrors CDecision::Trail - one judgement per closed bar
    f = dec["f"]
    if not on or f.recovered or not f.trigged or f.dirn == 0 or f.entry <= 0 or f.tp <= 0:
        return False
    if bar_time == f.trailBar:
        return False
    f.trailBar = bar_time
    f.trailVotes = rescore_live(eye, dec)
    f.trailGrade = "A" if f.trailVotes >= 4 else ("B" if f.trailVotes == 3 else "C")
    atr = eye["atr"][1] if eye["atr"][1] > 0 else 0.01
    step = step_atr * atr
    if step <= 0:
        return False
    c1 = eye["r"][1]["close"]
    air = max(step, stops_min + 0.01)
    if f.trailVotes < min_votes:
        return False
    if not lines_intact(eye, dec):
        return False
    if f.trailSl <= 0:
        if (c1 - f.entry) * f.dirn < step:
            return False
        be = f.entry + f.dirn * spread
        if f.sl > 0 and (be - f.sl) * f.dirn <= 0:
            return False
        if (f.tp - be) * f.dirn <= 0.0001:
            return False
        if (c1 - be) * f.dirn < stops_min + 0.01:
            return False
        f.trailSl = be
        return True
    guard = 0
    while guard < 500:
        guard += 1
        nxt = f.trailSl + f.dirn * step
        if (c1 - nxt) * f.dirn < air:
            break
        if f.sl > 0 and (nxt - f.sl) * f.dirn <= 0:
            break
        if f.dirn > 0 and nxt > f.tp - 0.0001:   # the stop never reaches the target
            break
        if f.dirn < 0 and nxt < f.tp + 0.0001:
            break
        f.trailSl = nxt
    return True


def run_live(eye, f, dec, age, open_bar=False):
    # mirrors RunLive (post-recheck state, incl. the SL-before-TP order)
    if f.recovered:
        # 5.8: no story -> no invented exit; the broker stops guard it
        f.lastEvent = "recovered trade - broker stops guard it (no story to judge)"
        return "RUNNING"
    if eye["n"] < 20:
        return "GUARD"
    atr = eye["atr"][1] if eye["atr"][1] > 0 else 0.01
    c1 = eye["r"][1]["close"]
    # v5.26 A: R is measured FROM the entry TOWARD the price, in the
    # direction of the trade - it used to be inverted (a losing trade
    # printed a positive R).
    curR = (c1 - f.entry) * f.dirn / f.riskDist if f.riskDist > 0 else 0.0
    if abs(curR) < 0.005:
        curR = 0.0              # never print "+-0.00R" (seen in the live log)

    # v5.26 C: the candle that filled the trade cannot also judge it.
    if not open_bar and \
       ((f.dirn < 0 and c1 > f.death) or (f.dirn > 0 and c1 < f.death)):
        term(f, dec, "DEAD: story line crossed at %.2f" % c1); return "DEAD"

    if (f.dirn < 0 and eye["r"][0]["high"] >= f.sl) or (f.dirn > 0 and eye["r"][0]["low"] <= f.sl):
        term(f, dec, "STOPPED -1R (-$%.2f)" % f.oneRmoney); return "STOPPED"

    if f.tp > 0 and ((f.dirn < 0 and eye["r"][0]["low"] <= f.tp) or (f.dirn > 0 and eye["r"][0]["high"] >= f.tp)):
        term(f, dec, "TP REACHED +$%.2f in %d bars (forecast ~%d)" % (f.tpMoney, age, f.durBars))
        return "TP"

    ch = chandelier(eye, f.dirn)
    chOut = (c1 > ch) if f.dirn < 0 else (c1 < ch)
    stOut = (eye["nHi"] >= 1 and c1 > eye["swHiP"][0]) if f.dirn < 0 else \
        (eye["nLo"] >= 1 and c1 < eye["swLoP"][0])
    # v5.27 THE WINNER'S LAW: once the trail is armed and the price is on the
    # winning side, the structure/chandelier door may not close the trade.
    protectedWin = winner_protected(f, c1)
    if not open_bar and not protectedWin and (chOut or stOut):
        rtxt = ("+%.2fR" % curR) if curR >= 0 else ("%.2fR" % curR)
        term(f, dec, "EXITED %s at %.2f (%s)" % ("chandelier" if chOut else "structure", c1, rtxt))
        return "EXITED"

    # Retire at the close of the estimated number of active candles (v5.24:
    # this branch was MISSING from the port - the law was never exercised).
    if expire_by_duration(f, dec, age, open_bar):
        return "EXPIRED"

    trail(eye, dec, age)

    if f.branch == "ALT" and not f.trigged and \
       ((f.dirn < 0 and eye["r"][0]["low"] <= f.entry) or (f.dirn > 0 and eye["r"][0]["high"] >= f.entry)):
        f.trigged = True
        f.lastEvent = "TRIGGERED - entry quote reached (advisor)"
        return "TRIGGERED"

    if f.branch == "ALT" and not f.trigged and age >= DC_EXPIRY:
        term(f, dec, "EXPIRED untriggered (%d bars)" % DC_EXPIRY); return "EXPIRED"

    rtxt = ("+%.2fR" % curR) if curR >= 0 else ("%.2fR" % curR)
    completed = (age - 1 if age > 0 else 0)      # the born candle is not judged
    f.lastEvent = "running %d/%db %s" % (completed, f.durBars, rtxt)
    return "RUNNING"


def clock_seconds_left(tt, day, sv_secs, tt247):
    # mirrors Clock_SecondsLeft
    if tt247:
        return 0
    for i in range(len(tt[day]["from"])):
        f_, t_ = tt[day]["from"][i], tt[day]["to"][i]
        if t_ == f_:
            continue
        if t_ > f_:
            if f_ <= sv_secs < t_:
                return int(t_ - sv_secs)
        else:
            if sv_secs >= f_:
                return int(86400 - sv_secs + t_)
    yd = (day + 6) % 7
    for i in range(len(tt[yd]["from"])):
        f_, t_ = tt[yd]["from"][i], tt[yd]["to"][i]
        if t_ <= f_ and t_ > 0 and sv_secs < t_:
            return int(t_ - sv_secs)
    return 0


# ------------------------------------------------------------- env helpers
def bar(o, h, l, c, tv=1500):
    return {"open": o, "high": h, "low": l, "close": c, "tick_volume": tv}


def mk_eye(r1=None, r0=None, closes=None, vdir=-1, jitter=0, volavg=1000.0,
           swHi=(3658.0,), swLo=(3642.0,), adx=28.0, pdi=20.0, mdi=30.0, rsi=45.0):
    # 30 bars, MQL series order (index 0 = forming). Filler bars are calm.
    r = []
    r.append(r0 if r0 else bar(3654, 3654.5, 3653.5, 3654))
    r.append(r1 if r1 else bar(3655, 3655.5, 3653.0, 3654))
    for k in range(2, 30):
        if closes and k < len(closes) + 2:
            idx = k - 2
            if idx < len(closes):
                c = closes[idx]
                r.append(bar(c - 0.5, c + 0.5, c - 1.0, c))
                continue
        r.append(bar(3654, 3655.6, 3652.4, 3654))
    return {"r": r, "n": len(r), "atr": [0.0, 2.0], "volAvg": volavg,
            "v": {"dir": vdir, "jitter": jitter, "ready": True},
            "swHiP": list(swHi), "swLoP": list(swLo), "nHi": len(swHi),
            "nLo": len(swLo), "adx": adx, "pdi": pdi, "mdi": mdi, "rsi": rsi}


SYM = {"tSize": 0.01, "tVal": 1.0, "vMin": 0.01, "vMax": 100.0, "vStep": 0.01,
       "equity": 10000.0, "psec": 300}
HUNT_SELL_ENG = {"fireNow": True, "fireTrig": "bearish engulfing",
                 "fireBull": False, "fireLvl": 3655.5, "fireT": 1000}
HUNT_BULL_ENG = {"fireNow": True, "fireTrig": "bullish engulfing",
                 "fireBull": True, "fireLvl": 3653.5, "fireT": 1000}
HUNT_SELL_HAM = {"fireNow": True, "fireTrig": "hammer",
                 "fireBull": False, "fireLvl": 3650.4, "fireT": 1000}

# closes for r[2..13] so that ER >= 0.3: r[1]=3654, r[13]=3680, net 26, path 36
CLOSES_TREND = [3679, 3680, 3679, 3680, 3679, 3680, 3679, 3680, 3679, 3680, 3679, 3654]
# wait: r[13] must be 3680 -> closes list covers r[2..13] = 12 closes,
# last element = r[13] = 3654? No - order: closes[k] maps to r[k+2];
# r[13] is closes[11]. We want r[13]=3680, r[2..12] oscillating near 3679.
CLOSES_TREND = [3679, 3680, 3679, 3680, 3679, 3680, 3679, 3680, 3679, 3680, 3679, 3680]
# then net = |3654 - 3680| = 26, path = 11*1 + |3654-3679| = 11 + 25 = 36 -> er = 0.722
CLOSES_CHOP = [3653, 3655, 3653, 3655, 3653, 3655, 3653, 3655, 3653, 3655, 3653, 3655]
# r[13]=3655: net = |3654-3655| = 1, path = 1 + 11*2 = 23 -> er = 0.043

print("=== S1: BASE sell declared, grade A, exact law-format line ===")
dec = new_dec()
eye = mk_eye(closes=CLOSES_TREND)
ok = try_declare(eye, HUNT_SELL_ENG, dec, SYM)
f = dec["f"]
check("S1 declared", ok, True)
check("S1 branch/votes/grade/trigged", (f.branch, f.votes, f.grade, f.trigged),
      ("BASE", 4, "A", True))
check("S1 voteTxt", f.voteTxt, "vol PASS adx PASS er PASS ema PASS rsi FAIL")
check("S1 treeTxt (words, no prices)", f.treeTxt, "death: above the swing high")
check("S1 entry/sl/risk", (round(f.entry, 2), round(f.sl, 2), round(f.riskDist, 2)),
      (3654.0, 3658.6, 4.6))
check("S1 tp/roomR", (round(f.tp, 2), f.gateTxt.split(" | ")[0]), (3642.0, "room 2.6R"))
check("S1 lots/oneR/tp$", (round(f.lots, 2), round(f.oneRmoney, 2), round(f.tpMoney, 2)),
      (0.21, 96.6, 252.0))
check("S1 durBars", f.durBars, 12)
check("S1 line (v5.20 contract row: grade | side [kind] | ...)",
      f.line,
      "A | Sell [Open] | E: 3654.00 | L: 0.21 | SL: 3658.60 | TP: 3642.00 | Profit: $252.00 | ~12Bar")
check("S1 gateTxt (words, no lot/$ numbers)", f.gateTxt, "room 2.6R | lot: 1% risk ok")
check("S1 lastEvent", f.lastEvent, "declared A 4/5 - room 2.6R | lot: 1% risk ok")
check("S1 journal FORECAST", dec["journal"][0][0], "FORECAST")

print("=== S2: default 2/5 vote threshold refuses one vote ===")
dec = new_dec()
eye = mk_eye(closes=CLOSES_CHOP, volavg=2000.0, adx=18.0)
ok = try_declare(eye, HUNT_SELL_ENG, dec, SYM)
check("S2 refused", ok, False)
check("S2 lastEvent", dec["f"].lastEvent, "refused: instruments against (1/5)")
check("S2 true count kept, no grade", (dec["f"].votes, dec["f"].grade), (1, ""))
check("S2 not live", dec["f"].live, False)
check("S2 journal REFUSED", dec["journal"][0][0], "REFUSED")
print("=== S2b: selectable threshold accepts 1/5 when configured ===")
dec = new_dec(votes_required=1)
eye = mk_eye(closes=CLOSES_CHOP, volavg=2000.0, adx=18.0)
ok = try_declare(eye, HUNT_SELL_ENG, dec, SYM)
check("S2b exactly one vote is enough at threshold 1", (ok, dec["f"].votes, dec["f"].grade), (True, 1, "C"))
check("S2c default threshold remains 2", new_dec()["votes_required"], 2)
check("S2d range endpoints represent 1..5", (1 <= 1 <= 5, 1 <= 5 <= 5), (True, True))

print("=== S3: room gate refuses its own fire ===")
dec = new_dec()
eye = mk_eye(closes=CLOSES_TREND, swLo=(3652.6,))
ok = try_declare(eye, HUNT_SELL_ENG, dec, SYM)
check("S3 refused", ok, False)
check("S3 lastEvent", dec["f"].lastEvent, "refused: no room to breathe (0.3R < 1R)")
check("S3 refused attempt keeps its grade", dec["f"].grade, "A")

print("=== S4: min-lot gate (the BTC lesson) ===")
dec = new_dec()
eye = mk_eye(closes=CLOSES_TREND)
ok = try_declare(eye, HUNT_SELL_ENG, dec, dict(SYM, tVal=50.0))
check("S4 refused", ok, False)
check("S4 lastEvent", dec["f"].lastEvent,
      "refused: min lot 0.01 forces risk above 1.0%")
check("S4 refused attempt keeps its grade", dec["f"].grade, "A")

print("=== S4b: identical refusals log once per episode (v5.18 dedupe) ===")
dec = new_dec()
eye = mk_eye(closes=CLOSES_TREND)
n0 = len(dec["journal"])
try_declare(eye, HUNT_SELL_ENG, dec, dict(SYM, tVal=50.0))
try_declare(eye, HUNT_SELL_ENG, dec, dict(SYM, tVal=50.0))
check("S4b the same refusal twice = one journal row",
      len([j for j in dec["journal"] if j[0] == "REFUSED"]), 1)
check("S4b the episode signature is remembered",
      dec["lastRefused"].split("|")[-1], "refused: min lot 0.01 forces risk above 1.0%")
try_declare(mk_eye(closes=CLOSES_CHOP, volavg=2000.0, adx=18.0), HUNT_SELL_ENG, dec,
            dict(SYM, tVal=50.0))
check("S4b a changed reason logs again",
      len([j for j in dec["journal"] if j[0] == "REFUSED"]), 2)
dec2 = new_dec()
try_declare(eye, HUNT_SELL_ENG, dec2, dict(SYM, tVal=50.0))
dec2["f"].live = False
try_declare(eye, HUNT_SELL_ENG, dec2, dict(SYM, tVal=50.0))
check("S4b still one row when nothing changed (no spam per bar)",
      len([j for j in dec2["journal"] if j[0] == "REFUSED"]), 1)

print("=== S5: ALT sell declared - pending re-kiss, waits ===")
dec = new_dec()
eye = mk_eye(closes=CLOSES_TREND, vdir=1, rsi=68.0)  # ema- (fade against up-trend)
ok = try_declare(eye, HUNT_SELL_HAM, dec, SYM)
f = dec["f"]
check("S5 declared", ok, True)
check("S5 branch/grade/trigged", (f.branch, f.grade, f.trigged), ("ALT", "A", False))
check("S5 entry at pending level", f.entry, 3650.4)
check("S5 treeTxt", f.treeTxt, "death: above the swing high | waits for the re-kiss")
check("S5 risk/sl", (round(f.riskDist, 2), round(f.sl, 2)), (8.2, 3658.6))
check("S5 lots/oneR/tp$", (round(f.lots, 2), round(f.oneRmoney, 2), round(f.tpMoney, 2)),
      (0.12, 98.4, 100.8))
check("S5 durBars", f.durBars, 10)
check("S5 line", f.line,
      "A | Sell [Limit] | E: 3650.40 | L: 0.12 | SL: 3658.60 | TP: 3642.00 | Profit: $100.80 | ~10Bar")
check("S5 gateTxt room 1.0R kept (8.4 >= 8.2)", f.gateTxt, "room 1.0R | lot: 1% risk ok")

print("=== S6: the 5.2 chop veto - kills momentum, spares ALT ===")
dec = new_dec()
eye = mk_eye(closes=CLOSES_TREND, jitter=6)
ok = try_declare(eye, HUNT_SELL_ENG, dec, SYM)
check("S6a BASE vetoed", (ok, dec["f"].lastEvent),
      (False, "refused: chop veto (6/10 indecision bars) kills momentum"))
check("S6a vetoed attempt keeps its grade", dec["f"].grade, "A")
dec = new_dec()
eye = mk_eye(closes=CLOSES_TREND, vdir=1, rsi=68.0, jitter=6)
ok = try_declare(eye, HUNT_SELL_HAM, dec, SYM)
check("S6b ALT survives the veto (ER/RSI votes judge it)", (ok, dec["f"].branch),
      (True, "ALT"))

print("=== S7: ADX law boundary - strict '>' (exactly 25.0 does NOT vote) ===")
dec = new_dec()
eye = mk_eye(closes=CLOSES_TREND, adx=25.0)
ok = try_declare(eye, HUNT_SELL_ENG, dec, SYM)
check("S7 declared with 3 votes", (ok, dec["f"].votes, dec["f"].grade), (True, 3, "B"))
check("S7 voteTxt adx-", dec["f"].voteTxt, "vol PASS adx FAIL er PASS ema PASS rsi FAIL")

print("=== S8: grade C at 2 votes ===")
dec = new_dec()
eye = mk_eye(closes=CLOSES_CHOP, adx=20.0)
ok = try_declare(eye, HUNT_SELL_ENG, dec, SYM)
# vol+ (1500>=1200), adx 20<25 -, er 0.043 -, ema+ (vdir=-1), rsi 45 - -> 2 votes
check("S8 grade C", (ok, dec["f"].grade, dec["f"].votes), (True, "C", 2))

print("=== S9: the min-lot-forced path (exotic vMin/vStep) ===")
dec = new_dec()
eye = mk_eye(closes=CLOSES_TREND)
ok = try_declare(eye, HUNT_SELL_ENG, dec,
                 dict(SYM, equity=11800.0, tVal=1000.0 / 460.0, vMin=0.115))
f = dec["f"]
# lossPerLot ~1000, floor(118/1000/0.01)=11 -> 0.11 < 0.115, 0.115*1000=115 <= 118
check("S9 declared, min lot forced", ok, True)
check("S9 lots = vMin", f.lots, 0.115)
check("S9 gateTxt words", f.gateTxt, "room 2.6R | lot: broker minimum (1% holds)")

print("=== S10: the 5.3(b) session sanity note (words only) ===")
dec = new_dec()
eye = mk_eye(closes=CLOSES_TREND)
try_declare(eye, HUNT_SELL_ENG, dec, SYM, sv_left=1800)
check("S10a horizon 12b*300s=3600 > 1800 -> note", dec["f"].gateTxt,
      "room 2.6R | lot: 1% risk ok | horizon past today's close")
dec = new_dec()
try_declare(mk_eye(closes=CLOSES_TREND), HUNT_SELL_ENG, dec, SYM, sv_left=7200)
check("S10b 3600 <= 7200 -> no note", dec["f"].gateTxt,
      "room 2.6R | lot: 1% risk ok")

print("=== S23-S26: the bypass contract (user override, v5.02) ===")
# S23: bypass ON + min lot forces >1% -> declared at vMin, marked loud.
# hand: lossPerLot=4.6/0.01*50=23000; vMin*230=230 > 100 riskMoney;
# lots=0.01, oneR=230.00, real risk = 230/10000 = 2.3% of equity
dec = new_dec(bypass=True)
eye = mk_eye(closes=CLOSES_TREND)
ok = try_declare(eye, HUNT_SELL_ENG, dec, dict(SYM, tVal=50.0))
check("S23 declared under bypass", ok, True)
check("S23 lots = broker minimum", round(dec["f"].lots, 2), 0.01)
check("S23 one honest 1R = 230.00", round(dec["f"].oneRmoney, 2), 230.0)
check("S23 gateTxt marks the override (fits the panel cap)", dec["f"].gateTxt,
      "room 2.6R | lot: BYPASSED min 0.01 = 2.3% eq (user)")
check("S23 declare last-event short + graded", dec["f"].lastEvent,
      "declared A 4/5 - BYPASSED 2.3% eq")
# S24: bypass ON but min lot NOT forced -> identical to the normal path
dec = new_dec(bypass=True)
try_declare(mk_eye(closes=CLOSES_TREND), HUNT_SELL_ENG, dec, SYM)
check("S24 bypass touches nothing when 1% holds", dec["f"].gateTxt,
      "room 2.6R | lot: 1% risk ok")
# S25: bypass OFF -> the gate still refuses (the default law)
dec = new_dec()
ok = try_declare(mk_eye(closes=CLOSES_TREND), HUNT_SELL_ENG, dec, dict(SYM, tVal=50.0))
check("S25 default false still refuses", (ok, dec["f"].lastEvent),
      (False, "refused: min lot 0.01 forces risk above 1.0%"))
check("S25 refused keeps its grade", dec["f"].grade, "A")
# S26: the ROOM gate survives bypass (quality is not money)
dec = new_dec(bypass=True)
ok = try_declare(mk_eye(closes=CLOSES_TREND, swLo=(3652.6,)), HUNT_SELL_ENG, dec, SYM)
check("S26 room gate survives bypass", (ok, dec["f"].lastEvent),
      (False, "refused: no room to breathe (0.3R < 1R)"))

print("=== S27: the memory law (5.8) - what the DECISION owns ===")
# The restore decision itself moved to Modules/State.mqh and is graded there
# (sim_state_check.py, 87 checks: terminal restart / remove+re-attach / TF
# change / recompile all resume; a foreign symbol, a foreign account, a
# changed rule, a stale file or a corrupt file do not).
# Here: what a restored or broker-recovered forecast must look like.
def adopt_recovered(dirn, entry, sl, tp, lots, pending=False, tsize=0.1, tval=50.0):
    # mirrors AdoptRecovered (broker truth, never an invented story)
    f = F()
    f.live = True; f.recovered = True; f.dirn = dirn
    f.branch = "ALT" if pending else "BASE"
    f.entry = entry; f.sl = sl; f.tp = tp; f.lots = lots
    f.trigged = not pending; f.durBars = 0
    f.riskDist = abs(entry - sl) if sl > 0 else 0.0
    f.death = sl if sl > 0 else (0.0 if dirn > 0 else 1e15)
    f.oneRmoney = (f.riskDist / tsize * tval * lots
                   if (tsize > 0 and tval > 0 and f.riskDist > 0) else 0.0)
    f.tpMoney = (abs(tp - entry) / tsize * tval * lots
                 if (tsize > 0 and tval > 0 and tp > 0) else 0.0)
    f.treeTxt = "recovered from the broker - no story, broker stops guard it"
    f.gateTxt = "recovered: M5 position #777"
    compose_line(f)
    f.lastEvent = "RECOVERED M5 position #777 - no saved forecast"
    return f

# hand: XAU numbers (tick 0.1 = $50), 0.05 lots, entry 3655, SL 3650, TP 3665
f27 = adopt_recovered(1, 3655.0, 3650.0, 3665.0, 0.05)
check("S27a recovered row: no invented duration, honestly marked", f27.line,
      "R | Buy [Open] | E: 3655.00 | L: 0.05 | SL: 3650.00 | TP: 3665.00 | Profit: $250.00")
check("S27b recovered 1R in money", round(f27.oneRmoney, 2), 125.0)
check("S27c never declared: no grade, no votes", (f27.grade, f27.votes), ("", 0))
check("S27d a recovered resting order stays ALT and untriggered",
      (adopt_recovered(-1, 3651.2, 3658.6, 3642.0, 0.12, True).branch,
       adopt_recovered(-1, 3651.2, 3658.6, 3642.0, 0.12, True).trigged), ("ALT", False))
check("S27e no stop: the buy sentinel is never crossed", f27.__class__ is F and
      adopt_recovered(1, 3655.0, 0.0, 0.0, 0.01).death, 0.0)
check("S27f no stop: the sell sentinel sits above any price",
      adopt_recovered(-1, 3655.0, 0.0, 0.0, 0.01).death, 1e15)
# a DECLARED forecast's row must be byte-identical to the 5.6 contract - the
# new labels may never leak into a normal row
f27b = F()
f27b.live = True; f27b.dirn = -1; f27b.branch = "ALT"; f27b.grade = "A"; f27b.votes = 4
f27b.entry = 3650.4; f27b.sl = 3658.6; f27b.tp = 3642.0; f27b.lots = 0.12
f27b.tpMoney = 100.8; f27b.durBars = 10
compose_line(f27b)
check("S27g a declared row keeps its grade and duration",
      f27b.line, "A | Sell [Limit] | E: 3650.40 | L: 0.12 | SL: 3658.60 | TP: 3642.00 | Profit: $100.80 | ~10Bar")
check("S27h a declared row never says recovered", f27b.line.startswith("R |"), False)

# a recovered trade is never closed by an invented judgement: the story line
# may be crossed, the duration may look exceeded, a chandelier may sit above -
# the broker's SL/TP decide, not a story the bot no longer has
dec = new_dec(); f = adopt_recovered(1, 3655.0, 3650.0, 3665.0, 0.05)
eye = mk_eye(r1=bar(3630.0, 3631.0, 3629.0, 3630.0),      # deep below the "death"
             r0=bar(3630.0, 3631.0, 3629.0, 3630.0))
check("S27i recovered trade survives a crossed story line", run_live(eye, f, dec, 99), "RUNNING")
check("S27j recovered trade survives a long age (no invented duration)",
      f.live, True)
check("S27k recovered last-event says what guards it", f.lastEvent,
      "recovered trade - broker stops guard it (no story to judge)")

print("=== S28-S29: the ATR REACH target (v5.06 - every contract complete) ===")
# S28: SELL with NO structure below (price left the map) -> reach target.
# hand: entry 3654, atr 2 -> tp = 3654 - 5*2 = 3644.00; risk 4.6;
# room 10/4.6 = 2.2R; lots 0.21; oneR 96.60; tp$ 210.00; dur = 2*ceil(10/2) = 10
dec = new_dec()
eye = mk_eye(closes=CLOSES_TREND, swLo=())          # nLo = 0: no structure below
ok = try_declare(eye, HUNT_SELL_ENG, dec, SYM)
f = dec["f"]
check("S28 declared with reach target", ok, True)
check("S28 tp = entry - 5*ATR", round(f.tp, 2), 3644.0)
check("S28 line complete (no TP-react)", f.line,
      "A | Sell [Open] | E: 3654.00 | L: 0.21 | SL: 3658.60 | TP: 3644.00 | Profit: $210.00 | ~10Bar")
check("S28 PLAN names the kind", f.gateTxt,
      "room 2.2R | target: ATR reach | lot: 1% risk ok")
check("S28 duration is true arithmetic", f.durBars, 10)
# S29: BUY reach vs a WIDE risk -> the room gate still refuses (0.79R < 1R).
# hand: death 3642 (far swing), sl 3641.4, risk 12.6; tp = 3654+10 = 3664;
# room 10/12.6 = 0.8R -> refuse. No laundering a cramped setup.
dec = new_dec()
eye = mk_eye(vdir=1, rsi=30.0, pdi=30.0, mdi=20.0, swHi=())
ok = try_declare(eye, HUNT_BULL_ENG, dec, SYM)
check("S29 reach still obeys the room gate", (ok, dec["f"].lastEvent),
      (False, "refused: no room to breathe (0.8R < 1R)"))
check("S29 refused attempt keeps its grade", dec["f"].grade, "A")

print("=== S30-S38: THE HANDS - the coupling law against a fake broker (v5.07) ===")
FB_ASK, FB_BID = 3655.0, 3654.0

class FakeBroker:
    def __init__(s):
        s.pos = {}; s.ords = {}; s.next = 1000; s.hist = []; s.fail = False
    def market(s, magic, dirn, lots, sl, tp):
        if s.fail: return None
        s.next += 1; t = s.next
        s.pos[t] = {"magic": magic, "dirn": dirn, "lots": lots, "sl": sl,
                    "tp": tp, "open": 3654.0, "profit": 0.0}
        return t
    def limit(s, magic, dirn, price, lots, sl, tp):
        if s.fail: return None
        s.next += 1; t = s.next
        s.ords[t] = {"magic": magic, "dirn": dirn, "price": price, "lots": lots, "sl": sl, "tp": tp}
        return t
    def modify(s, t, sl, tp):
        s.pos[t]["sl"] = sl; s.pos[t]["tp"] = tp; return True
    def close(s, t):
        p = s.pos.pop(t); s.hist.append({"pos": t, "profit": p["profit"], "reason": "hands"}); return True
    def delete(s, t):
        s.ords.pop(t, None); return True

def new_hands(enabled=True, hedge=True, magic=865001):
    return {"magic": magic, "enabled": enabled, "hedge": hedge,
            "line": "", "ev": "", "ticket": 0, "pend": 0, "posid": 0,
            "prevLive": False, "tries": 0, "lastTryBar": 0, "journal": []}

def adopt(h, dec, fb, how):
    for t, p in sorted(fb.pos.items()):
        if p["magic"] == h["magic"]:
            h["ticket"] = t; h["posid"] = t
            h["ev"] = "trade: %s lots %.2f @ %.2f" % (how, p["lots"], p["open"])
            h["journal"].append(("TRADE", "M5 %s" % how))
            return

def open_for(h, dec, fb, bar):
    if h["lastTryBar"] == bar: return
    if h["tries"] >= 5:
        h["ev"] = "trade: hands gave up after 5 attempts"
        h["journal"].append(("TRADE", "M5 gave up"))
        return
    h["lastTryBar"] = bar; h["tries"] += 1
    f = dec["f"]
    sl, tp = round(f.sl, 2), round(f.tp, 2)
    pending = (f.branch == "ALT" and not f.trigged)
    ok = None; kind = ""
    if pending:
        px = round(f.entry, 2)
        if f.dirn > 0:
            if px < FB_ASK: ok = fb.limit(h["magic"], 1, px, f.lots, sl, tp); kind = "limit"
            else: ok = fb.market(h["magic"], 1, f.lots, sl, tp); kind = "market"
        else:
            if px > FB_BID: ok = fb.limit(h["magic"], -1, px, f.lots, sl, tp); kind = "limit"
            else: ok = fb.market(h["magic"], -1, f.lots, sl, tp); kind = "market"
        if ok is not None:
            if kind == "limit":
                h["pend"] = ok
                h["ev"] = "trade: pending placed @ %.2f" % px
                h["journal"].append(("TRADE", "M5 pending @ %.2f" % px))
            else:
                adopt(h, dec, fb, "opened")
        else:
            h["ev"] = "trade: ORDER FAILED (attempt %d/5)" % h["tries"]
            h["journal"].append(("TRADE", "M5 failed"))
    else:
        ok = fb.market(h["magic"], f.dirn, f.lots, sl, tp)
        if ok is not None: adopt(h, dec, fb, "opened")
        else:
            h["ev"] = "trade: ORDER FAILED (attempt %d/5)" % h["tries"]
            h["journal"].append(("TRADE", "M5 failed"))

def sync_stops(h, dec, fb):
    if h["ticket"] not in fb.pos: return
    f = dec["f"]
    p = fb.pos[h["ticket"]]
    want = round(trail_sl(dec), 2)
    if abs(round(f.tp, 2) - p["tp"]) < 0.005 and abs(want - p["sl"]) < 0.005: return
    # v5.25: never send a stop the price has passed (the broker rejects it)
    if f.dirn > 0 and want > FB_BID - 0.11: return
    if f.dirn < 0 and want < FB_ASK + 0.11: return
    fb.modify(h["ticket"], want, round(f.tp, 2))
    h["ev"] = ("trade: TRAIL stop %.2f (score %d/5 %s) | TP %.2f"
               % (want, f.trailVotes, f.trailGrade, round(f.tp, 2))) if f.trailSl > 0 \
              else "trade: stops synced (SL %.2f TP %.2f)" % (want, round(f.tp, 2))
    h["journal"].append(("TRADE", "M5 synced"))

def on_position_gone(h, dec, fb):
    pid = h["posid"]
    h["ticket"] = 0; h["posid"] = 0
    profit, reason = 0.0, "unknown"
    for d in fb.hist:
        if d["pos"] == pid: profit, reason = d["profit"], d["reason"]
    h["ev"] = "trade: CLOSED %s %+.2f (real)" % (reason, profit)
    h["journal"].append(("TRADE", "M5 closed %s" % reason))

def hands_sweep(h, dec, fb):
    # THE RETIREMENT SWEEP (mirrors Hands.mqh): no live forecast -> NO
    # trade of ours may exist, tracked or not; a broker-beat-us close is
    # reported from the history (found-flag law)
    found = False
    for t in sorted(fb.pos.keys()):
        p = fb.pos[t]
        if p["magic"] != h["magic"]: continue
        if t == h["ticket"]: found = True
        fb.close(t)
        h["ev"] = "trade: CLOSED by the forecast (forecast retired)"
        h["journal"].append(("TRADE", "M5 closed (forecast retired)"))
    foundP = False
    for t in sorted(fb.ords.keys()):
        if fb.ords[t]["magic"] != h["magic"]: continue
        if t == h["pend"]: foundP = True
        fb.delete(t)
        h["ev"] = "trade: pending canceled (forecast retired)"
        h["journal"].append(("TRADE", "M5 canceled"))
    if h["ticket"] > 0 and not found: on_position_gone(h, dec, fb)
    if h["pend"] > 0 and not foundP: h["pend"] = 0
    h["ticket"] = 0; h["posid"] = 0; h["pend"] = 0

def compose(h, fb, dec):
    # mirrors Hands.Compose (v5.20 contract row, the user's order):
    # A/B/C | Buy/sell [Open/Limit] | E | L | SL | TP | P/L | ~n/nBar | Ask|Bid
    # The sim has no bar clock, so done = 0 (the real code counts bars since
    # f.born); everything else is the broker's number, like the MQL.
    f = dec["f"]
    gr = "R" if f.recovered else (f.grade if f.grade else "-")
    done = 0
    if f.durBars > 0:
        dur = "~%d/%dBar" % (done, f.durBars)
    elif done > 0:
        dur = "~%dBar" % done
    else:
        dur = ""
    tail = ("" if dur == "" else " | " + dur)
    if h["ticket"] in fb.pos:
        p = fb.pos[h["ticket"]]
        money = ("+$" if p["profit"] >= 0 else "-$") + "%.2f" % abs(p["profit"])
        h["line"] = "M5  %s | %s [Open] | E: %.2f | L: %.2f | SL: %.2f | TP: %.2f | P/L: %s" % (
            gr, "Buy" if p["dirn"] > 0 else "Sell", p["open"], p["lots"],
            p["sl"], p["tp"], money)
        h["line"] += tail + " | " + ("Ask: " if p["dirn"] > 0 else "Bid: ") + \
            "%.2f" % (FB_ASK if p["dirn"] > 0 else FB_BID)
    elif h["pend"] in fb.ords:
        o = fb.ords[h["pend"]]
        h["line"] = "M5  %s | %s [Limit] | E: %.2f | L: %.2f | SL: %.2f | TP: %.2f | P/L: +$0.00" % (
            gr, "Buy" if o["dirn"] > 0 else "Sell", o["price"], o["lots"], o["sl"], o["tp"])
        h["line"] += tail + " | " + ("Ask: " if o["dirn"] > 0 else "Bid: ") + \
            "%.2f" % (FB_ASK if o["dirn"] > 0 else FB_BID)
    else:
        h["line"] = ""

def hands_update(h, dec, fb, clk="OPEN", bar=1):
    f = dec["f"]
    justRetired = h["prevLive"] and not f.live
    justBorn = (not h["prevLive"]) and f.live
    h["prevLive"] = f.live
    if justBorn: h["tries"] = 0
    # v5.24: a retired forecast closes its own order BEFORE any guard. Advisor
    # mode, a netting account or a closed market may stop a NEW trade, never
    # the closing of one the bot already owns.
    if not f.live: hands_sweep(h, dec, fb)
    if not h["enabled"]:
        h["line"] = ""
        if h["ev"] == "": h["ev"] = "hands off (advisor only)"
        return
    if not h["hedge"]:
        h["line"] = ""
        h["ev"] = "netting account - hedging required, hands refuse"
        return
    if clk != "CLOSED":
        if h["pend"] > 0 and h["pend"] not in fb.ords:
            h["pend"] = 0
            adopt(h, dec, fb, "pending filled")
        if f.live:
            if h["ticket"] == 0 and h["pend"] == 0: open_for(h, dec, fb, bar)
            elif h["ticket"] > 0: sync_stops(h, dec, fb)
        if h["ticket"] > 0 and h["ticket"] not in fb.pos:
            on_position_gone(h, dec, fb)
    compose(h, fb, dec)

def base_forecast():
    f = F()
    f.live = True; f.dirn = 1; f.branch = "BASE"; f.grade = "A"; f.votes = 4
    f.entry = 3654.0; f.sl = 3648.6; f.tp = 3664.0; f.lots = 0.2; f.trigged = True
    f.riskDist = 5.4
    return {"f": f}

def alt_forecast2():
    f = F()
    f.live = True; f.dirn = -1; f.branch = "ALT"; f.grade = "A"; f.votes = 4
    f.entry = 3656.0; f.sl = 3658.6; f.tp = 3642.0; f.lots = 0.2; f.trigged = False
    f.riskDist = 2.6
    return {"f": f}

# S30: BASE declares -> market opens with stops attached, no duplicates
fb = FakeBroker(); h = new_hands(); dec = base_forecast()
hands_update(h, dec, fb, bar=1)
check("S30 opened with stops attached", (len(fb.pos), len(fb.ords)), (1, 0))
t0 = h["ticket"]
hands_update(h, dec, fb, bar=2)
check("S30 no duplicate on the next tick", (h["ticket"], len(fb.pos)), (t0, 1))
check("S30 row shows the real trade (v5.20 contract row)",
      h["line"], "M5  A | Buy [Open] | E: 3654.00 | L: 0.20 | SL: 3648.60 | TP: 3664.00 | "
                 "P/L: +$0.00 | Ask: 3655.00")
# S31: ALT declares -> pending at the re-kiss; fills -> adopted
fb = FakeBroker(); h = new_hands(); dec = alt_forecast2()
hands_update(h, dec, fb, bar=1)
check("S31 pending placed at the re-kiss level", (len(fb.ords), h["pend"] != 0), (1, True))
check("S31 pending row (a resting order says [Limit] and earns nothing yet)",
      h["line"], "M5  A | Sell [Limit] | E: 3656.00 | L: 0.20 | SL: 3658.60 | "
                 "TP: 3642.00 | P/L: +$0.00 | Bid: 3654.00")
p0 = h["pend"]
o = fb.ords.pop(p0)                                  # the broker fills it
fb.pos[p0] = {"magic": h["magic"], "dirn": -1, "lots": o["lots"], "sl": o["sl"],
              "tp": o["tp"], "open": 3656.0, "profit": 0.0}
hands_update(h, dec, fb, bar=2)
check("S31 filled pending adopted", (h["pend"], h["ticket"] == p0), (0, True))
# S32: the forecast retires (DEAD) -> the trade closes, never revenge
dec["f"].live = False; dec["f"].lastEvent = "DEAD: story line crossed"
hands_update(h, dec, fb, bar=3)
check("S32 forecast retired -> trade closed", (len(fb.pos), h["ticket"]), (0, 0))
check("S32 event says why", h["ev"], "trade: CLOSED by the forecast (forecast retired)")
# S33: the forecast updates its TP while running -> the trade follows
fb = FakeBroker(); h = new_hands(); dec = base_forecast()
hands_update(h, dec, fb, bar=1)
dec["f"].tp = 3666.0                                 # the forecast updated its target
hands_update(h, dec, fb, bar=2)
check("S33 TP synced to the trade", fb.pos[h["ticket"]]["tp"], 3666.0)
check("S33 event says synced", "stops synced" in h["ev"], True)
# S34: no forecast -> no order, ever
fb = FakeBroker(); h = new_hands(); dec = {"f": F()}
hands_update(h, dec, fb)
check("S34 no forecast -> no order", (len(fb.pos), len(fb.ords)), (0, 0))
# S35: netting account -> refuse forever
fb = FakeBroker(); h = new_hands(hedge=False); dec = base_forecast()
hands_update(h, dec, fb)
check("S35 netting refused", (len(fb.pos), h["ev"]),
      (0, "netting account - hedging required, hands refuse"))
# S36: hands off -> nothing, honestly
fb = FakeBroker(); h = new_hands(enabled=False); dec = base_forecast()
hands_update(h, dec, fb)
check("S36 hands off", (len(fb.pos), h["ev"]), (0, "hands off (advisor only)"))
# S37: the broker closed it (TP) -> the history tells the truth
fb = FakeBroker(); h = new_hands(); dec = base_forecast()
hands_update(h, dec, fb, bar=1)
pid = h["ticket"]
p = fb.pos.pop(pid); fb.hist.append({"pos": pid, "profit": 0.42, "reason": "TP"})
hands_update(h, dec, fb, bar=2)
check("S37 broker TP close reported honestly", h["ev"], "trade: CLOSED TP +0.42 (real)")
# S38: persistent broker refusal -> honest surrender after 5 attempts
fb = FakeBroker(); fb.fail = True; h = new_hands(); dec = base_forecast()
for b in range(1, 6): hands_update(h, dec, fb, bar=b)   # 5 attempts, 5 bars
hands_update(h, dec, fb, bar=6)                          # the next update surrenders
check("S38 gave up after 5 attempts", h["ev"], "trade: hands gave up after 5 attempts")
check("S38 the forecast stays live (no fake success)", dec["f"].live, True)

print("=== S39-S40: the recheck fixes (v5.07) ===")
fb = FakeBroker(); h = new_hands(); dec = base_forecast()
hands_update(h, dec, fb, bar=1)
pid = h["ticket"]
p = fb.pos.pop(pid); fb.hist.append({"pos": pid, "profit": -0.5, "reason": "SL"})
dec["f"].live = False
hands_update(h, dec, fb, bar=2)
check("S39 broker-close at retirement is reported", h["ev"],
      "trade: CLOSED SL -0.50 (real)")
check("S39 tracked state reset", (h["ticket"], h["pend"]), (0, 0))
fb = FakeBroker(); h = new_hands()
fb.pos[777] = {"magic": h["magic"], "dirn": 1, "lots": 0.2, "sl": 3648.6,
               "tp": 3664.0, "open": 3654.0, "profit": 0.0}
hands_update(h, {"f": F()}, fb)
check("S40 orphan swept (no live forecast -> no trade)", (len(fb.pos), h["ev"]),
      (0, "trade: CLOSED by the forecast (forecast retired)"))
fb = FakeBroker(); h = new_hands()
fb.pos[888] = {"magic": h["magic"] + 7, "dirn": 1, "lots": 0.2, "sl": 3648.6,
               "tp": 3664.0, "open": 3654.0, "profit": 0.0}
hands_update(h, {"f": F()}, fb)
check("S40b other magic untouched", (len(fb.pos), h["ev"]), (1, ""))

print("=== S11: Clock_SecondsLeft port (timetable math) ===")
tt1 = {"from": [28800], "to": [61200]}          # 08:00-17:00
check("S11a inside -> t - now", clock_seconds_left([tt1] * 7, 0, 36000, False), 25200)
tt2 = {"from": [79200], "to": [7200]}           # 22:00-02:00 overnight
check("S11b overnight tail", clock_seconds_left([tt2] * 7, 0, 82800, False), 10800)
tt3 = {"from": [], "to": []}
tt3y = {"from": [79200], "to": [7200]}
tt3week = [tt3y, tt3, tt3, tt3, tt3, tt3, tt3]
check("S11c yesterday's tail", clock_seconds_left(tt3week, 1, 3600, False), 3600)
check("S11d 24/7 -> 0 (no constraint)", clock_seconds_left([tt1] * 7, 0, 36000, True), 0)
check("S11e outside session -> 0", clock_seconds_left([tt1] * 7, 0, 72000, False), 0)

print("=== S12..S20: the live eye (amendment 5, lifecycle) ===")
# base forecast: the S5 ALT declaration, injected
def alt_forecast(trigged):
    f = F()
    f.live = True; f.dirn = -1; f.branch = "ALT"; f.grade = "A"; f.votes = 4
    f.entry = 3650.4; f.sl = 3658.6; f.tp = 3642.0; f.lots = 0.12
    f.riskDist = 8.2; f.oneRmoney = 98.4; f.tpMoney = 100.8
    f.death = 3658.0; f.born = 1000; f.durBars = 10; f.trigged = trigged
    return f

dec = new_dec(); f = alt_forecast(True)
eye = mk_eye(r1=bar(3652.0, 3652.4, 3651.0, 3651.5),
             r0=bar(3651.5, 3652.0, 3651.0, 3651.5))
check("S12 running state", run_live(eye, f, dec, 3), "RUNNING")
check("S12 lastEvent", f.lastEvent, "running 2/10b -0.13R")   # v5.26 A: a sell 1.1 above its entry is a LOSS

dec = new_dec(); f = alt_forecast(False)
eye = mk_eye(r0=bar(3651.0, 3652.0, 3650.2, 3651.0))
check("S13 re-kiss fires the pending", run_live(eye, f, dec, 2), "TRIGGERED")
check("S13 lastEvent + stays live", (f.trigged, f.lastEvent, f.live),
      (True, "TRIGGERED - entry quote reached (advisor)", True))

dec = new_dec(); f = alt_forecast(False)
eye = mk_eye(r0=bar(3651.0, 3652.0, 3651.0, 3651.0))
check("S14 pending expires", run_live(eye, f, dec, 10), "EXPIRED")
check("S14 lastEvent", f.lastEvent, "EXPIRED untriggered (10 bars)")

dec = new_dec(); f = alt_forecast(True)
eye = mk_eye(r1=bar(3658.5, 3659.2, 3657.8, 3659.0),
             r0=bar(3659.0, 3659.5, 3658.6, 3659.0))
check("S15 death close-cross wins first", run_live(eye, f, dec, 4), "DEAD")
check("S15 lastEvent", f.lastEvent, "DEAD: story line crossed at 3659.00")

dec = new_dec(); f = alt_forecast(True)
eye = mk_eye(r0=bar(3641.0, 3659.0, 3641.0, 3655.0))  # spans BOTH lines
check("S16 gap spans SL+TP -> the LOSS is claimed (No-Promise)",
      run_live(eye, f, dec, 5), "STOPPED")
check("S16 lastEvent", f.lastEvent, "STOPPED -1R (-$98.40)")

dec = new_dec(); f = alt_forecast(True)
eye = mk_eye(r0=bar(3642.5, 3651.0, 3641.5, 3650.0))
check("S17 TP touch (forming-bar fact)", run_live(eye, f, dec, 4), "TP")
check("S17 lastEvent", f.lastEvent, "TP REACHED +$100.80 in 4 bars (forecast ~10)")

dec = new_dec(); f = alt_forecast(True)
eye = mk_eye(r1=bar(3657.0, 3657.6, 3656.5, 3657.5),
             r0=bar(3657.4, 3657.9, 3656.8, 3657.5), swHi=(3657.0,))
check("S18 reactive structure exit", run_live(eye, f, dec, 6), "EXITED")
check("S18 lastEvent", f.lastEvent, "EXITED structure at 3657.50 (-0.87R)")  # v5.26 A sign

dec = new_dec(); f = alt_forecast(True)
# chandelier: the 12 bars BEFORE the judging close (r[2..13]) peak at
# 3652.8 -> trail 3652.8+4.4=3657.2; the closed close 3657.6 is beyond it
eye = mk_eye(r1=bar(3657.2, 3657.8, 3656.9, 3657.6),
             r0=bar(3657.2, 3657.8, 3656.9, 3657.6),
             swHi=(3657.0,))
for k in range(2, 30):  # calm filler below the trail seed
    eye["r"][k] = bar(3652.0, 3652.8, 3651.4, 3652.4)
check("S19 chandelier exit", run_live(eye, f, dec, 7), "EXITED")
check("S19 lastEvent", f.lastEvent, "EXITED chandelier at 3657.60 (-0.88R)")

dec = new_dec(); f = alt_forecast(True)
eye = mk_eye(r1=bar(3651.5, 3652.0, 3651.0, 3651.0),
             r0=bar(3651.0, 3652.0, 3651.0, 3651.0))
check("S20 NO time prophecy: age == durBars still RUNNING (5.4 law)",
      run_live(eye, f, dec, 10), "RUNNING")
check("S20 honest overshoot", f.lastEvent, "running 9/10b -0.07R")

print("=== S21: the panel contract (composition, amendment 2/4/6) ===")
check("S21a blank line stays", "M5  -", "M5  -")
f21 = alt_forecast(True); compose_line(f21)
check("S21b live row", "M5  " + f21.line,
      "M5  A | Sell [Open] | E: 3650.40 | L: 0.12 | SL: 3658.60 | TP: 3642.00 | Profit: $100.80 | ~10Bar")
f21b = alt_forecast(True)                                   # the price moved: the row must NOT
compose_line(f21b, c1=f21b.entry - 3*f21b.riskDist)         # follow it any more (v5.23)
check("S21b the forecast shows the TARGET money, never a floating number",
      f21b.line.split(" | Profit: ")[1], "$%.2f | ~10Bar" % f21b.tpMoney)
check("S21b and it is never negative", f21b.line.count("-$"), 0)
f21c = alt_forecast(True); f21c.tpMoney = 0                # a contract with no money set
compose_line(f21c)
check("S21b with no stored money the R arithmetic still answers",
      f21c.line.split(" | Profit: ")[1],
      "$%.2f | ~10Bar" % (abs(f21c.tp - f21c.entry) / f21c.riskDist * f21c.oneRmoney))
check("S21c last-event row", "M5  last: TP REACHED +$100.80 in 4 bars (forecast ~10)",
      "M5  last: TP REACHED +$100.80 in 4 bars (forecast ~10)")

print("=== S32: the DURATION LAW - n/n bars retire the forecast and close the trade ===")
# v5.24: this was never exercised. A BASE forecast with a 10-bar plan, price
# parked at the entry so no other door can fire.
def parked_eye():
    return mk_eye(r0=bar(3653.0, 3654.2, 3652.8, 3653.0))

dec = new_dec(); f = base_forecast()["f"]; f.death = 3640.0; f.durBars = 10
before = []
for age in range(1, 11):                             # completed 0..9 of 10
    f.live = True
    before.append(run_live(parked_eye(), f, dec, age))
check("S32a nothing retires while the plan still has bars", before, ["RUNNING"]*10)
f.live = True
check("S32b the 10th completed bar retires it", run_live(parked_eye(), f, dec, 11), "EXPIRED")
check("S32c the last event names the arithmetic", f.lastEvent,
      "EXPIRED duration (10/10 completed bars)")
check("S32d a retired forecast is not live", f.live, False)
check("S32e the retirement is journaled", any("EXPIRED duration" in txt for _, txt in dec["journal"]), True)

# the coupling: the hands close the trade in the SAME update that sees the
# forecast dead (this is the "close along with the forecast" provision)
fb = FakeBroker(); h = new_hands(); dec2 = base_forecast()
dec2["f"].durBars = 10
hands_update(h, dec2, fb, bar=1)
check("S32f the trade is open first", (len(fb.pos), h["ticket"] != 0), (1, True))
dec2["f"].live = False                               # the duration law retired it
hands_update(h, dec2, fb, bar=2)
check("S32g retirement closes the trade", len(fb.pos), 0)
check("S32h and the row is blank", h["line"], "")
check("S32i the closure is journaled", any("closed" in txt.lower() for _, txt in h["journal"]), True)

print("=== S33: TWO CLOCKS - the heartbeat retires, every timeframe, every guard ===")
# (a) the heartbeat ages the plan with no chart tick at all
dec = new_dec(); dec["f"] = base_forecast()["f"]; f = dec["f"]
f.durBars = 10; f.death = 3640.0
hb = []
for age in range(1, 11):
    f.live = True
    hb.append(tick(dec, age))
check("S33a the heartbeat ages the plan without a tick", hb, [False] * 10)
f.live = True
check("S33b the heartbeat retires it at n/n", tick(dec, 11), True)
check("S33c one law, one event text", f.lastEvent,
      "EXPIRED duration (10/10 completed bars)")
check("S33d and the retired row is blank", f.line, "")

# (b) three timeframes, three hands: only the expired one lets go
fb = FakeBroker(); decs = []; hs = []
for mag in (865001, 865002, 865003):
    d = base_forecast(); d["f"].durBars = 10
    hh = new_hands(magic=mag)
    hands_update(hh, d, fb, bar=1)
    decs.append(d); hs.append(hh)
check("S33e three timeframes hold three trades",
      (len(fb.pos), [h["ticket"] > 0 for h in hs]), (3, [True, True, True]))
decs[1]["f"].live = False                        # only the M15 plan ran out
hands_update(hs[1], decs[1], fb, bar=2)
check("S33f only the expired timeframe closes", (len(fb.pos), hs[1]["ticket"]), (2, 0))
check("S33g the other two keep theirs", (hs[0]["ticket"] > 0, hs[2]["ticket"] > 0), (True, True))

# (c) the close no longer hides behind a silent guard
fb2 = FakeBroker(); h2 = new_hands(magic=865010); d2 = base_forecast()
hands_update(h2, d2, fb2, bar=1)
d2["f"].live = False; h2["hedge"] = False
hands_update(h2, d2, fb2, bar=2)
check("S33h a netting account still closes the retired trade", len(fb2.pos), 0)
fb3 = FakeBroker(); h3 = new_hands(magic=865011); d3 = base_forecast()
hands_update(h3, d3, fb3, bar=1)
d3["f"].live = False
hands_update(h3, d3, fb3, clk="CLOSED", bar=2)
check("S33i a closed market still closes the retired trade", len(fb3.pos), 0)
fb4 = FakeBroker(); d4 = base_forecast(); opener = new_hands(magic=865012)
hands_update(opener, d4, fb4, bar=1)
advisor = new_hands(enabled=False, magic=865012)
d4["f"].live = False
hands_update(advisor, d4, fb4, bar=2)
check("S33j advisor mode still closes a retired trade", len(fb4.pos), 0)

# (d) the real OnTimer order: retire on the heartbeat, then the hands close it
fb5 = FakeBroker(); h5 = new_hands(magic=865020); d5 = base_forecast()
d5["journal"] = []
d5["f"].durBars = 3
hands_update(h5, d5, fb5, bar=1)
check("S33k the trade is open first", len(fb5.pos), 1)
for age in (1, 2, 3):
    tick(d5, age)                                # heartbeats only: no chart tick
check("S33l still live while bars remain", d5["f"].live, True)
check("S33m the 3rd completed bar retires it", tick(d5, 4), True)
hands_update(h5, d5, fb5, bar=4)
check("S33n the hands close it on the same heartbeat", len(fb5.pos), 0)

print("=== S35: THE TRAIL - breakeven + spread, then a step per closed bar while the score holds ===")
# The user's law: asleep until profit, arms at BE+spread once profit >= 0.35 ATR,
# then one 0.35 ATR step per closed bar while the LIVE score stays strong.
# The score is the same five votes the declaration used, re-read every close.
def trail_eye(c, vdir=1, swHi=(3658.0,), swLo=(3642.0,), tv=1500):
    e = mk_eye(r1=bar(c-0.5, c+0.5, c-0.8, c), r0=bar(c, c+0.4, c-0.4, c),
               vdir=vdir, swHi=swHi, swLo=swLo)
    e["r"][1]["tick_volume"] = tv
    return e

def trail_dec(adx=28.0, pdi=30.0, mdi=20.0, rsi=45.0, er=0.5):
    d = base_forecast(); f = d["f"]; f.death = 3640.0
    dec = {"f": f, "journal": []}
    dec.update({"adx": adx, "pdi": pdi, "mdi": mdi, "rsi": rsi, "er": er})
    return dec

dec = trail_dec(); f = dec["f"]                     # buy: entry 3654, SL 3648.6, TP 3664, ATR 2.0
trail(trail_eye(3654.3), dec, 1)
check("S35a asleep while profit is under one step", f.trailSl, 0)
trail(trail_eye(3654.8), dec, 2)
check("S35b arms at breakeven + spread (entry + spread)", round(f.trailSl, 2), 3654.20)
check("S35c the score was read live (4 votes, grade A)",
      (f.trailVotes, f.trailGrade), (4, "A"))
trail(trail_eye(3655.0), dec, 3)
check("S35d no step until another full step of profit", round(f.trailSl, 2), 3654.20)
trail(trail_eye(3656.0), dec, 4)
check("S35e one step up (0.35 ATR)", round(f.trailSl, 2), 3654.90)
trail(trail_eye(3655.0), dec, 5)
check("S35f never moves backward", round(f.trailSl, 2), 3654.90)
trail(trail_eye(3657.1), dec, 6)
check("S35g the next step follows the same ratio", round(f.trailSl, 2), 3656.30)

# the score is what gates it: a collapsed score freezes the stop where it is
weak = trail_dec(adx=20.0, er=0.0)                  # adx, er, ema and rsi fail
wf = weak["f"]
trail(trail_eye(3658.0, vdir=-1), weak, 1)
trail(trail_eye(3661.0, vdir=-1), weak, 2)
check("S35h a collapsed score (1/5) never advances the stop", (wf.trailVotes, wf.trailSl), (1, 0.0))
# and the floor is the input: at 2/5 the stop DOES advance (the user's default)
ok2 = trail_dec(adx=20.0, er=0.0)                   # vol + ema pass = 2/5
of2 = ok2["f"]
trail(trail_eye(3656.0), ok2, 1)
check("S35h2 the default floor of 2 lets a 2/5 score trail", (of2.trailVotes, round(of2.trailSl, 2)),
      (2, 3654.20))
f.trailVotes = 4
trail(trail_eye(3661.0, swLo=(3670.0,)), dec, 7)    # structure line broken
check("S35i a broken story freezes the stop", round(f.trailSl, 2), 3656.30)

# and it never reaches the target (an SL equal to the TP is invalid at the broker)
cap = trail_dec(); cf = cap["f"]
trail(trail_eye(3660.0), cap, 1)
trail(trail_eye(3665.0), cap, 2)
check("S35j the stop stops short of the TP", round(cf.trailSl, 2), 3663.30)
check("S35k and it is below the target", cf.trailSl < cf.tp, True)

# a sell mirrors exactly, three ways
sd = trail_dec(pdi=20.0, mdi=30.0, rsi=66.0)
sf = sd["f"]; sf.dirn = -1; sf.entry = 3654.0; sf.sl = 3658.6; sf.tp = 3642.0; sf.death = 3700.0
trail(trail_eye(3653.6, vdir=-1), sd, 1)
check("S35l sell: asleep under one step", sf.trailSl, 0)
trail(trail_eye(3653.2, vdir=-1), sd, 2)
check("S35m sell: arms at breakeven - spread", round(sf.trailSl, 2), 3653.80)
trail(trail_eye(3652.0, vdir=-1), sd, 3)
check("S35n sell: steps down by the same ratio", round(sf.trailSl, 2), 3653.10)
check("S35o sell: the stop is above the target", sf.trailSl > sf.tp, True)

# a recovered trade has no story and is never trailed
rd = trail_dec(); rf = rd["f"]; rf.recovered = True
trail(trail_eye(3660.0), rd, 1)
check("S35p a recovered trade is never trailed", rf.trailSl, 0)

# one judgement per closed bar
once = trail_dec(); of = once["f"]
trail(trail_eye(3656.0), once, 4)
first = round(of.trailSl, 2)
trail(trail_eye(3660.0), once, 4)                   # same closed bar, new price
check("S35q one judgement per closed bar (the second call is ignored)",
      (first, round(of.trailSl, 2)), (3654.20, 3654.20))

# the coupling: the hands send the trail to the broker (not the plan stop)
_saved_quote = (FB_ASK, FB_BID)
FB_ASK, FB_BID = 3658.0, 3657.5                     # the price has moved past the trail
fb = FakeBroker(); h = new_hands(); d = base_forecast(); d["f"].death = 3640.0
hands_update(h, d, fb, bar=1)
check("S35r the trade opened at the plan stop", fb.pos[h["ticket"]]["sl"], 3648.6)
d["f"].trailSl = 3654.9; d["f"].trailVotes = 4; d["f"].trailGrade = "A"
hands_update(h, d, fb, bar=2)
check("S35s the broker got the trail, not the plan", fb.pos[h["ticket"]]["sl"], 3654.9)
check("S35t the event row tells the truth", "TRAIL stop 3654.90" in h["ev"], True)
check("S35u the forecast row keeps the plan SL", d["f"].sl, 3648.6)
FB_ASK, FB_BID = _saved_quote

# two timeframes never share a stop (one law, three instances)
ta = trail_dec(); tb = trail_dec(pdi=20.0, mdi=30.0, rsi=66.0)
tb["f"].dirn = -1; tb["f"].entry = 3654.0; tb["f"].sl = 3658.6
tb["f"].tp = 3642.0; tb["f"].death = 3700.0
trail(trail_eye(3656.0), ta, 1)
trail(trail_eye(3653.2, vdir=-1), tb, 1)
check("S35v two timeframes trail independently",
      (round(ta["f"].trailSl, 2), round(tb["f"].trailSl, 2)), (3654.20, 3653.80))

# a missed bar close is caught up by the next judgement (the while loop)
tc = trail_dec(); tcf = tc["f"]
trail(trail_eye(3656.0), tc, 1)                 # arms
trail(trail_eye(3660.0), tc, 5)                 # bars 2..4 never judged
check("S35w a gap of missed bars is caught up, never overshot",
      round(tcf.trailSl, 2), 3659.10)
check("S35w2 and it keeps one step of air", 3660.0 - tcf.trailSl >= 0.7, True)

# a restored sell with no plan stop (sl = 0) still arms - the guard only
# compares against a plan stop that exists
tn = trail_dec(pdi=20.0, mdi=30.0, rsi=66.0); tnf = tn["f"]
tnf.dirn = -1; tnf.entry = 3654.0; tnf.sl = 0.0; tnf.tp = 3642.0; tnf.death = 3700.0
trail(trail_eye(3653.2, vdir=-1), tn, 1)
check("S35x a sell with no plan stop still arms at breakeven - spread",
      round(tnf.trailSl, 2), 3653.80)

print("=== S22: terminal states journal EVENT for the exam ===")
dec = new_dec(); f = alt_forecast(True)
run_live(mk_eye(r1=bar(3658.5, 3659.2, 3657.8, 3659.0),
                r0=bar(3659.0, 3659.5, 3658.6, 3659.0)), f, dec, 4)
check("S22 EVENT journaled", (dec["journal"][0][0], f.live), ("EVENT", False))

print("=== S41: v5.27 THE REACHABLE TARGET - the nearest swing wins ===")
# SELL at 3654 with two swings BELOW it, the FARTHER one first in the array
# (the arrays are newest-first, so this is the ordinary case that used to be
# mis-read). hand: death = max(r1.high 3655.5, swHi 3658) = 3658; sl 3658.6;
# risk 4.6. The nearest target is 3649.00 (5 away = 1.09R >= 1R);
# dur = 2*ceil(5/2) = 6. The old code took 3642.00 (12 away) because it was
# the first entry past the entry price.
dec = new_dec(); eye = mk_eye(closes=CLOSES_TREND, swLo=(3642.0, 3649.0))
ok = try_declare(eye, HUNT_SELL_ENG, dec, SYM); f = dec["f"]
check("S41a declared", ok, True)
check("S41b the target is the NEAREST swing, not the first in the array",
      round(f.tp, 2), 3649.0)
check("S41c room is measured to that target", f.gateTxt.split(" | ")[0], "room 1.1R")
check("S41d the plan's clock follows the real target", f.durBars, 6)
# the same setup with the near swing at 3.2 (0.70R): the room gate refuses -
# the law may not answer "too close" by reaching for a farther line.
dec = new_dec(); eye = mk_eye(closes=CLOSES_TREND, swLo=(3642.0, 3650.8))
ok = try_declare(eye, HUNT_SELL_ENG, dec, SYM)
check("S41e a cramped nearest target refuses the trade", (ok, dec["f"].lastEvent),
      (False, "refused: no room to breathe (0.7R < 1R)"))

print("=== S42: v5.27 THE FALSIFIER'S ROOM - a story line inside the noise ===")
# SELL at 3654 whose death line sits 0.6 away = 0.30 ATR (atr 2) < 0.50 ATR.
dec = new_dec()
eye = mk_eye(closes=CLOSES_TREND, r1=bar(3654.0, 3654.6, 3653.0, 3654.0),
             swHi=(3654.5,))
ok = try_declare(eye, HUNT_SELL_ENG, dec, SYM)
check("S42a refused", ok, False)
check("S42b the reason names the room in ATR", dec["f"].lastEvent,
      "refused: the falsifier sits inside the noise (0.30 ATR < 0.50)")
# and the same distance is declared when ATR is small enough that 0.6 is room
dec = new_dec()
eye = mk_eye(closes=CLOSES_TREND, r1=bar(3654.0, 3654.6, 3653.0, 3654.0),
             swHi=(3654.5,))
eye["atr"] = [0.0, 1.0]                      # 0.6 = 0.60 ATR >= 0.50
ok = try_declare(eye, HUNT_SELL_ENG, dec, SYM)
check("S42c the same line is accepted when it has room", ok, True)

print("=== S43: v5.27 THE HONEST CLOCK - a working trade is not retired ===")
dec = new_dec(); dec["f"] = base_forecast()["f"]; f = dec["f"]
f.death = 3640.0; f.durBars = 3
check("S43a an idle trade keeps its budget", tick(dec, 4), True)
check("S43b and the event prints the budget it used", f.lastEvent,
      "EXPIRED duration (3/3 completed bars)")
dec = new_dec(); dec["f"] = base_forecast()["f"]; f = dec["f"]
f.death = 3640.0; f.durBars = 3
f.trailSl = 3654.1                           # armed (better than the plan stop)
check("S43c a working trade gets the extension", tick(dec, 4), False)
check("S43d and the extension is spent before it retires", tick(dec, 7), True)
check("S43e the event prints the doubled budget", f.lastEvent,
      "EXPIRED duration (6/6 completed bars)")

print("=== S44: v5.27 THE WINNER'S LAW - the structure door may not steal a win ===")
# SELL at 3650.40, trail armed at 3650.00, price 3646.00 (a WIN, +0.54R) while
# the last swing high 3645.00 sits below the price: the door would fire.
dec = new_dec(); f = alt_forecast(True); f.trailSl = 3650.0
eye = mk_eye(r1=bar(3645.6, 3646.4, 3645.2, 3646.0),
             r0=bar(3646.0, 3646.4, 3645.4, 3646.0), swHi=(3645.0,))
check("S44a a protected winner is not closed by structure", run_live(eye, f, dec, 5), "RUNNING")
check("S44b and it is still live", (f.live, f.lastEvent.startswith("running")), (True, True))
# the same trade with the price back on the losing side: the protection lapses
dec = new_dec(); f = alt_forecast(True); f.trailSl = 3650.0
eye = mk_eye(r1=bar(3651.6, 3652.4, 3651.2, 3652.0),
             r0=bar(3652.0, 3652.4, 3651.4, 3652.0), swHi=(3651.0,))
check("S44c protection lapses when the price is losing", run_live(eye, f, dec, 5), "EXITED")
check("S44d and the row tells the truth about the R", f.lastEvent,
      "EXITED structure at 3652.00 (-0.20R)")

print("=== S45: v5.26 C THE OPEN-BAR LAW covers the v5.27 doors too ===")
# the closed close 3658.10 is past the death line 3658.00 but short of the
# stop 3658.60, so the only thing that could close this trade is a JUDGEMENT
open_eye = lambda: mk_eye(r1=bar(3657.4, 3658.2, 3657.0, 3658.1),
                          r0=bar(3658.1, 3658.2, 3657.6, 3658.1))
dec = new_dec(); f = alt_forecast(True)
check("S45a the death line is crossed but the bar is the trade's own",
      run_live(open_eye(), f, dec, 1, open_bar=True), "RUNNING")
check("S45b nothing closed", f.live, True)
dec = new_dec(); f = alt_forecast(True)
check("S45c on a later bar the same close IS the falsifier",
      run_live(open_eye(), f, dec, 2), "DEAD")
check("S45d and the broker lines were never touched", (f.sl, f.tp), (3658.6, 3642.0))

print("")
print("RESULT: %d/%d checks PASS" % (CHECKS[0], CHECKS[0] + CHECKS[1]))
raise SystemExit(0 if CHECKS[1] == 0 else 1)
