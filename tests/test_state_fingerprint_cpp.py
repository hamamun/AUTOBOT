"""Compile the real State_Fingerprint() text from AUTOBOT.mq5 with C++ stubs.

Not an MT5 compilation test: it proves the memory fingerprint (abb.md 5.8)
is built from exactly the four rules that give a forecast its meaning, and
that the two inputs which must NEVER erase memory (the entry-exclusion TF and
the secondary panel) are not part of it.
"""
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]

class StateFingerprintTest(unittest.TestCase):
    @unittest.skipUnless(shutil.which('g++'), 'requires g++')
    def test_fingerprint(self):
        source = (ROOT / 'AUTOBOT.mq5').read_text()
        start = source.index('string State_Fingerprint()')
        end = source.index('bool State_SaveAll(bool force)', start)
        fn = source[start:end]
        program = r'''
#include <string>
#include <cassert>
using std::string;
// the four rules (part of the fingerprint)
bool InpAutoTrade     = false;
int  InpVotesRequired = 2;
bool InpBypassRisk    = false;
long InpMagicBase     = 865001;
// the two non-rules (must never change the fingerprint)
enum EBlockedTradeTF { BLOCK_TF_NONE=0, BLOCK_TF_M5=1, BLOCK_TF_M15=2, BLOCK_TF_M30=3 };
EBlockedTradeTF InpAutoTradingNotAllowedTF = BLOCK_TF_NONE;
bool InpSecondaryPanel = false;
// shims (MQL5 StringFormat mirrors C printf for these four specifiers)
#include <cstdio>
#include <cstdarg>
string StringFormat(const char *fmt, ...)
{
   char buf[256];
   va_list ap; va_start(ap, fmt);
   std::vsnprintf(buf, sizeof(buf), fmt, ap);
   va_end(ap);
   return string(buf);
}
''' + fn + r'''
int main()
{
   const string base = State_Fingerprint();
   assert(base == "auto 0|votes 2|bypass 0|magic 865001");

   // every rule that shapes a contract changes the fingerprint
   InpAutoTrade = true;     assert(State_Fingerprint() != base); InpAutoTrade = false;
   InpVotesRequired = 3;    assert(State_Fingerprint() != base); InpVotesRequired = 2;
   InpBypassRisk = true;    assert(State_Fingerprint() != base); InpBypassRisk = false;
   InpMagicBase = 900000;   assert(State_Fingerprint() != base); InpMagicBase = 865001;
   assert(State_Fingerprint() == base);

   // the entry gate and the display setting never erase memory
   for(int tf=0; tf<=3; tf++)
   {
      InpAutoTradingNotAllowedTF = (EBlockedTradeTF)tf;
      assert(State_Fingerprint() == base);
   }
   InpSecondaryPanel = true;  assert(State_Fingerprint() == base);
   InpSecondaryPanel = false; assert(State_Fingerprint() == base);

   // the two rules are independent: both together still changes it
   InpAutoTrade = true; InpBypassRisk = true;
   assert(State_Fingerprint() == "auto 1|votes 2|bypass 1|magic 865001");
}
'''
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / 'fp.cpp'
            path.write_text(program)
            exe = Path(tmp) / 'fp'
            subprocess.run(['g++', '-std=c++17', '-Wall', '-Wextra', '-Werror',
                            str(path), '-o', str(exe)], check=True)
            subprocess.run([str(exe)], check=True)

if __name__ == '__main__':
    unittest.main()
