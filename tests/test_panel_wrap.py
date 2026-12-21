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
        text_at = body.index('Panel_PutRun(pfx')
        self.assertLess(wrap_at, text_at, 'the row must be split BEFORE its runs are drawn')
        self.assertIn('run, cur);', body, 'a label carries one run at a time, never the raw row')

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

    # ---------------------------------------------------------------- v5.20
    def _ok(self, cond, why):
        self.assertTrue(cond, why)

    def test_the_palette_is_the_picture_the_user_gave(self):
        # sampled from image-3.png: bg (0,43,54), text (131,148,150)
        for name, rgb in [('CLR_BG', '0,43,54'), ('CLR_TEXT', '131,148,150'),
                          ('CLR_UP', '72,187,133'), ('CLR_DN', '231,111,92'),
                          ('CLR_HEAD', '224,168,82'), ('CLR_TITLE', '224,168,82'),
                          ('CLR_ATT', '224,168,82')]:
            m = re.search(r'#define\s+' + name + r"\s+C'([^']*)'", self.panel.replace(' ', ''))
            if m is None:
                m = re.search(r'#define\s+' + name + r"\s+C'([^']*)'", self.panel)
            self.assertIsNotNone(m, name + ' must be defined as C(r,g,b)')
            self.assertEqual(m.group(1), rgb, name + ' is the sampled colour')

    def test_every_plain_colour_is_the_same_grey(self):
        # no second grey crept in: neutral/dim/info are the text colour
        for name in ('CLR_NEUT', 'CLR_DIM', 'CLR_INFO'):
            self._ok(re.search(r'#define\s+' + name + r'\s+CLR_TEXT', self.panel) is not None,
                     name + ' must be CLR_TEXT (one grey, all text)')

    def test_the_group_headers_keep_their_colour_and_their_words(self):
        app = read('AUTOBOT.mq5')
        for word in ('T R E N D', 'F O R E C A S T', 'A U T O T R A D I N G'):
            self._ok('"' + word + '"' in app, 'the header text is not to be touched: ' + word)

    def test_the_markers_are_invisible_to_the_wrap_and_to_every_store(self):
        self._ok(re.search(r'bool\s+Panel_IsMk\(', self.panel) is not None,
                 'Panel_IsMk must exist')
        for ch, fn in (('1', 'Panel_MkUp'), ('2', 'Panel_MkDn'), ('3', 'Panel_MkEnd')):
            m = re.search(fn + r'\(\)\s*\{\s*return\(CharToString\((?:\(uchar\))?' + ch + r'\)\);', self.panel)
            self._ok(m is not None,
                     fn + ' must be CharToString(' + ch + '), a non-printing character')
        self._ok('if(!Panel_IsMk(c)) out += CharToString((uchar)c);' in self.panel,
                 'Panel_Clean keeps every character that is not a marker')
        self._ok('while(j < StringLen(s) && Panel_IsMk(StringGetCharacter(s, j))) j++;' in self.panel,
                 'a "|" may follow a marker and still count as a pipe')
        self._ok('Panel_Clean(d.f.line)' in read('Modules/State.mqh'),
                 'the memory file must never hold a marker')
        self._ok('Panel_Clean(f.line)' in read('Modules/Decision.mqh'),
                 'the journal must never hold a marker')
        self._ok('if(openMk != 0) chunk += Panel_MkEnd();' in self.panel,
                 'a colour that spans a break is closed, never leaked')

    def test_the_pipe_rule_comes_first(self):
        fn = self.panel[self.panel.index('int Panel_CutAt('):]
        fn = fn[:fn.index('//--- does the row start')]
        self._ok("StringGetCharacter(s, j) == '|'" in fn, 'the pipe must be found')
        self._ok(fn.index('lastPipe') < fn.index('return(lastSpace)'),
                 'a "|" field wins over a plain space')
        self._ok('if(cut <= 0) cut = Panel_RawAtVis(body, room);' in self.panel,
                 'one unbreakable token is cut, never dropped')

    def test_a_colour_run_is_one_label_and_stale_runs_are_cleared(self):
        self._ok('"S" + IntegerToString(seg)' in self.panel,
                 'every run but the first gets its own label')
        self._ok('g_segs[wid][i] = seg;' in self.panel, 'the run count is remembered')
        self._ok('for(int j=seg; j<g_segs[wid][i]; j++)' in self.panel,
                 'a run that disappears is deleted')

    def test_the_two_contract_rows_keep_the_users_field_order(self):
        # FORECAST:     grade | Buy/sell [Open/Limit] | E | L | SL | TP | Profit: $x | ~nBar
        # AUTOTRADING:  grade | Buy/sell [Open/Limit] | E | L | SL | TP | P/L | ~n/nBar | Ask/Bid
        for rel, last in (('Modules/Decision.mqh', '" | Profit: "'),
                          ('Modules/Hands.mqh', '" | P/L: "')):
            src = read(rel)
            keys = ['] | E: ', '" | L: "', '" | SL: "', '" | TP: "', last]
            idx = [src.index(k) for k in keys]
            self.assertEqual(idx, sorted(idx),
                             rel + ': E, L, SL, TP, then the money - the order the user fixed')
            self._ok('(buy ? Panel_MkUp() + "Buy" + Panel_MkEnd()' in src, rel + ': "Buy" is green')
            self._ok(': Panel_MkDn() + "Sell" + Panel_MkEnd())' in src, rel + ': "Sell" is red')

        dec = read('Modules/Decision.mqh')
        hands = read('Modules/Hands.mqh')
        # v5.23: the FORECAST never shows a floating number any more
        self._ok('iClose(_Symbol, tf, 1)' not in dec,
                 'the forecast row no longer reads the market at all')
        self._ok('" | Profit: " + Panel_MkUp() + "$" + DoubleToString(prof, 2)' in dec,
                 'the forecast carries the TP money, always green, never signed')
        self._ok('MathAbs(f.tp - f.entry) / f.riskDist * f.oneRmoney' in dec,
                 'the money is a distance to the TP - it cannot be negative')
        # the trade row keeps the live P/L, and follows its own sign
        self._ok('(pf >= 0 ? Panel_MkUp() : Panel_MkDn())' in hands,
                 'the trade P/L keeps green/red by its sign')
        self._ok('" [Open] | E: "' in hands and '" [Limit] | E: "' in hands,
                 'the trade row says which kind it is')
        self._ok('" | P/L: +$0.00"' in hands, 'a resting order earns nothing yet')

    def test_the_live_quote_lost_its_words(self):
        # v5.23 (the user): "Ask: 80.259" - the words " real time" are gone
        hands = read('Modules/Hands.mqh')
        self._ok('real time' not in hands, 'the row must not say " real time" any more')
        self.assertEqual(hands.count('(buy ? "Ask: " : "Bid: ")'), 2,
                         'a buy reads the Ask, a sell the Bid - price only')

    def test_a_trade_with_no_plan_invents_no_duration(self):
        hands = read('Modules/Hands.mqh')
        self._ok('if(dec.f.durBars > 0)' in hands,
                 'a planned duration is counted against its own plan')
        self._ok('else if(done > 0)' in hands,
                 'a recovered trade may say how long it has been open')
        self.assertEqual(hands.count('(dur == "" ? "" : " | " + dur)'), 2,
                         'and says nothing at all when there is nothing true to say')

    def test_nothing_invents_a_recovered_marking_on_the_row(self):
        for rel in ('Modules/Decision.mqh', 'Modules/Hands.mqh'):
            self._ok('(recovered)' not in read(rel),
                     rel + ': the grade slot says R - no suffix is bolted on')

    def test_the_palette_is_applied_every_frame_not_only_at_creation(self):
        # v5.21: a leftover object keeps ITS colour - the colour must be set
        # on every draw, never only inside the "does it exist?" branch
        for obj, colour in (('bg', 'CLR_BG'), ('tb', 'CLR_BAR'), ('dv', 'CLR_EDGE')):
            self._ok(('ObjectSetInteger(0, ' + obj + ', OBJPROP_BGCOLOR, ' + colour + ');')
                     in self.panel,
                     obj + ' must be given ' + colour + ' on every draw')
        self._ok('if(ObjectFind(0, bg) < 0) ObjectCreate(0, bg, OBJ_RECTANGLE_LABEL, 0, 0, 0);'
                 in self.panel,
                 'the background is created once and coloured every time')

    def test_a_fresh_attach_wipes_the_old_face(self):
        app = read('AUTOBOT.mq5')
        init = app[app.index('int OnInit()'):app.index('void OnDeinit')]
        self._ok('Panel_Wipe();' in init,
                 'an older build\'s objects must be removed when the EA is attached')

    def test_the_panel_is_one_platform_line_wide(self):
        # v5.22 (the user's rule): 63 characters is all MT5 will ever show,
        # so the box is 63 characters wide - never "as wide as the chart".
        m = re.search(r'#define\s+P_PANELCH\s+(\d+)', self.panel)
        self.assertIsNotNone(m, 'P_PANELCH is the panel width in characters')
        self.assertEqual(int(m.group(1)), 63, 'the platform keeps 63 characters')
        self._ok('int w = P_PANELCH * g_charw + 22;' in self.panel,
                 'the width comes from the 63-character trough')
        self._ok('maxLen * g_charw' not in self.panel,
                 'never "as wide as the longest row" - that law made the box huge')

    def test_a_lying_measurement_is_refused(self):
        # MT5 measured 27 px per character on the user's screen while the
        # labels drew at 9 - the box came out three times too wide.
        self._ok('if(cw >= P_MINCHW && cw <= P_MAXCHW)' in self.panel,
                 'only a believable 10 pt advance may be believed')
        self._ok('g_advW  = (int)pw;' in self.panel,
                 'and the segment advance follows the same decision')

    def test_the_font_is_measured_before_it_is_drawn(self):
        measure = self.panel[self.panel.index('void Panel_MeasureChar('):]
        measure = measure[:measure.index('\n  }')]
        self._ok('TextSetFont("Consolas", P_FONT*10, 0)' in measure,
                 'the width must be measured in the font that will be drawn')
        self._ok('int cw = (int)((pw + 19) / 20);' in measure,
                 'round up: a column is never narrower than the glyph')

if __name__ == '__main__':
    unittest.main()
