"""v5.26: the three lessons of the eleven-day log, pinned in the source.

B - a stop must be able to survive the noise (0.35 ATR / 3 x spread floor);
A - R is printed from the entry toward the price, in the trade's direction;
C - the candle that filled a trade cannot also close it.

Each test names the failure it prevents, because every one of them already
happened in the terminal logs and cost real money.
"""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
DEC = (ROOT / "Modules/Decision.mqh").read_text()
HANDS = (ROOT / "Modules/Hands.mqh").read_text()
STATE = (ROOT / "Modules/State.mqh").read_text()


def method_body(text, signature):
    start = text.index(signature)
    end = text.index("\n     }", start)
    return text[start:end]


class TheUsableStopLaw(unittest.TestCase):
    """B: USOIL carried a 4.8-point stop on an $81 price - one spread - and
    was walked through for -3.0R. The floor is ATR *and* spread *and* broker."""

    def setUp(self):
        self.declare = method_body(DEC, "   bool TryDeclare(CPerception &eye, CHunt &hunt)")

    def test_the_floor_is_atr_and_spread(self):
        self.assertIn("#define DC_MINSTOP  0.35", DEC)
        self.assertIn("#define DC_MINSPRD  3.0", DEC)
        self.assertIn("MathMax(DC_MINSTOP*atr, DC_MINSPRD*spreadPx)", self.declare)

    def test_the_broker_distance_wins_when_it_is_wider(self):
        self.assertIn("MathMax(floorPx, brokerMin + _Point)", self.declare)

    def test_a_stop_is_only_ever_widened_outward(self):
        self.assertIn("sl = entry - dirn*floorPx;", self.declare)
        self.assertIn("if(MathAbs(entry - sl) < floorPx)", self.declare)

    def test_the_widened_distance_is_the_risk_everything_else_uses(self):
        # risk, the lot and the room gate must all read the WIDENED stop,
        # otherwise a 1% trade would silently risk 5% with the wide stop
        floor = self.declare.index("sl = entry - dirn*floorPx;")
        self.assertLess(floor, self.declare.index("double risk = MathAbs(entry - sl);"))
        self.assertLess(floor, self.declare.index("lossPerLot"))
        self.assertLess(floor, self.declare.index("DoubleToString(MathAbs(entry-tp)/risk, 1)"))

    def test_the_exam_is_told(self):
        self.assertIn('" | stop: usable floor"', self.declare)


class TheHonestRLaw(unittest.TestCase):
    """A: '+0.42R' was printed on a trade that lost $1.02 - the sign was
    inverted, which hid every early cut from the user."""

    def test_r_is_measured_from_entry_toward_price(self):
        self.assertIn("(c1 - f.entry)*f.dirn/f.riskDist", DEC)
        self.assertNotIn("(f.entry - c1)*f.dirn/f.riskDist", DEC)

    def test_one_r_definition_only(self):
        # the trail already used this convention - one fact, one ruler
        self.assertIn("(c1 - f.entry)*f.dirn < step", DEC)


class TheOpenBarLaw(unittest.TestCase):
    """C: XAU was bought and sold inside the same second (+$0.18) because the
    declaring bar's own extreme was read as broken structure."""

    def setUp(self):
        self.run = method_body(DEC, "   void RunLive(")

    def test_the_guard_exists_and_is_broker_timed(self):
        self.assertIn("bool openBar = (f.openT > 0 && iBarShift(_Symbol, tf, f.openT) == 0);",
                      self.run)

    def test_no_discretionary_exit_on_the_open_bar(self):
        self.assertIn("if(!openBar && ((f.dirn < 0 && c1 > f.death)", self.run)   # death
        # v5.27 added the winner's law in front of the structure door
        self.assertIn("if(!openBar && !protectedWin && (chOut || stOut))", self.run)

    def test_the_duration_law_carries_its_own_guard(self):
        # the Tick() heartbeat calls ExpireByDuration() every second without
        # ever computing openBar, so the guard must live inside the function -
        # otherwise a trade could still expire on the bar that filled it
        expire = method_body(DEC, "   bool ExpireByDuration()")
        self.assertIn("iBarShift(_Symbol, tf, f.openT) == 0", expire)
        tick = method_body(DEC, "   void Tick()")
        self.assertIn("ExpireByDuration();", tick)
        self.assertNotIn("openBar", tick)

    def test_the_broker_stops_are_never_blocked(self):
        # SL and TP are facts, not judgements: they must stay unguarded
        self.assertIn("eye.r[0].low <= f.sl", self.run)
        self.assertIn('Terminate("STOPPED -1R', self.run)
        self.assertIn("TP REACHED", self.run)
        for line in self.run.splitlines():
            if "f.sl)" in line or "f.tp))" in line:
                self.assertNotIn("openBar", line)

    def test_the_reversal_doors_obey_it_too(self):
        # v5.27 replaced the pattern doors with the structural ones; both still
        # honour the open-bar law, so the assertion follows the law, not the text
        update = method_body(DEC, "   void Update(CPerception &eye, CHunt &hunt, EClockState clk")
        self.assertIn("bool realReversal = (!f.recovered && !openBar && !protectedWin &&", update)
        self.assertIn("if(!f.recovered && !openBar && SidewaysReversal", update)

    def test_the_fill_time_comes_from_the_broker(self):
        self.assertIn("dec.f.openT = (datetime)PositionGetInteger(POSITION_TIME);", HANDS)
        self.assertEqual(
            HANDS.count("dec.f.openT = (datetime)PositionGetInteger(POSITION_TIME);"), 2)

    def test_a_ticket_that_is_not_ours_clears_it(self):
        self.assertIn("dec.f.openT = 0;", HANDS)

    def test_the_law_survives_a_restart(self):
        self.assertIn('State_PutI(s, p + ".open",', STATE)
        self.assertIn('State_I(keys, vals, p + ".open", 0)', STATE)

    def test_it_is_cleared_with_the_forecast(self):
        zero = method_body(DEC, "   void ZeroF()")
        self.assertIn("f.openT = 0;", zero)

    def test_a_stale_fill_time_can_never_leak_into_a_new_plan(self):
        # a retired plan and a fresh declaration must both carry no fill time,
        # otherwise the new trade inherits the old trade's open bar
        terminate = method_body(DEC, "   void Terminate(string ev)")
        self.assertIn("f.openT = 0;", terminate)
        declare = method_body(DEC, "   bool TryDeclare(CPerception &eye, CHunt &hunt)")
        self.assertIn("f.openT = 0;", declare)


if __name__ == "__main__":
    unittest.main()
