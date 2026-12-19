"""Compile actual range detector using C++ indicator-buffer stubs, not MT5."""
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]

class SidewaysTest(unittest.TestCase):
    @unittest.skipUnless(shutil.which('g++'), 'requires g++')
    def test_real_detector(self):
        src = (ROOT / 'Modules/Decision.mqh').read_text()
        start = src.index('   bool SidewaysReversal(')
        end = src.index('   //----------------------------------------------------------------', start)
        method = src[start:end]
        cpp = r'''
#include <cassert>
#include <cmath>
#include <string>
using std::string;
const int PERIOD_M5=5, PERIOD_M15=15, PERIOD_M30=30, INVALID_HANDLE=-1;
const double EMPTY_VALUE=1e100; int _Digits=2;
double ad=19, c2=110,c1=90, up2=105,up1=105,lo2=95,lo1=95;
bool available=true;
bool MathIsValidNumber(double d){return std::isfinite(d);}
string DoubleToString(double x,int){return std::to_string(x);}
string IntegerToString(int x){return std::to_string(x);}
int CopyBuffer(int h,int b,int,int count,double *out){
 if(!available)return 0;
 if(h==1)out[0]=ad;
 if(h==2){out[0]=c2;out[1]=c1;}
 if(h==3 && b==1){out[0]=up2;out[1]=up1;}
 if(h==3 && b==2){out[0]=lo2;out[1]=lo1;}
 return count;
}
struct Bar{long long time=0;double high=105,low=100,open=102,close=101;};
struct CPerception{struct V{bool ready=true;int dir=0;} v;int n=30;Bar r[3];};
struct F{bool live=true;int dirn=1;long long born=8;};
class CDecision{public:F f;int hADX=1,hCCI=2,hBands=3,tf=PERIOD_M5;
''' + method + r'''
};
int main(){
 CPerception e;e.r[1].time=10;e.r[2].time=9;CDecision d;int s;string info;
 assert(d.SidewaysReversal(e,s,info) && s==100);
 e.r[1].open=100;assert(d.SidewaysReversal(e,s,info) && s==80);
 d.tf=PERIOD_M15;ad=21;assert(!d.SidewaysReversal(e,s,info) && s==70);
 e.r[1].open=102;assert(d.SidewaysReversal(e,s,info) && s==90);
 ad=22;assert(!d.SidewaysReversal(e,s,info));
 d.tf=PERIOD_M30;ad=24;assert(d.SidewaysReversal(e,s,info));
 e.v.dir=1;assert(!d.SidewaysReversal(e,s,info));e.v.dir=0;
 available=false;assert(!d.SidewaysReversal(e,s,info));available=true;
 e.r[1].time=8;assert(!d.SidewaysReversal(e,s,info));e.r[1].time=10;
 c1=100;assert(!d.SidewaysReversal(e,s,info));c1=90;
 e.r[1].high=104;e.r[2].high=104;assert(!d.SidewaysReversal(e,s,info));
 e.r[2].high=105;assert(d.SidewaysReversal(e,s,info));
 e.r[1].close=105;assert(!d.SidewaysReversal(e,s,info));
 // Mirror down: cross above -100 and close above lower band.
 d.f.dirn=-1;ad=19;c2=-100;c1=-99;e.r[1].low=95;e.r[1].close=99;e.r[1].open=98;
 assert(d.SidewaysReversal(e,s,info) && s==100);
 c1=-100;assert(!d.SidewaysReversal(e,s,info));
}
'''
        with tempfile.TemporaryDirectory() as tmp:
            path=Path(tmp)/'test.cpp'; path.write_text(cpp)
            exe=Path(tmp)/'test'
            subprocess.run(['g++','-std=c++17','-Wall','-Wextra','-Werror',str(path),'-o',str(exe)],check=True)
            subprocess.run([str(exe)],check=True)
