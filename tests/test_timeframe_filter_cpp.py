"""Compile actual timeframe mapping with C++ stubs; not an MT5 test."""
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]

class TimeframeFilterTest(unittest.TestCase):
    @unittest.skipUnless(shutil.which('g++'), 'requires g++')
    def test_every_option(self):
        source = (ROOT / 'AUTOBOT.mq5').read_text()
        enum = source[source.index('enum EBlockedTradeTF'):source.index('input bool InpSecondaryPanel')]
        mapping = source[source.index('bool TradingEntryAllowed(int slot)'):source.index('bool TFAllowed()')]
        code = '#include <cassert>\n' + enum + '\nEBlockedTradeTF InpAutoTradingNotAllowedTF = BLOCK_TF_NONE;\n' + mapping + r'''
int main() {
 for(int slot=0;slot<3;slot++) assert(TradingEntryAllowed(slot));
 for(int blocked=1;blocked<=3;blocked++) {
   InpAutoTradingNotAllowedTF=(EBlockedTradeTF)blocked;
   for(int slot=0;slot<3;slot++) assert(TradingEntryAllowed(slot)==(slot!=blocked-1));
 }
}
'''
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / 'filter.cpp'
            path.write_text(code)
            exe = Path(tmp) / 'filter'
            subprocess.run(['g++', '-std=c++17', '-Wall', '-Wextra', '-Werror', str(path), '-o', str(exe)], check=True)
            subprocess.run([str(exe)], check=True)

if __name__ == '__main__':
    unittest.main()
