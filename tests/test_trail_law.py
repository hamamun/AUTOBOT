"""v5.25: the trail's safety rails, pinned in the source.

The simulation proves the arithmetic (S35); these tests prove the three things
that would make a trail dangerous if they ever drifted: the score is re-read
live, the stop can only move one way, and no step can violate the broker's
rules or the contract row.
"""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
DEC = (ROOT / "Modules/Decision.mqh").read_text()
HANDS = (ROOT / "Modules/Hands.mqh").read_text()
STATE = (ROOT / "Modules/State.mqh").read_text()
MAIN = (ROOT / "AUTOBOT.mq5").read_text()


def method_body(text, signature):
    start = text.index(signature)
    end = text.index("\n     }", start)
    return text[start:end]


class TheTrailLaw(unittest.TestCase):
    def setUp(self):
        self.trail = method_body(DEC, "   void Trail(CPerception &eye)")
        self.run = method_body(DEC, "   void RunLive(")

    def test_it_runs_on_the_live_path(self):
        self.assertEqual(self.run.count("Trail(eye);"), 1)

    def test_it_never_trails_a_storyless_trade(self):
        for guard in ("!trailOn", "f.recovered", "!f.trigged"):
            self.assertIn(guard, self.trail)

    def test_one_judgement_per_closed_bar(self):
        self.assertIn("iTime(_Symbol, tf, 1)", self.trail)
        self.assertIn("closedBar == f.trailBar", self.trail)
        self.assertIn("f.trailBar = closedBar", self.trail)

    def test_the_score_is_re_read_every_bar(self):
        self.assertIn("f.trailVotes = RescoreLive(eye);", self.trail)
        rescore = method_body(DEC, "   int RescoreLive(CPerception &eye)")
        for vote in ("vVol", "vADX", "vER", "vEMA", "vRSI"):
            self.assertIn(vote, rescore)

    def test_the_stop_only_ever_moves_forward(self):
        # exactly two writers: the arm (breakeven) and the step (+= one step)
        self.assertEqual(self.trail.count("f.trailSl = be;"), 1)
        self.assertEqual(self.trail.count("f.trailSl = next;"), 1)
        self.assertEqual(self.trail.count("f.trailSl ="), 2)

    def test_it_keeps_air_and_respects_the_broker(self):
        self.assertIn("SYMBOL_TRADE_STOPS_LEVEL", self.trail)
        self.assertIn("SYMBOL_SPREAD", self.trail)
        self.assertIn("if((c1 - next)*f.dirn < air) break;", self.trail)
        self.assertIn("if(f.dirn > 0 && next > f.tp - _Point) break;", self.trail)
        self.assertIn("if(f.dirn < 0 && next < f.tp + _Point) break;", self.trail)

    def test_a_weak_score_freezes_instead_of_loosening(self):
        self.assertIn("if(f.trailVotes < trailMinVotes) return;", self.trail)
        self.assertIn("if(!LinesIntact(eye)) return;", self.trail)


class TheCoupling(unittest.TestCase):
    def test_the_hands_send_the_trail_not_the_plan(self):
        sync = method_body(HANDS, "   void SyncStops(")
        self.assertIn("dec.SLForBroker()", sync)
        self.assertIn("SYMBOL_TRADE_STOPS_LEVEL", sync)   # never a passed stop

    def test_the_forecast_row_keeps_the_plan_sl(self):
        row = method_body(DEC, "   void ComposeLine()")
        self.assertIn("f.sl", row)

    def test_the_trail_survives_a_restart(self):
        for key in ('p + ".trail"', 'p + ".tvotes"', 'p + ".tgrade"', 'p + ".tbar"'):
            self.assertIn(key, STATE)


class TheSwitch(unittest.TestCase):
    def test_the_user_can_turn_it_off_and_set_the_step(self):
        self.assertIn("InpTrailStop", MAIN)
        self.assertIn("InpTrailStepATR", MAIN)
        self.assertIn("InpTrailMinVotes", MAIN)
        self.assertEqual(MAIN.count("InpTrailStop, InpTrailStepATR, InpTrailMinVotes"), 3)
        # the user's floor: two votes, the same as the declaration's own minimum
        self.assertIn("InpTrailMinVotes  = 2;", MAIN)
        self.assertIn("InpTrailStepATR = 0.35;", MAIN)


if __name__ == "__main__":
    unittest.main()
