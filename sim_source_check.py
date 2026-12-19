#!/usr/bin/env python3
# sim_source_check.py - Chapter 5.8b THE SOURCE AUDIT (v5.17).
#
# WHY THIS EXISTS: no MQL5 compiler runs in this sandbox. sim_* and the C++
# harnesses prove BEHAVIOUR against ports and stubs - none of them proves that
# the real .mq5/.mqh sources are well formed. Twice now a defect slipped past
# grep-style audits and was found only by reading: a FileMove that wrote to the
# wrong folder, and a flag used in five places but never declared.
#
# So this is a poor man's compiler for the code we cannot compile. It parses the
# real sources in textual include order (include guards honoured, modules pulled
# in where the #include sits) and checks:
#   balance      braces/parens/brackets, comments and strings handled
#   ascii        no non-ASCII byte (MetaEditor mangles them silently)
#   member       every var.member.chain resolves against the parsed class/struct
#   arity        every own call (function or method) matches its signature
#   undeclared   every bare identifier inside a body is a param/local/member/global
#   order        own macros and types exist and are defined before their first use
#   dupe         no function defined twice, no macro with two different values
#
# tests/test_source_audit.py proves the checker has teeth: it breaks the sources
# on purpose (10 ways) and requires every break to be caught.
#
# It is NOT a MetaEditor compile. It checks names, shapes and ordering - not
# types, not the broker API, not runtime behaviour.
import re, sys
from pathlib import Path

ROOT = Path(sys.argv[1] if len(sys.argv) > 1 and not sys.argv[1].startswith('-') else '.').resolve()
VERBOSE = '-v' in sys.argv
APP = ROOT / "AUTOBOT.mq5"
MODULES = sorted((ROOT / "Modules").glob("*.mqh"))
FILES = [APP] + MODULES

PRIM = set("void bool int long double string datetime ulong color uint ushort uchar short float char".split())
KEYWORDS = set("""if else for while do return switch case break continue new delete this
public private protected const static virtual override true false NULL""".split())
MQL_VARS = set("_Symbol _Period _Point _Digits _LastError _RandomSeed".split())
MQL_TYPES = set("""ENUM_TIMEFRAMES ENUM_DAY_OF_WEEK ENUM_ACCOUNT_MARGIN_MODE ENUM_SYMBOL_TRADE_MODE
ENUM_ORDER_TYPE ENUM_POSITION_TYPE ENUM_ORDER_TYPE_TIME ENUM_ORDER_TYPE_FILLING ENUM_DEAL_REASON
ENUM_DEAL_ENTRY MqlTick MqlRates MqlDateTime MqlTradeRequest MqlTradeResult MqlTradeCheckResult
CTrade CExpert""".split())
MQL_CALLS = set("""Print PrintFormat Comment Alert GetLastError ResetLastError EnumToString
ArrayResize ArraySize ArraySetAsSeries ArrayCopy ArrayInitialize ArrayFree ArrayMaximum ArrayMinimum
AccountInfoInteger AccountInfoDouble AccountInfoString
SymbolInfoInteger SymbolInfoDouble SymbolInfoString SymbolInfoTick SymbolSelect
SymbolInfoSessionTrade SymbolInfoSessionQuote
PositionsTotal PositionGetTicket PositionGetString PositionGetInteger PositionGetDouble
PositionSelectByTicket PositionSelect PositionGetSymbol
OrderSelect OrdersTotal OrderGetTicket OrderGetString OrderGetInteger OrderGetDouble
HistoryOrderSelect HistoryOrderGetInteger HistoryOrderGetDouble HistoryDealGetInteger
HistoryDealGetDouble HistoryDealGetTicket HistorySelectByPosition HistorySelect
HistoryDealsTotal HistoryOrdersTotal
IndicatorRelease iADX iRSI iBands iCCI iATR iMA iTime iBarShift iClose iHigh iLow iOpen iVolume
CopyBuffer CopyRates CopyTime CopyRealVolume Bars
TimeCurrent TimeLocal TimeToString TimeToStruct StructToTime
StringFormat StringLen StringFind StringSubstr StringReplace StringToInteger StringToDouble
StringToUpper StringToLower StringGetCharacter CharToString StringTrimLeft StringTrimRight
IntegerToString DoubleToString MathAbs MathMin MathMax MathCeil MathFloor MathRound MathSqrt
MathPow MathLog MathRand MathIsValidNumber MathArctan MathCos MathSin
NormalizeDouble MathSrand
FileOpen FileClose FileWriteString FileReadString FileIsEnding FileIsExist FileDelete FileMove
FolderCreate FolderDelete FileSeek FileSize FileTell
TerminalInfoInteger TerminalInfoDouble EventSetTimer EventKillTimer ChartRedraw ChartGetInteger
ChartGetDouble ChartSymbol ChartPeriod ObjectsDeleteAll ObjectCreate ObjectDelete ObjectFind
ObjectSetInteger ObjectSetString ObjectGetInteger ObjectGetString
TextSetFont TextOut TextGetSize Sleep ExpertRemove SendNotification""".split())

# ---------------------------------------------------------------- text
def strip_comments(src):
    out = []; i = 0; n = len(src); instr = False
    while i < n:
        c = src[i]
        if instr:
            if c == '\\':
                out.append('  '); i += 2; continue
            if c == '"':
                instr = False; out.append('"'); i += 1; continue
            out.append(' '); i += 1; continue
        if c == '"':
            instr = True; out.append('"'); i += 1; continue
        if c == "'":
            j = src.find("'", i+1)
            if 0 < j and j - i <= 4:
                out.append('0' * (j - i + 1)); i = j + 1; continue
        if src.startswith('//', i):
            j = src.find('\n', i); i = n if j < 0 else j; continue
        if src.startswith('/*', i):
            j = src.find('*/', i+2)
            seg = src[i:(n if j < 0 else j+2)]
            out.append('\n' * seg.count('\n')); i = n if j < 0 else j+2; continue
        out.append(c); i += 1
    return "".join(out)

def expand(path, guards, base):
    p = (base / path) if (base / path).exists() else (ROOT / "Modules" / Path(path).name)
    lines = []
    for l in p.read_text().split('\n'):
        lines.append(l if re.match(r'\s*#include\s+"', l) else strip_comments(l))
    g = None
    for l in lines:
        m = re.match(r'\s*#ifndef\s+(\w+)', l)
        if m: g = m.group(1); break
    if g:
        if g in guards: return ""
        guards.add(g)
    out = []
    for l in lines:
        m = re.match(r'\s*#include\s+"([^"]+)"', l)
        out.append(expand(m.group(1), guards, p.parent) if m else l)
    return "\n".join(out)

# ---------------------------------------------------------------- helpers
def match_brace(t, i):
    d = 0; j = i
    while j < len(t):
        if t[j] == '{': d += 1
        elif t[j] == '}':
            d -= 1
            if d == 0: return j
        j += 1
    return -1

def paren_text(t, i):
    d = 0; j = i
    while j < len(t):
        if t[j] == '(': d += 1
        elif t[j] == ')':
            d -= 1
            if d == 0: return t[i+1:j]
        j += 1
    return None

def split_top(s):
    if not s.strip(): return []
    parts = []; d = 0; cur = ''
    for ch in s:
        if ch in '([{': d += 1; cur += ch
        elif ch in ')]}': d -= 1; cur += ch
        elif ch == ',' and d == 0: parts.append(cur); cur = ''
        else: cur += ch
    parts.append(cur)
    return [p for p in parts if p.strip()]

def parse_params(t):
    d = {}
    for p in split_top(t):
        head = p.split('=')[0]
        ids = re.findall(r'[A-Za-z_]\w*', head)
        if len(ids) < 2: continue
        name = ids[-1]; typ = ids[0]
        if name == 'const': continue
        d[name] = typ
    return d

# ---------------------------------------------------------------- parse
class Unit:
    def __init__(self, text):
        self.text = text; self.lines = text.split('\n')
        self.classes = {}; self.globals = {}; self.funcs = {}
        self.macros = {}; self.enums = set(); self.enumvals = set()
    def line_of(self, pos): return self.text.count('\n', 0, pos) + 1

def decl_names(rest):
    out = []
    for part in split_top(rest):
        m = re.match(r'\s*&?\s*([A-Za-z_]\w*)', part)
        if m: out.append(m.group(1))
    return out

def parse(text):
    u = Unit(text)
    for m in re.finditer(r'(?m)^\s*enum\s+(\w+)\s*\{([^}]*)\}', text):
        u.enums.add(m.group(1))
        for part in m.group(2).split(','):
            nm = re.match(r'\s*([A-Za-z_]\w*)', part)
            if nm: u.enumvals.add(nm.group(1))
    for m in re.finditer(r'(?m)^\s*(?:class|struct)\s+(\w+)\s*(?::[^{]*)?\{', text):
        name = m.group(1); o = text.index('{', m.start()); c = match_brace(text, o)
        body = text[o+1:c]
        flat = []; d = 0
        for ch in body:
            if ch == '{': d += 1; flat.append(' ')
            elif ch == '}': d -= 1; flat.append('\n')
            else: flat.append(ch if d == 0 else ' ')
        flat = "".join(flat)
        methods = {}
        for mm in re.finditer(r'(?:^|\n)[ \t]*(?:const\s+)?(?:void|bool|int|long|double|string|datetime|ulong|color|uint|ushort)\s+(\w+)\s*\(', flat):
            po = flat.index('(', mm.end()-1)
            t = paren_text(flat, po)
            if t is None: continue
            methods[mm.group(1)] = parse_params(t)
        members = {}
        # each ';' chunk is either a declaration or the tail of a method signature.
        # anything before the last ')' is a signature - drop it, keep what follows.
        for chunk in flat.split(';'):
            line = ' '.join(chunk.split())
            line = re.sub(r'^(public|private|protected)\s*:', '', line).strip()
            if not line: continue
            if '(' in line:
                line = line[line.rindex(')')+1:].strip()
                line = re.sub(r'^(public|private|protected)\s*:', '', line).strip()
                if not line: continue
            mm = re.match(r'(?:static\s+)?(?:const\s+)?([A-Za-z_]\w*)\s+(.+)$', line)
            if not mm: continue
            typ, rest = mm.group(1), mm.group(2)
            if typ in KEYWORDS: continue
            for nm in decl_names(rest):
                if nm in PRIM or nm in KEYWORDS: continue
                members[nm] = typ
        u.classes[name] = {'members': members, 'methods': methods, 'range': (o+1, c)}
    for m in re.finditer(r'(?m)^(?:static\s+)?(?:const\s+)?([A-Za-z_]\w*)\s+(g_\w+)\s*(?:\[[^\]]*\])?\s*[;=]', text):
        if m.group(1) not in KEYWORDS: u.globals[m.group(2)] = m.group(1)
    for m in re.finditer(r'(?m)^(?:const\s+)?([A-Za-z_]\w*)\s+(\w+)\s*\(', text):
        if m.group(1) in KEYWORDS: continue
        t = paren_text(text, m.end()-1)
        if t is None: continue
        tail = text[m.end()-1+len(t)+2:]
        if not re.match(r'\s*\{', tail): continue
        o = m.end()-1+len(t)+2+tail.index('{'); c = match_brace(text, o)
        u.funcs[m.group(2)] = (parse_params(t), o, c, m.group(1))
    for i, l in enumerate(u.lines):
        mm = re.match(r'\s*#define\s+(\w+)', l)
        if mm and mm.group(1) not in u.macros: u.macros[mm.group(1)] = i
    return u

def local_types(u, body):
    """name -> type for declarations inside a body"""
    out = {}
    for m in re.finditer(r'(?m)(?:^|[;{}(])\s*([A-Za-z_]\w*)\s+([^;{}\n]*)', body):
        t, rest = m.group(1), m.group(2)
        if t in KEYWORDS or re.match(r'\s*\(', rest): continue
        if not (t in PRIM or t in u.classes or t in u.enums or t in MQL_TYPES):
            continue
        for nm in decl_names(rest):
            if nm not in PRIM and nm not in KEYWORDS: out[nm] = t
    return out

def bodies(u):
    out = []
    for name, (params, s, e, ret) in u.funcs.items():
        out.append((name, None, params, s, e))
    for cls, d in u.classes.items():
        body = u.text[d['range'][0]:d['range'][1]]
        for mname, params in d['methods'].items():
            mm = re.search(r'(?m)^[ \t]*(?:const\s+)?(?:void|bool|int|long|double|string|datetime|ulong|color|uint|ushort)\s+'+mname+r'\s*\(', body)
            if not mm: continue
            t = paren_text(body, body.index('(', mm.end()-1))
            if t is None: continue
            tail = body[mm.end()-1+len(t)+2:]
            if not re.match(r'\s*\{', tail): continue
            o = mm.end()-1+len(t)+2+tail.index('{'); c = match_brace(body, o)
            out.append((cls+'.'+mname, cls, params, d['range'][0]+o+1, d['range'][0]+c))
    return out

# ---------------------------------------------------------------- checks
FAIL = []
def bad(check, where, msg): FAIL.append((check, where, msg))

def check_balance(p, raw):
    s = strip_comments(raw)
    for op, cl, nm in (('{', '}', 'braces'), ('(', ')', 'parens'), ('[', ']', 'brackets')):
        d = 0; line = 1
        for ch in s:
            if ch == '\n': line += 1
            elif ch == op: d += 1
            elif ch == cl:
                d -= 1
                if d < 0:
                    bad('balance', '%s:%d' % (p.name, line), 'unexpected %s' % cl); d = 0
        if d != 0: bad('balance', '%s:%d' % (p.name, line), '%s never closed (%+d)' % (nm, d))
    na = [(i, ch) for i, ch in enumerate(raw) if ord(ch) > 127]
    if na: bad('ascii', p.name, 'non-ASCII %r at byte %d' % (na[0][1], na[0][0]))

def known_types(u, t):
    return t in u.classes

def check_bodies(u):
    for label, cls, params, s, e in bodies(u):
        body = u.text[s:e]
        locs = local_types(u, body)
        typed = dict(locs); typed.update({k: v for k, v in params.items() if v not in PRIM})
        typed.update({k: v for k, v in u.globals.items()})
        members = set(u.classes[cls]['members']) | set(u.classes[cls]['methods']) if cls else set()
        gnames = set(u.globals) | set(u.macros) | MQL_CALLS | MQL_VARS | KEYWORDS | PRIM
        gnames |= u.enums | MQL_TYPES
        # ---- undeclared identifiers
        for m in re.finditer(r'(?<![\w.])([a-z_]\w*)\b(?!\s*\()', body):
            nm = m.group(1)
            if nm in locs or nm in params or nm in members or nm in gnames: continue
            if nm in ('const','static','return','else','case','default','break','continue'): continue
            bad('undeclared', '%s line %d' % (label, u.line_of(s+m.start())), '"%s" is not declared here' % nm)
        # ---- member chains
        for m in re.finditer(r'(?<![\w.])([a-z_]\w*)\s*(?:\[[^\]]*\]\s*)?((?:\.\s*[A-Za-z_]\w*)+)', body):
            base = m.group(1); t = typed.get(base)
            if t is None or t not in u.classes: continue
            chain = [c.strip() for c in m.group(2).split('.') if c.strip()]
            full = base + '.' + '.'.join(chain); ok = True
            for k, field in enumerate(chain):
                d = u.classes.get(t)
                if d is None: bad('member', '%s line %d' % (label, u.line_of(s+m.start())), '%s: type %s is not a class' % (full, t)); ok=False; break
                if field in d['methods']:
                    if k < len(chain)-1:
                        bad('member', '%s line %d' % (label, u.line_of(s+m.start())), '%s: %s.%s is a method' % (full, t, field)); ok=False
                    break
                if field not in d['members']:
                    bad('member', '%s line %d' % (label, u.line_of(s+m.start())), '%s: %s has no member "%s"' % (full, t, field)); ok=False; break
                if k < len(chain)-1:
                    t = d['members'][field]
                    if t not in u.classes:
                        bad('member', '%s line %d' % (label, u.line_of(s+m.start())), '%s: %s.%s is %s (scalar)' % (full, d['members'][field], field, t)); ok=False; break
            del ok
        # ---- method-call arity
        for m in re.finditer(r'(?<![\w.])([a-z_]\w*)\s*(?:\[[^\]]*\]\s*)?\.\s*([A-Za-z_]\w*)\s*\(', body):
            base, meth = m.group(1), m.group(2)
            t = typed.get(base)
            if t is None or t not in u.classes: continue
            sig = u.classes[t]['methods'].get(meth)
            if sig is None: continue
            txt = paren_text(body, body.index('(', m.end()-1))
            got = len(split_top(txt)) if txt else 0
            req = len(sig)
            if got != req:
                bad('arity', '%s line %d' % (label, u.line_of(s+m.start())), '%s.%s got %d args, signature takes %d' % (base, meth, got, req))

def check_global_arity(u):
    for name, (params, s, e, ret) in u.funcs.items():
        req = len(params)
        declared_optional = 0
        for m in re.finditer(r'(?<![\w.])'+name+r'\s*\(', u.text):
            if s <= m.start() <= e: continue
            txt = paren_text(u.text, m.end()-1)
            got = len(split_top(txt)) if txt else 0
            if got != req:
                bad('arity', 'line %d' % u.line_of(m.start()), '%s got %d args, signature takes %d' % (name, got, req))

def check_order(u):
    own = re.compile(r'^(ST|HD|DC|HN|PC|P|CLR|J|AB|CLK|BLOCK|MT|CS)_|^(J_DIR|AB_VER)$')
    for name, dline in u.macros.items():
        if not own.match(name): continue
        for i in range(dline):
            l = u.lines[i]
            if re.match(r'\s*#', l): continue
            if re.search(r'\b'+name+r'\b', l):
                bad('order', 'line %d' % (i+1), 'macro %s used before its #define (line %d)' % (name, dline+1)); break
    # a name we own a prefix for must actually exist (macro or enum constant)
    for m in re.finditer(r'\b(ST|HD|DC|HN|PC|P|CLR|J|AB|CLK|BLOCK|MT|CS)_[A-Z0-9_]+\b', u.text):
        name = m.group(0)
        if name in u.macros or name in u.enumvals: continue
        line = u.line_of(m.start())
        if any(x == line for _, x, _ in []): continue
        bad('order', 'line %d' % line, '%s is used but never defined (macro or enum)' % name)
    tdef = {}
    for i, l in enumerate(u.lines):
        m = re.match(r'\s*(?:class|struct)\s+(\w+)', l)
        if m and m.group(1) not in tdef: tdef[m.group(1)] = i
    for name, dline in tdef.items():
        for i in range(dline):
            l = u.lines[i]
            if re.match(r'\s*#', l): continue
            if re.search(r'\b'+name+r'\b', l):
                bad('order', 'line %d' % (i+1), 'type %s used before its definition (line %d)' % (name, dline+1)); break

def check_dupes():
    fn = {}
    for p in FILES:
        for m in re.finditer(r'(?m)^(?:const\s+)?(?:void|bool|int|long|double|string|datetime|ulong|color|uint|ushort)\s+(\w+)\s*\(', strip_comments(p.read_text())):
            fn.setdefault(m.group(1), []).append(p.name)
    for n, where in fn.items():
        if len(where) > 1: bad('dupe', ','.join(where), 'function %s defined %d times' % (n, len(where)))
    md = {}
    for p in FILES:
        for m in re.finditer(r'(?m)^\s*#define\s+(\w+)\s*(.*)$', strip_comments(p.read_text())):
            md.setdefault(m.group(1), set()).add(m.group(2).strip())
    for n, vals in md.items():
        if len(vals) > 1: bad('dupe', n, 'macro %s defined with %d different values' % (n, len(vals)))

def check_panel_budget(u):
    """The face must never write past its own row array (5.8b).

    Two invariants, both decidable from the text:
      a) P_MAXROWS leaves room for the documented worst case (27 rows:
         brand 1 + out-of-range 1 + market 1 + clock note 1 + 3 dividers +
         TREND 6 + FORECAST 7 + AUTOTRADING 7);
      b) every function that writes rows[n] outside the top-level composer
         checks P_MAXROWS BEFORE its first write, so a full panel drops the
         remaining rows instead of crashing the EA with "array out of range".
    """
    pm = re.search(r'#define P_MAXROWS (\d+)', u.text)
    if not pm:
        bad('panel', 'Panel.mqh', 'P_MAXROWS is not defined'); return
    pmax = int(pm.group(1))
    NEED = 27
    if pmax < NEED + 3:                       # the worst case plus headroom
        bad('panel', 'Panel.mqh',
            'P_MAXROWS=%d leaves no headroom over the %d-row worst case' % (pmax, NEED))
    for m in re.finditer(r'(?m)^void (\w+)\s*\(string &rows\[\].*?\)\s*\{', u.text):
        fn = m.group(1)
        o = u.text.index('{', m.start()); c = match_brace(u.text, o)
        body = u.text[o+1:c]
        first_write = body.find('rows[n] =')
        if first_write < 0: continue
        if m.group(1) == 'UpdateFace':        # writes only rows 0..3, before any section
            continue
        if 'P_MAXROWS' not in body[:first_write + 200]:
            bad('panel', fn, '%s writes rows[n] without a P_MAXROWS bounds guard' % fn)
    if VERBOSE:
        print("panel: P_MAXROWS=%d (worst case %d + headroom)" % (pmax, NEED))

def main():
    for p in FILES: check_balance(p, p.read_text())
    unit = expand("AUTOBOT.mq5", set(), ROOT)
    u = parse(unit)
    check_bodies(u)
    check_global_arity(u)
    check_order(u)
    check_dupes()
    check_panel_budget(u)
    if VERBOSE:
        print("classes:", {k: (len(v['members']), len(v['methods']), len(v['members'])) for k, v in u.classes.items()})
        print("globals:", len(u.globals), "| funcs:", len(u.funcs), "| macros:", len(u.macros), "| enums:", sorted(u.enums))
        print("bodies:", len(bodies(u)))
    for c, w, m in FAIL: print("  FAIL [%s] %s: %s" % (c, w, m))
    print("RESULT: %d problem(s)" % len(FAIL))
    return 1 if FAIL else 0

if __name__ == '__main__':
    sys.exit(main())
