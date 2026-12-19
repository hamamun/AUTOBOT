"""Guard the v5.18 FIRE LAW in the real sources (the user's rule).

The 20-bar zone cooldown (`HN_COOL`) is gone: a forecast is declared, it is
retired by the bot's own rules, and the NEXT candle may declare a fresh one.

Why a source test on top of sim_hunt_check.py: the sim proves the LAW, but it
cannot see the .mqh. While writing v5.18 the real file briefly used
`iBarShift(fireT) == 0` to mean "still on the fire bar" - which is never true
(a closed bar is shift 1), so the hunt would have fired on every tick of the
bar while the sim stayed green. This test closes that blind spot.
"""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]


def read(rel):
    return (ROOT / rel).read_text()


class FireLaw(unittest.TestCase):
    def test_no_cooldown_survives_in_the_hunt(self):
        src = read('Modules/Hunt.mqh')
        self.assertNotIn('HN_COOL', src, 'the rejected 20-bar cooldown is back')
        # words that can only describe the old timer, wherever they appear
        for phrase in ('stays silent for', 'bars left', 'cooling'):
            self.assertNotIn(phrase, src.casefold(), 'the cooldown law is back: %r' % phrase)

    def test_only_the_fire_bar_is_suppressed(self):
        src = read('Modules/Hunt.mqh')
        # the fire bar is identified by BAR TIME, not by a bar shift
        self.assertIn('sameBar = (hasFire && fireT == eye.r[1].time)', src)
        self.assertNotIn('iBarShift', src,
                         'iBarShift(fireT) is 1 for the last closed bar - it can never mean "still firing"')
        # and the suppression must be the ONLY thing between two fires
        self.assertIn('if(!sameBar)', src)
        self.assertIn('fireNow = true; fireTrig = trig; fireBull = bullSide;', src)

    def test_journal_key_has_no_bar_time(self):
        src = read('Modules/Hunt.mqh')
        self.assertIn('string key = tfName + "|" + trig + "|" + DoubleToString(lvl, _Digits);', src,
                      'the episode key must not carry the bar time (that was journal spam per bar)')
        self.assertIn('lastKey = "";', src, 'leaving the zone must end the fire episode')

    def test_the_forecast_is_the_brake_not_a_timer(self):
        dec = read('Modules/Decision.mqh')
        # a new declaration needs: no live forecast, hands free, not the death bar
        self.assertIn('if(!f.live && canDeclare && currentBar != 0 && currentBar != reversalBar &&', dec)
        self.assertIn('lastFireUsed != fireBar', dec)
        # retirement stamps the bar it died on -> the next candle is free
        self.assertIn('void Terminate(string ev)', dec)
        tail = dec[dec.index('void Terminate(string ev)'):]
        tail = tail[:tail.index('void ComposeLine')]
        self.assertIn('reversalBar = iTime(_Symbol, tf, 0);', tail)
        self.assertIn('f.live = false;', tail)
        # advisor mode hands everything to the forecast itself
        self.assertIn('if(!enabled) return(true);', read('Modules/Hands.mqh'))

    def test_identical_refusals_do_not_spam_without_the_cooldown(self):
        dec = read('Modules/Decision.mqh')
        self.assertIn('string lastRefusal;', dec)
        self.assertIn('string sig = hunt.lastKey + "|" + f.lastEvent;', dec)
        self.assertIn('if(sig != lastRefusal)', dec)
        self.assertIn('lastRefusal = "";', dec, 'a real declaration must re-arm the refusal log')


if __name__ == '__main__':
    unittest.main()
