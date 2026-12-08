#!/usr/bin/env python3
"""Exercise selected *source* functions with a C++ shim; not an MT5 test.

The actual MQL function bodies are extracted, with dynamic array syntax
translated to C++ vectors. The file API and ANSI conversion are simulated;
this is not a MetaEditor compile and cannot establish terminal behavior.
"""
import subprocess
import tempfile
from pathlib import Path


def function(source, signature):
    start = source.index(signature)
    brace = source.index('{', start)
    depth = 0
    # These particular functions contain no brace characters in strings.
    for i in range(brace, len(source)):
        if source[i] == '{': depth += 1
        if source[i] == '}':
            depth -= 1
            if depth == 0:
                return source[start:i + 1]
    raise ValueError('unclosed function')


journal = Path('Modules/Journal.mqh').read_text()
history = Path('Modules/TradeHistory.mqh').read_text()
functions = '\n'.join([
    function(journal, 'string Journal_Quoted('),
    function(journal, 'int Journal_ExpectedBytes('),
    function(history, 'int History_ReadRecord('),
])
functions = functions.replace('string &fields[]', 'vector<string> &fields')
functions = functions.replace('uchar bytes[];', 'vector<uchar> bytes;')

shim = r'''
#include <iostream>
#include <vector>
#include <string>
#include <random>
using namespace std;
using ushort=unsigned short; using uchar=unsigned char;
const int J_N=69, CP_ACP=0;
string input; size_t cursor=0;
int StringLen(const string &s){return (int)s.size();}
ushort StringGetCharacter(const string &s,int i){return (unsigned char)s.at(i);}
string ShortToString(ushort c){return string(1,(char)c);}
void StringReplace(string &s,string from,string to){
  size_t p=0; while((p=s.find(from,p))!=string::npos){s.replace(p,from.size(),to);p+=to.size();}
}
int StringToCharArray(string s,vector<uchar>&v,int,int,int){v.assign(s.begin(),s.end());v.push_back(0);return (int)v.size();}
int ArrayResize(vector<string>&v,int n){v.resize(n);return n;}
bool FileIsEnding(int){return cursor>=input.size();}
string FileReadString(int){
  auto e=input.find("\r\n",cursor);
  if(e==string::npos){string s=input.substr(cursor);cursor=input.size();return s;}
  string s=input.substr(cursor,e-cursor);cursor=e+2;return s;
}
'''
main = r'''
string disk(string text){string result; for(size_t i=0;i<text.size();++i){
 if(text[i]=='\n' && (i==0 || text[i-1]!='\r')) { result+='\r'; }
 result+=text[i];}return result;}
int main(){
 mt19937 rng(731); const string alphabet="abXY 09,\"\n";
 for(int test=0;test<2000;test++){
  vector<string> expected(J_N); string line;
  for(int i=0;i<J_N;i++){
   int n=rng()%19; for(int j=0;j<n;j++) expected[i]+=alphabet[rng()%alphabet.size()];
   if(i) { line+=","; }
   line+=Journal_Quoted(expected[i]);
  }
  line+="\n"; input=disk(line); cursor=0; vector<string> actual;
  if(Journal_ExpectedBytes(line)!=(int)input.size()){cerr<<"byte length mismatch "<<test;return 1;}
  if(History_ReadRecord(0,actual)!=1 || actual!=expected || History_ReadRecord(0,actual)!=0)
   {cerr<<"CSV mismatch "<<test;return 1;}
 }
 vector<string> values;
 input="\"unterminated";cursor=0;
 if(History_ReadRecord(0,values)!=-1){cerr<<"unterminated accepted";return 1;}
 input="\"x\"oops,\"y\"\r\n";cursor=0;
 if(History_ReadRecord(0,values)!=-1){cerr<<"illegal quote accepted";return 1;}
 input="one,two\r\n";cursor=0;
 if(History_ReadRecord(0,values)!=-1){cerr<<"truncated row accepted";return 1;}
 cout<<"PASS: 2000 source-function ASCII CSV roundtrips; byte counts; malformed records\n";
}
'''
with tempfile.TemporaryDirectory() as tmp:
    cpp = Path(tmp) / 'check.cpp'
    exe = Path(tmp) / 'check'
    cpp.write_text(shim + '\n' + functions + '\n' + main)
    subprocess.run(['g++', '-std=c++17', '-O2', '-Wall', '-Wextra', str(cpp), '-o', str(exe)], check=True)
    subprocess.run([str(exe)], check=True)
