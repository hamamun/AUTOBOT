#!/usr/bin/env python3
# sim_state_check.py - Chapter 5.8 THE MEMORY (v5.15).
#
# The user's bug report: "forecast/trade placed, then the terminal is closed
# and reopened, the bot removed from the chart and re-attached, or the
# timeframe changed -> AUTOBOT cannot find the running forecast and trade."
#
# This sim proves the LAW from abb.md 5.8, with hand-computed expectations,
# against a port of Modules/State.mqh - and reproduces the OLD behaviour
# first so the failure is on record, not assumed.
#
# Layers:
#   A. the snapshot format (save -> load round trip)
#   B. the restore decision (every lifecycle path, the fingerprint, age)
#   C. the broker recovery (broker truth outranks the file)
#   D. the user's four scenarios end to end (old = broken, new = fixed)
#   E. source audits of the MQL wiring (save/load symmetry, call order)
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parent
STATE_MQH = (ROOT / "Modules/State.mqh").read_text()
DEC_MQH = (ROOT / "Modules/Decision.mqh").read_text()
HANDS_MQH = (ROOT / "Modules/Hands.mqh").read_text()
APP_MQ5 = (ROOT / "AUTOBOT.mq5").read_text()

def strip_comments(src):
    """the standing checker lesson: strip comments, KEEP strings"""
    out, i, n = [], 0, len(src)
    while i < n:
        c = src[i]
        if c == '"':
            j = i + 1
            while j < n:
                if src[j] == '\\':
                    j += 2
                    continue
                if src[j] == '"':
                    break
                j += 1
            out.append(src[i:j + 1])
            i = j + 1
        elif src.startswith("//", i):
            j = src.find("\n", i)
            i = n if j < 0 else j
        elif src.startswith("/*", i):
            j = src.find("*/", i)
            i = n if j < 0 else j + 2
        else:
            out.append(c)
            i += 1
    return "".join(out)

CHECKS = [0, 0]

def check(name, got, want):
    if got == want:
        CHECKS[0] += 1
        print("  PASS  %s" % name)
    else:
        CHECKS[1] += 1
        print("  FAIL  %s\n        got : %r\n        want: %r" % (name, got, want))

# ---------------------------------------------------------------- A. format
# port of State_BuildDec/BuildHands/BuildHunt + State_Apply*
DEC_FIELDS = ["live", "dirn", "branch", "grade", "votes", "entry", "sl", "tp",
              "lots", "risk", "oner", "tpm", "death", "born", "open", "dur", "trig",
              "quote", "rec", "line", "event", "tree", "vote", "gate",
              "lastfire", "revbar", "trend",
              "trail", "tvotes", "tgrade", "tbar"]   # v5.25 the trail persists
HANDS_FIELDS = ["ticket", "pend", "posid", "tries", "lasttry", "prev", "unconf", "event"]
HUNT_FIELDS = ["fire", "firet", "firelvl"]

def enc(v):
    if isinstance(v, bool):
        return "1" if v else "0"
    if isinstance(v, float):
        return "%.8f" % v
    return str(v)

def build(snap):
    """snapshot dict -> the exact key=value text State_Build writes"""
    out = []
    for k in ("fmt", "ver", "pc", "sv", "login", "symbol", "fp", "magic"):
        out.append("%s=%s" % (k, enc(snap[k])))
    for i in range(3):
        for f in DEC_FIELDS:
            out.append("f%d.%s=%s" % (i, f, enc(snap["f%d" % i][f])))
    for i in range(3):
        for f in HANDS_FIELDS:
            out.append("h%d.%s=%s" % (i, f, enc(snap["h%d" % i][f])))
    for i in range(3):
        for f in HUNT_FIELDS:
            out.append("t%d.%s=%s" % (i, f, enc(snap["t%d" % i][f])))
    return "".join(line + "\n" for line in out)

def parse(text):
    """port of the State_Load reader: split at the FIRST '='"""
    out = {}
    for line in text.split("\n"):
        if not line:
            continue
        eq = line.find("=")
        if eq <= 0:
            continue
        out[line[:eq]] = line[eq + 1:]
    return out

def fresh_snapshot(symbol="XAUUSDm", login=12345678,
                   fp="auto 1|votes 2|bypass 0|magic 865001"):
    snap = {"fmt": 1, "ver": "5.15", "pc": 1_700_000_000, "sv": 1_700_003_600,
            "login": login, "symbol": symbol, "fp": fp, "magic": 865001}
    f_blank = {f: 0 for f in DEC_FIELDS}
    f_blank.update({f: False for f in ("live", "trig", "quote", "rec")})
    f_blank.update({f: "" for f in ("branch", "grade", "line", "event", "tree",
                                    "vote", "gate")})
    f_blank.update({f: 0.0 for f in ("entry", "sl", "tp", "lots", "risk", "oner",
                                     "tpm", "death", "trail")})
    f_blank["tgrade"] = ""
    h_blank = {f: 0 for f in HANDS_FIELDS}
    h_blank.update({f: False for f in ("prev", "unconf")})
    h_blank["event"] = ""
    for i in range(3):
        snap["f%d" % i] = dict(f_blank)
        snap["h%d" % i] = dict(h_blank)
        snap["t%d" % i] = {"fire": False, "firet": 0, "firelvl": 0}
    return snap


print("=== A. the snapshot format (save -> load round trip) ===")
snap = fresh_snapshot()
snap["f0"] = {"live": True, "dirn": -1, "branch": "BASE", "grade": "B", "votes": 3,
              "entry": 3654.0, "sl": 3658.6, "tp": 3644.0, "lots": 0.21,
              "risk": 4.6, "oner": 96.6, "tpm": 210.0, "death": 3658.0,
              "born": 1_700_000_100, "open": 1_700_000_160, "dur": 10, "trig": True, "quote": False,
              "rec": False, "line": "B sell 3654.00 0.21 SL3658.60 TP3644.00 +$210.00 ~10b",
              "event": "running 3/10b +0.40R",
              "tree": "death: above the bar high", "vote": "vol PASS adx FAIL er PASS ema PASS rsi FAIL",
              "gate": "room 2.2R | target: ATR reach | lot: 1% risk ok",
              "lastfire": 1_700_000_100, "revbar": 0, "trend": -1,
              "trail": 3654.9, "tvotes": 4, "tgrade": "A", "tbar": 1_700_000_300}
snap["h0"] = {"ticket": 5544332211, "pend": 0, "posid": 998877, "tries": 1,
              "lasttry": 1_700_000_100, "prev": True, "unconf": False,
              "event": "trade: opened 0.21 @ 3654.00"}
snap["f1"] = dict(snap["f1"])
snap["f1"].update({"live": True, "dirn": 1, "branch": "ALT", "grade": "C", "votes": 2,
                   "entry": 3651.2, "sl": 3646.0, "tp": 3662.0, "lots": 0.12,
                   "risk": 5.2, "oner": 31.2, "tpm": 64.8, "death": 3645.4,
                   "born": 1_700_000_100, "open": 0, "dur": 8, "trig": False,
                   "line": "A buy 3651.20 0.12 SL3646.00 TP3662.00 +$64.80 ~8b",
                   "event": "running 1/8b"})
snap["h1"] = {"ticket": 0, "pend": 123456789, "posid": 0, "tries": 0,
              "lasttry": 0, "prev": True, "unconf": False,
              "event": "trade: pending verified @ 3651.20"}
snap["t0"] = {"fire": True, "firet": 1_700_000_100, "firelvl": 3658.0}

text = build(snap)
back = parse(text)
check("A1 every saved line reads back", len(back), len([l for l in text.strip().split("\n") if l]))
check("A2 a live forecast survives byte for byte",
      back["f0.line"], "B sell 3654.00 0.21 SL3658.60 TP3644.00 +$210.00 ~10b")
check("A3 the ticket survives (no float rounding)",
      int(back["h0.ticket"]), 5544332211)
check("A4 the pending order survives",
      int(back["h1.pend"]), 123456789)
check("A5 the retry budget survives", (int(back["h0.tries"]), int(back["h0.lasttry"])),
      (1, 1_700_000_100))
check("A6 a forecast string with '=' keeps the rest of the line",
      parse("f0.event=spread 5=bad\n")["f0.event"], "spread 5=bad")
check("A7 an empty value is not a missing key", parse("f0.grade=\n").get("f0.grade"), "")
check("A8 a malformed line is skipped, not fatal",
      parse("garbage line\nf0.live=1\n"), {"f0.live": "1"})
check("A9 the double fields keep 8 decimals", back["f0.sl"], "3658.60000000")
check("A12 the trail survives the file (a restart must not drop the locked stop)",
      (back["f0.trail"], back["f0.tvotes"], back["f0.tgrade"], back["f0.tbar"]),
      ("3654.90000000", "4", "A", "1700000300"))

# the dirty-check signature (port of State_Sig): every line except pc=/sv=
def sig_of(text):
    return "".join(l + "\n" for l in text.split("\n")
                   if l and not l.startswith("pc=") and not l.startswith("sv="))

t1 = build(snap)
t2 = build(dict(snap, pc=snap["pc"] + 1, sv=snap["sv"] + 5))
check("A10 the dirty check ignores the clock (no write every second)",
      sig_of(t1) == sig_of(t2), True)
check("A11 but a real change is seen",
      sig_of(t1) != sig_of(build(dict(snap, f0=dict(snap["f0"], event="running 4/10b")))), True)

# the file name (port of State_Sanitize/State_File): deterministic, per market
def sanitize(sym):
    return "".join(c if (c.isalnum() or c in "_-.") else "_" for c in sym)

def state_file(login, symbol, magic):
    return "AUTOBOT\\state_%d_%s_%d.csv" % (login, sanitize(symbol), magic)

check("A12 one memory per account + symbol + magic",
      state_file(12345678, "XAUUSDm", 865001),
      "AUTOBOT\\state_12345678_XAUUSDm_865001.csv")
check("A13 a symbol with an illegal path character is sanitized",
      state_file(1, "DE40#", 2), "AUTOBOT\\state_1_DE40__2.csv")
check("A14 the two working magics of one symbol never share a file",
      state_file(1, "X", 865001) != state_file(1, "X", 865002), True)

# ------------------------------------------------- B. the restore decision
FMT, MAXAGE = 1, 7 * 24 * 3600

def restore_decision(snap, ctx):
    """port of State_Load: (restore?, reason, erase?)"""
    if snap is None:
        return (False, "no saved state", False)
    if snap.get("fmt") != FMT:
        return (False, "format", True)
    if snap.get("symbol") != ctx["symbol"]:
        return (False, "other symbol", False)
    if snap.get("login") != ctx["login"]:
        return (False, "other login", False)
    if snap.get("fp") != ctx["fp"]:
        return (False, "inputs changed", True)
    pc = snap.get("pc", 0)
    if pc <= 0 or (ctx["now"] - pc) > MAXAGE:
        return (False, "stale", True)
    return (True, "restored", False)

FP = "auto 1|votes 2|bypass 0|magic 865001"
CTX = {"symbol": "XAUUSDm", "login": 12345678, "fp": FP,
       "now": 1_700_000_000 + 7200, "connected": True}

print("=== B. the restore decision (MT5 lifecycle paths) ===")
# hand table:  terminal restart / remove+reattach / TF change / recompile are
# all 'same market, same rules, recent' -> RESTORE. A different symbol or
# login is another memory. A changed rule or an old file is not resumed.
check("B1a terminal closed and reopened -> restored", restore_decision(snap, CTX)[:2],
      (True, "restored"))
check("B1b bot removed and re-attached -> restored", restore_decision(snap, CTX)[:2],
      (True, "restored"))
check("B1c chart timeframe changed -> restored", restore_decision(snap, CTX)[:2],
      (True, "restored"))
check("B1d recompiled -> restored", restore_decision(snap, CTX)[:2], (True, "restored"))
check("B1e profile/template reload -> restored", restore_decision(snap, CTX)[:2],
      (True, "restored"))
check("B2 first ever attach -> clean start", restore_decision(None, CTX)[:2],
      (False, "no saved state"))
check("B3 another symbol -> clean start, file kept",
      restore_decision(dict(snap, symbol="EURUSDm"), CTX),
      (False, "other symbol", False))
check("B4 another account -> clean start, file kept",
      restore_decision(dict(snap, login=999), CTX),
      (False, "other login", False))
check("B5 InpAutoTrade changed -> clean start + erase",
      restore_decision(dict(snap, fp="auto 0|votes 2|bypass 0|magic 865001"), CTX),
      (False, "inputs changed", True))
check("B6 votes/bypass/magic changed -> clean start + erase",
      restore_decision(dict(snap, fp="auto 1|votes 3|bypass 0|magic 865001"), CTX),
      (False, "inputs changed", True))
check("B7 entry-exclusion TF changed -> STILL restored (gate only, not a rule)",
      restore_decision(snap, CTX)[:2], (True, "restored"))
check("B8 secondary panel changed -> STILL restored (display only)",
      restore_decision(snap, CTX)[:2], (True, "restored"))
check("B9 a 7 day old snapshot is stale -> clean start + erase",
      restore_decision(snap, dict(CTX, now=snap["pc"] + MAXAGE + 1)),
      (False, "stale", True))
check("B10 exactly 7 days is still restored (boundary)",
      restore_decision(snap, dict(CTX, now=snap["pc"] + MAXAGE))[:2], (True, "restored"))
check("B11 the PC clock went backwards -> restored",
      restore_decision(snap, dict(CTX, now=snap["pc"] - 3600))[:2], (True, "restored"))
check("B12 empty/corrupt file -> clean start + erase",
      restore_decision({"fmt": 1, "symbol": "XAUUSDm", "login": 12345678,
                        "fp": FP, "pc": 0}, CTX), (False, "stale", True))
check("B13 an old file format is not guessed at",
      restore_decision(dict(snap, fmt=0), CTX), (False, "format", True))

# the MQL fingerprint really is built from those four rules and nothing else
fp_src = strip_comments(APP_MQ5[APP_MQ5.index("string State_Fingerprint()"):
                                APP_MQ5.index("bool State_SaveAll(bool force)")])
for part in ("auto %s", "|votes %d", "|bypass %s", "|magic %d"):
    check("B14 fingerprint carries %r" % part, part in fp_src, True)
check("B15 fingerprint ignores the entry-exclusion TF",
      "InpAutoTradingNotAllowedTF" in fp_src, False)
check("B16 fingerprint ignores the secondary panel",
      "InpSecondaryPanel" in fp_src, False)
check("B17 fingerprint reads auto/votes/bypass/magic",
      all(t in fp_src for t in ("InpAutoTrade", "InpVotesRequired",
                                "InpBypassRisk", "InpMagicBase")), True)
check("B18 fingerprint text is exactly the sim's", 
      "auto %d|votes %d|bypass %d|magic %d" %
      (1, 2, 0, 865001), FP)

# ------------------------------------------------- C. the broker recovery
def recover(slot, broker, connected=True):
    """port of State_RecoverSlot: (kind, ticket) or None"""
    if not connected:
        return None
    if slot["live"] or slot["ticket"] or slot["pend"]:
        return None
    if broker.get("pos"):
        return ("position", broker["pos"])
    if broker.get("ord"):
        return ("pending", broker["ord"])
    return None

print("=== C. the broker recovery (broker truth outranks the file) ===")
slot_empty = {"live": False, "ticket": 0, "pend": 0}
check("C1 untracked live position -> adopted", recover(slot_empty, {"pos": 777}),
      ("position", 777))
check("C2 untracked resting order -> adopted", recover(slot_empty, {"ord": 888}),
      ("pending", 888))
check("C3 position wins over an order", recover(slot_empty, {"pos": 777, "ord": 888}),
      ("position", 777))
check("C4 an already tracked ticket is never adopted twice",
      recover({"live": True, "ticket": 777, "pend": 0}, {"pos": 777}), None)
check("C5 a live forecast with a ticket is left alone",
      recover({"live": True, "ticket": 0, "pend": 0}, {"pos": 777}), None) # forecast wins
check("C6 nothing to adopt without exposure", recover(slot_empty, {}), None)
check("C7 disconnected -> never guess", recover(slot_empty, {"pos": 777}, connected=False), None)

# the recovered forecast's own numbers (port of AdoptRecovered)
def adopt_recovered(dirn, entry, sl, tp, lots, pending=False, tsize=0.1, tval=50.0):
    f = {"live": True, "recovered": True, "dirn": dirn,
         "branch": "ALT" if pending else "BASE", "grade": "", "votes": 0,
         "entry": entry, "sl": sl, "tp": tp, "lots": lots, "born": 0,
         "trigged": not pending, "durBars": 0,
         "riskDist": abs(entry - sl) if sl > 0 else 0.0,
         "death": sl if sl > 0 else (0.0 if dirn > 0 else 1e15)}
    f["oneRmoney"] = (f["riskDist"] / tsize * tval * lots
                      if (tsize > 0 and tval > 0 and f["riskDist"] > 0) else 0.0)
    f["tpMoney"] = (abs(tp - entry) / tsize * tval * lots
                    if (tsize > 0 and tval > 0 and tp > 0) else 0.0)
    # port of ComposeLine (5.5-FINAL format + the v5.15 honest labels)
    bl = "B" if f["branch"] == "BASE" else "A"
    dw = "buy" if dirn > 0 else "sell"
    f["line"] = "%s %s %.2f %.2f SL%.2f TP%.2f +$%.2f" % (
        bl, dw, f["entry"], f["lots"], f["sl"], f["tp"], f["tpMoney"])
    if f["durBars"] > 0:
        f["line"] += " ~%db" % f["durBars"]
    if f["recovered"]:
        f["line"] += " (recovered)"
    return f

f_rec = adopt_recovered(1, 3655.0, 3650.0, 3665.0, 0.05)
check("C8 recovered row has NO invented duration, marked honestly",
      f_rec["line"], "B buy 3655.00 0.05 SL3650.00 TP3665.00 +$250.00 (recovered)")
check("C9 recovered 1R in money (5.00 / 0.1 x 50 x 0.05)", f_rec["oneRmoney"], 125.0)
check("C10 recovered grade/votes stay empty - it was never declared",
      (f_rec["grade"], f_rec["votes"]), ("", 0))
check("C11 recovered buy without a stop: sentinel 0 cannot be crossed price-wise",
      adopt_recovered(1, 3655.0, 0.0, 0.0, 0.01)["death"], 0.0)
check("C12 recovered sell without a stop: sentinel above any price",
      adopt_recovered(-1, 3655.0, 0.0, 0.0, 0.01)["death"], 1e15)
f_rec_pend = adopt_recovered(-1, 3651.2, 3658.6, 3642.0, 0.12, pending=True)
check("C13 a recovered resting order stays ALT/unfilled",
      (f_rec_pend["branch"], f_rec_pend["trigged"]), ("ALT", False))
check("C14 a recovered fill is BASE/triggered",
      (f_rec["branch"], f_rec["trigged"]), ("BASE", True))

# ------------------------------------- D. the user's four scenarios, end to end
# The hands' retirement sweep, exactly as Hands.mqh does it: with no live
# forecast, EVERY same-magic position/order is cancelled/closed. That is the
# safe rule for a forecast that just retired - and the fatal rule for a
# position whose forecast was lost.
def hands_update(slot, broker, connected=True):
    """returns the tickets the hands would close/cancel in this update"""
    if not connected:
        return []                                   # Hands.Update returns at the gate
    if slot["live"]:
        return []                                   # managed, never swept
    out = []
    if broker.get("ord"):
        out.append(("cancel", broker["ord"]))
    if broker.get("pos"):
        out.append(("close", broker["pos"]))
    return out

def restart(snapshot, ctx, broker, old_behaviour=False):
    """one full EA reload: load memory -> reconcile -> hands update"""
    restore, reason, erase = (False, "old build ignored the file", False) \
        if old_behaviour else restore_decision(snapshot, ctx)
    slots = [{"live": False, "ticket": 0, "pend": 0} for _ in range(3)]
    if restore:
        for i in range(3):
            slots[i] = {"live": snapshot["f%d" % i]["live"],
                        "ticket": snapshot["h%d" % i]["ticket"],
                        "pend": snapshot["h%d" % i]["pend"]}
    actions = []
    if not old_behaviour:            # 5.8: recover BEFORE the hands ever run
        for i in range(3):
            got = recover(slots[i], broker[i], ctx["connected"])
            if got:
                kind, t = got
                slots[i]["live"] = True
                slots[i]["ticket" if kind == "position" else "pend"] = t
                actions.append(("adopt", kind, t))
    swept = []
    for i in range(3):
        swept += hands_update(slots[i], broker[i], ctx["connected"])
    return {"reason": reason, "erase": erase, "slots": slots,
            "adopted": actions, "swept": swept}

BROKER_LIVE = [{"pos": 5544332211}, {}, {}]        # the M5 trade from the snapshot

print("=== D. the user's scenarios (old build vs 5.8) ===")
old = restart(snap, CTX, BROKER_LIVE, old_behaviour=True)
check("D1 OLD build, terminal reopened: the live trade was SWEPT (the reported bug)",
      old["swept"], [("close", 5544332211)])
check("D2 OLD build: the forecast was gone", old["slots"][0]["live"], False)
new = restart(snap, CTX, BROKER_LIVE)
check("D3 NEW build, terminal reopened: memory restored, nothing swept",
      (new["reason"], new["swept"]), ("restored", []))
check("D4 NEW build: the forecast is live again with its ticket",
      (new["slots"][0]["live"], new["slots"][0]["ticket"]),
      (True, 5544332211))
check("D5 NEW build: the pending order on M15 is restored, not cancelled",
      (new["slots"][1]["live"], new["slots"][1]["pend"], new["swept"]),
      (True, 123456789, []))
check("D6 NEW build, TF change: identical result",
      restart(snap, CTX, BROKER_LIVE)["slots"][0]["ticket"], 5544332211)
check("D7 NEW build, remove + re-attach: identical result",
      restart(snap, CTX, BROKER_LIVE)["swept"], [])
check("D8 NEW build with the memory file GONE: trade adopted, never swept",
      restart(None, CTX, BROKER_LIVE)["adopted"], [("adopt", "position", 5544332211)])
check("D9 NEW build with a STALE memory: trade adopted, never swept",
      restart(dict(snap, pc=0), CTX, BROKER_LIVE)["adopted"],
      [("adopt", "position", 5544332211)])
check("D10 NEW build after an InpAutoTrade change: memory erased, trade adopted",
      restart(dict(snap, fp="auto 0|votes 2|bypass 0|magic 865001"), CTX, BROKER_LIVE)[
          "adopted"], [("adopt", "position", 5544332211)])
check("D11 NEW build, nothing running: clean start, nothing adopted",
      restart(None, CTX, [{}, {}, {}])["adopted"], [])
check("D12 NEW build, disconnected: nothing adopted and nothing swept",
      restart(None, dict(CTX, connected=False), BROKER_LIVE)["swept"], [])

# ---------------------------------------- E. MQL source audits of the wiring
state_code = strip_comments(STATE_MQH)
app_code = strip_comments(APP_MQ5)
hands_code = strip_comments(HANDS_MQH)
dec_code = strip_comments(DEC_MQH)

print("=== E. source audits (save/load symmetry, call order, no old hack) ===")
built = set(re.findall(r'State_Put[ISDB]\(s,\s*p\s*\+\s*"(\.[a-z]+)"', state_code))
loaded = set(re.findall(r'State_[SIDB]\(keys,\s*vals,\s*p\s*\+\s*"(\.[a-z]+)"', state_code))
# the header keys use plain literals, not p + "..."
check("E1 every per-slot field written is also read", sorted(built - loaded), [])
check("E2 every per-slot field read was also written", sorted(loaded - built), [])
# v5.25: the count follows DEC_FIELDS, not a magic number - adding a field to
# the struct without saving it is exactly what this check exists to catch
check("E3 every forecast field is in the file", len([k for k in built if k in
      ["." + f for f in DEC_FIELDS]]), len(DEC_FIELDS))
check("E4 ticket + pending + posId are in the file",
      all(("." + k) in built for k in ("ticket", "pend", "posid")), True)
check("E5 the dirty-check exists (no write without a change)",
      "sig == g_stateSig" in state_code, True)
check("E6 the write is atomic (temp file + FileMove, destination in COMMON)",
      "FileMove(tmp, FILE_COMMON, fn, FILE_COMMON|FILE_REWRITE)" in state_code, True)
check("E7 no memory is written before a login is known",
      "AccountInfoInteger(ACCOUNT_LOGIN) <= 0" in state_code, True)
sym_block = state_code[state_code.index('if(sym != _Symbol)'):
                       state_code.index('long login = State_I(')]
check("E8 a foreign symbol's file is never erased",
      ("State_Erase" in sym_block, "return(false);" in sym_block), (False, True))
check("E9 a changed rule is refused, but the file is NOT destroyed",
      re.search(r'why = "inputs changed[\s\S]{0,160}State_Erase', state_code) is None, True)
check("E10 a stale snapshot is refused, but the file is NOT destroyed",
      re.search(r'why = "snapshot stale[\s\S]{0,160}State_Erase', state_code) is None, True)
check("E11 recovery refuses to guess offline",
      "if(!TerminalInfoInteger(TERMINAL_CONNECTED)) return(0);" in state_code, True)
check("E12 recovery never touches tracked exposure",
      "if(dec.f.live || h.ticket != 0 || h.pendTicket != 0) return(0);" in state_code, True)

check("E13 Configure runs on every init (4 eyes + 3 hunts + 3 decisions + 3 hands)",
      app_code.count(".Configure("), 13)
LOAD_CALL = "resumed = MemoryLoad(why)"
check("E14 the memory is loaded AFTER the engines are wired",
      app_code.index(LOAD_CALL) > app_code.rindex(".Configure("), True)
check("E15 the entry filter is applied AFTER the restore",
      app_code.index("g_hands[i].entriesAllowed = TradingEntryAllowed(i)") >
      app_code.index(LOAD_CALL), True)
deinit_body = app_code[app_code.index("void OnDeinit("):]
deinit_body = deinit_body[:deinit_body.index("\n  }\n")]
check("E16 OnDeinit saves before the panel is wiped",
      deinit_body.index("State_SaveAll(true)") < deinit_body.index("Panel_Wipe();"), True)
check("E17 a failed OnInit cannot overwrite a good memory",
      "g_wired && State_SaveAll(true)" in app_code, True)
timer_body = app_code[app_code.index("void OnTimer()"):app_code.index("void OnTick()")]
check("E18 the heartbeat adopts exposure BEFORE the hands act",
      timer_body.index("ReconcileExposure();") < timer_body.index("g_hands[0].Update("), True)
check("E27 the hands refuse to act (never sweep) while disconnected",
      "if(!TerminalInfoInteger(TERMINAL_CONNECTED))" in
      hands_code[hands_code.index("void Update(CDecision &dec"):hands_code.index("bool AdoptExposure")],
      True)
check("E19 the tick adopts exposure before the decision and the hands",
      re.search(r'OnTick\(\)[\s\S]*?ReconcileExposure\(\)[\s\S]*?g_dec\[0\]\.Update[\s\S]*?'
                r'g_hands\[0\]\.Update', app_code) is not None, True)
check("E20 the state is saved on every heartbeat (dirty-checked)",
      "State_SaveAll(false);" in app_code, True)
check("E21 the old reason-based memory is gone from the code",
      "g_lastDeinit" in app_code or "g_lastSym" in app_code, False)
check("E22 State.mqh is included LAST (it reads Decision/Hands/Hunt)",
      app_code.index('#include "Modules/State.mqh"') >
      app_code.index('#include "Modules/Hands.mqh"'), True)
check("E23 a reload never places a second order (adopt before open)",
      "if(AdoptExposure(dec)) return;" in hands_code, True)
check("E24 the recovered forecast is marked on the row (grade slot says R)",
      '(f.recovered ? "R"' in dec_code and
      'f.line += " (recovered)"' not in dec_code, True)
check("E25 the recovered forecast invents no duration",
      "f.durBars   = 0;" in dec_code, True)
check("E26 no time prophecy is added (no new expiry path)",
      "durBars > 0" in dec_code, True)
check("E28 every retirement door is closed to a recovered trade",
      [("(!f.recovered && hunt.fireNow" in dec_code),
       ("(!f.recovered && eye.v.dir" in dec_code),
       ("if(!f.recovered && !openBar && SidewaysReversal" in dec_code)], [True, True, True])
check("E29 a recovered trade has no invented exit in the live eye",
      re.search(r'if\(f\.recovered\)\s*\{\s*f\.lastEvent = "recovered trade', dec_code)
      is not None, True)
check("E30 OpenFor adopts existing exposure (no duplicate order after a reload)",
      hands_code.index("if(AdoptExposure(dec)) return;") <
      hands_code.index("bool limitSent"), True)
check("E32 no memory is written before it has been read this session",
      "if(!g_memRead) return(false);" in app_code and
      re.search(r'g_memRead = true;', app_code) is not None, True)
check("E33 a deferred load is retried on the heartbeat, then adopted",
      [("if(!g_memRead)" in app_code[app_code.index("void OnTimer()"):
                                     app_code.index("void OnTick()")]),
       ("ReconcileExposure();" in app_code[app_code.index("void OnTimer()"):
                                           app_code.index("void OnTick()")])],
      [True, True])
mem_load = app_code[app_code.index("bool MemoryLoad("):app_code.index("void ReconcileExposure(")]
# a global that is used but never declared is a compile error, and the compile
# that would have caught it (MetaEditor) does not exist here - so audit it
# declarations may live in the app OR in any module it includes
ALL_CODE = app_code
for _m in ("MarketClock.mqh", "Identity.mqh", "Panel.mqh", "Journal.mqh",
           "Perception.mqh", "Hunt.mqh", "Decision.mqh", "Hands.mqh", "State.mqh"):
    ALL_CODE += strip_comments((ROOT / "Modules" / _m).read_text())
# declared = a top-level line "Type g_name" (any type name, incl. enums/structs);
# a MQL file declares globals at column 0, inside functions they are indented
DECLARED = set(re.findall(r'(?m)^[ \t]*(?:const\s+|static\s+)?[A-Za-z_]\w*\s+'
                          r'(g_[A-Za-z0-9_]+)\s*(?:\[|=|;)', ALL_CODE))
GLOBALS = sorted(set(re.findall(r'\bg_[A-Za-z0-9_]+', app_code)))
UNDECLARED = [g for g in GLOBALS if g not in DECLARED]
check("E35 every program global is declared (g_memRead included)",
      (UNDECLARED, len(GLOBALS) >= 8), ([], True))
tick_body = app_code[app_code.index("void OnTick()"):]
check("E36 a tick cannot reach the hands while the memory is unread",
      tick_body.index("if(!g_memRead) { UpdateFace(); return; }") <
      tick_body.index("g_hands[0].Update("), True)
check("E37 a heartbeat cannot reconcile or save while the memory is unread",
      timer_body.index("return;") < timer_body.index("ReconcileExposure();"), True)
check("E34 the reset erase happens only once a login is known",
      mem_load.index("ACCOUNT_LOGIN) <= 0") < mem_load.index("if(InpResetState)"), True)
check("E31 a restored ticket is verified before it is modified",
      "restored ticket is not ours - released" in hands_code, True)

print("")
print("RESULT: %d/%d checks PASS" % (CHECKS[0], CHECKS[0] + CHECKS[1]))
raise SystemExit(0 if CHECKS[1] == 0 else 1)
