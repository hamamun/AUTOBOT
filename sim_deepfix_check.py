#!/usr/bin/env python3
"""Focused safety regression checks. Source structure + small models, not MT5."""
from pathlib import Path
import unittest

HANDS = Path('Modules/Hands.mqh').read_text()
DECISION = Path('Modules/Decision.mqh').read_text()
MAIN = Path('AUTOBOT.mq5').read_text()


def method(source, signature):
    start = source.index(signature)
    left = source.index('{', start)
    depth = 0
    for i in range(left, len(source)):
        if source[i] == '{':
            depth += 1
        elif source[i] == '}':
            depth -= 1
            if depth == 0:
                return source[left:i + 1]
    raise AssertionError('unterminated method: ' + signature)


def confirmed(sent, result, selected, values_match):
    return sent and result in ('done', 'no_changes') and selected and values_match


def swap_complete(connected, position_present, complete_history):
    return connected and not position_present and complete_history


def weaker_stop(buy, broker, desired):
    return broker > 0 and (desired <= 0 or
                           (buy and desired < broker - .005) or
                           (not buy and desired > broker + .005))


class DeepFixTests(unittest.TestCase):
    def test_readiness_guards_update_and_runlive(self):
        for name in ('void Update(CPerception &eye', 'void RunLive(CPerception &eye'):
            body = method(DECISION, name)
            self.assertIn('!eye.v.ready', body)
            self.assertIn('ArraySize(eye.r) < 20', body)
            self.assertIn('ArraySize(eye.atr) < 2', body)
        body = method(DECISION, 'void Update(CPerception &eye')
        self.assertLess(body.index('ArraySize(eye.atr) < 2) return;'), body.index('if(f.live) RunLive(eye)'))

    def test_confirmation_requires_result_and_readback(self):
        for name in ('void SyncStops(CDecision &dec)', 'void SyncPending(CDecision &dec)'):
            body = method(HANDS, name)
            self.assertIn('TRADE_RETCODE_DONE', body)
            self.assertIn('TRADE_RETCODE_NO_CHANGES', body)
            self.assertIn('if(confirmed)', body)
            self.assertIn('unconfirmed', body)
        for args in [(False, 'done', True, True), (True, 'rejected', True, True),
                     (True, 'done', False, True), (True, 'done', True, False)]:
            self.assertFalse(confirmed(*args))
        self.assertTrue(confirmed(True, 'done', True, True))
        self.assertTrue(confirmed(True, 'no_changes', True, True))

    def test_swap_guards(self):
        body = method(HANDS, 'void Update(CDecision &dec, EClockState clk)')
        self.assertIn('OnPositionGone(dec); // validates full entry/exit history', body)
        self.assertIn('if(ticket>0) swapped=false;', body)
        self.assertIn('TerminalInfoInteger(TERMINAL_CONNECTED)', body)
        self.assertIn('!PositionSelectByTicket(ticket)', body)
        guard = body.index('if(dec.f.live && bornAt != dec.f.born)')
        self.assertLess(guard, body.index('//--- THE COUPLING:'))
        self.assertIn('return;', body[guard:body.index('//--- THE COUPLING:', guard)])
        partial = body[body.index('if(!ReconcilePending(dec))'):guard]
        self.assertIn('bornAt == dec.f.born', partial)
        self.assertIn('ticket > 0 && PositionSelectByTicket(ticket)) SyncStops(dec)', partial)
        for args in [(False, False, True), (True, True, True), (True, False, False)]:
            self.assertFalse(swap_complete(*args))
        self.assertTrue(swap_complete(True, False, True))

    def test_tick_and_broker_modes_are_separate(self):
        body = method(DECISION, 'void RunLive(CPerception &eye)')
        self.assertNotIn('eye.r[0].high >= f.sl', body)
        self.assertNotIn('eye.r[0].low <= f.entry', body)
        tick = method(DECISION, 'void ObservePaperTick(')
        self.assertIn('tick.ask <= f.entry', tick)
        self.assertIn('tick.bid >= f.entry', tick)
        self.assertIn('f.dirn > 0 ? tick.bid : tick.ask', tick)
        self.assertIn('if(!InpAutoTrade)', MAIN)
        self.assertIn('if(g_hands[i].PaperReady()) g_dec[i].ObservePaperTick(tick);', MAIN)
        paper_guard = method(HANDS, 'bool PaperReady()')
        for part in ('!recoveryBlocked', 'ticket == 0', 'pendTicket == 0', 'TrackKey("open")', 'FilterKey("cancel")'):
            self.assertIn(part, paper_guard)
        self.assertLess(MAIN.index('ObservePaperTick(tick)'), MAIN.index('g_dec[i].Update(g_eye[i]'))

    def test_recovery_and_unknown_open_fail_closed(self):
        reconcile = method(HANDS, 'bool ReconcilePending(CDecision &dec)')
        self.assertIn('if(!HistoryOrderSelect(order)) return(false);', reconcile)
        self.assertIn('ORDER_STATE_PARTIAL', reconcile)
        self.assertIn('ORDER_VOLUME_INITIAL', reconcile)
        self.assertIn('ORDER_POSITION_ID', reconcile)
        open_body = method(HANDS, 'void OpenFor(CDecision &dec)')
        self.assertLess(open_body.index('GlobalVariableSet(TrackKey("open")'), open_body.index('trade.BuyLimit('))
        self.assertLess(open_body.index('SymbolInfoTick(_Symbol, quote)'), open_body.index('GlobalVariableSet(TrackKey("open")'))
        self.assertIn('quote.ask < quote.bid', open_body)
        self.assertIn('no automatic retry', open_body)
        restore = method(HANDS, 'bool RestoreTracked(CDecision &dec)')
        self.assertIn('recoveryBlocked = true', restore)
        self.assertIn('POSITION_IDENTIFIER', restore)
        self.assertIn('Decision_ServerHash()', HANDS)
        self.assertIn('recoveryBlocked = true', MAIN)

    def test_never_weaken_broker_stop(self):
        body = method(HANDS, 'void SyncStops(CDecision &dec)')
        self.assertLess(body.index('broker stop is stronger'), body.index('trade.PositionModify'))
        for buy, broker, desired, want in [(True, 10, 9, True), (False, 10, 11, True),
                                           (True, 10, 0, True), (False, 10, 0, True),
                                           (True, 10, 11, False), (False, 10, 9, False),
                                           (True, 0, 9, False)]:
            self.assertEqual(weaker_stop(buy, broker, desired), want)


if __name__ == '__main__':
    unittest.main(verbosity=2)
