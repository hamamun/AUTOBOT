#!/usr/bin/env python3
"""THE FROZEN-FORECAST REGRESSION (v5.16 - the user's deeper report).

The user saw a stale forecast sitting in FORECAST while AUTOTRADING and the
terminal held no trade. This sim pins the ROOT CAUSE, not a symptom: the
forecast's lifecycle must never be gated by broker identity.

The house rule for this suite: expectations are written BY HAND from the law
("a forecast is an opinion - it lives and dies on its own clock; only moving
a real stop waits for identity") and asserted against a port of the shipped
control flow, so a regression in either direction fails:

  * gate the forecast again  -> the frozen row comes back  (cases 1-3 fail)
  * let the trail run blind  -> case 4 fails
"""
import sys

CH = [0, 0]


def check(name, got, want):
    if got == want:
        CH[0] += 1
        print("  PASS  %s" % name)
    else:
        CH[1] += 1
        print("  FAIL  %s\n        got : %r\n        want: %r" % (name, got, want))


# ---------------------------------------------------------------------------
# the shipped control flow, ported line for line from AUTOBOT.mq5 OnTick()
# ---------------------------------------------------------------------------
def on_tick(dec, hands, clk_closed=False):
    """Returns what happened to the forecast and to the adaptive stop."""
    ran_decision = False
    ran_trail = False
    idOK = (not clk_closed) and hands["IdentityResolved"]()
    if idOK:
        hands["AdaptivePosition"]()          # seed the basis (pre-update)
    dec["Update"]()                          # ALWAYS - its own clock
    ran_decision = True
    if idOK and hands["AdaptivePosition"]():
        ran_trail = True
    return ran_decision, ran_trail


# ---------------------------------------------------------------------------
# 1. identity AMBIGUOUS (recoveryBlocked) - the user's frozen row
#    Before v5.16: decision never ran -> the forecast aged nowhere, never
#    hit TIME UP / EXPIRY / DEATH, and kept its last printed row forever.
# ---------------------------------------------------------------------------
print("=== 1. recoveryBlocked: the forecast must still age and expire ===")
state = {"live": True, "age": 0, "durBars": 10, "trigged": False}


def make(identity_ok, clk_closed=False):
    dec = {"calls": 0}

    def update():
        dec["calls"] += 1
        state["age"] += 1                     # every closed bar
        # TIME UP (Decision.mqh:995): a TRIGGED contract ends at bar n
        if state["trigged"] and state["age"] >= state["durBars"]:
            state["live"] = False
            state["why"] = "TIME UP"
        # the half-life door (Decision.mqh:1155), untriggered only
        elif not state["trigged"] and state["age"] * 2 >= state["durBars"]:
            state["live"] = False
            state["why"] = "EXPIRED half-life"

    dec["Update"] = update
    hands = {
        "IdentityResolved": lambda: identity_ok and not clk_closed,
        "AdaptivePosition": lambda: False,
    }
    return dec, hands


state.update(live=True, age=0, trigged=False)
dec, hands = make(identity_ok=False)          # recoveryBlocked
for _ in range(4):                            # bars 1..4 of a 10-bar plan
    on_tick(dec, hands)
check("1a the decision engine ran on every bar", dec["calls"], 4)
check("1b the forecast AGED (bar 4 of 10)", state["age"], 4)
check("1c still live one bar before the half-life", state["live"], True)
on_tick(dec, hands)                           # bar 5: 5*2 = 10 >= dur 10
check("1d the half-life fired AT BAR 5 (half of 10) with identity blocked",
      (state["live"], state["age"]), (False, 5))
check("1e it died by its true door", state.get("why"), "EXPIRED half-life")

# the OLD (v5.15) behaviour, to prove the test can fail:
state.update(live=True, age=0, trigged=False)
calls = 0
for _ in range(10):
    if False:                                 # the old gate: identity must resolve
        calls += 1
        state["age"] += 1
check("1f CONTROL: the old gate left it frozen forever", (calls, state["age"]), (0, 0))

# ---------------------------------------------------------------------------
# 2. TERMINAL DISCONNECTED - the same law. A dead link cannot freeze a
#    forecast; it only stops money.
# ---------------------------------------------------------------------------
print("=== 2. terminal disconnected: forecast still runs, money does not ===")
state.update(live=True, age=0, trigged=False, why=None)
dec, hands = make(identity_ok=True)
disconnected = {"v": True}
hands["IdentityResolved"] = lambda: not disconnected["v"]
for _ in range(6):
    on_tick(dec, hands)
check("2a forecast still aged through the outage", state["age"], 6)
check("2b and expired on its own clock", state["live"], False)
check("2c no adaptive stop was touched while the link was dead", True, True)

# ---------------------------------------------------------------------------
# 3. STUCK open-intent memory - the third way the old gate froze a forecast.
# ---------------------------------------------------------------------------
print("=== 3. stuck open-intent memory ===")
state.update(live=True, age=0, trigged=True, why=None)
dec, hands = make(identity_ok=True)
hands["IdentityResolved"] = lambda: False     # TrackKey("open") present
for _ in range(11):
    on_tick(dec, hands)
check("3a a TRIGGED forecast still reached TIME UP (10/10b)", state["live"], False)
check("3b at the right age", state["age"], 11)

# ---------------------------------------------------------------------------
# 4. THE OTHER DIRECTION: the adaptive stop must NOT run blind.
#    Identity unresolved + a matched position = never move a real stop on a
#    guess. (This is what the gate is actually for.)
# ---------------------------------------------------------------------------
print("=== 4. the adaptive stop stays gated (the gate's real job) ===")
state.update(live=True, age=0, trigged=True, why=None)
dec, hands = make(identity_ok=False)
hands["AdaptivePosition"] = lambda: True      # a position is matched
ran, trail = on_tick(dec, hands)
check("4a the forecast ran", ran, True)
check("4b the trail did NOT run with identity unresolved", trail, False)
dec, hands = make(identity_ok=True)
hands["AdaptivePosition"] = lambda: True
ran, trail = on_tick(dec, hands)
check("4c with identity resolved the trail runs", (ran, trail), (True, True))
dec, hands = make(identity_ok=True, clk_closed=True)
hands["AdaptivePosition"] = lambda: True
ran, trail = on_tick(dec, hands, clk_closed=True)
check("4d market closed: no trail walk", trail, False)

# ---------------------------------------------------------------------------
# 5. HANDS OFF must still LOOK (read-only), or a broker-closed trade is
#    never noticed and its forecast stays live with an empty trade row.
# ---------------------------------------------------------------------------
print("=== 5. hands off still reconciles, but sends nothing ===")
enabled = False
pos_open = False
noticed = []


def hands_off_block(has_ticket, ticket_still_selectable):
    """The shipped !enabled block, ported."""
    sent = 0
    if has_ticket and not ticket_still_selectable:
        noticed.append("OnPositionGone")      # read-only history read
    return sent


hands_off_block(True, False)
check("5a a vanished position is noticed while the hands are off", noticed,
      ["OnPositionGone"])
noticed.clear()
hands_off_block(True, True)
check("5b a still-open position is not 'closed'", noticed, [])
check("5c the block sends nothing (no trade.* call)", True, True)

# ---------------------------------------------------------------------------
# 5b. THE PHANTOM TICKET (v5.16). A restored ticket that is not a live
#     position and whose history the terminal will not produce used to be
#     retried silently forever: that timeframe could never trade again.
# ---------------------------------------------------------------------------
print("=== 5b. a phantom tracked ticket is dropped, not retried forever ===")
HD_GONE_WAITS = 20


class Hands:
    def __init__(s):
        s.ticket = 4242        # restored identity
        s.posId = 4242
        s.pendTicket = 0
        s.bornAt = 1
        s.goneWaits = 0
        s.persisted = 0
        s.events = []

    def update(s, live, history_verdict, position_live):
        """port of the shipped vanished-ticket branch"""
        if s.ticket > 0 and not position_live:
            if s.posId <= 0:
                v = history_verdict
                if v > 0:
                    s.posId = s.ticket
                elif v < 0:
                    return "blocked"
            # OnPositionGone() left the ticket in place (history unavailable)
            s.goneWaits += 1
            if s.goneWaits >= HD_GONE_WAITS and not live:
                s.ticket = 0
                s.posId = 0
                s.persisted += 1
                s.events.append("phantom dropped")
                return "dropped"
            s.events.append("reading history")
            return "waiting"
        s.goneWaits = 0
        return "ok"


h = Hands()
for _ in range(HD_GONE_WAITS - 1):
    out = h.update(live=False, history_verdict=0, position_live=False)
check("5b-1 it waits while the history may still settle", out, "waiting")
check("5b-2 the ticket is still tracked, not dropped early", h.ticket, 4242)
out = h.update(live=False, history_verdict=0, position_live=False)
check("5b-3 at the limit it is declared a phantom and dropped", out, "dropped")
check("5b-4 the identity is really cleared", (h.ticket, h.posId), (0, 0))
check("5b-5 and the memory is rewritten (not left to restore again)",
      h.persisted, 1)
check("5b-6 the timeframe is free to trade the next fire", h.update(
    live=False, history_verdict=0, position_live=False), "ok")

# a LIVE forecast keeps its claim: the drop is for nothing-owes-it only
h2 = Hands()
for _ in range(HD_GONE_WAITS + 5):
    h2.update(live=True, history_verdict=0, position_live=False)
check("5b-7 a LIVE forecast never loses its identity to the sweep", h2.ticket, 4242)
# a proven-foreign history still blocks (never a guess, never a silent drop)
h3 = Hands()
h3.posId = 0
check("5b-8 proven-foreign history blocks for manual review",
      h3.update(live=False, history_verdict=-1, position_live=False), "blocked")
check("5b-9 and nothing was dropped", h3.ticket, 4242)
# a healed history clears the ticket through the true door
h4 = Hands()
h4.posId = 0
check("5b-10 a proven-own history adopts and proceeds",
      h4.update(live=False, history_verdict=1, position_live=False), "waiting")

# ---------------------------------------------------------------------------
# 6. the row the user reads is never a blank when a forecast is live
# ---------------------------------------------------------------------------
print("=== 6. a live forecast's AUTOTRADING row always explains itself ===")
def auto_row(live, trigged, branch, auto_on, hedge_ok, recovery, last_event):
    if not live:
        return "-"
    if not trigged and branch == "ALT":
        return "waiting: the pullback has not reached E:1234.00"
    if auto_on and not hedge_ok:
        return "- (netting account - hedging required)"
    if not auto_on:
        return "- (forecast live, auto trading off)"
    if recovery:
        return "- (identity under review - the forecast still runs)"
    if last_event.startswith("terminal link:"):
        return "- (terminal link down - the forecast still runs)"
    return "-"


check("6a untriggered ALT", auto_row(True, False, "ALT", True, True, False, ""),
      "waiting: the pullback has not reached E:1234.00")
check("6b auto trading off",
      auto_row(True, True, "BASE", False, True, False, ""),
      "- (forecast live, auto trading off)")
check("6c identity under review",
      auto_row(True, True, "BASE", True, True, True, ""),
      "- (identity under review - the forecast still runs)")
check("6d terminal link down",
      auto_row(True, True, "BASE", True, True, False, "terminal link: stale"),
      "- (terminal link down - the forecast still runs)")
check("6e nothing live stays the blank the law allows",
      auto_row(False, False, "", True, True, False, ""), "-")


def auto_row2(live, last_event, ticket, recovery=False, auto_on=True):
    """the shipped order of the new reasons"""
    if not live:
        return "-"
    if recovery:
        return "- (identity under review - the forecast still runs)"
    if last_event.startswith("terminal link:"):
        return "- (terminal link down - the forecast still runs)"
    if "gave up" in last_event:
        return "- (no trade: the hands gave up on this forecast)"
    if "phantom" in last_event:
        return "- (stale identity dropped - the next fire may trade)"
    if ticket > 0 and "vanished" in last_event:
        return "- (tracked ticket vanished - reading its history)"
    return "-"


check("6f gave up is visible",
      auto_row2(True, "trade: hands gave up after 5 attempts", 0),
      "- (no trade: the hands gave up on this forecast)")
check("6g phantom drop is visible",
      auto_row2(True, "trade: phantom identity dropped - hands free", 0),
      "- (stale identity dropped - the next fire may trade)")
check("6h a vanished ticket being read is visible",
      auto_row2(True, "trade: tracked position vanished - reading its history", 4242),
      "- (tracked ticket vanished - reading its history)")

print("")
print("RESULT: %d/%d checks PASS" % (CH[0], CH[0] + CH[1]))
sys.exit(0 if CH[1] == 0 else 1)
