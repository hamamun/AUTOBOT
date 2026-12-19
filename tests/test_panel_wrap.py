"""Guard the v5.19 WRAP LAW in Modules/Panel.mqh (the user's rule).

MetaTrader keeps only the first 63 characters of a chart object's text and
cuts the rest silently. A panel can therefore never be "wide enough" for a
long row - it must be wrapped. This test guards the source itself, because
the simulation (sim_panel_check.py) proves the arithmetic of the port but
cannot see the .mqh.

The user's contract:
  - a row longer than 60 characters gets a second label under it;
  - M5 / M15 / M30 / TIDE / FLOW are row HEADS, the body is left aligned
    at one column, and a wrapped line starts under the BODY column;
  - group headers (T R E N D, O P P O R T U N I T Y, ...) are not touched.
"""
from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[1]


def read(rel):
    return (ROOT / rel).read_text()


class WrapLaw(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.panel = read('Modules/Panel.mqh')

    def test_wrap_width_is_under_the_platform_cap(self):
        m = re.search(r'#define\s+P_WRAP\s+(\d+)', self.panel)
        self.assertIsNotNone(m, 'P_WRAP is the wrap width - it must be defined')
        wrap = int(m.group(1))
        self.assertEqual(wrap, 60, 'the user asked for 60')
        self.assertLess(wrap, 63, 'the platform cuts anything past 63 - 60 is the margin')

    def test_the_body_column_is_six(self):
        m = re.search(r'#define\s+P_HEADW\s+(\d+)', self.panel)
        self.assertIsNotNone(m, 'P_HEADW is the body column')
        self.assertEqual(int(m.group(1)), 6, '"M5    " / "TIDE: " -> body at column 6')

    def test_the_five_heads_are_the_users_heads(self):
        m = re.search(r'string hd\[\d+\] = \{([^}]*)\}', self.panel)
        self.assertIsNotNone(m, 'Panel_HeadOf must carry the head list')
        heads = [h.strip().strip('"') for h in m.group(1).split(',')]
        self.assertEqual(heads, ['M5', 'M15', 'M30', 'TIDE', 'FLOW'],
                         'exactly the five heads the user named')

    def test_a_head_must_end_at_a_word_boundary(self):
        # without this, "M50" would be read as the M5 head and lose a space
        self.assertIn("StringGetCharacter(s, k) != ' '", self.panel)

    def test_rows_are_wrapped_before_they_are_drawn(self):
        body = self.panel[self.panel.index('int Panel_Draw('):]
        wrap_at = body.index('Panel_WrapRow(')
        text_at = body.index('OBJPROP_TEXT')
        self.assertLess(wrap_at, text_at, 'the row must be split BEFORE the label is set')

    def test_a_wrapped_line_starts_under_the_body(self):
        fn = self.panel[self.panel.index('void Panel_WrapRow('):]
        fn = fn[:fn.index('//----------------------------------------------------------------')]
        self.assertIn('Panel_Pad(hw)', fn,
                      'the continuation lead is the body indent, never the head')
        self.assertIn('if(room < 10) room = 10;', fn, 'never a zero-width line')

    def test_a_short_headless_row_is_painted_verbatim(self):
        # group headers must survive untouched: no re-indent, no re-spacing
        self.assertIn('(nc == 0 && head == "" ? row : lead + body)', self.panel,
                      'a row with no head and no wrap must be drawn exactly as written')

    def test_the_line_budget_can_hold_the_row_budget(self):
        rows = int(re.search(r'#define\s+P_MAXROWS\s+(\d+)', self.panel).group(1))
        lines = int(re.search(r'#define\s+P_MAXLINES\s+(\d+)', self.panel).group(1))
        self.assertGreaterEqual(lines, 2 * rows,
                                'every logical row may need a second line')

    def test_the_panel_height_follows_the_wrapped_lines(self):
        self.assertIn('int h = nl * P_ROWH + 14;', self.panel,
                      'the background must grow with the physical lines')

    def test_the_body_indents_are_wired(self):
        self.assertIn('Panel_Pad(P_HEADW) + h.sNeed', read('Modules/Hunt.mqh'),
                      'the hunt need-row sits under the body column')
        app = read('AUTOBOT.mq5')
        self.assertIn('Panel_Pad(P_HEADW) + "votes: "', app)
        self.assertIn('Panel_Pad(P_HEADW) + "gates: "', app)


if __name__ == '__main__':
    unittest.main()
