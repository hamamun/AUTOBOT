"""Scenario model of the requested reversal and broker cleanup policy.

This is not an MT5 execution test; the MQL implementation must also be
compiled and tested against MT5's Strategy Tester and a demo broker.
"""
import unittest
from dataclasses import dataclass

@dataclass
class State:
    direction: int = 1
    last_trend: int = 1
    live: bool = True
    reversal_bar: int = 0
    position: bool = True
    pending: bool = False
    uncertain: bool = False

    def detect(self, bar, trend, opposite_fire=False):
        if not self.live:
            return
        flip = trend != 0 and trend == -self.direction and trend != self.last_trend
        self.last_trend = trend
        if opposite_fire or flip:
            self.live = False
            self.reversal_bar = bar

    def can_declare(self, bar, connected=True):
        return (not self.live and connected and not self.uncertain and
                not self.position and not self.pending and bar != self.reversal_bar)

    def sweep(self, cancel_ok=True, close_ok=True, fill_on_cancel=False):
        if self.pending and cancel_ok:
            self.pending = False
            if fill_on_cancel:
                self.position = True
        if self.position and close_ok:
            self.position = False

class ReversalScenarios(unittest.TestCase):
    def test_opposite_opportunity_and_qualified_opportunity(self):
        for qualified in (False, True):
            with self.subTest(qualified=qualified):
                s = State()
                # A qualified opportunity is also an opposite opportunity.
                s.detect(10, 1, opposite_fire=True)
                self.assertFalse(s.live)
                s.sweep()
                self.assertFalse(s.can_declare(10))
                self.assertTrue(s.can_declare(11))

    def test_trend_change_range_is_not_opposite(self):
        s = State()
        s.detect(10, 0)
        self.assertTrue(s.live)
        s.detect(11, -1)
        self.assertFalse(s.live)

    def test_closing_retry_and_timeframe_isolation(self):
        a, b = State(), State()
        a.detect(10, -1)
        a.sweep(close_ok=False)
        self.assertFalse(a.can_declare(11))
        self.assertTrue(b.live)
        a.sweep()
        self.assertTrue(a.can_declare(11))

    def test_fill_during_cancel_and_failed_close(self):
        s = State(position=False, pending=True)
        s.detect(10, 1, True)
        s.sweep(fill_on_cancel=True, close_ok=False)
        self.assertFalse(s.can_declare(11))
        s.sweep()
        self.assertTrue(s.can_declare(11))

    def test_uncertain_and_disconnected_block(self):
        s = State(live=False, position=False, uncertain=True)
        self.assertFalse(s.can_declare(11))
        s.uncertain = False
        self.assertFalse(s.can_declare(11, connected=False))

if __name__ == '__main__':
    unittest.main()
