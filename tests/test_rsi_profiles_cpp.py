"""Exercise the actual RSI profile selection statements with C++ stubs."""
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

class RSIProfilesTest(unittest.TestCase):
    @unittest.skipUnless(shutil.which('g++'), 'requires g++')
    def test_profiles(self):
        source = (Path(__file__).resolve().parents[1]/'Modules/Decision.mqh').read_text()
        a=source.index('      string marketType = Identity_Classify(_Symbol);')
        b=source.index('      Print("AUTOBOT ", tfName, " RSI profile',a)
        selection=source[a:b]
        program=r'''
#include <string>
#include <cassert>
using std::string;
string _Symbol;
string Identity_Classify(string sym){return sym;}
void select(string sym,double &rsiBuyLevel,double &rsiSellLevel){_Symbol=sym;
''' + selection + r'''
}
int main(){double buy=0,sell=0;
 for(string name:{"crypto","metals","energy"}){select(name,buy,sell);assert(buy==30 && sell==70);}
 for(string name:{"forex","index","stocks","other",""}){select(name,buy,sell);assert(buy==35 && sell==65);}
}
'''
        with tempfile.TemporaryDirectory() as tmp:
            path=Path(tmp)/'test.cpp';path.write_text(program);exe=Path(tmp)/'test'
            subprocess.run(['g++','-std=c++17','-Wall','-Wextra','-Werror',str(path),'-o',str(exe)],check=True)
            subprocess.run([str(exe)],check=True)
