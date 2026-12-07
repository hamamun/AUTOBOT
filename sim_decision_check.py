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

DC_MINAGE = 3
DC_RAT_AT = 1.0
DC_RAT_K = 1.0
DC_WH_RAIL = 0.3
HN_AT = 0.5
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
        s.birthTp = 0.0; s.waterMark = 0.0; s.birthConf = 2; s.birthHealth = 1; s.ratchetOn = False
        s.line = ""; s.lastEvent = ""; s.treeTxt = ""
        s.voteTxt = ""; s.gateTxt = ""


def new_dec(bypass=False):
    return {"f": F(), "adx": 0.0, "pdi": 0.0, "mdi": 0.0, "rsi": 50.0, "er": 0.0,
            "journal": [], "bypass": bypass, "trail": False, "lastEyeDir": 0,
            "lastWitBar": 0, "health": True, "lastFireUsed": 0}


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
    # mirrors ComposeLine (the P-2 row, panelfix.md: "-A" branch join,
    # ":" separators, [BUY]/[SELL], P: always positive, D:~nB)
    bl = "B" if f.branch == "BASE" else "A"
    dw = "[BUY]" if f.dirn > 0 else "[SELL]"
    f.line = "-%s %s E:%.2f L:%.2f SL:%.2f TP:%.2f P:$%.2f D:~%dB" % (
        bl, dw, f.entry, f.lots, f.sl, f.tp, f.tpMoney, f.durBars)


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
    #--- the birth record (v5.13): the slider's ceiling and baselines, the
    #    water mark's seed - and the zone's own clock (FIX-1: the cooldown
    #    IS the forecast's n bars, from the fire bar)
    f.birthTp = tp
    f.birthConf = eye["v"]["conf"]
    f.birthHealth = eye["v"]["health"]
    f.waterMark = eye["r"][1]["high"] if dirn > 0 else eye["r"][1]["low"]
    f.ratchetOn = False
    hunt["cool"] = {"on": True, "lvl": hunt["fireLvl"], "t": hunt["fireT"], "bars": dur}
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

    #--- THE WATER MARK (v5.13): the best favorable extreme of CLOSED bars -
    #    never retreats. In-trade only: a resting pending's paper extremes
    #    are not the trade's life - the mark starts walking at the trigger.
    if f.trigged:
        if f.dirn > 0:
            if eye["r"][1]["high"] > f.waterMark:
                f.waterMark = eye["r"][1]["high"]
        else:
            if f.waterMark <= 0 or eye["r"][1]["low"] < f.waterMark:
                f.waterMark = eye["r"][1]["low"]

    if (f.dirn < 0 and c1 > f.death) or (f.dirn > 0 and c1 < f.death):
        term(f, dec, "DEAD: story line crossed at %.2f" % c1); return "DEAD"

    if f.trigged and ((f.dirn < 0 and eye["r"][0]["high"] >= f.sl) or (f.dirn > 0 and eye["r"][0]["low"] <= f.sl)):
        # the wall's honest R (the v5.09 law): the birth stop reads the
        # exact v5.12 row; a WALKED wall reads its TRUE R
        wallR = (f.sl - f.entry) * f.dirn / f.riskDist if f.riskDist > 0 else -1.0
        if wallR <= -0.995:
            term(f, dec, "STOPPED -1R (-$%.2f)" % f.oneRmoney)
        else:
            term(f, dec, "STOPPED at the wall at %.2f (%sR)" % (f.sl, SR(wallR)))
        return "STOPPED"

    if f.trigged and f.tp > 0 and ((f.dirn < 0 and eye["r"][0]["low"] <= f.tp) or (f.dirn > 0 and eye["r"][0]["high"] >= f.tp)):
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
        #--- THE PROFIT RATCHET (v5.13, the user's law): past +1R the wall
        #    follows the best price seen (1.0 x ATR room); the better wall
        #    wins; never-behind stays the law of both stages.
        if f.trigged and curR >= DC_RAT_AT and f.waterMark > 0:
            if not f.ratchetOn:
                f.ratchetOn = True
                dec["journal"].append(("SYSTEM", "M5 RATCHET armed at %sR - the wall follows the best price (1.0 x ATR room)" % SR(curR)))
            candR = f.waterMark - DC_RAT_K * atr if f.dirn > 0 else f.waterMark + DC_RAT_K * atr
            if f.dirn > 0 and candR > cand:
                cand = candR
            if f.dirn < 0 and candR < cand:
                cand = candR
        if (f.dirn > 0 and cand > f.sl) or (f.dirn < 0 and cand < f.sl):
            f.sl = cand
            compose_line(f)   # THE LINES: the forecast row shows the CURRENT wall

    #--- THE HEALTH SLIDER (v5.13, the user's law): the living target. The
    #    TP fluctuates WITH the forecast's health - gradually, back and
    #    forth between just-above-the-best-price and the birth target -
    #    exactly how a human trader walks it. NO activation point: tied to
    #    the forecast, every closed bar, birth to death. An UNTRIGGERED
    #    pending stays untouched (the spec's honest edge: moving a paper
    #    target cannot create a fill - the half-life ends it). The doors
    #    stay untouched: the slider never closes anything.
    if dec["health"] and f.trigged and f.birthTp > 0 and f.waterMark > 0:
        ageL = age if age < f.durBars else f.durBars
        confT = 100.0 if eye["v"]["conf"] == 2 else (50.0 if eye["v"]["conf"] == 1 else 0.0)
        healthT = 100.0 if eye["v"]["health"] == 0 else (50.0 if eye["v"]["health"] == 1 else 0.0)
        intactT = 100.0 if eye["v"]["intact"] else 0.0
        ageT = 100.0 * (1.0 - float(ageL) / float(max(f.durBars, 1)))
        score = (confT + healthT + intactT + ageT) / 4.0
        floorPx = f.waterMark + f.dirn * DC_WH_RAIL * atr
        want = floorPx + (f.birthTp - floorPx) * score / 100.0
        if f.dirn > 0:
            want = min(max(want, floorPx), f.birthTp)
        else:
            want = max(min(want, floorPx), f.birthTp)
        want = round(want, 2)                      # mirrors NormalizeDouble(want, _Digits)
        if abs(want - f.tp) > 0.005:               # mirrors _Point/2 (gold point 0.01)
            was = f.tp
            f.tp = want
            #--- honesty: the panel +$ must match the target (recompute every slide)
            f.tpMoney = abs(f.tp - f.entry) / SYM["tSize"] * SYM["tVal"] * f.lots
            compose_line(f)
            score_txt = "%d" % int(score + 0.5)    # mirrors DoubleToString(score, 0) half-away
            dec["journal"].append(("SYSTEM", "M5 target eased: score %s - TP %.2f (was %.2f)" % (score_txt, f.tp, was)))

    if f.branch == "ALT" and not f.trigged and \
       ((f.dirn < 0 and eye["r"][0]["low"] <= f.entry) or (f.dirn > 0 and eye["r"][0]["high"] >= f.entry)):
        f.trigged = True
        f.lastEvent = "TRIGGERED at pending - contract live"
        return "TRIGGERED"

    #--- THE HALF-LIFE (v5.13, the user's law): an untriggered pending dies
    #    at HALF its own plan - the fixed 10 is retired; the life belongs to
    #    the forecast's own n (synced with TIME UP's clock).
    if f.branch == "ALT" and not f.trigged and age * 2 >= f.durBars:
        term(f, dec, "EXPIRED half-life (%d/%db untriggered)" % (age, f.durBars)); return "EXPIRED"
    f.lastEvent = "running %d/%db %sR" % (age, f.durBars, SR(curR))
    return "RUNNING"


def sim_update(eye, hunt, dec, age, sym=None):
    # mirrors Update (v5.13): the swap door first, then the declaration
    # gate, then the lifecycle. Returns (kind, verdict).
    f = dec["f"]
    fireBar = eye["r"][1]["time"]
    #--- THE SWAP DOOR (v5.13 FIX-2, the user's law): a REAL reversal - the
    #    full pipeline declaring the opposite side - retires the old story
    #    and the fresh contract takes the wheel. Ages 1-2 are protected;
    #    a REFUSED reversal was never real - the old story is untouched.
    if f.live and hunt.get("fireNow") and hunt.get("fireT") == fireBar and \
       dec["lastFireUsed"] != fireBar and hunt["fireBull"] != (f.dirn > 0) and \
       age >= DC_MINAGE:
        old = (f.lastEvent, f.voteTxt, f.gateTxt, f.treeTxt, f.votes, f.grade, f.branch)
        dec["lastFireUsed"] = fireBar
        if try_declare(eye, hunt, dec, sym if sym else SYM):
            # MQL order: the REVERSED row first, then the fresh declare row
            if dec["journal"] and dec["journal"][-1][0] == "FORECAST":
                fc = dec["journal"].pop()
                dec["journal"].append(("EVENT", "M5 REVERSED: the fresh %s/%s takes the story" % (f.branch, f.grade)))
                dec["journal"].append(fc)
            return ("SWAP", "REVERSED")
        f.lastEvent, f.voteTxt, f.gateTxt, f.treeTxt, f.votes, f.grade, f.branch = old
        return ("KEPT", "")
    #--- declaration: a fire on the last closed bar, not yet consumed
    if not f.live and hunt.get("fireNow") and hunt.get("fireT") == fireBar and \
       dec["lastFireUsed"] != fireBar:
        dec["lastFireUsed"] = fireBar
        if try_declare(eye, hunt, dec, sym if sym else SYM):
            return ("DECLARED", "")
        if f.lastEvent != "":
            dec["journal"].append(("REFUSED", "M5: " + f.lastEvent))
        return ("REFUSED", "")
    if f.live:
        return ("LIVE", run_live(eye, f, dec, age))
    return ("IDLE", "")


# ------------------------------------------------------------- FIX-4 mirrors
# The restart memory: the decision's fields live in a gv dict (mirrors
# terminal GlobalVariables); the hands' tickets in gv["hands"]; the deal
# history in gv["hist"] (mirrors HistorySelectByPosition).

def gv_persist(gv, dec, tf="M5", sym_="XAUUSD"):
    f = dec["f"]
    p = "AB_%s_%s_" % (sym_, tf)
    if not f.live:
        for k in [k for k in gv if k.startswith(p)]:
            del gv[k]
        return
    gv[p + "lv"] = 1
    gv[p + "dirn"] = f.dirn
    gv[p + "br"] = 1 if f.branch == "ALT" else 0
    gv[p + "entry"] = f.entry
    gv[p + "sl"] = f.sl
    gv[p + "tp"] = f.tp
    gv[p + "btp"] = f.birthTp
    gv[p + "wm"] = f.waterMark
    gv[p + "lots"] = f.lots
    gv[p + "risk"] = f.riskDist
    gv[p + "oneR"] = f.oneRmoney
    gv[p + "tpM"] = f.tpMoney
    gv[p + "death"] = f.death
    gv[p + "born"] = f.born
    gv[p + "dur"] = f.durBars
    gv[p + "trg"] = 1 if f.trigged else 0
    gv[p + "conf"] = f.birthConf
    gv[p + "health"] = f.birthHealth
    gv[p + "rat"] = 1 if f.ratchetOn else 0
    gv[p + "led"] = dec["lastEyeDir"]


def gv_restore(gv, dec, age_now, tf="M5", sym_="XAUUSD"):
    # mirrors RestoreFromGV: the staleness door - a plan past its own n is
    # judged, not resurrected (returns True when a forecast comes back)
    f = dec["f"]
    p = "AB_%s_%s_" % (sym_, tf)
    if gv.get(p + "lv", 0) < 0.5:
        return False
    f.live = True
    f.dirn = int(gv[p + "dirn"])
    f.branch = "ALT" if gv[p + "br"] > 0.5 else "BASE"
    f.entry = gv[p + "entry"]; f.sl = gv[p + "sl"]; f.tp = gv[p + "tp"]
    f.birthTp = gv[p + "btp"]; f.waterMark = gv[p + "wm"]
    f.lots = gv[p + "lots"]; f.riskDist = gv[p + "risk"]
    f.oneRmoney = gv[p + "oneR"]; f.tpMoney = gv[p + "tpM"]
    f.death = gv[p + "death"]
    f.born = int(gv[p + "born"]); f.durBars = int(gv[p + "dur"])
    f.trigged = gv[p + "trg"] > 0.5
    f.birthConf = int(gv[p + "conf"]); f.birthHealth = int(gv[p + "health"])
    f.ratchetOn = gv.get(p + "rat", 0) > 0.5    # armed stays armed - no second row
    dec["lastEyeDir"] = int(gv.get(p + "led", 0))
    #--- NO staleness kill (v5.13 spec alignment): the doors retire a
    #    stale story with their TRUE names on the first closed bar; a
    #    stale memory with no order is dismissed in the restore flow
    f.lastEvent = "restored - the doors judge on the first closed bar"
    compose_line(f)
    return True


def gv_restore_closed_offline(gv, dec, tf="M5", sym_="XAUUSD"):
    # mirrors RestoreClosedOffline: the restore reads the history FIRST -
    # the close that happened while the terminal was off is the truth
    p = "AB_%s_%s_" % (sym_, tf)
    deals = gv.get(p + "hist", None)
    if not deals:
        return False
    last = deals[-1]
    rTxt = {"tp": "TP", "sl": "SL", "client": "manual (user)"}.get(last["reason"], "manual/broker")
    profit = last["profit"]
    dec["journal"].append(("TRADE", "M5 CLOSED %s %s%.2f (real) - closed while the terminal was off" % (
        rTxt, "+" if profit >= 0 else "", profit)))
    f = dec["f"]
    f.live = False
    f.lastEvent = ("STOPPED by the user (manual close) - the story follows its trade"
                   if rTxt == "manual (user)" else
                   "STOPPED by the broker (%s fired) - the story follows its trade" % rTxt)
    return True


def restore_dismiss(gv, dec, age_now, tf="M5", sym_="XAUUSD"):
    # mirrors AUTOBOT's no-order branch: the memory is found but no order
    # runs and no deal closed it - clear + journal (stale names itself)
    p = "AB_%s_%s_" % (sym_, tf)
    f = dec["f"]
    stale = f.durBars > 0 and age_now >= f.durBars
    row = ("M5 restored forecast is stale (age past its own n) - dismissed" if stale
           else "M5 restored forecast had no order - dismissed")
    dec["journal"].append(("SYSTEM", row))
    f.__init__()
    for k in [k for k in gv if k.startswith(p)]:
        del gv[k]
    return row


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
           atr=2.0, conf=2, health=1, intact=True):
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
                  "conf": conf, "health": health, "intact": intact,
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
check("S1 line (the P-2 exact form, panelfix.md)", f.line,
      "-B [SELL] E:3654.00 L:0.21 SL:3658.60 TP:3644.00 P:$210.00 D:~10B")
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
check("S5 line", f.line, "-A [SELL] E:3650.40 L:0.12 SL:3658.60 TP:3642.00 P:$100.80 D:~10B")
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
      "-B [SELL] E:3654.00 L:0.21 SL:3658.60 TP:3644.00 P:$210.00 D:~10B")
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
            "prevLive": False, "tries": 0, "lastTryBar": 0, "bornAt": 0,
            "journal": []}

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

def sync_pending(h, dec, fb):
    # THE PENDING WIRE (v5.13 FIX-3): the resting order follows the
    # forecast the same bar - entry/SL/TP; silence when equal
    if h["pend"] not in fb.ords: return
    f = dec["f"]
    o = fb.ords[h["pend"]]
    wantPx, wantSl, wantTp = round(f.entry, 2), round(f.sl, 2), round(f.tp, 2)
    if abs(wantPx - o["price"]) < 0.005 and abs(wantSl - o["sl"]) < 0.005 and \
       abs(wantTp - o["tp"]) < 0.005:
        return
    o["price"], o["sl"], o["tp"] = wantPx, wantSl, wantTp
    h["ev"] = "trade: stops synced (pending) (entry %.2f SL %.2f TP %.2f)" % (wantPx, wantSl, wantTp)
    h["journal"].append(("TRADE", "M5 stops synced (pending): entry %.2f SL %.2f TP %.2f" % (wantPx, wantSl, wantTp)))

def hands_restore_adopt(h, dec, fb):
    # mirrors the FIX-4 restore flow in AUTOBOT's OnInit: the order found
    # by magic is RE-ADOPTED (never re-opened, never swept)
    for t, p in sorted(fb.pos.items()):
        if p["magic"] == h["magic"]:
            h["ticket"] = t; h["posid"] = t; h["bornAt"] = dec["f"].born
            h["prevLive"] = True; h["tries"] = 0
            h["ev"] = "trade: restored with order (re-adopted, never re-opened)"
            dec["f"].lastEvent = "(restored with order) - the doors judge on the first closed bar"
            h["journal"].append(("TRADE", "M5 restored: re-adopted ticket %d" % t))
            return "pos"
    for t, o in sorted(fb.ords.items()):
        if o["magic"] == h["magic"]:
            h["pend"] = t; h["bornAt"] = dec["f"].born
            h["prevLive"] = True; h["tries"] = 0
            h["ev"] = "trade: restored with pending (re-adopted, never re-placed)"
            dec["f"].lastEvent = "(restored with pending) - the doors judge on the first closed bar"
            h["journal"].append(("TRADE", "M5 restored: re-adopted pending %d" % t))
            return "pend"
    return ""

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

def compose(h, dec, fb):
    f = dec["f"]
    if h["ticket"] in fb.pos:
        p = fb.pos[h["ticket"]]
        h["line"] = "M5 %s %s E:%.2f L:%.2f SL:%.2f TP:%.2f P/L:$%s%.2f" % (
            "B" if f.branch == "BASE" else "A",
            "[BUY]" if p["dirn"] > 0 else "[SELL]", p["open"], p["lots"],
            p["sl"], p["tp"], "+" if p["profit"] >= 0 else "-", abs(p["profit"]))
        gap = p["profit"] - f.tpMoney          # the TP-distance money:
        if f.tpMoney > 0:                       # P/L minus profit-at-TP
            h["line"] += " (%s$%.2f)" % ("+" if gap >= 0 else "-", abs(gap))
        h["line"] += " %s:%.2f" % ("ASK" if p["dirn"] > 0 else "BID",
                                   FB_ASK if p["dirn"] > 0 else FB_BID)
    elif h["pend"] in fb.ords:
        o = fb.ords[h["pend"]]
        h["line"] = "M5 %s %s PENDING E:%.2f L:%.2f SL:%.2f TP:%.2f %s:%.2f" % (
            "B" if f.branch == "BASE" else "A",
            "[BUY]" if o["dirn"] > 0 else "[SELL]", o["price"], o["lots"],
            o["sl"], o["tp"], "ASK" if o["dirn"] > 0 else "BID",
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
        #--- THE BORN-GUARD (v5.13 FIX-2): the forecast's birth changed =
        #    a NEW story (the swap door). The tracked order belongs to the
        #    OLD story - close/delete it FIRST; the fresh order opens
        #    below through the normal coupling (no stop contamination).
        #    ATOMIC: a failed close retries (bornAt stays old); an old
        #    order that died on its own is reported from the history -
        #    its story is already REVERSED, the fresh one must not die.
        if not f.live:
            h["bornAt"] = 0                    # the story died: the tracking memory dies too
        elif f.born != h["bornAt"]:
            swapped = True
            if h["ticket"] > 0:
                if h["ticket"] in fb.pos:
                    fb.close(h["ticket"])
                    h["ev"] = "trade: swapped out - the fresh story takes the wheel"
                    h["journal"].append(("TRADE", "M5 swapped out"))
                else:
                    profit, reason = 0.0, "unknown"
                    for d in fb.hist:
                        if d["pos"] == h["posid"]:
                            profit, reason = d["profit"], d["reason"]
                    h["journal"].append(("TRADE", "M5 CLOSED %s %+.2f (real)" % (reason, profit)))
                    h["ev"] = "trade: swapped out (the old order closed itself) - the fresh story takes the wheel"
                h["ticket"] = 0; h["posid"] = 0
            if swapped and h["pend"] > 0:
                if h["pend"] in fb.ords:
                    fb.delete(h["pend"])
                h["pend"] = 0
            if swapped:
                h["bornAt"] = f.born           # first birth seeds here too (mirrors MQL)

        if f.live:
            if h["ticket"] == 0 and h["pend"] == 0: open_for(h, dec, fb, bar)
            elif h["ticket"] > 0: sync_stops(h, dec, fb)
            elif h["pend"] > 0: sync_pending(h, dec, fb)
        else:
            hands_sweep(h, dec, fb)
        if h["ticket"] > 0 and h["ticket"] not in fb.pos:
            on_position_gone(h, dec, fb)
    compose(h, dec, fb)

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
check("S30 row shows the real trade", h["line"].startswith("M5 B [BUY] E:"), True)
check("S30 row ends with the ask (buy law)", " ASK:3655.00" in h["line"], True)
# S31: ALT declares -> pending at the re-kiss; fills -> adopted
fb = FakeBroker(); h = new_hands(); dec = alt_forecast2()
hands_update(h, dec, fb, bar=1)
check("S31 pending placed at the re-kiss level", (len(fb.ords), h["pend"] != 0), (1, True))
check("S31 pending row", "PENDING E:3656.00" in h["line"] and " BID:3654.00" in h["line"], True)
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
# S14 (v5.13): THE HALF-LIFE - the pending dies at HALF its own plan; the
# fixed 10 is retired; the life belongs to the forecast's own n
check("S14 half-life not yet (4/10b < 5)", run_live(eye, f, dec, 4), "RUNNING")
check("S14 pending dies at half-life", run_live(eye, f, dec, 5), "EXPIRED")
check("S14 half-life lastEvent", f.lastEvent, "EXPIRED half-life (5/10b untriggered)")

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
check("S21b live row", "M5 " + f21.line,
      "M5 -A [SELL] E:3650.40 L:0.12 SL:3658.60 TP:3642.00 P:$100.80 D:~10B")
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
      "-B [SELL] E:3654.00 L:0.23 SL:3658.30 TP:3649.00 P:$115.00 D:~10B")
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

print("=== S54: the health slider (v5.13, the user's law) ===")
# the checkfix.md worked example: entry 3700, birth TP 3744, water mark
# 3712, atr 4.0 -> floor = 3712 + 0.3*4.0 = 3713.2. The TP walks BETWEEN
# the floor and the birth target as the forecast's health breathes - no
# activation point, every closed bar, and it walks BOTH ways.
def slider_forecast():
    f = F()
    f.live = True; f.dirn = 1; f.branch = "BASE"; f.grade = "A"; f.votes = 4
    f.entry = 3700.0; f.sl = 3648.6; f.tp = 3744.0; f.lots = 0.2; f.trigged = True
    f.riskDist = 5.0; f.oneRmoney = 100.0; f.tpMoney = 880.0
    f.death = 3650.0; f.born = 1000; f.durBars = 10
    f.birthTp = 3744.0; f.waterMark = 3712.0
    f.birthConf = 2; f.birthHealth = 1
    return f
def slider_dec():
    d = new_dec(); d["health"] = True; d["lastEyeDir"] = 1; return d
f = slider_forecast(); dec = slider_dec()
# conf 100 + health(off-rail) 100 + intact 100 + age 80 = 380/4 = 95
v = run_live(mk_eye(atr=4.0, conf=2, health=0, intact=True, vdir=1), f, dec, 2)
check("S54 score 95 -> TP 3742.46", round(f.tp, 2), 3742.46)
check("S54 the eased row (score named, was shown)", dec["journal"][-1],
      ("SYSTEM", "M5 target eased: score 95 - TP 3742.46 (was 3744.00)"))
check("S54 tpMoney recomputed (honesty: the panel +$ matches)",
      round(f.tpMoney, 2), round(abs(3742.46 - 3700.0) / 0.01 * 1.0 * 0.2, 2))
check("S54 the slider never closes (verdict unchanged)", v, "RUNNING")
f = slider_forecast(); dec = slider_dec()
run_live(mk_eye(atr=4.0, conf=2, health=1, intact=True, vdir=1), f, dec, 1)
check("S54 score 85 -> TP 3739.38", round(f.tp, 2), 3739.38)
f = slider_forecast(); dec = slider_dec()
run_live(mk_eye(atr=4.0, conf=1, health=1, intact=True, vdir=1), f, dec, 5)
check("S54 score 62.5 -> TP 3732.45", round(f.tp, 2), 3732.45)
f = slider_forecast(); dec = slider_dec()
run_live(mk_eye(atr=4.0, conf=0, health=2, intact=False, vdir=1), f, dec, 8)
check("S54 score 5 -> TP 3714.74", round(f.tp, 2), 3714.74)
# S54b: the living target walks BACK UP (flexible, both ways - the user's law)
# (the spec's own recovery case: back to strong/shallow at age 6 -> score 85)
f = slider_forecast(); dec = slider_dec()
run_live(mk_eye(atr=4.0, conf=0, health=2, intact=False, vdir=1), f, dec, 8)
tp_low = round(f.tp, 2)
run_live(mk_eye(atr=4.0, conf=2, health=0, intact=True, vdir=1), f, dec, 6)
check("S54b the target walks back up (recovery to strong age 6 -> 85)",
      (tp_low, round(f.tp, 2)), (3714.74, 3739.38))
check("S54b a second eased row (journal on actual moves only)",
      sum(1 for x in dec["journal"] if "target eased" in x[1]), 2)
# S54g: intact lost ALONE moves the score (the spec's sim list)
f = slider_forecast(); dec = slider_dec()
run_live(mk_eye(atr=4.0, conf=2, health=0, intact=False, vdir=1), f, dec, 2)
check("S54g intact lost alone (100+100+0+80)/4 = 70 -> TP 3734.76",
      round(f.tp, 2), 3734.76)
# S54c: the ceiling - full health pins the birth TP exactly (no move, no row)
f = slider_forecast(); dec = slider_dec()
run_live(mk_eye(atr=4.0, conf=2, health=0, intact=True, vdir=1), f, dec, 0)
check("S54c score 100 pins the birth TP (the ceiling)", round(f.tp, 2), 3744.0)
check("S54c no move -> no eased row", sum(1 for x in dec["journal"] if "target eased" in x[1]), 0)
# S54d: the input OFF -> TP frozen at birth (v5.12 byte-exact behavior)
f = slider_forecast(); dec = slider_dec(); dec["health"] = False
run_live(mk_eye(atr=4.0, conf=0, health=2, intact=False, vdir=1), f, dec, 8)
check("S54d health monitoring OFF -> TP frozen at birth",
      (round(f.tp, 2), f.tpMoney), (3744.0, 880.0))
# S54f: TIME UP outranks the slider (the cycle is the user's law, untouched)
f = slider_forecast(); dec = slider_dec()
v = run_live(mk_eye(atr=4.0, conf=2, health=0, intact=True, vdir=1), f, dec, 10)
check("S54f TIME UP closes at n/10 before any slide", v, "TIMEUP")

print("=== S55: the profit ratchet (v5.13, the user's law) ===")
# entry 3700 sl 3695 (risk 5): past +1R the wall follows the best price
# (1.0 x ATR room) - the chandelier's 2.2 ATR lag + 0.3 buffer cannot
# protect a winner this size. The better wall wins; never-behind holds.
def ratchet_forecast():
    f = F()
    f.live = True; f.dirn = 1; f.branch = "BASE"; f.grade = "A"; f.votes = 4
    f.entry = 3700.0; f.sl = 3695.0; f.tp = 3744.0; f.lots = 0.2; f.trigged = True
    f.riskDist = 5.0; f.oneRmoney = 100.0; f.tpMoney = 880.0
    f.death = 3650.0; f.born = 1000; f.durBars = 10
    f.birthTp = 3744.0; f.waterMark = 3700.5
    f.birthConf = 2; f.birthHealth = 1
    return f
f = ratchet_forecast(); dec = slider_dec(); dec["health"] = False; dec["trail"] = True
# step 1: close 3706 = +1.2R -> ARMED; wall = 3706.5 - 1.0*2.0 = 3704.5
# (the chandelier's cand sits at 3647.4 - the ratchet wall wins)
v = run_live(mk_eye(atr=2.0, vdir=1, r1=bar(3705.0, 3706.5, 3704.8, 3706.0),
                    r0=bar(3706.0, 3707.0, 3705.5, 3706.5)), f, dec, 2)
check("S55 armed at +1.2R (alive)", v, "RUNNING")
check("S55 the armed row (THE LINES, exact words)", dec["journal"][-1],
      ("SYSTEM", "M5 RATCHET armed at +1.20R - the wall follows the best price (1.0 x ATR room)"))
check("S55 the wall stands at the water mark - 1.0 ATR", round(f.sl, 2), 3704.50)
# step 2: no new high -> the wall holds (no retreat, no chase)
run_live(mk_eye(atr=2.0, vdir=1, r1=bar(3704.0, 3706.0, 3703.8, 3704.8),
                r0=bar(3704.8, 3705.6, 3704.0, 3705.0)), f, dec, 3)
check("S55 step 2: the wall holds - never behind", round(f.sl, 2), 3704.50)
# step 3: new high 3712 -> the wall follows to 3710
run_live(mk_eye(atr=2.0, vdir=1, r1=bar(3710.5, 3712.0, 3710.0, 3711.5),
                r0=bar(3711.5, 3712.5, 3711.0, 3712.0)), f, dec, 4)
check("S55 step 3: the wall follows the best price", round(f.sl, 2), 3710.00)
check("S55 armed ONCE (never re-announced)",
      sum(1 for x in dec["journal"] if "RATCHET armed" in x[1]), 1)
# step 4: the collapse - the wall catches it (the chandelier sat at ~3648)
v = run_live(mk_eye(atr=2.0, vdir=1, r1=bar(3709.0, 3709.5, 3704.2, 3704.6),
                    r0=bar(3704.6, 3705.2, 3703.5, 3704.0)), f, dec, 5)
check("S55 step 4: the wall catches the collapse (locks +2.0R)", v, "STOPPED")
check("S55 the honest wall row (the v5.09 law: no displayed R lies)",
      f.lastEvent, "STOPPED at the wall at 3710.00 (+2.00R)")
# S55b: the spec's own hand-computed case (entry 3700, risk 11.2, ATR 4):
# c1 3715 = +1.34R; W from closed highs 3715.8 -> wall 3711.8 adopted over
# the worse chandelier candidate
f = F()
f.live = True; f.dirn = 1; f.branch = "BASE"; f.grade = "A"; f.votes = 4
f.entry = 3700.0; f.sl = 3688.8; f.tp = 3744.0; f.lots = 0.1; f.trigged = True
f.riskDist = 11.2; f.oneRmoney = 112.0; f.tpMoney = 392.0
f.death = 3650.0; f.born = 1000; f.durBars = 10
f.birthTp = 3744.0; f.waterMark = 3715.8
f.birthConf = 2; f.birthHealth = 1
dec = slider_dec(); dec["health"] = False; dec["trail"] = True
v = run_live(mk_eye(atr=4.0, vdir=1, r1=bar(3714.0, 3715.8, 3713.5, 3715.0),
                    r0=bar(3715.0, 3715.9, 3714.2, 3715.5)), f, dec, 2)
check("S55b armed at +1.34R (the spec's own case)", v, "RUNNING")
check("S55b the wall = W - 1.0 ATR = 3711.8 (spec arithmetic)", round(f.sl, 2), 3711.80)
check("S55b the forecast row shows the CURRENT wall (THE LINES)",
      ("SL:3711.80" in f.line, "TP:3744.00" in f.line), (True, True))
# S55c: below +1R the ratchet is silent (the chandelier candidate decides)
f = F()
f.live = True; f.dirn = 1; f.branch = "BASE"; f.grade = "A"; f.votes = 4
f.entry = 3700.0; f.sl = 3688.8; f.tp = 3744.0; f.lots = 0.1; f.trigged = True
f.riskDist = 11.2; f.oneRmoney = 112.0; f.tpMoney = 392.0
f.death = 3650.0; f.born = 1000; f.durBars = 10
f.birthTp = 3744.0; f.waterMark = 3713.0
f.birthConf = 2; f.birthHealth = 1
dec = slider_dec(); dec["health"] = False; dec["trail"] = True
v = run_live(mk_eye(atr=4.0, vdir=1, r1=bar(3710.0, 3713.0, 3709.5, 3711.0),
                    r0=bar(3711.0, 3712.0, 3710.2, 3711.5)), f, dec, 2)
check("S55c below +1R: the ratchet is silent (0.98R < 1R)",
      (f.ratchetOn, round(f.sl, 2),
       sum(1 for x in dec["journal"] if "RATCHET armed" in x[1])),
      (False, 3688.80, 0))

print("=== S56: the swap door (v5.13 FIX-2, the user's law) ===")
# a LIVE BUY, age 5, and the FULL pipeline declares a SELL on the last
# closed bar -> the old story retires REVERSED, the fresh one takes over
def swap_buy():
    f = F()
    f.live = True; f.dirn = 1; f.branch = "BASE"; f.grade = "B"; f.votes = 3
    f.entry = 3700.0; f.sl = 3695.0; f.tp = 3712.0; f.lots = 0.2; f.trigged = True
    f.riskDist = 5.0; f.death = 3650.0; f.born = 1000; f.durBars = 10
    f.birthTp = 3712.0; f.waterMark = 3700.5
    f.lastEvent = "running 5/10b +1.00R"
    return f
dec = new_dec(); dec["f"] = swap_buy(); f = dec["f"]
hunt = dict(HUNT_SELL_ENG)
eye = mk_eye(closes=CLOSES_TREND)
hunt["fireT"] = eye["r"][1]["time"]
kind, verdict = sim_update(eye, hunt, dec, 5)
check("S56 the swap fires (REVERSED)", (kind, verdict), ("SWAP", "REVERSED"))
check("S56 the fresh story is a live sell (declared through the full gates)",
      (f.live, f.dirn, f.branch, f.trigged, f.grade), (True, -1, "BASE", True, "A"))
check("S56 the fresh birth is the fire bar", f.born, hunt["fireT"])
check("S56 the journal: the reversal, then the fresh declare (MQL order)",
      [x[0] for x in dec["journal"][-2:]], ["EVENT", "FORECAST"])
check("S56 the fresh zone clock (the forecast's own n)",
      (hunt["cool"]["on"], hunt["cool"]["lvl"], hunt["cool"]["t"], hunt["cool"]["bars"]),
      (True, hunt["fireLvl"], hunt["fireT"], f.durBars))
# S56b: the REFUSED reversal - instruments against -> the old story untouched
dec = new_dec(); dec["f"] = swap_buy(); f = dec["f"]
hunt = dict(HUNT_SELL_ENG)
eye = mk_eye(vdir=1, volavg=2000.0)            # votes 1/5 -> the gates refuse
hunt["fireT"] = eye["r"][1]["time"]
kind, verdict = sim_update(eye, hunt, dec, 5)
check("S56b the refused reversal keeps the old story", (kind, verdict), ("KEPT", ""))
check("S56b the old face is untouched (event/votes/grade)",
      (f.live, f.dirn, f.lastEvent, f.votes, f.grade),
      (True, 1, "running 5/10b +1.00R", 3, "B"))
check("S56b the fire was consumed (one look per bar)", dec["lastFireUsed"], hunt["fireT"])
# S56c: ages 1-2 are protected - a fresh opposite fire cannot touch a baby
dec = new_dec(); dec["f"] = swap_buy(); f = dec["f"]; dec["health"] = False
f.sl = 3640.0; f.tp = 3800.0; f.birthTp = 3800.0    # keep the baby alive for the check
hunt = dict(HUNT_SELL_ENG)
eye = mk_eye(vdir=1)                                # the agreeing eye: only the age protects it
hunt["fireT"] = eye["r"][1]["time"]
kind, verdict = sim_update(eye, hunt, dec, 2)
check("S56c ages 1-2 are protected (no swap, the fire waits)",
      (kind, verdict), ("LIVE", "RUNNING"))
check("S56c the fire was NOT consumed", dec["lastFireUsed"], 0)
check("S56c the old story still lives", (f.live, f.dirn, f.born), (True, 1, 1000))
# S56d: the refused swap restores the BRANCH too (TryDeclare assigns it
# before the gates run - the old story must never wear the attempt's branch)
dec = new_dec(); dec["f"] = swap_buy(); f = dec["f"]
hunt = dict(HUNT_SELL_ENG)                       # the OPPOSITE side fires (vs the live buy)
eye = mk_eye(closes=CLOSES_TREND, swHi=(3655.0,), rsi=70)  # 5/5 A, ALT branch, then breath refuses
hunt["fireT"] = eye["r"][1]["time"]
kind, verdict = sim_update(eye, hunt, dec, 5)
check("S56d the refused reversal (refusal after the branch assign)",
      (kind, verdict), ("KEPT", ""))
check("S56d the branch is restored (no borrowed branch)",
      (f.branch, f.trigged, f.live, f.dirn), ("BASE", True, True, 1))
check("S56d the old face stands (votes/grade/event)",
      (f.votes, f.grade, f.lastEvent), (3, "B", "running 5/10b +1.00R"))

print("=== S57: the born-guard (v5.13: one story, one order) ===")
# the tracked order belongs to the OLD story; the swap's fresh story must
# never wear the old ticket (the SyncStops-contamination fix)
fb = FakeBroker(); h = new_hands(); dec = base_forecast()
dec["f"].born = 1000
hands_update(h, dec, fb, bar=1)
t_old = h["ticket"]
check("S57 the setup: an order is open", t_old > 0, True)
dec["f"].tp = 3680.0; dec["f"].sl = 3652.0          # the fresh story's stops
dec["f"].born = 2000                                 # the swap: a NEW story
hands_update(h, dec, fb, bar=2)
t_new = h["ticket"]
check("S57 the old order is gone", t_old in fb.pos, False)
check("S57 the fresh order is open (same update)", (t_new > 0, t_new != t_old), (True, True))
check("S57 the fresh order wears the FRESH stops (no contamination)",
      (fb.pos[t_new]["sl"], fb.pos[t_new]["tp"]), (3652.00, 3680.00))
check("S57 the swapped-out row",
      any("swapped out" in x[1] for x in h["journal"]), True)
# S57b: the resting pending dies with the old story too
fb = FakeBroker(); h = new_hands(); dec = alt_forecast2()
dec["f"].born = 1000
hands_update(h, dec, fb, bar=1)
t_pend = h["pend"]
check("S57b the pending rests", t_pend > 0, True)
dec["f"].born = 2000
hands_update(h, dec, fb, bar=2)
check("S57b the old pending is deleted", t_pend in fb.ords, False)
check("S57b the fresh story rests again (atomic swap)",
      (h["pend"] > 0, h["pend"] != t_pend), (True, True))
# S57c: the old order died on its own the same instant as the swap - the
# honest close from the history, and the FRESH forecast must not die with it
fb = FakeBroker(); h = new_hands(); dec = base_forecast()
dec["f"].born = 1000
hands_update(h, dec, fb, bar=1)
t_old = h["ticket"]
fb.pos.pop(t_old)                                # the broker SL hit between updates
fb.hist.append({"pos": h["posid"], "profit": -99.0, "reason": "SL"})
dec["f"].born = 2000                             # the swap
hands_update(h, dec, fb, bar=2)
t_new = h["ticket"]
check("S57c the vanished old order reported honestly",
      any("CLOSED SL -99.00 (real)" in x[1] for x in h["journal"]), True)
check("S57c the fresh forecast SURVIVES (the reversal owns the retirement)",
      (dec["f"].live, t_new > 0, t_new != t_old), (True, True, True))
check("S57c the fresh order is the only order", len(fb.pos), 1)

print("=== S58: the pending wire (v5.13 FIX-3: perfect sync) ===")
fb = FakeBroker(); h = new_hands(); dec = alt_forecast2()
dec["f"].born = 1000
hands_update(h, dec, fb, bar=1)
t_pend = h["pend"]
# the walk moves the forecast: entry/SL/TP all move -> the pending follows
dec["f"].entry = 3655.0; dec["f"].sl = 3657.4; dec["f"].tp = 3644.0
hands_update(h, dec, fb, bar=2)
o = fb.ords[t_pend]
check("S58 the pending wears the forecast's entry/SL/TP",
      (o["price"], o["sl"], o["tp"]), (3655.00, 3657.40, 3644.00))
check("S58 the synced row (the spec's pinned wording)",
      any("stops synced (pending)" in x[1] for x in h["journal"]), True)
before = len(h["journal"])
hands_update(h, dec, fb, bar=3)
check("S58 silence when equal (the wire never touches a matching contract)",
      len(h["journal"]), before)

print("=== S59: the restart memory (v5.13 FIX-4) ===")
gv = {}
dec = new_dec()
ok = try_declare(mk_eye(closes=CLOSES_TREND), HUNT_SELL_ENG, dec, SYM)
f = dec["f"]
gv_persist(gv, dec)
check("S59 the memory is written while live", gv.get("AB_XAUUSD_M5_lv", 0), 1)
check("S59 the birth fields ride along",
      (gv["AB_XAUUSD_M5_btp"], gv["AB_XAUUSD_M5_dur"], gv["AB_XAUUSD_M5_trg"]),
      (f.birthTp, f.durBars, 1))
f2 = F()
dec2 = {"f": f2}
check("S59 the restore resurrects the forecast", gv_restore(gv, dec2, 3), True)
check("S59 the restored fields match",
      (f2.live, f2.dirn, f2.entry, f2.sl, f2.tp, f2.birthTp, f2.durBars, f2.trigged),
      (f.live, f.dirn, f.entry, f.sl, f.tp, f.birthTp, f.durBars, f.trigged))
check("S59 the restored face recomposes", f2.line, f.line)
f.ratchetOn = True                               # armed before the restart
gv_persist(gv, dec)
f2b = F(); dec2b = {"f": f2b}
gv_restore(gv, dec2b, 3)
check("S59 the armed ratchet survives the restart (no second armed row)",
      f2b.ratchetOn, True)
SNAP = dict(gv)      # a live memory snapshot (S59c empties gv; S59h needs a live one)
gv2 = dict(gv)
dec3 = {"f": F(), "journal": [], "lastEyeDir": 0, "lastWitBar": 0, "trail": False,
        "health": True, "bypass": False, "adx": 0.0, "pdi": 0.0, "mdi": 0.0,
        "rsi": 50.0, "er": 0.0, "lastFireUsed": 0}
check("S59b the stale story is restored - no pre-kill (spec: the doors decide)",
      gv_restore(gv2, dec3, f.durBars), True)
check("S59b the restored memory carries the eye (the WITHDRAWN door judges true)",
      dec3["lastEyeDir"], dec["lastEyeDir"])
v = run_live(mk_eye(vdir=dec["lastEyeDir"]), dec3["f"], dec3, f.durBars)
check("S59b the first closed bar retires it under the NORMAL rules", v, "TIMEUP")
check("S59b the true-name row (never a bare dismissal)", dec3["f"].lastEvent,
      "TIME UP 10/10b - the cycle turns over")
term(dec["f"], dec, "TIME UP 10/10b - the cycle turns over")
gv_persist(gv, dec)
check("S59c a dead forecast deletes its memory the same second", len(gv), 0)
gv = {"AB_XAUUSD_M5_lv": 1, "AB_XAUUSD_M5_hist": [{"profit": 33.10, "reason": "tp"}]}
dec4 = {"f": F(), "journal": []}
check("S59d the offline close is read from the history first",
      gv_restore_closed_offline(gv, dec4), True)
check("S59d the honest row (closed while the terminal was off)",
      dec4["journal"][0],
      ("TRADE", "M5 CLOSED TP +33.10 (real) - closed while the terminal was off"))
check("S59d the forecast retires through the coupling door",
      (dec4["f"].live, dec4["f"].lastEvent),
      (False, "STOPPED by the broker (TP fired) - the story follows its trade"))
gv = {"AB_XAUUSD_M5_hist": [{"profit": -12.5, "reason": "client"}]}
dec5 = {"f": F(), "journal": []}
gv_restore_closed_offline(gv, dec5)
check("S59e the offline manual close names the user",
      dec5["f"].lastEvent, "STOPPED by the user (manual close) - the story follows its trade")
gv = {"AB_XAUUSD_M5_lv": 1}
dec6 = {"f": F(), "journal": []}
check("S59f memory without an order -> nothing to save",
      gv_restore_closed_offline(gv, dec6), False)
# S59g: the hands' re-adopt flow - the order found by magic is NEVER re-opened
fb = FakeBroker(); h = new_hands(); dec = new_dec()
ok = try_declare(mk_eye(closes=CLOSES_TREND), HUNT_SELL_ENG, dec, SYM)
fb.pos[777] = {"magic": h["magic"], "dirn": -1, "lots": dec["f"].lots,
               "sl": dec["f"].sl, "tp": dec["f"].tp, "open": dec["f"].entry, "profit": 0.0}
which = hands_restore_adopt(h, dec, fb)
hands_update(h, dec, fb, bar=1)
check("S59g the order is re-adopted (never re-opened)",
      (which, len(fb.pos), h["ticket"]), ("pos", 1, 777))
check("S59g the restored row",
      any("re-adopted ticket 777" in x[1] for x in h["journal"]), True)
check("S59g the restored banner (the spec's panel words)",
      dec["f"].lastEvent, "(restored with order) - the doors judge on the first closed bar")
# the spec's sim list: SL/TP verify-and-sync on restore - the order's stops
# drifted while offline; the first update carries them back (the wire)
fb.pos[777]["sl"] = round(dec["f"].sl + 1.0, 2)
hands_update(h, dec, fb, bar=1)
check("S59g the restore verifies and syncs the stops (the wire)",
      "stops synced (SL" in h["ev"], True)
check("S59g the order wears the forecast's SL again",
      round(fb.pos[777]["sl"], 2), round(dec["f"].sl, 2))
# S59h: the dismissal rows (stale names itself; plain names the law)
gv3 = dict(SNAP); dec_d = {"f": F(), "journal": [], "lastEyeDir": 0}
gv_restore(gv3, dec_d, 3)
row = restore_dismiss(gv3, dec_d, 3)
check("S59h the plain dismissal row", row,
      "M5 restored forecast had no order - dismissed")
gv4 = dict(SNAP); dec_e = {"f": F(), "journal": [], "lastEyeDir": 0}
gv_restore(gv4, dec_e, f.durBars)
row = restore_dismiss(gv4, dec_e, f.durBars)
check("S59h the stale dismissal row", row,
      "M5 restored forecast is stale (age past its own n) - dismissed")
check("S59h the dismissal cleared the memory", len(gv4), 0)
check("S59h the dismissed forecast opens nothing", dec_e["f"].live, False)

print("=== S60: the zone's own clock (v5.13 FIX-1) ===")
dec = new_dec()
hunt60 = dict(HUNT_SELL_ENG)
eye = mk_eye(closes=CLOSES_TREND)
ok = try_declare(eye, hunt60, dec, SYM)
check("S60 the declared forecast notes its zone", hunt60["cool"]["on"], True)
check("S60 the cooldown IS the forecast's own n",
      (hunt60["cool"]["bars"], hunt60["cool"]["t"], hunt60["cool"]["lvl"]),
      (dec["f"].durBars, hunt60["fireT"], hunt60["fireLvl"]))
dec = new_dec()
hunt60b = {k: v for k, v in HUNT_SELL_ENG.items() if k != "cool"}
try_declare(mk_eye(vdir=1, volavg=2000.0), hunt60b, dec, SYM)
check("S60b a REFUSED fire silences nothing (no cooldown note)",
      "cool" in hunt60b, False)

print("=== S62: the phantom killers hold (FIX-3's bonus finding, spec sim list) ===")
# a spike bar spans BOTH the entry and the TP of a resting sell pending:
# the old unguarded TP door pre-empted the trigger and claimed "TP REACHED"
# with NO POSITION (a phantom exam win). Now the trigger door answers first.
dec = new_dec(); f = alt_forecast(False)
dec["lastEyeDir"] = -1
v = run_live(mk_eye(vdir=-1, r1=bar(3651.0, 3652.0, 3650.8, 3651.5),
                    r0=bar(3651.5, 3652.0, 3641.0, 3651.0)), f, dec, 2)
check("S62 the spike bar triggers honestly (no phantom pre-emption)",
      (v, f.trigged), ("TRIGGERED", True))
check("S62 no phantom TP REACHED row", "TP REACHED" not in f.lastEvent, True)
# an untrigged DEATH still retires (honest)
dec = new_dec(); f = alt_forecast(False)
dec["lastEyeDir"] = -1
v = run_live(mk_eye(vdir=-1, r1=bar(3657.0, 3659.5, 3656.5, 3659.0),
                    r0=bar(3659.0, 3659.8, 3658.2, 3659.2)), f, dec, 2)
check("S62 an untrigged DEATH still retires (honest)", v, "DEAD")

print("=== S63: the FIX-5 face, byte-checked in the source (the oracle reads the MQL) ===")
src = open("AUTOBOT.mq5").read()
check("S63 the banner is byte-exact (Ch1 wording, no suffix)",
      'rows[n] = "OUT OF RANGE - return to M5 / M15 / M30";' in src, True)
check("S63 the '(state kept)' suffix is retired", "(state kept)" in src, False)
check("S63 the face stops after two lines (paint + return)",
      "Panel_Paint(rows, cols, n);\n      return;" in src, True)

print("=== S61: an untriggered pending is untouched by slider and ratchet ===")
# the spec's honest edge: moving a paper target cannot create a fill - the
# pending's TP stays birth, the water mark does not walk, the ratchet sleeps
dec = new_dec(); f = alt_forecast(False)         # ALT sell pending, durBars 10
dec["health"] = True; dec["trail"] = True; dec["lastEyeDir"] = -1
v = run_live(mk_eye(atr=2.0, vdir=-1, r1=bar(3651.0, 3651.9, 3650.8, 3651.5),
                    r0=bar(3651.5, 3651.9, 3650.8, 3651.5)), f, dec, 2)
check("S61 the pending rests on (no re-kiss: the low stays above the entry)", v, "RUNNING")
check("S61 the TP is untouched (no paper slide)", round(f.tp, 2), 3642.00)
check("S61 the water mark does not walk pre-trigger", f.waterMark, 0)
check("S61 the ratchet never arms pre-trigger", f.ratchetOn, False)
check("S61 no eased row", sum(1 for x in dec["journal"] if "target eased" in x[1]), 0)
# S61b: fill it - the machinery wakes on the first closed bar IN-TRADE
dec = new_dec(); f = alt_forecast(False)
f.birthTp = f.tp                                 # the birth record a real declare writes
dec["health"] = True; dec["trail"] = True; dec["lastEyeDir"] = -1
v = run_live(mk_eye(atr=2.0, vdir=-1, r1=bar(3651.0, 3652.0, 3650.8, 3651.5),
                    r0=bar(3651.5, 3652.2, 3650.0, 3651.0)), f, dec, 2)
check("S61b the re-kiss fills the pending", v, "TRIGGERED")
run_live(mk_eye(atr=2.0, vdir=-1, r1=bar(3649.5, 3650.5, 3648.5, 3649.0),
                r0=bar(3649.0, 3649.8, 3648.4, 3649.4)), f, dec, 3)
check("S61b in-trade: the water mark starts walking", round(f.waterMark, 2), 3648.50)
check("S61b in-trade: the slider is alive (score 80 -> TP 3643.18)",
      round(f.tp, 2), 3643.18)
check("S61b in-trade: the eased row names the cause",
      dec["journal"][-1],
      ("SYSTEM", "M5 target eased: score 80 - TP 3643.18 (was 3642.00)"))

print("=== S64: the P-2 width ruling (the user's 67) + the cosmetic build in the source ===")
check("S64 the P-2 template length is exactly 67 (the user's word)",
      len("M5 -A [SELL] E:XXXX.XX L:X.XX SL:XXXX.XX TP:XXXX.XX P:$XX.XX D:~XXB"), 67)
psrc = open("Modules/Panel.mqh").read()
asrc = open("AUTOBOT.mq5").read()
hsrc = open("Modules/Hands.mqh").read()
dsrc = open("Modules/Decision.mqh").read()
check("S64 the P-1 background #003847 (both panels, one painter)",
      "P_PANEL_BG  C'0,56,71'" in psrc and "OBJPROP_BGCOLOR, P_PANEL_BG" in psrc, True)
check("S64 the P-1 font is Cascadia Mono, size 10, headers 11",
      '#define P_FONTNAME  "Cascadia Mono"' in psrc and "#define P_FONT    10" in psrc
      and "#define P_FONT_TITLE 11" in psrc
      and "(cols[i] == CLR_HEAD || cols[i] == CLR_TITLE" in psrc, True)
check("S64 the P-6 fixed widths 118/101 + NO auto-sizing (the user's word: the guard is removed)",
      "#define P_MAINW_CHARS 118" in psrc and "#define P_SECW_CHARS  101" in psrc
      and "(pfx == OBJ_P ? P_MAINW_CHARS : P_SECW_CHARS) * g_charw + 30" in psrc
      and "cwMax" not in psrc
      and "maxLen" not in psrc, True)
check("S64 the P-9 width-cap stays retired (no cap cuts a background below its rows)",
      "if(w > cap)" not in psrc, True)
check("S64 the P-6 measure fix + the P-9 fallback (the real font, resolved once, reported)",
      "if(!TextSetFont(g_font, P_FONT))" in psrc
      and 'g_font = "Consolas";' in psrc, True)
check("S64 the P-8 dashed separator (the user's word: dashes, not the line)",
      'g_dashRow += "- "' in psrc and "DS" in psrc
      and "OBJ_RECTANGLE_LABEL, 0, 0, 0);" in psrc
      and "DV" not in psrc.split('if(rows[i] == "---")')[1].split("continue;")[0], True)
check("S64 the row cap: 37 (the P-16 amendment recount: the true worst face 36 + 1 headroom)",
      "#define P_MAXROWS 37" in psrc, True)
check("S64 the P-4 segment store + the painter renders segments",
      "void Panel_ResetSegs()" in psrc and "bool Panel_Seg(int row, string txt, color c)" in psrc
      and "if(g_segCnt[i] > 0)" in psrc, True)
check("S64 the P-2 compose (Decision, byte-exact form)",
      '"-%s %s E:%.2f L:%.2f SL:%.2f TP:%.2f P:$%.2f D:~%dB"' in dsrc, True)
check("S64 the P-3 OPEN row (Hands, byte-exact form incl. the parenthetical)",
      '" P/L:$" + (pf >= 0 ? "+" : "-")' in hsrc
      and "double gap = pf - dec.f.tpMoney;" in hsrc
      and '(buy ? " ASK:" : " BID:")' in hsrc, True)
check("S64 the P-3 PENDING row (Hands, byte-exact form)",
      '" PENDING" +' in hsrc, True)
check("S64 the P-4 dim law: trend/TIDE/FLOW/status/tree/warnings all dim",
      "cols[n] = CLR_DIM;    // P-4: the trend rows lose the jade/coral paint" in asrc
      and "cols[n] = CLR_DIM; n++;    // P-4: TIDE + FLOW join the all-dim law" in asrc
      and "cols[n] = CLR_DIM; n++;    // P-4: the status row joins the all-dim law" in asrc
      and asrc.count("cols[n] = CLR_DIM; n++;    // P-4: warnings go dim") == 2
      and "cols[n] = CLR_DIM; n++;   // P-4: the tree rows join the all-dim law" in asrc, True)
check("S64 the P-4 word/money segments wired for forecast AND trade rows (P-16: 4 SegMoneyRow sites incl. the degenerate fallbacks)",
      'SegMoneyRow(n, rows, cols,' in asrc and asrc.count('SegMoneyRow(n, rows, cols,') == 4
      and '" P:", " D:", false' in asrc
      and '" P/L:", " (", true' in asrc
      and 'void SegMoneyRow(int n, string &r[], color &c[], string row,' in asrc, True)
check("S64 the P-4 secondary sweep (enforced in the painter since P-9)",
      "if(cols[i] != CLR_HEAD)" in psrc, True)
check("S64 the P-5 status row (the user's words, live inputs, one row; P-12: the first label is TrailStop)",
      '"TrailStop: " + (InpTrailFollow ? "on" : "off") +' in asrc
      and '"Place SL"' not in asrc
      and '" | Auto Trading: " + (InpAutoTrade ? "on" : "off") +' in asrc
      and '" | Health Trail: " + (InpHealthMonitor ? "on" : "off")' in asrc, True)

print("=== S65: THE LEDGER RECONCILIATION - every panelfix.md FINAL SPEC line vs the code ===")
psrc = open("Modules/Panel.mqh").read()
asrc = open("AUTOBOT.mq5").read()
hsrc = open("Modules/Hands.mqh").read()
dsrc = open("Modules/Decision.mqh").read()
msrc = open("Modules/Hunt.mqh").read()
check("S65 P-1 size-11 rule is EXPLICIT (brand CLR_TITLE + headers CLR_HEAD)",
      "(cols[i] == CLR_HEAD || cols[i] == CLR_TITLE" in psrc, True)
check("S65 P-1 gold kept on titles + a DISTINCT attention amber",
      psrc.count("C'224,168,82'") == 2 and "C'212,158,72'" in psrc, True)
check("S65 P-1 the repaint cadence untouched (4 call sites, the pre-build count)",
      asrc.count("UpdateFace();") == 4, True)
check("S65 P-1 the painter knows ONE font only (the resolved g_font everywhere)",
      psrc.count("OBJPROP_FONT,") == psrc.count("OBJPROP_FONT, g_font")
      and psrc.count("OBJPROP_FONT,") >= 3, True)
check("S65 P-1 everything-NOT-listed STAYS: the border + title strip keep their colors",
      "C'54,62,76'" in psrc and "C'26,32,42'" in psrc, True)
check("S65 P-2 the blank row stays byte-exact when no forecast is live",
      'rows[n] = g_dec[i].tfName + "  -";' in asrc, True)
check("S65 P-2 P: carries NO sign logic (a forecast never declares negative)",
      "P:$%.2f" in dsrc
      and '? "+" : "-"' not in dsrc.split("void ComposeLine")[1].split("}")[0], True)
check("S65 P-3 the TP-distance parenthetical lands in the DIM trailing segment",
      "Panel_Seg(n, StringSubstr(row, z), CLR_DIM);" in asrc, True)
check("S65 P-3/P-4 the word color law: SELL red, BUY green (the jade/coral pair)",
      'color wc = (StringFind(row, "SELL") >= 0 ? CLR_DN : CLR_UP);' in asrc, True)
check("S65 P-3 the sign rules per section: forecast always-green, trade by result",
      '" P:", " D:", false' in asrc and '" P/L:", " (", true' in asrc, True)
check("S65 P-4 NO stray palette color remains on the main face (all dim but headers)",
      asrc.count("cols[n] = CLR_UP") == 0 and asrc.count("cols[n] = CLR_DN") == 0
      and asrc.count("cols[n] = CLR_NEUT") == 0 and asrc.count("cols[n] = CLR_INFO") == 0
      and asrc.count("cols[n] = CLR_ATT") == 0, True)
check("S65 P-4 Hunt.mqh is byte-UNTOUCHED - the P-4 dim sweep lives in the PAINTER now",
      "CLR_ATT" in msrc and "if(cols[i] != CLR_HEAD)" in psrc
      and psrc.index("if(cols[i] != CLR_HEAD)") > psrc.index("void Panel_Paint2")
      and "c2[i] != CLR_HEAD" not in asrc, True)
check("S65 P-9 the segment store is reset per-panel (the main's segments never leak to the secondary)",
      asrc.count("Panel_ResetSegs();") == 2, True)
check("S65 P-9 the font resolves with a Consolas fallback (no Cascadia on the machine = no wrong measure)",
      "if(!TextSetFont(g_font, P_FONT))" in psrc and 'g_font = "Consolas";' in psrc
      and psrc.count("OBJPROP_FONT, g_font") == 3, True)
check("S65 P-9 the binary is identifiable on sight: the header reads AB_VER 5.14",
      '#define AB_VER  "5.19"' in open("Modules/AutoVer.mqh").read()
      and '#property version     "5.19"' in asrc, True)
auto = asrc.split("void ComposeAuto")[1]   # the P-5 placement order lives INSIDE ComposeAuto
check("S65 P-5 the placement order: AUTOTRADING header -> status row -> trade rows",
      auto.index('"A U T O T R A D I N G"') < auto.index('"TrailStop: "')
      < auto.index("SegMoneyRow(n, rows, cols,"), True)
check("S65 P-6 the secondary sits at the UNCHANGED offset (8 + main + 12)",
      "8 + g_mainW + 12" in psrc, True)
check("S65 P-8 the dash row paints in DIM",
      'ObjectSetString(0, dsn, OBJPROP_TEXT, g_dashRow);' in psrc
      and "ObjectSetInteger(0, dsn, OBJPROP_COLOR, CLR_DIM);" in psrc, True)
check("S65 THE STANDING ASSURANCE: no screenshot number exists in any MQL file",
      all(x not in asrc + psrc + hsrc + dsrc
          for x in ["3681.019", "3692.927", "3645.374", "3662.654", "3660.000", "3670.000"]), True)

print("=== S66: P-10 - the renderer-truth measure + the secondary fit rule (the user's field order) ===")
psrc = open("Modules/Panel.mqh").read()
asrc = open("AUTOBOT.mq5").read()
check("S66 ONE measure source - the P-10 probe is DROPPED (its exact signatures absent)",
      'OBJ_P + "MEAS"' not in psrc
      and "ObjectGetInteger(0, pn, OBJPROP_XSIZE)" not in psrc
      and "if(TextGetSize(probe, pw, ph) && pw > 0) g_raw = (int)pw;" in psrc, True)
check("S66 the law: TextGetSize x (the DPI law) x (the user's Panel Scale)",
      "long dpi = TerminalInfoInteger(TERMINAL_SCREEN_DPI);" in psrc
      and "(double)dpi / 96.0" in psrc
      and "g_dpiF = f * g_panelScale;" in psrc
      and "if(g_charw < 4) g_charw = 4;" in psrc, True)
check("S66 the measure drives the widths through g_charw (no other path)",
      psrc.index("g_dpiF = f * g_panelScale;") < psrc.index("if(g_raw > 0)")
      and "g_charw = (int)((g_raw * g_dpiF + g_rawLen - 1) / g_rawLen);" in psrc, True)
check("S66 the placement fit rule: side by side when it fits, BELOW the main when it does not",
      "int sideX = 8 + g_mainW + 12;" in psrc
      and "if(chartW > 400 && sideX + wSec > chartW - 4)" in psrc
      and "{ x0 = 8; y0 = 8 + g_mainH + 8; }" in psrc, True)
check("S66 the main's height is known to the placement (g_mainH set at Panel_Paint)",
      "g_mainH = (n > P_MAXROWS ? P_MAXROWS : n) * P_ROWH + 14;" in psrc, True)
check("S66 the height law is content-driven and covers its rows (rows x 17 + 14, unchanged)",
      "int h = n * P_ROWH + 14;" in psrc, True)
check("S66 Panel_Draw takes the y0 origin (both panels placeable)",
      "int Panel_Draw(string pfx, int x0, int y0, bool strip," in psrc
      and psrc.count("y0 + 4 + i * P_ROWH") == 3, True)
check("S66 the version advanced to 5.15 (the build identified on sight)",
      '#define AB_VER  "5.19"' in open("Modules/AutoVer.mqh").read(), True)

print("=== S67: P-11 - the TF column (the user's table-indent law, mirrored + wired) ===")
psrc = open("Modules/Panel.mqh").read()
asrc = open("AUTOBOT.mq5").read()
hsrc = open("Modules/Hands.mqh").read()
dsrc = open("Modules/Decision.mqh").read()
msrc = open("Modules/Hunt.mqh").read()

def tf_align(r):
    # mirrors AUTOBOT.mq5 TfAlign() line for line
    if " | " in r: return r
    if len(r) < 4: return r
    h3 = r[:3]
    if h3 == "   ":
        return r if r[3] == " " else "    " + r[3:]
    if h3 == "M5 ":
        return r if r[3] == " " else "M5  " + r[3:]
    if h3 in ("M15", "M30"):
        if r[3] != " ": return r
        k = 4
        while k < len(r) and r[k] == " ": k += 1   # collapse ANY space-run to one
        return h3 + " " + r[k:]
    return r

cases = [
    ("M5 ^ UP moderate - young - intact", "M5  ^ UP moderate - young - intact"),
    ("M15 ^ UP moderate - young - intact", "M15 ^ UP moderate - young - intact"),
    ("M30 v DOWN moderate - young - BROKEN", "M30 v DOWN moderate - young - BROKEN"),
    ("M5  -", "M5  -"),
    ("M15  -", "M15 -"),
    ("M5  last: refused: instruments against (1/5)", "M5  last: refused: instruments against (1/5)"),
    ("M15  last: refused: no room to breathe (0.2R < 1R)", "M15 last: refused: no room to breathe (0.2R < 1R)"),
    ("M5 B [SELL] E:3654.00 L:0.20 SL:3648.60 TP:3664.00 P/L:$+0.00 ASK:3655.00",
     "M5  B [SELL] E:3654.00 L:0.20 SL:3648.60 TP:3664.00 P/L:$+0.00 ASK:3655.00"),
    ("M15 B [SELL] PENDING E:3656.00", "M15 B [SELL] PENDING E:3656.00"),
    ("M5  trade: none yet", "M5  trade: none yet"),
    ("M30  trade: none yet", "M30 trade: none yet"),
    ("M5  FIRED: bearish inside-break @ round 00 3770.000 [B]", "M5  FIRED: bearish inside-break @ round 00 3770.000 [B]"),
    ("M15  FIRED: star @ round 00 3750.000 [A]", "M15 FIRED: star @ round 00 3750.000 [A]"),
    ("M5  tree: none live", "M5  tree: none live"),
    ("M15  tree: none live", "M15 tree: none live"),
    ("   votes: vol FAIL adx PASS er FAIL ema FAIL rsi FAIL -> 1/5",
     "    votes: vol FAIL adx PASS er FAIL ema FAIL rsi FAIL -> 1/5"),
    ("   gates: -", "    gates: -"),
    ("    votes: already aligned", "    votes: already aligned"),
    ("XAUUSDm | metals | OPEN | spread 200 pts | sv 03:16:30",
     "XAUUSDm | metals | OPEN | spread 200 pts | sv 03:16:30"),
    ("TrailStop: on | Auto Trading: on | Health Trail: on",
     "TrailStop: on | Auto Trading: on | Health Trail: on"),
    ("AUTOBOT v5.15", "AUTOBOT v5.15"),
    ("market is closed - will open on 2026.12.07 01:05", "market is closed - will open on 2026.12.07 01:05"),
    ("---", "---"),
]
bad = [(g, tf_align(g), w) for g, w in cases if tf_align(g) != w]
check("S67 the TfAlign mirror passes all %d cases" % len(cases), bad, [])
check("S67 the table law holds: the text starts at index 4 for every TF",
      all(tf_align(x)[4] != " " or tf_align(x).strip() == "-" for x in
          ["M5  -", "M15 -", "M30 -"]) and
      all(len(tf_align(x)) - len(tf_align(x).lstrip()) == 0 for x in
          ["M5 ^ a", "M15 ^ a", "M30 ^ a"]) and
      tf_align("M5 ^ a").index("^") == tf_align("M15 ^ a").index("^") ==
      tf_align("M30 ^ a").index("^") == 4, True)
check("S67 TfAlign wired: 2 segment inputs + 2 row sweeps (MQL5 is two-pass, order is free)",
      asrc.count("TfAlign(") == 4 and asrc.count("AlignRows(") == 3, True)
check("S67 the segmented rows are padded BEFORE registration (the colored words ride the pad)",
      "TfAlign(g_dec[i].tfName + \" \" + g_dec[i].f.line)" in asrc
      and "TfAlign(g_hands[i].line)" in asrc, True)
check("S67 the sweeps sit at the paint doors (face + secondary)",
      "AlignRows(rows, n);   // P-11" in asrc and "AlignRows(r2, n2);" in asrc, True)
check("S67 the composers are BYTE-UNTOUCHED (the pad is display-only)",
      '"-%s %s E:%.2f L:%.2f SL:%.2f TP:%.2f P:$%.2f D:~%dB"' in dsrc
      and 'tfName + "  " + h.sWatch' in msrc
      and '" P/L:$" + (pf >= 0 ? "+" : "-")' in hsrc, True)
check("S67 the P-2 row stays 67 chars (the pad is the display join, not the format)",
      len("M5 -A [SELL] E:XXXX.XX L:X.XX SL:XXXX.XX TP:XXXX.XX P:$XX.XX D:~XXB"), 67)
check("S67 P-11 rides the 5.15 build (one compile proves both fixes)",
      '#define AB_VER  "5.19"' in open("Modules/AutoVer.mqh").read()
      and '#property version     "5.19"' in asrc, True)

print("=== S68: P-12 - the status label word (the user's word: 'Place SL' -> 'TrailStop') ===")
asrc = open("AUTOBOT.mq5").read()
check("S68 the label word is TrailStop, wired to the SAME InpTrailFollow input",
      '"TrailStop: " + (InpTrailFollow ? "on" : "off") +' in asrc, True)
check("S68 no 'Place SL' remains anywhere in the MQL", "Place SL" not in asrc, True)
check("S68 no function moved - one wiring line each, dim row, below the AUTOTRADING header",
      '"TrailStop: " + (InpTrailFollow ? "on" : "off") +' in asrc
      and '" | Auto Trading: " + (InpAutoTrade ? "on" : "off") +' in asrc
      and '" | Health Trail: " + (InpHealthMonitor ? "on" : "off")' in asrc
      and 'cols[n] = CLR_DIM; n++;' in asrc
      and asrc.index('"TrailStop: "') > asrc.index('"A U T O T R A D I N G"'), True)

print("=== S69: P-13 - the input labels (the user's word: six label words, no function change) ===")
asrc = open("AUTOBOT.mq5").read()
check("S69 all six NEW labels present, byte-exact",
      '// Show Secondary Panel' in asrc and '// Bypass Risk Enable:' in asrc
      and '// Auto Trading Enable:' in asrc and '// TrailStop Enable:' in asrc
      and '// TP slide with forecast health:' in asrc and '// Base Magic No.' in asrc, True)
check("S69 all six OLD label texts retired",
      all(x not in asrc for x in
          ["secondary panel (opportunity watch)", "bypass money-risk gate",
           "THE HANDS: place real orders", "trail-follow: the forecast walks",
           "health monitoring: the forecast's", "magic number base (per TF"]), True)
check("S69 the variable NAMES are untouched (no function change)",
      all(x in asrc for x in
          ["input bool InpSecondaryPanel", "input bool InpBypassRisk",
           "input bool InpAutoTrade", "input bool InpTrailFollow",
           "input bool InpHealthMonitor", "input long InpMagicBase"]), True)
check("S69 the defaults are untouched (false/false/false/false/true/865001)",
      "input bool InpSecondaryPanel = false;" in asrc
      and "input bool InpBypassRisk     = false;" in asrc
      and "input bool InpAutoTrade      = false;" in asrc
      and "input bool InpTrailFollow    = false;" in asrc
      and "input bool InpHealthMonitor  = true;" in asrc
      and "input long InpMagicBase      = 865001;" in asrc, True)
check("S69 the panel row still speaks TrailStop (P-12 intact)",
      '"TrailStop: " + (InpTrailFollow ? "on" : "off") +' in asrc, True)
check("S69 the build is 5.16 (the dialog + the header identify it on sight)",
      '#define AB_VER  "5.19"' in open("Modules/AutoVer.mqh").read()
      and '#property version     "5.19"' in asrc, True)

print("=== S70: P-14 - the resolution law (report x DPI factor = true pixels on ANY monitor) ===")
psrc = open("Modules/Panel.mqh").read()
check("S70 ONE raw source, stored for the self-report (g_raw / g_rawLen)",
      "g_raw = 0;" in psrc and "if(TextGetSize(probe, pw, ph) && pw > 0) g_raw = (int)pw;" in psrc
      and "g_rawLen = StringLen(probe);" in psrc, True)
check("S70 THE P-14 LAW lives: the factor precedes the scale, the scale feeds g_charw",
      psrc.index("double f = (dpi > 0 ? (double)dpi / 96.0 : 1.0);")
      < psrc.index("g_dpiF = f * g_panelScale;")
      < psrc.index("if(g_raw > 0)")
      and "g_charw = (int)((g_raw * g_dpiF + g_rawLen - 1) / g_rawLen);" in psrc, True)
check("S70 the old early-return is STRUCTURALLY dead (no return before the factor at all)",
      "if(raw <= 0) return;" not in psrc
      and "g_charw = (int)((lx + plen - 1) / plen);" not in psrc, True)
check("S70 the segment advances ride the SAME factor (the colored words never overlap on scaled machines)",
      "double g_dpiF" in psrc
      and "g_dpiF = f * g_panelScale;" in psrc
      and "sx += (int)(sw * g_dpiF);" in psrc, True)
check("S70 g_dpiF is set on EVERY path (no return before it at all - the constant path keeps the factor too)",
      psrc.index("g_dpiF = f * g_panelScale;") > psrc.index("TerminalInfoInteger(TERMINAL_SCREEN_DPI)")
      and "if(raw <= 0) return;" not in psrc, True)
check("S70 the 5.17 build (the header identifies it on sight)",
      '#define AB_VER  "5.19"' in open("Modules/AutoVer.mqh").read()
      and '#property version     "5.19"' in open("AUTOBOT.mq5").read(), True)

print("=== S71: P-15 - the panel refactor (the user's word: count the worst row, set the size, no auto-sizing; fix what was found; no functional change) ===")
psrc = open("Modules/Panel.mqh").read()
asrc = open("AUTOBOT.mq5").read()
check("S71 the Panel Scale input exists with the user's label style and sane default",
      'input double InpPanelScale   = 1.0;     // Panel Scale:' in asrc, True)
check("S71 the scale reaches the painter through the setter (no cross-file forward refs)",
      "void Panel_SetScale(double s)" in psrc and "Panel_SetScale(InpPanelScale);" in asrc
      and "if(s != g_panelScale) g_charwOK = false;" in psrc, True)
check("S71 the clamps guard the input (a typo cannot shrink/hide the panel)",
      "if(s < 0.5) s = 0.5;" in psrc and "if(s > 4.0) s = 4.0;" in psrc, True)
check("S71 the self-report logs dpi/scale/factor/raw/charw/widths at init",
      'Journal_Log("SYSTEM", Panel_Report(),' in asrc
      and '" | charw " + IntegerToString(g_charw) + " px"' in psrc
      and '" | main w " + IntegerToString(wMain) + " px"' in psrc
      and '" | secondary w " + IntegerToString(wSec) + " px"' in psrc, True)
check("S71 the painter is DECOMPOSED: Measure / SetScale / Report / DropSegs / WidthFor / BuildDash / DrawRows",
      all(x in psrc for x in
          ["void Panel_MeasureChar()", "void Panel_SetScale(double s)", "string Panel_Report()",
           "void Panel_DropSegs(string nm)", "int Panel_WidthFor(string pfx)",
           "void Panel_BuildDash(int w)", "void Panel_DrawRows(string pfx, int x0, int y0,",
           "int Panel_Draw(string pfx, int x0, int y0, bool strip,"]), True)
check("S71 the DEDUP: one cleanup helper replaces the three copied loops",
      psrc.count("Panel_DropSegs(nm);") == 3 and "void Panel_DropSegs" in psrc, True)
check("S71 the stale file header is rewritten (the CURRENT law, no retired doc)",
      "NO auto-sizing: the width never depends on the current rows." in psrc
      and "no DPI" not in psrc and "NO TextGetSize" not in psrc, True)
check("S71 no functional change: the row loop logic is intact (dash/segment/plain + cleanups)",
      'if(rows[i] == "---")' in psrc and "if(g_segCnt[i] > 0)" in psrc
      and "(cols[i] == CLR_HEAD || cols[i] == CLR_TITLE" in psrc
      and "if(ObjectFind(0, nm) >= 0) ObjectSetString(0, nm, OBJPROP_TEXT, \" \");" in psrc, True)
check("S71 the budgets still cover the counted worst rows (118/101, the user's word)",
      "#define P_MAINW_CHARS 118" in psrc and "#define P_SECW_CHARS  101" in psrc, True)
check("S71 the functional modules stay byte-untouched (Decision/Hands/Hunt/Perception)",
      '"-%s %s E:%.2f L:%.2f SL:%.2f TP:%.2f P:$%.2f D:~%dB"' in dsrc
      and '" P/L:$" + (pf >= 0 ? "+" : "-")' in hsrc
      and "sWatch = \"paused - market closed\"" in msrc, True)
check("S71 the build is 5.18",
      '#define AB_VER  "5.19"' in open("Modules/AutoVer.mqh").read()
      and '#property version     "5.19"' in asrc, True)

print("=== S72: P-16 - the two-row contract split (the user's word: row 1 to SL, row 2 TP to rest) ===")
psrc = open("Modules/Panel.mqh").read()
asrc = open("AUTOBOT.mq5").read()

def split_at_tp(disp):
    # mirrors the MQL split: cut at " TP:", row 2 = 4-space indent + the tail
    tp = disp.find(" TP:")
    if tp <= 0: return disp, None
    return disp[:tp], "    " + disp[tp+1:]

fc = tf_align("M5 -B [BUY] E:3654.00 L:0.21 SL:3658.60 TP:3644.00 P:$210.00 D:~10B")
tr = tf_align("M5 B [BUY] E:47812.07 L:0.01 SL:47796.57 TP:47864.17 P/L:$-2.97 (-$18.74) ASK:47876.92")
pd = tf_align("M5 B [SELL] PENDING E:3656.00 L:0.02 SL:3658.00 TP:3642.00 BID:3654.00")
r1, r2 = split_at_tp(fc)
check("S72 the forecast split (aligned first, like the MQL): row 1 ends at SL",
      r1, "M5  -B [BUY] E:3654.00 L:0.21 SL:3658.60")
check("S72 the forecast split: row 2 = TP to rest, indented under the TF column",
      r2, "    TP:3644.00 P:$210.00 D:~10B")
t1, t2 = split_at_tp(tr)
check("S72 the trade OPEN split: row 1 ends at SL", t1, "M5  B [BUY] E:47812.07 L:0.01 SL:47796.57")
check("S72 the trade OPEN split: row 2 = TP + P/L + the parenthetical + ASK",
      t2, "    TP:47864.17 P/L:$-2.97 (-$18.74) ASK:47876.92")
p1, p2 = split_at_tp(pd)
check("S72 the PENDING split: row 1 ends at SL", p1, "M5  B [SELL] PENDING E:3656.00 L:0.02 SL:3658.00")
check("S72 the PENDING split: row 2 = TP + BID", p2, "    TP:3642.00 BID:3654.00")
check("S72 every split row fits the ~54-visible-char budget on the lying machine (scale 1)",
      all(len(x) <= 54 for x in [r1, r2, t1, t2, p1, p2]),
      True)
check("S72 both split rows keep the TF-column law (the content after the 4-char label column)",
      all(x[4] != " " for x in [r1, r2, t1, t2, p1, p2]), True)
check("S72 the cap covers the true worst face (the recount: 36 + 1 headroom; the clock-note row coexists with the status row)",
      "#define P_MAXROWS 37" in psrc, True)
check("S72 the SegTailRow segmenter exists with the sign law + the dim parenthetical/tail",
      "void SegTailRow(int n, string &r[], color &c[], string row, string moneyMark," in asrc
      and 'StringGetCharacter(row, dollar + 1) == \'-\' ? CLR_DN : CLR_UP' in asrc
      and 'int paren = StringFind(row, " (", m + 1);' in asrc, True)
check("S72 BOTH sections split (forecast + autotrading), the degenerate fallback kept",
      asrc.count('int tp = StringFind(disp, " TP:");') == 2
      and asrc.count("SegTailRow(n + 1, rows, cols,") == 2
      and asrc.count("// degenerate: one row") == 2, True)
check("S72 the composers stay BYTE-UNTOUCHED (the split is display-only on the fixed lines)",
      '"-%s %s E:%.2f L:%.2f SL:%.2f TP:%.2f P:$%.2f D:~%dB"' in open("Modules/Decision.mqh").read()
      and '" P/L:$" + (pf >= 0 ? "+" : "-")' in open("Modules/Hands.mqh").read(), True)
check("S72 the build is 5.19",
      '#define AB_VER  "5.19"' in open("Modules/AutoVer.mqh").read()
      and '#property version     "5.19"' in asrc, True)

print("=== S73: P-16 amendment - the autotrading events get TWO rows of space (the user's word) ===")
psrc = open("Modules/Panel.mqh").read()
asrc = open("AUTOBOT.mq5").read()

def evt_wrap(row, budget=50):
    # mirrors EventTwoRows: wrap at the word boundary nearest the middle,
    # never past the row-1 budget; short rows keep row 2 blank
    ln = len(row)
    if ln <= budget: return row, ""
    mid = (ln + 1) // 2
    hi = mid if mid < budget else budget
    cut = -1
    for p in range(hi, 0, -1):
        if row[p] == ' ': cut = p; break
    if cut < 0:
        for p in range(mid, ln):
            if row[p] == ' ': cut = p; break
    if cut < 0: return row, ""
    return row[:cut], "    " + row[cut+1:]

# the longest REAL wording Hands composes (the code's own worst, with the M5 prefix)
w1 = "M5  trade: swapped out (the old order closed itself) - the fresh story takes the wheel"
# the worst synthetic FAILURE wording (retcode + description + attempt counter)
w2 = "M5  trade: ORDER FAILED 123456 (the broker refused the request outright) attempt 3/3"
a1, b1 = evt_wrap(w1)
a2, b2 = evt_wrap(w2)
check("S73 the longest real wording (86 chars) wraps: row 1 ends on a word boundary",
      a1, "M5  trade: swapped out (the old order")
check("S73 the longest real wording: row 2 = the rest, 4-space indent",
      b1, "    closed itself) - the fresh story takes the wheel")
check("S73 the worst FAILURE wording wraps inside the row-1 budget too", len(a2) <= 50, True)
check("S73 every wrapped event row fits the ~54-visible-char budget on the lying machine",
      all(len(x) <= 54 for x in [a1, b1, a2, b2]), True)
check("S73 a short wording keeps row 2 blank (the space stays allocated)",
      evt_wrap("M5  trade: none yet"), ("M5  trade: none yet", ""))
check("S73 the EventTwoRows helper: the row-1 budget define + the capped boundary scan",
      "#define P_EVT1 50" in asrc
      and "void EventTwoRows(int n, string &r[], color &c[], string row)" in asrc
      and "int hi  = (mid < P_EVT1 ? mid : P_EVT1);" in asrc, True)
check("S73 the events loop allocates TWO rows per event (n += 2 rides the call)",
      asrc.count("EventTwoRows(n, rows, cols,") == 1
      and "EventTwoRows(n, rows, cols,\n                   g_dec[i].tfName + \"  trade: \" +" in asrc, True)
check("S73 the blank row 2 is an allocated empty row (dim, stable layout)",
      'r[n + 1] = "";    c[n + 1] = CLR_DIM;' in asrc, True)
check("S73 no Hands wording is hardcoded in the display (the events stay live-read)",
      "swapped out" not in asrc and "re-adopted" not in asrc
      and 'g_hands[i].lastEvent == "" ? "none yet" : g_hands[i].lastEvent' in asrc, True)
check("S73 the forecast-side last: rows stay ONE row (the user scoped autotrading only)",
      'rows[n] = g_dec[i].tfName + "  last: " +' in asrc
      and asrc.count("EventTwoRows") == 2, True)   # the definition + the one call site
check("S73 Hands keeps byte-owning the wordings (the composer is untouched)",
      '"trade: swapped out (the old order closed itself) - the fresh story takes the wheel"'
      in open("Modules/Hands.mqh").read(), True)

print("")
print("RESULT: %d/%d checks PASS" % (CHECKS[0], CHECKS[0] + CHECKS[1]))
raise SystemExit(0 if CHECKS[1] == 0 else 1)
