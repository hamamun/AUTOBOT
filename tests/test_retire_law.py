"""v5.24: the retirement wiring - one law, two clocks, every timeframe.

The simulations prove the arithmetic and the hands; only the source can prove
the WIRING that made the law invisible live: a plan aged on the tick path but
never on the heartbeat, and a close hidden behind four silent guards.
"""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
DEC = (ROOT / "Modules/Decision.mqh").read_text()
HANDS = (ROOT / "Modules/Hands.mqh").read_text()
MAIN = (ROOT / "AUTOBOT.mq5").read_text()


def method_body(text, signature):
    start = text.index(signature)
    end = text.index("\n     }", start)
    return text[start:end]


class OneLawTwoClocks(unittest.TestCase):
    def test_the_law_has_exactly_one_home(self):
        self.assertEqual(DEC.count("bool ExpireByDuration()"), 1)

    def test_the_tick_path_obeys_it(self):
        run = method_body(DEC, "   void RunLive(")
        self.assertIn("ExpireByDuration()", run)

    def test_the_heartbeat_obeys_it(self):
        tick = method_body(DEC, "   void Tick()")
        self.assertIn("ExpireByDuration()", tick)
        # the heartbeat ages the plan and nothing else: no trade calls there
        for forbidden in ("OpenFor", "PositionClose", "OrderDelete"):
            self.assertNotIn(forbidden, tick)

    def test_the_heartbeat_runs_before_the_hands_on_all_three(self):
        start = MAIN.index("void OnTimer()")
        timer = MAIN[start:MAIN.index("void OnTick()")]   # the whole heartbeat
        self.assertEqual(timer.count(".Tick()"), 3)
        for i in range(3):
            self.assertLess(timer.index("g_dec[%d].Tick()" % i),
                            timer.index("g_hands[%d].Update(" % i))

    def test_the_retired_plan_takes_its_order_with_it(self):
        update = method_body(HANDS, "   void Update(")
        sweep = update.index("if(!dec.f.live) SweepRetired(dec);")
        for guard in ("if(!enabled)", "if(!hedgeOK)", "if(!TerminalInfoInteger(TERMINAL_CONNECTED))"):
            self.assertIn(guard, update)
            self.assertLess(sweep, update.index(guard),
                            "%s must never outrank the closing of a retired trade" % guard)
        self.assertLess(sweep, update.index("clk != CS_CLOSED"))


class OneSweepThreeTimeframes(unittest.TestCase):
    def test_the_sweep_has_no_timeframe_of_its_own(self):
        body = method_body(HANDS, "   void SweepRetired(")
        for forbidden in ("PERIOD_", "tfName ==", "tf =="):
            self.assertNotIn(forbidden, body)
        # it reads the broker by this instance's magic only - so the same code
        # serves M5, M15 and M30 without a special case
        self.assertIn("ORDER_MAGIC) != magic", body)
        self.assertIn("POSITION_MAGIC) != magic", body)

    def test_the_sweep_waits_for_no_permission(self):
        body = method_body(HANDS, "   void SweepRetired(")
        for forbidden in ("enabled", "hedgeOK", "TERMINAL_CONNECTED", "CS_CLOSED"):
            self.assertNotIn(forbidden, body)

    def test_a_retry_does_not_write_a_line_every_second(self):
        # the sweep may retry every heartbeat; the journal is throttled in BOTH
        # paths (cancel + close): first attempt, then once a minute
        body = method_body(HANDS, "   void SweepRetired(")
        self.assertEqual(body.count("% 60 == 0"), 2)

    def test_an_unconfirmed_close_stays_on_the_row(self):
        body = method_body(HANDS, "   void SweepRetired(")
        self.assertIn("closeTries", body)
        self.assertIn("forecast retired", body)


if __name__ == "__main__":
    unittest.main()
