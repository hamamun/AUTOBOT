"""v5.27: the four laws that stop the wound happening (not the bandages).

Measured cause, 48 hours of v5.26 on a live demo:
  * the plan's target was 3.12R median and the bot's own exit took +0.09R
    median - 2 targets in 167 declarations, 4 expiries in 167;
  * 32 of 52 reversal cuts closed a trade whose own H4 tide was still with it;
  * 26 of 59 stop-outs were taken against an already-opposite, intact tide -
    every one of them lost ($106 of planned risk).

So: a pattern may no longer end a trade (L2), the tide vetoes every fire (L1),
a protected winner is not cut at +0.1R (L3), and the clock may not retire a
trade that is working (L4).
"""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
DEC = (ROOT / "Modules/Decision.mqh").read_text()
HUNT = (ROOT / "Modules/Hunt.mqh").read_text()
MAIN = (ROOT / "AUTOBOT.mq5").read_text()
VER = (ROOT / "Modules/AutoVer.mqh").read_text()


def method_body(text, signature):
    start = text.index(signature)
    end = text.index("\n     }", start)
    return text[start:end]


class TheTideVeto(unittest.TestCase):
    """L1: the counter-tide exception was the single biggest source of
    guaranteed losers - it is gone, for every trigger."""

    def test_every_trigger_is_vetoed_not_just_momentum(self):
        self.assertNotIn("momentumTrig", HUNT)
        self.assertIn("tide.v.intact", HUNT)
        self.assertIn("skip: against an intact H4 tide", HUNT)

    def test_a_broken_tide_is_workable(self):
        # the veto needs the staircase to be INTACT - a broken tide is the
        # turn the bot is supposed to hunt
        gate = HUNT[HUNT.index("THE FLOW GATE"):HUNT.index("THE FLOW GATE") + 1200]
        self.assertIn("tide.v.intact", gate)
        self.assertIn("&& tide.v.intact", gate)

    def test_the_decision_receives_one_tide_from_the_orchestrator(self):
        self.assertIn("void SetTide(int dir, bool intact)", DEC)
        self.assertIn("g_dec[i].SetTide(g_eye[3].v.dir, g_eye[3].v.intact)", MAIN)
        # one fact, one owner: the tide is read once and given to all three
        self.assertIn("for(int i=0; i<3; i++) g_dec[i].SetTide(", MAIN)


class TheReversalLaw(unittest.TestCase):
    """L2: the two halves of the user's sentence - real reversals were missed
    and fake ones were obeyed. Both doors are now structural."""

    def setUp(self):
        self.update = method_body(DEC, "   void Update(CPerception &eye, CHunt &hunt, EClockState clk")

    def test_a_pattern_alone_can_never_close_a_trade(self):
        self.assertIn("if(oppositeFire) lastFireUsed = fireBar;", self.update)
        for bad in ('Terminate(oppositeFire ? "REVERSED: opposite opportunity"',
                    'Terminate("REVERSED: opposite trend")'):
            self.assertNotIn(bad, self.update)
        # the sideways score's Terminate exists, but only inside the
        # structure-break branch - never on the score alone
        sideways = self.update.index('Terminate("REVERSED: sideways score "')
        guard = self.update.rindex("if(structBroke)", 0, sideways)
        self.assertLess(guard, sideways)
        self.assertIn("(not a closer on its own)", self.update)

    def test_a_reversal_needs_a_broken_structure_and_a_turn_against(self):
        self.assertIn("bool structBroke = ((f.dirn > 0 && eye.nLo >= 1 && c1 < eye.swLoP[0])", self.update)
        self.assertIn("bool tideAgainst = (tideDir != 0 && tideDir == -f.dirn);", self.update)
        self.assertIn("bool realReversal = (!f.recovered && !openBar && !protectedWin &&", self.update)
        self.assertIn("(tideAgainst || trendFlip));", self.update)

    def test_the_sideways_score_is_a_witness_not_a_judge(self):
        self.assertIn("(not a closer on its own)", self.update)
        self.assertIn("if(structBroke)", self.update)

    def test_a_recovered_trade_keeps_every_door_shut(self):
        self.assertIn("!f.recovered && !openBar && !protectedWin", self.update)


class TheWinnersLaw(unittest.TestCase):
    """L3: +0.09R is not a result. Once the stop is at breakeven + spread the
    structure may not cut the trade - the trail owns the exit and the target
    gets its chance."""

    def setUp(self):
        self.run = method_body(DEC, "   void RunLive(")
        self.declare = method_body(DEC, "   bool TryDeclare(CPerception &eye, CHunt &hunt)")
        self.update = method_body(DEC, "   void Update(CPerception &eye, CHunt &hunt, EClockState clk")

    def test_a_protected_winner_is_not_cut_by_structure(self):
        self.assertIn("bool protectedWin = WinnerProtected(c1);", self.run)
        self.assertIn("if(!openBar && !protectedWin && (chOut || stOut))", self.run)

    def test_the_same_law_covers_the_reversal_door(self):
        # the audit found the first version of L3 guarded the structure door
        # only - the reversal door used nearly the same test and stayed open
        self.assertIn("bool realReversal = (!f.recovered && !openBar && !protectedWin &&", self.update)
        self.assertEqual(DEC.count("WinnerProtected(c1)"), 2)   # RunLive + Update

    def test_one_definition_and_it_can_lapse(self):
        body = method_body(DEC, "   bool WinnerProtected(double c1)")
        self.assertIn("TrailArmed()", body)
        # protection needs the trade to be STILL winning - a winner that has
        # fallen back through the entry is judged normally again
        self.assertIn("(c1 - f.entry)*f.dirn > 0", body)

    def test_the_guard_is_the_armed_trail_not_a_new_flag(self):
        self.assertIn("bool TrailArmed()", DEC)
        # the same fact that puts the stop at breakeven is the one that lifts
        # the judgement doors - no second opinion, no new input
        self.assertIn("SLForBroker()", DEC)

    def test_the_falsifier_must_not_sit_inside_the_noise(self):
        self.assertIn("#define DC_MINDEATH 0.5", DEC)
        self.assertIn("double deathRoom = MathAbs(entry - death);", self.declare)
        self.assertIn("if(deathRoom < DC_MINDEATH*atr)", self.declare)
        self.assertIn("refused: the falsifier sits inside the noise", self.declare)


class TheReachableTarget(unittest.TestCase):
    """L5: the target must be the NEAREST swing beyond the entry. The arrays
    are newest-first, so "the first one past the entry" could be a distant
    older line with a nearer obstacle in front of it."""

    def setUp(self):
        self.declare = method_body(DEC, "   bool TryDeclare(CPerception &eye, CHunt &hunt)")

    def test_the_nearest_swing_is_the_target(self):
        self.assertIn("double TargetSwing(CPerception &eye, int dirn, double entry)", DEC)
        self.assertIn("double tp = TargetSwing(eye, dirn, entry);", self.declare)
        # the old first-hit scan is gone
        self.assertNotIn("if(eye.swLoP[i] < entry) { tp = eye.swLoP[i]; break; }", DEC)
        self.assertNotIn("if(eye.swHiP[i] > entry) { tp = eye.swHiP[i]; break; }", DEC)

    def test_the_reach_fallback_and_the_room_gate_survive(self):
        self.assertIn("tp = entry + dirn*DC_REACH*atr;", self.declare)
        self.assertIn("if(MathAbs(entry - tp) < DC_MINROOM*risk)", self.declare)


class TheHonestJournal(unittest.TestCase):
    def test_no_double_sign_on_a_rounded_R(self):
        self.assertIn("if(MathAbs(curR) < 0.005) curR = 0;", DEC)


class TheHonestClock(unittest.TestCase):
    """L4: the duration was counted from a target that never happens, and it
    retired 4 trades in 167. A working trade now keeps its clock."""

    def setUp(self):
        self.expire = method_body(DEC, "   bool ExpireByDuration()")

    def test_a_working_trade_gets_its_extension(self):
        self.assertIn("int budget = (TrailArmed() ? f.durBars*2 : f.durBars);", self.expire)
        self.assertIn("if(age <= 0 || completed < budget) return(false);", self.expire)

    def test_the_event_prints_the_budget_it_used(self):
        # a doubled clock must never read "30/15"
        self.assertIn('IntegerToString(budget) + " completed bars)"', self.expire)
        self.assertNotIn('IntegerToString(f.durBars) + " completed bars)"', self.expire)

    def test_it_still_reads_no_market_data_of_its_own(self):
        # the row-composition law: stored facts only, never a live read
        self.assertNotIn("iClose", DEC)

    def test_the_heartbeat_and_the_close_share_it(self):
        # one definition + two callers: the Tick() heartbeat and RunLive()
        self.assertEqual(DEC.count("ExpireByDuration()"), 3)


class TheWiring(unittest.TestCase):
    def test_the_version_is_5_27(self):
        self.assertIn('#define AB_VER  "5.27"', VER)
        self.assertIn('#property version     "5.27"', MAIN)


if __name__ == "__main__":
    unittest.main()
