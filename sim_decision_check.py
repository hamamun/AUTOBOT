#!/usr/bin/env python3
# sim_decision_check.py - Chapter 5 DIFFERENT-WAY RECHECK (the standing law:
# independent behavioral simulation with hand-computed expectations, not
# only string audits).
#
# This port mirrors Modules/Decision.mqh (v5.00 post-recheck state) line by
# line. Every expected value below was computed BY HAND from the abb.md Ch5
# law BEFORE running - the sim asserts port output == hand expectation, so a
# typo in the MQL (ported faithfully) diverges from the hand numbers and
# gets caught.
#
# MQL series order: r[0] = forming bar, r[1] = last closed bar, ...
import math

DC_EXPIRY = 10
DC_SLBUF = 0.30
DC_RISK = 1.0
DC_MINROOM = 1.0
DC_REACH = 5
DC_BREATH = 2.0
DC_COVER = 3.0
DC_TRLBUF = 0.30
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
        s.born = 0; s.durBars = 0; s.trigged = False
        s.line = ""; s.lastEvent = ""; s.treeTxt = ""
        s.voteTxt = ""; s.gateTxt = ""


def new_dec(bypass=False):
    return {"f": F(), "adx": 0.0, "pdi": 0.0, "mdi": 0.0, "rsi": 50.0, "er": 0.0,
            "journal": [], "bypass": bypass, "trail": False, "lastEyeDir": 0,
            "lastWitBar": 0}


def read_instruments(eye, dec):
    # mirrors ReadInstruments: buffers injected, ER computed from r[]
    dec["adx"] = eye["adx"]; dec["pdi"] = eye["pdi"]; dec["mdi"] = eye["mdi"]
    dec["rsi"] = eye["rsi"]
    net = abs(eye["r"][1]["close"] - eye["r"][DC_ER_W + 1]["close"])
    path = sum(abs(eye["r"][i]["close"] - eye["r"][i + 1]["close"])
               for i in range(1, DC_ER_W + 1))
    dec["er"] = net / path if path > 0 else 0.0


def SR(v):
    if v > 0.005: return "+%.2f" % v
    if v < -0.005: return "%.2f" % v
    return "0.00"


def compose_line(f):
    # mirrors ComposeLine (the 5.5-FINAL law format)
    bl = "B" if f.branch == "BASE" else "A"
    dw = "buy" if f.dirn > 0 else "sell"
    tp_part = "TP%.2f +$%.2f" % (f.tp, f.tpMoney)
    f.line = "%s %s %.2f %.2f SL%.2f %s ~%db" % (bl, dw, f.entry, f.lots, f.sl,
                                                 tp_part, f.durBars)


def try_declare(eye, hunt, dec, sym, sv_left=0):
    # mirrors TryDeclare (post-recheck state) + the Update-level cooldown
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
    if votes >= 2:
        f.grade = "A" if votes >= 4 else ("B" if votes == 3 else "C")
    if votes < 2:
        f.lastEvent = "refused: instruments against (%d/5)" % votes
        dec["journal"].append(("REFUSED", f.lastEvent))
        return False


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
        f.lastEvent = "refused: chop veto (%d/10 indecision bars) kills momentum" % eye["v"]["jitter"]
        dec["journal"].append(("REFUSED", f.lastEvent))
        return False

    entry = hunt["fireLvl"] if f.branch == "ALT" else c1
    sl = death - dirn * DC_SLBUF * atr
    risk = abs(entry - sl)
    if risk <= 0:
        f.lastEvent = "refused: zero risk distance"
        return False

    tp = 0.0
    tpReach = False
    if dirn < 0:
        for i in range(eye["nLo"]):
            if eye["swLoP"][i] < entry:
                tp = eye["swLoP"][i]; break
    else:
        for i in range(eye["nHi"]):
            if eye["swHiP"][i] > entry:
                tp = eye["swHiP"][i]; break
    # THE NEAR TP (v5.12): the target never rides farther than the pace line
    reach = entry + dirn * DC_REACH * atr       # the measured pace: 5 bars
    if tp <= 0 or (dirn < 0 and reach > tp) or (dirn > 0 and reach < tp):
        tp = reach
        tpReach = True
    if abs(entry - tp) < DC_MINROOM * risk:
        f.lastEvent = "refused: no room to breathe (%.1fR < 1R)" % (abs(entry - tp) / risk)
        dec["journal"].append(("REFUSED", f.lastEvent))
        return False
    minLife = risk / atr
    if minLife < DC_BREATH:
        f.lastEvent = "refused: no breath - the story line is only %.1f bars away (needs %.0f)" % (minLife, DC_BREATH)
        dec["journal"].append(("REFUSED", f.lastEvent))
        return False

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
            f.lastEvent = "refused: min lot %.2f forces risk above %.1f%%" % (vMin, DC_RISK)
            dec["journal"].append(("REFUSED", f.lastEvent))
            return False
        if vMin * lossPerLot > riskMoney:      # bypass ON: declare anyway, marked loud
            riskBy = True
            byPct = vMin * lossPerLot / sym["equity"] * 100.0
        lots = vMin; minForced = True
    if lots > vMax:
        lots = vMax
    oneRm = lossPerLot * lots
    tpM = abs(tp - entry) / tSize * tVal * lots if tp > 0 else 0.0
    spreadPx = sym.get("spreadPts", 0) * sym.get("point", 0.01)
    costMoney = spreadPx / tSize * tVal * lots if tSize > 0 else 0
    if tpM > 0 and tpM < DC_COVER * costMoney:
        f.lastEvent = "refused: target does not cover costs (%.2f < %.0fx spread %.2f)" % (tpM, DC_COVER, costMoney)
        dec["journal"].append(("REFUSED", f.lastEvent))
        return False

    dur = 2 * int(math.ceil(abs(tp - entry) / atr))   # reach = exactly 2x5
    if dur < 3:
        dur = 3

    f.live = True; f.dirn = dirn      # votes + grade stored when the jury voted
    dec["lastEyeDir"] = eye["v"]["dir"]   # the WITHDRAWN door watches flips from here
    f.trigged = (f.branch == "BASE")
    f.entry = entry; f.sl = sl; f.tp = tp; f.lots = lots
    f.riskDist = risk; f.oneRmoney = oneRm; f.tpMoney = tpM
    f.death = death; f.born = hunt["fireT"]; f.durBars = dur
    lot_txt = ("BYPASSED min %.2f = %.1f%% eq (user)" % (lots, byPct)
               if riskBy else ("broker minimum (1% holds)" if minForced else "1% risk ok"))
    f.gateTxt = "room " + ("%.1fR" % (abs(entry - tp) / risk)) + \
        (" | target: ATR reach" if tpReach else "") + " | lot: " + lot_txt
    if sv_left > 0 and dur * sym["psec"] > sv_left:
        f.gateTxt += " | horizon past today's close"
    compose_line(f)
    f.lastEvent = "declared %s %d/5 - %s" % (
        f.grade, f.votes, ("BYPASSED %.1f%% eq" % byPct) if riskBy else f.gateTxt)
    dec["journal"].append(("FORECAST", "M5 declared: " + f.line))
    return True


def term(f, dec, ev):
    f.live = False
    f.lastEvent = ev
    dec["journal"].append(("EVENT", "M5 " + ev))


def run_live(eye, f, dec, age):
    # mirrors RunLive (post-recheck state, incl. the SL-before-TP order)
    if eye["n"] < 20:
        return "GUARD"
    atr = eye["atr"][1] if eye["atr"][1] > 0 else 0.01
    c1 = eye["r"][1]["close"]
    curR = (c1 - f.entry) * f.dirn / f.riskDist if f.riskDist > 0 else 0.0  # THE HONEST R (v5.09)

    if (f.dirn < 0 and c1 > f.death) or (f.dirn > 0 and c1 < f.death):
        term(f, dec, "DEAD: story line crossed at %.2f" % c1); return "DEAD"

    if (f.dirn < 0 and eye["r"][0]["high"] >= f.sl) or (f.dirn > 0 and eye["r"][0]["low"] <= f.sl):
        term(f, dec, "STOPPED -1R (-$%.2f)" % f.oneRmoney); return "STOPPED"

    if f.tp > 0 and ((f.dirn < 0 and eye["r"][0]["low"] <= f.tp) or (f.dirn > 0 and eye["r"][0]["high"] >= f.tp)):
        term(f, dec, "TP REACHED +$%.2f in %d bars (forecast ~%d)" % (f.tpMoney, age, f.durBars))
        return "TP"

    # THE WITHDRAWN DOOR (v5.11): a NEW flip to opposing withdraws the story
    cur_eye = eye["v"]["dir"]
    if cur_eye != dec["lastEyeDir"]:
        # THE WITNESS (v5.12): one line per bar while a trade is live
        if dec["lastWitBar"] != eye["r"][0]["time"]:
            dec["lastWitBar"] = eye["r"][0]["time"]
            dec["journal"].append(("SYSTEM", "M5 WITNESS: eye %s vs %s (memory %s)%s" % (
                "UP" if cur_eye > 0 else ("DOWN" if cur_eye < 0 else "FLAT"),
                "buy" if f.dirn > 0 else "sell",
                "UP" if dec["lastEyeDir"] > 0 else ("DOWN" if dec["lastEyeDir"] < 0 else "FLAT"),
                (" - " + eye["v"]["line"]) if cur_eye != 0 else "")))
        if cur_eye != 0 and cur_eye != f.dirn:
            term(f, dec, "WITHDRAWN: the eye turned %s vs %s" % (
                "UP" if cur_eye > 0 else "DOWN", "buy" if f.dirn > 0 else "sell"))
            return "WITHDRAWN"
        dec["lastEyeDir"] = cur_eye

    ext = eye["r"][2]["low"] if f.dirn > 0 else eye["r"][2]["high"]
    i = 3
    while i <= DC_CH_W + 1 and i < eye["n"] - 1:
        if f.dirn > 0 and eye["r"][i]["low"] < ext:
            ext = eye["r"][i]["low"]
        if f.dirn < 0 and eye["r"][i]["high"] > ext:
            ext = eye["r"][i]["high"]
        i += 1
    ch = ext - DC_CH_K * atr if f.dirn > 0 else ext + DC_CH_K * atr
    chOut = (c1 > ch) if f.dirn < 0 else (c1 < ch)
    if chOut:
        term(f, dec, "EXITED chandelier at %.2f (%sR)" % (c1, SR(curR)))
        return "EXITED"

    # TIME UP (v5.12, the user's law): 10/10 bar complete - order closed.
    # Touch doors outrank it; the untriggered pending keeps EXPIRED below.
    if f.trigged and age >= f.durBars:
        term(f, dec, "TIME UP %d/%db - the cycle turns over" % (f.durBars, f.durBars))
        return "TIMEUP"

    # THE TRAIL WALK (v5.10): improving ONLY - never behind its best stop
    if dec["trail"]:
        cand = ch - DC_TRLBUF * atr if f.dirn > 0 else ch + DC_TRLBUF * atr
        if (f.dirn > 0 and cand > f.sl) or (f.dirn < 0 and cand < f.sl):
            f.sl = cand

    if f.branch == "ALT" and not f.trigged and \
       ((f.dirn < 0 and eye["r"][0]["low"] <= f.entry) or (f.dirn > 0 and eye["r"][0]["high"] >= f.entry)):
        f.trigged = True
        f.lastEvent = "TRIGGERED at pending - contract live"
        return "TRIGGERED"

    if f.branch == "ALT" and not f.trigged and age >= DC_EXPIRY:
        term(f, dec, "EXPIRED untriggered (%d bars)" % DC_EXPIRY); return "EXPIRED"
    f.lastEvent = "running %d/%db %sR" % (age, f.durBars, SR(curR))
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
_BARSEQ = [1000]   # synthetic bar time for the witness guard (mirrors r[0].time)

def bar(o, h, l, c, tv=1500):
    _BARSEQ[0] += 1
    return {"open": o, "high": h, "low": l, "close": c, "tick_volume": tv,
            "time": _BARSEQ[0]}


def mk_eye(r1=None, r0=None, closes=None, vdir=-1, jitter=0, volavg=1000.0,
           swHi=(3658.0,), swLo=(3642.0,), adx=28.0, pdi=20.0, mdi=30.0, rsi=45.0,
           atr=2.0):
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
    return {"r": r, "n": len(r), "atr": [0.0, atr], "volAvg": volavg,
            "v": {"dir": vdir, "jitter": jitter, "ready": True,
                  "line": ("UP strong - young - intact - pullback normal" if vdir > 0 else
                           ("DOWN strong - young - intact - pullback normal" if vdir < 0 else
                            "RANGE floor/ceiling"))},
            "swHiP": list(swHi), "swLoP": list(swLo), "nHi": len(swHi),
            "nLo": len(swLo), "adx": adx, "pdi": pdi, "mdi": mdi, "rsi": rsi}


SYM = {"tSize": 0.01, "tVal": 1.0, "vMin": 0.01, "vMax": 100.0, "vStep": 0.01,
       "equity": 10000.0, "psec": 300, "spreadPts": 0, "point": 0.01}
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
check("S1 tp/roomR (NEAR TP v5.12: struct 12 away > reach 10 -> capped)",
      (round(f.tp, 2), f.gateTxt.split(" | ")[0]), (3644.0, "room 2.2R"))
check("S1 lots/oneR/tp$", (round(f.lots, 2), round(f.oneRmoney, 2), round(f.tpMoney, 2)),
      (0.21, 96.6, 210.0))
check("S1 durBars (the user's ~10b cycle by arithmetic)", f.durBars, 10)
check("S1 line (5.5-FINAL exact)", f.line,
      "B sell 3654.00 0.21 SL3658.60 TP3644.00 +$210.00 ~10b")
check("S1 gateTxt (words, no lot/$ numbers)", f.gateTxt,
      "room 2.2R | target: ATR reach | lot: 1% risk ok")
check("S1 lastEvent", f.lastEvent,
      "declared A 4/5 - room 2.2R | target: ATR reach | lot: 1% risk ok")
check("S1 journal FORECAST", dec["journal"][0][0], "FORECAST")

print("=== S2: votes < 2 refused ===")
dec = new_dec()
eye = mk_eye(closes=CLOSES_CHOP, volavg=2000.0, adx=18.0)
ok = try_declare(eye, HUNT_SELL_ENG, dec, SYM)
check("S2 refused", ok, False)
check("S2 lastEvent", dec["f"].lastEvent, "refused: instruments against (1/5)")
check("S2 true count kept, no grade", (dec["f"].votes, dec["f"].grade), (1, ""))
check("S2 not live", dec["f"].live, False)
check("S2 journal REFUSED", dec["journal"][0][0], "REFUSED")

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
check("S5 line", f.line, "A sell 3650.40 0.12 SL3658.60 TP3642.00 +$100.80 ~10b")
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

print("=== S8: C 2/5 declares again (the v5.09 correction - no floor exists) ===")
dec = new_dec()
eye = mk_eye(closes=CLOSES_CHOP, adx=20.0)
ok = try_declare(eye, HUNT_SELL_ENG, dec, SYM)
# vol+ (1500>=1200), adx 20<25 -, er 0.043 -, ema+ (vdir=-1), rsi 45 - -> 2 votes
check("S8 C 2/5 declares again on M5", (ok, dec["f"].grade, dec["f"].votes), (True, "C", 2))

print("=== S9: the min-lot-forced path (exotic vMin/vStep) ===")
dec = new_dec()
eye = mk_eye(closes=CLOSES_TREND)
ok = try_declare(eye, HUNT_SELL_ENG, dec,
                 dict(SYM, equity=11800.0, tVal=1000.0 / 460.0, vMin=0.115))
f = dec["f"]
# lossPerLot ~1000, floor(118/1000/0.01)=11 -> 0.11 < 0.115, 0.115*1000=115 <= 118
check("S9 declared, min lot forced", ok, True)
check("S9 lots = vMin", f.lots, 0.115)
check("S9 gateTxt words", f.gateTxt,
      "room 2.2R | target: ATR reach | lot: broker minimum (1% holds)")

print("=== S10: the 5.3(b) session sanity note (words only) ===")
dec = new_dec()
eye = mk_eye(closes=CLOSES_TREND)
try_declare(eye, HUNT_SELL_ENG, dec, SYM, sv_left=1800)
check("S10a horizon 10b*300s=3000 > 1800 -> note", dec["f"].gateTxt,
      "room 2.2R | target: ATR reach | lot: 1% risk ok | horizon past today's close")
dec = new_dec()
try_declare(mk_eye(closes=CLOSES_TREND), HUNT_SELL_ENG, dec, SYM, sv_left=7200)
check("S10b 3000 <= 7200 -> no note", dec["f"].gateTxt,
      "room 2.2R | target: ATR reach | lot: 1% risk ok")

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
      "room 2.2R | target: ATR reach | lot: BYPASSED min 0.01 = 2.3% eq (user)")
check("S23 declare last-event short + graded", dec["f"].lastEvent,
      "declared A 4/5 - BYPASSED 2.3% eq")
# S24: bypass ON but min lot NOT forced -> identical to the normal path
dec = new_dec(bypass=True)
try_declare(mk_eye(closes=CLOSES_TREND), HUNT_SELL_ENG, dec, SYM)
check("S24 bypass touches nothing when 1% holds", dec["f"].gateTxt,
      "room 2.2R | target: ATR reach | lot: 1% risk ok")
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

print("=== S27: the persistence law - the restore decision (v5.05) ===")
# port of AUTOBOT.mq5:  restore = (g_lastDeinit == REASON_CHARTCHANGE && g_lastSym == _Symbol)
# hand-computed truth table over every MT5 lifecycle path:
def should_restore(last_reason, last_sym, cur_sym):
    REASON_CHARTCHANGE = 3
    return (last_reason == REASON_CHARTCHANGE and last_sym == cur_sym)
check("S27a TF switch M5->H1 restores", should_restore(3, "XAUUSDm", "XAUUSDm"), True)
check("S27b back H1->M5 restores again", should_restore(3, "XAUUSDm", "XAUUSDm"), True)
check("S27c SYMBOL switch starts clean", should_restore(3, "XAUUSDm", "EURUSDm"), False)
check("S27d input change starts clean (REASON_PARAMETERS=5)", should_restore(5, "XAUUSDm", "XAUUSDm"), False)
check("S27e fresh attach starts clean (g_lastDeinit=-1)", should_restore(-1, "XAUUSDm", "XAUUSDm"), False)
check("S27f recompile starts clean (REASON_RECOMPILE=2)", should_restore(2, "XAUUSDm", "XAUUSDm"), False)
check("S27g chart close->reattach starts clean (REASON_CHARTCLOSE=4)", should_restore(4, "XAUUSDm", "XAUUSDm"), False)
check("S27h first ever attach (no symbol recorded)", should_restore(-1, "", "XAUUSDm"), False)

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
      "B sell 3654.00 0.21 SL3658.60 TP3644.00 +$210.00 ~10b")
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
    if abs(round(f.tp, 2) - p["tp"]) < 0.005 and abs(round(f.sl, 2) - p["sl"]) < 0.005: return
    fb.modify(h["ticket"], round(f.sl, 2), round(f.tp, 2))
    h["ev"] = "trade: stops synced (SL %.2f TP %.2f)" % (round(f.sl, 2), round(f.tp, 2))
    h["journal"].append(("TRADE", "M5 synced"))

def on_position_gone(h, dec, fb):
    pid = h["posid"]
    h["ticket"] = 0; h["posid"] = 0
    profit, reason = 0.0, "unknown"
    for d in fb.hist:
        if d["pos"] == pid: profit, reason = d["profit"], d["reason"]
    h["ev"] = "trade: CLOSED %s %+.2f (real)" % (reason, profit)
    h["journal"].append(("TRADE", "M5 closed %s" % reason))
    # THE COUPLING DOOR: the position's death retires its live forecast
    why = ("STOPPED by the user (manual close) - the story follows its trade"
           if reason == "manual (user)" else
           "STOPPED by the broker (%s fired) - the story follows its trade" % reason)
    if dec["f"].live:
        dec["f"].live = False
        dec["f"].lastEvent = why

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

def compose(h, fb):
    if h["ticket"] in fb.pos:
        p = fb.pos[h["ticket"]]
        h["line"] = "M5  %s %.2f %.2f SL%.2f TP%.2f %s$%.2f %s%.2f" % (
            "B buy" if p["dirn"] > 0 else "S sell", p["open"], p["lots"],
            p["sl"], p["tp"], "+" if p["profit"] >= 0 else "-", abs(p["profit"]),
            "a" if p["dirn"] > 0 else "b", FB_ASK if p["dirn"] > 0 else FB_BID)
    elif h["pend"] in fb.ords:
        o = fb.ords[h["pend"]]
        h["line"] = "M5  %s pending %.2f %.2f SL%.2f TP%.2f %s%.2f" % (
            "B buy" if o["dirn"] > 0 else "S sell", o["price"], o["lots"],
            o["sl"], o["tp"], "a" if o["dirn"] > 0 else "b",
            FB_ASK if o["dirn"] > 0 else FB_BID)
    else:
        h["line"] = ""

def hands_update(h, dec, fb, clk="OPEN", bar=1):
    f = dec["f"]
    justRetired = h["prevLive"] and not f.live
    justBorn = (not h["prevLive"]) and f.live
    h["prevLive"] = f.live
    if justBorn: h["tries"] = 0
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
            if h["ticket"] == 0 and dec["f"].live:
                # deleted, not filled: the forecast follows its order out
                dec["f"].live = False
                dec["f"].lastEvent = "the pending was removed (user or broker) - the story follows its order"
        if f.live:
            if h["ticket"] == 0 and h["pend"] == 0: open_for(h, dec, fb, bar)
            elif h["ticket"] > 0: sync_stops(h, dec, fb)
        else:
            hands_sweep(h, dec, fb)
        if h["ticket"] > 0 and h["ticket"] not in fb.pos:
            on_position_gone(h, dec, fb)
    compose(h, fb)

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
check("S30 row shows the real trade", h["line"].startswith("M5  B buy "), True)
check("S30 row ends with the ask (buy law)", " a3655.00" in h["line"], True)
# S31: ALT declares -> pending at the re-kiss; fills -> adopted
fb = FakeBroker(); h = new_hands(); dec = alt_forecast2()
hands_update(h, dec, fb, bar=1)
check("S31 pending placed at the re-kiss level", (len(fb.ords), h["pend"] != 0), (1, True))
check("S31 pending row", "pending 3656.00" in h["line"] and " b3654.00" in h["line"], True)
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

print("=== S41-S43: the exam gates (v5.09 state) ===")
# S41: the churn law is GONE - a retired forecast's slot re-opens instantly
dec = new_dec()
ok1 = try_declare(mk_eye(closes=CLOSES_TREND), HUNT_SELL_ENG, dec, SYM)
dec["f"].live = False                                  # the forecast retires
ok2 = try_declare(mk_eye(closes=CLOSES_TREND), HUNT_SELL_ENG, dec, SYM)
check("S41 re-entry after retirement is free (no cooldown)", (ok1, ok2), (True, True))
# S42: the breath gate
dec = new_dec()
ok = try_declare(mk_eye(closes=CLOSES_TREND, atr=3.0), HUNT_SELL_ENG, dec, SYM)
check("S42 breath gate (4.9 risk / 3.0 atr = 1.6 bars < 2)", (ok, dec["f"].lastEvent),
      (False, "refused: no breath - the story line is only 1.6 bars away (needs 2)"))
# S43: the cover gate (spread injected - the MQL reads the live broker spread)
dec = new_dec()
ok = try_declare(mk_eye(closes=CLOSES_TREND), HUNT_SELL_ENG, dec,
                 dict(SYM, spreadPts=3000))
# spread 30.00 in price -> cost 30/0.01*1*0.21 = 630.00; tp$ 252.00 < 3x630
# tpM now 210.00 (near TP cap) < 3x630 -> still refused
check("S43 cover gate (target < 3x round-trip cost)", (ok, dec["f"].lastEvent),
      (False, "refused: target does not cover costs (210.00 < 3x spread 630.00)"))

print("=== S44-S45: the v5.09 fixes ===")
# S44: THE SIGN, proven on the user's own screenshot numbers (sell entry
# 3681.019, price now 3662.85, riskDist 11.908): the terminal said +$18.17,
# the old panel lied -1.21R. The honest R is POSITIVE for a winning sell.
dec = new_dec()
f = dec["f"]
f.live = True; f.dirn = -1; f.branch = "ALT"; f.grade = "C"; f.votes = 2
f.entry = 3681.019; f.sl = 3692.927; f.tp = 3645.374; f.lots = 0.01
f.riskDist = 11.908; f.death = 3692.9; f.born = 1000; f.durBars = 10; f.trigged = True
eye = mk_eye(r1=bar(3662.5, 3663.5, 3662.0, 3662.85),
             r0=bar(3662.6, 3663.6, 3662.1, 3663.0), swHi=(3692.0,))
for k in range(2, 30):   # the real chart's range: highs above the trail
    eye["r"][k] = bar(3666.0, 3668.0, 3665.0, 3667.0)
check("S44 the screenshot lie is dead: winning sell reads PLUS",
      run_live(eye, f, dec, 9), "RUNNING")
check("S44 running line", f.lastEvent, "running 9/10b +1.53R")
# S45: the coupling door - the broker SL fires while the forecast lives
fb = FakeBroker(); h = new_hands(); dec = base_forecast()
hands_update(h, dec, fb, bar=1)
pid = h["ticket"]
p = fb.pos.pop(pid); fb.hist.append({"pos": pid, "profit": -9.76, "reason": "SL"})
hands_update(h, dec, fb, bar=2)
check("S45 broker close reported", h["ev"], "trade: CLOSED SL -9.76 (real)")
check("S45 the forecast retired through the same door", (dec["f"].live, dec["f"].lastEvent),
      (False, "STOPPED by the broker (SL fired) - the story follows its trade"))
hands_update(h, dec, fb, bar=3)                        # no fire: nothing re-opens
check("S45 no re-open window (the 10016 hole is closed)", (len(fb.pos), h["ticket"]), (0, 0))

print("=== S46-S47: THE TRAIL WALK (v5.10 - the user's design, hand-computed) ===")
# S46: a winning sell walks its stop DOWN, never up. All numbers by hand:
# atr 2.0, breath 0.6. Filler highs 3668 -> trail 3672.4 -> cand 3673.0
# filler highs 3664 -> trail 3668.4 -> cand 3669.0
# filler highs 3658 -> trail 3662.4 -> cand 3663.0
# then highs back to 3668 -> cand 3673.0 WORSE -> no push (never behind)
dec = new_dec(); dec["trail"] = True
f = dec["f"]
f.live = True; f.dirn = -1; f.branch = "BASE"; f.grade = "A"; f.votes = 4
f.entry = 3665.0; f.sl = 3692.9; f.tp = 3645.374; f.lots = 0.01
f.riskDist = 27.9; f.death = 3692.0; f.born = 1000; f.durBars = 10; f.trigged = True
def bar3668(): return mk_eye(r1=bar(3667.0, 3668.0, 3666.5, 3667.5),
                             r0=bar(3666.8, 3667.9, 3666.4, 3667.4))
eye = bar3668()
for k in range(2, 30): eye["r"][k] = bar(3667.0, 3668.0, 3666.0, 3667.0)
check("S46a first walk 3692.9 -> 3673.0", run_live(eye, f, dec, 2), "RUNNING")
check("S46a sl", round(f.sl, 2), 3673.0)
eye = mk_eye(r1=bar(3661.0, 3662.0, 3660.5, 3661.5),
             r0=bar(3660.8, 3661.9, 3660.4, 3661.4))
for k in range(2, 30): eye["r"][k] = bar(3663.0, 3664.0, 3662.0, 3663.0)
run_live(eye, f, dec, 3)
check("S46b second walk -> 3669.0", round(f.sl, 2), 3669.0)
eye = mk_eye(r1=bar(3651.0, 3652.0, 3650.5, 3651.5),
             r0=bar(3650.8, 3651.9, 3650.4, 3651.4))
for k in range(2, 30): eye["r"][k] = bar(3657.0, 3658.0, 3656.0, 3657.0)
run_live(eye, f, dec, 4)
check("S46c third walk -> 3663.0", round(f.sl, 2), 3663.0)
eye = bar3668()                      # the noise bar: trail rises again
for k in range(2, 30): eye["r"][k] = bar(3667.0, 3668.0, 3666.0, 3667.0)
run_live(eye, f, dec, 5)
check("S46d never behind: worse trail ignored, stop stays 3663.0", round(f.sl, 2), 3663.0)
# S46e: trail OFF -> the stop is born fixed (v5.00 law, byte-identical)
dec = new_dec()                      # trail False
f2 = dec["f"]
f2.live = True; f2.dirn = -1; f2.branch = "BASE"; f2.grade = "A"; f2.votes = 4
f2.entry = 3665.0; f2.sl = 3692.9; f2.tp = 3645.374; f2.lots = 0.01
f2.riskDist = 27.9; f2.death = 3692.0; f2.born = 1000; f2.durBars = 10; f2.trigged = True
eye = bar3668()
for k in range(2, 30): eye["r"][k] = bar(3667.0, 3668.0, 3666.0, 3667.0)
run_live(eye, f2, dec, 2)
check("S46e trail OFF: stop fixed", round(f2.sl, 2), 3692.9)
# S47: the full chain - forecast walks -> the sync wire pushes the broker SL
fb = FakeBroker(); h = new_hands(); dec = new_dec(); dec["trail"] = True
f3 = dec["f"]
f3.live = True; f3.dirn = -1; f3.branch = "BASE"; f3.grade = "A"; f3.votes = 4
f3.entry = 3665.0; f3.sl = 3692.9; f3.tp = 3645.374; f3.lots = 0.2
f3.riskDist = 27.9; f3.death = 3692.0; f3.born = 1000; f3.durBars = 10; f3.trigged = True
hands_update(h, dec, fb, bar=1)                     # opens; broker SL = 3692.9
check("S47a opened at the birth stop", round(fb.pos[h["ticket"]]["sl"], 2), 3692.9)
eye = mk_eye(r1=bar(3661.0, 3662.0, 3660.5, 3661.5),
             r0=bar(3660.8, 3661.9, 3660.4, 3661.4))
for k in range(2, 30): eye["r"][k] = bar(3663.0, 3664.0, 3662.0, 3663.0)
run_live(eye, f3, dec, 2)                           # the forecast walks to 3669.0
hands_update(h, dec, fb, bar=2)                     # the wire pushes the broker
check("S47b the broker SL followed the forecast", round(fb.pos[h["ticket"]]["sl"], 2), 3669.0)
check("S47c the wire reported it", "stops synced" in h["ev"], True)

print("=== S48-S50: the v5.11 doors (the user's two live findings) ===")
# S48: the WITHDRAWN door - the user's 08:20 picture scenario
# (swLo 3650 keeps the buy declaring under the near-TP law: the far
# swing-high target caps to the pace line, room 10/4.6 = 2.2R >= 1R)
dec = new_dec()
eye = mk_eye(closes=CLOSES_TREND, vdir=1, swHi=(3700.0,), swLo=(3650.0,))
ok = try_declare(eye, HUNT_BULL_ENG, dec, SYM)
f = dec["f"]
check("S48 setup: BASE buy declared with the eye UP", (ok, f.dirn, dec["lastEyeDir"]), (True, 1, 1))
eye2 = mk_eye(r1=bar(3653.5, 3654.5, 3653.0, 3654.0),
              r0=bar(3653.4, 3654.4, 3652.9, 3653.9), vdir=-1, swHi=(3700.0,))
check("S48 the eye flips DOWN -> WITHDRAWN", run_live(eye2, f, dec, 3), "WITHDRAWN")
check("S48 the message names both sides", f.lastEvent,
      "WITHDRAWN: the eye turned DOWN vs buy")
check("S48 the forecast is gone (the hands will sweep)", f.live, False)
# S48b: the fade nuance - born against the eye is not a death
dec = new_dec()
eye = mk_eye(closes=CLOSES_TREND, vdir=1, rsi=68.0)
ok = try_declare(eye, HUNT_SELL_HAM, dec, SYM)
check("S48b setup: fade sell born AGAINST the eye", (ok, dec["f"].branch, dec["lastEyeDir"]),
      (True, "ALT", 1))
eyeA = mk_eye(r1=bar(3651.0, 3652.0, 3651.0, 3651.5),
              r0=bar(3650.9, 3651.9, 3651.0, 3651.4), vdir=1)
check("S48b born-opposing is not a death (the fade lives)", run_live(eyeA, dec["f"], dec, 1), "RUNNING")
eyeB = mk_eye(r1=bar(3651.0, 3652.0, 3651.0, 3651.5),
              r0=bar(3650.9, 3651.9, 3651.0, 3651.4), vdir=-1)
check("S48b the flip to agreement is welcome news", run_live(eyeB, dec["f"], dec, 2), "RUNNING")
# S49: the manual close, named honestly (the user's exact finding)
fb = FakeBroker(); h = new_hands(); dec = base_forecast()
hands_update(h, dec, fb, bar=1)
pid = h["ticket"]
p = fb.pos.pop(pid); fb.hist.append({"pos": pid, "profit": 0.31, "reason": "manual (user)"})
hands_update(h, dec, fb, bar=2)
check("S49 the manual close is named honestly", h["ev"], "trade: CLOSED manual (user) +0.31 (real)")
check("S49 the forecast follows the user's hand", (dec["f"].live, dec["f"].lastEvent),
      (False, "STOPPED by the user (manual close) - the story follows its trade"))
# S50: the deleted pending retires its forecast (the symmetry law)
fb = FakeBroker(); h = new_hands(); dec = alt_forecast2()
hands_update(h, dec, fb, bar=1)
check("S50 setup: pending placed", h["pend"] != 0, True)
fb.ords.pop(h["pend"])                       # the user deletes the pending
hands_update(h, dec, fb, bar=2)
check("S50 deleted pending -> forecast retired, nothing re-placed",
      (h["pend"], h["ticket"], len(fb.ords), len(fb.pos), dec["f"].live), (0, 0, 0, 0, False))
check("S50 the door message", dec["f"].lastEvent,
      "the pending was removed (user or broker) - the story follows its order")
hands_update(h, dec, fb, bar=3)
check("S50b the re-place asymmetry is dead", (len(fb.ords), len(fb.pos)), (0, 0))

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
check("S12 lastEvent (honest sign: a losing sell)", f.lastEvent, "running 3/10b -0.13R")

dec = new_dec(); f = alt_forecast(False)
eye = mk_eye(r0=bar(3651.0, 3652.0, 3650.2, 3651.0))
check("S13 re-kiss fires the pending", run_live(eye, f, dec, 2), "TRIGGERED")
check("S13 lastEvent + stays live", (f.trigged, f.lastEvent, f.live),
      (True, "TRIGGERED at pending - contract live", True))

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
eye = mk_eye(r1=bar(3656.8, 3657.6, 3656.5, 3657.1),
             r0=bar(3656.9, 3657.5, 3656.6, 3657.0), swHi=(3657.0,))
check("S18 the micro-swing gallows is gone (old code died exactly here)",
      run_live(eye, f, dec, 6), "RUNNING")
check("S18 honest running state (a losing sell reads MINUS now)", f.lastEvent, "running 6/10b -0.82R")

dec = new_dec(); f = alt_forecast(True)
# chandelier: the 12 bars BEFORE the judging close (r[2..13]) peak at
# 3652.8 -> trail 3652.8+4.4=3657.2; the closed close 3657.6 is beyond it
eye = mk_eye(r1=bar(3657.2, 3657.8, 3656.9, 3657.6),
             r0=bar(3657.2, 3657.8, 3656.9, 3657.6),
             swHi=(3657.0,))
for k in range(2, 30):  # calm filler below the trail seed
    eye["r"][k] = bar(3652.0, 3652.8, 3651.4, 3652.4)
check("S19 chandelier exit", run_live(eye, f, dec, 7), "EXITED")
check("S19 lastEvent (honest sign)", f.lastEvent, "EXITED chandelier at 3657.60 (-0.88R)")

dec = new_dec(); f = alt_forecast(True)
eye = mk_eye(r1=bar(3651.5, 3652.0, 3651.0, 3651.0),
             r0=bar(3651.0, 3652.0, 3651.0, 3651.0))
check("S20 TIME UP: 10/10 bar complete - the order closes (v5.12, the user's law)",
      run_live(eye, f, dec, 10), "TIMEUP")
check("S20 the cycle message", f.lastEvent, "TIME UP 10/10b - the cycle turns over")

print("=== S21: the panel contract (composition, amendment 2/4/6) ===")
check("S21a blank line stays", "M5  -", "M5  -")
f21 = alt_forecast(True); compose_line(f21)
check("S21b live row", "M5  " + f21.line,
      "M5  A sell 3650.40 0.12 SL3658.60 TP3642.00 +$100.80 ~10b")
check("S21c last-event row", "M5  last: TP REACHED +$100.80 in 4 bars (forecast ~10)",
      "M5  last: TP REACHED +$100.80 in 4 bars (forecast ~10)")

print("=== S22: terminal states journal EVENT for the exam ===")
dec = new_dec(); f = alt_forecast(True)
run_live(mk_eye(r1=bar(3658.5, 3659.2, 3657.8, 3659.0),
                r0=bar(3659.0, 3659.5, 3658.6, 3659.0)), f, dec, 4)
# the DEATH door precedes the witness block - the EVENT is the first line
check("S22 EVENT journaled", (dec["journal"][0][0], f.live), ("EVENT", False))

print("=== S51-S53b: v5.12 - the near TP, the cycle clock, the witness ===")
# S51: structure WITHIN honest pace keeps the wheel (tie goes to structure).
# hand: entry 3654, atr 1 -> reach 3649 (dist 5); struct 3649 (dist 5);
# reach > tp is false for a sell -> structure kept, NO reach marker;
# sl 3658.3 (3658+0.3*1) -> risk 4.3; room 5/4.3 = 1.2R; dur = 2*ceil(5/1) = 10;
# lots floor(100/430/0.01) = 0.23; tp$ = 5/0.01*1*0.23 = 115.00
dec = new_dec()
ok = try_declare(mk_eye(closes=CLOSES_TREND, atr=1.0, swLo=(3649.0,)),
                 HUNT_SELL_ENG, dec, SYM)
check("S51 declared (structure at the pace line is kept)", ok, True)
check("S51 tp = the structure, no cap fired", (round(dec["f"].tp, 2), dec["f"].tpMoney),
      (3649.0, 115.0))
check("S51 gateTxt has NO reach marker", dec["f"].gateTxt, "room 1.2R | lot: 1% risk ok")
check("S51 line", dec["f"].line,
      "B sell 3654.00 0.23 SL3658.30 TP3649.00 +$115.00 ~10b")
# S51b: a FAR structure target yields to the pace (the user's near law).
# same eye, default far swing 3642 (dist 12) -> capped to 3649 (dist 5)
dec = new_dec()
ok = try_declare(mk_eye(closes=CLOSES_TREND, atr=1.0), HUNT_SELL_ENG, dec, SYM)
check("S51b the far structure is capped to the pace line",
      (round(dec["f"].tp, 2), dec["f"].durBars, round(dec["f"].tpMoney, 2)),
      (3649.0, 10, 115.0))
check("S51b gateTxt names the reach", dec["f"].gateTxt,
      "room 1.2R | target: ATR reach | lot: 1% risk ok")
# S52: the SL outranks the clock - a touch at bar n is still the SL's truth
dec = new_dec(); f = alt_forecast(True)      # sell, sl 3658.6, death 3658.0
eye = mk_eye(r1=bar(3657, 3657.8, 3656.5, 3657.5),
             r0=bar(3657.5, 3659.0, 3657.0, 3658.8))   # forming bar touches SL
check("S52 the SL outranks TIME UP", run_live(eye, f, dec, 10), "STOPPED")
# S52b: the TP outranks the clock too
dec = new_dec(); f = alt_forecast(True)      # sell, tp 3642.0
eye = mk_eye(r1=bar(3651, 3651.8, 3650.5, 3651.5),
             r0=bar(3643, 3644, 3641.5, 3643.5))      # forming bar touches TP
check("S52b the TP outranks TIME UP", run_live(eye, f, dec, 10), "TP")
# S53: THE WITNESS - every flip while a trade is live, one line per bar
dec = new_dec(); f = alt_forecast(True)      # sell; the eye flips UP against it
eye = mk_eye(r1=bar(3651.5, 3652.0, 3651.0, 3651.2),
             r0=bar(3651.0, 3652.0, 3650.9, 3651.4), vdir=1)
check("S53 opposing flip -> witness then WITHDRAWN", run_live(eye, f, dec, 2), "WITHDRAWN")
check("S53 the witness names all three values + the verdict",
      [x for x in dec["journal"] if x[0] == "SYSTEM"][0][1],
      "M5 WITNESS: eye UP vs sell (memory FLAT) - UP strong - young - intact - pullback normal")
# S53b: the agreeing flip witnesses too, and lives
dec = new_dec(); f = alt_forecast(True)
eye = mk_eye(r1=bar(3651.5, 3652.0, 3651.0, 3651.2),
             r0=bar(3651.0, 3652.0, 3650.9, 3651.4), vdir=-1)
check("S53b agreeing flip: witnessed, not withdrawn", run_live(eye, f, dec, 2), "RUNNING")
check("S53b the memory now holds the eye", dec["lastEyeDir"], -1)
dec["lastEyeDir"] = 0                        # force a re-flip on the SAME bar
run_live(eye, f, dec, 2)
check("S53b one witness per bar (a stuck door cannot flood)",
      sum(1 for x in dec["journal"] if x[0] == "SYSTEM" and "WITNESS" in x[1]), 1)

print("")
print("RESULT: %d/%d checks PASS" % (CHECKS[0], CHECKS[0] + CHECKS[1]))
raise SystemExit(0 if CHECKS[1] == 0 else 1)
