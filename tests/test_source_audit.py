"""Prove sim_source_check.py has teeth before trusting it.

A checker that only greps can green-light a typo (abb.md Ch0 lesson - twice).
So this test does two things:

  1. THE REAL SOURCES ARE CLEAN. sim_source_check.py must report 0 problems on
     the repository as committed.

  2. THE CHECKER CATCHES DELIBERATE BREAKAGE. Each mutation below is a real
     MQL5 compile error (undefined member, wrong argument count, undeclared
     identifier, macro used before it exists, a lost brace, a non-ASCII byte,
     a duplicated function). Every one must be reported. If a mutation slips
     through, the checker is blind where it claims to see - that is a failure
     of THIS test, not of the sources.

The mutations run on a throwaway copy of the tree; the repository is never
modified.
"""
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
CHECKER = ROOT / 'sim_source_check.py'

# (name, file, exact text to replace, replacement) - each creates a compile error
MUTATIONS = [
    ("member: a struct field is renamed",
     'Modules/Decision.mqh',
     "bool     recovered;", "bool     recoveredFlag;"),
    ("member: a field access is misspelled",
     'Modules/Hands.mqh',
     "if(!PositionSelectByTicket(ticket)) return;\n      // 5.8: a RESTORED ticket",
     "if(!PositionSelectByTicket(ticket)) return;\n      double zz = dec.f.recoverd; // 5.8: a RESTORED ticket"),
    ("arity: State_Recover loses a parameter",
     'Modules/State.mqh',
     "CHands &h5, CHands &h15, CHands &h30)\n  {\n   if(!TerminalInfoInteger(TERMINAL_CONNECTED))",
     "CHands &h5, CHands &h15)\n  {\n   if(!TerminalInfoInteger(TERMINAL_CONNECTED))"),
    ("arity: CHunt::Update loses a parameter",
     'Modules/Hunt.mqh',
     "bool Update(CPerception &eye, CPerception &o1, CPerception &o2, CPerception &tide, EClockState clk)",
     "bool Update(CPerception &eye, CPerception &o1, CPerception &o2, EClockState clk)"),
    ("undeclared: an assignment is misspelled",
     'Modules/Hands.mqh',
     "slot = a_slot; tfName = a_name;", "slott = a_slot; tfName = a_name;"),
    ("undeclared: a local declaration disappears",
     'Modules/Decision.mqh',
     "double atr = (eye.atr[1] > 0 ? eye.atr[1] : _Point);\n      double c1 = eye.r[1].close;\n      bool bull",
     "double c1 = eye.r[1].close;\n      bool bull"),
    ("order: a macro is never defined",
     'Modules/State.mqh',
     "#define ST_MAXAGE (7*24*60*60)            // PC seconds: older than this = not resumed\n", ""),
    ("balance: a closing brace is lost",
     'Modules/Hands.mqh',
     '      else\n         line = "";                        // the blank stays, like forecast\n     }',
     '      else\n         line = "";                        // the blank stays, like forecast\n     '),
    ("ascii: a non-ASCII character sneaks in",
     'Modules/State.mqh',
     "//--- write the whole memory atomically", "//--- write the whole memory \u2014 atomically"),
    ("panel: the row array is shrunk below the worst case",
     'Modules/Panel.mqh', "#define P_MAXROWS 34", "#define P_MAXROWS 20"),
    ("panel: a composer loses its bounds guard",
     'AUTOBOT.mq5',
     "   // never write past the panel array - a full panel drops the rest, it\n   // never crashes the EA (5.8b: the row budget is a hard limit)\n   if(n + 7 > P_MAXROWS) return;\n",
     ""),
    ("dupe: a function is defined twice",
     'Modules/State.mqh',
     "void State_BuildHunt(string &s, string p, CHunt &t)", "void State_BuildDec(string &s, string p, CHunt &t)"),
]


class SourceAuditTest(unittest.TestCase):
    def test_1_the_real_sources_are_clean(self):
        r = subprocess.run([sys.executable, str(CHECKER), str(ROOT)],
                           capture_output=True, text=True)
        self.assertEqual(r.returncode, 0,
                         "sim_source_check.py found problems in the sources:\n" + r.stdout)

    def test_2_every_deliberate_break_is_caught(self):
        with tempfile.TemporaryDirectory() as tmp:
            copy = Path(tmp) / 'repo'
            shutil.copytree(ROOT, copy,
                            ignore=shutil.ignore_patterns('.git', '__pycache__', '*.pyc'))
            for name, rel, old, new in MUTATIONS:
                with self.subTest(mutation=name):
                    p = copy / rel
                    original = p.read_text()
                    self.assertIn(old, original,
                                  'the audit test is stale: %r is not in %s any more' % (old[:40], rel))
                    p.write_text(original.replace(old, new, 1))
                    try:
                        r = subprocess.run([sys.executable, str(CHECKER), str(copy)],
                                           capture_output=True, text=True)
                        self.assertNotEqual(r.returncode, 0,
                                            'the audit MISSED this break: ' + name)
                        self.assertIn('FAIL', r.stdout)
                    finally:
                        p.write_text(original)


if __name__ == '__main__':
    unittest.main()
