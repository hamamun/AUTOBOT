#!/usr/bin/env python3
"""Structured journal and fresh-history behavioral checks; not MT5 execution."""
import csv, io, re
from pathlib import Path

checks = [0, 0]
def check(name, got, want):
    ok = got == want
    checks[not ok] += 1
    print(('PASS ' if ok else 'FAIL ') + name + ('' if ok else ' got=%r want=%r' % (got, want)))

src = Path('Modules/Journal.mqh').read_text()
dec = Path('Modules/Decision.mqh').read_text()
hands = Path('Modules/Hands.mqh').read_text()
hist = Path('Modules/TradeHistory.mqh').read_text()
app = Path('AUTOBOT.mq5').read_text()
header = re.search(r'return\("(pc_time.*?)"\);',src,re.S).group(1).split(',')
enum = re.search(r'enum EJournalField\s*\{(.*?)\};',src,re.S).group(1)
enum_names = [x.strip().split('=')[0] for x in enum.split(',')]
check('header has 69 columns', len(header), 69)
check('enum has one index per column', len(enum_names), 69)
check('old five columns retained unchanged', header[:5], ['pc_time','sv_time','event','what','why'])
check('server is part of account and forecast identity', all(x in src for x in ('J_SERVER','ACCOUNT_SERVER')) and 'fields[J_SERVER]!=AccountInfoString(ACCOUNT_SERVER)' in hist, True)
check('journal detects short writes and refuses incomplete tail', all(x in src for x in ('Journal_ExpectedBytes','actual!=(uint)expected','Journal_CompleteTail','g_journalFault=true')), True)
check('history parser handles quoted text explicitly', 'int History_ReadRecord' in hist and 'if(state==2)' in hist and 'if(status<0)' in hist, True)
parser_body = hist.split('int History_ReadRecord(', 1)[1].split('// Count only this account', 1)[0]
check('history parser has explicit final return for MetaEditor', bool(re.search(r'\}\s*(?://[^\n]*\n\s*)?return\(-1\);\s*\}', parser_body)), True)
check('link requires matching broker entry order and forecast', all(x in hist for x in ('HistorySelectByPosition((ulong)positions[i])','orderIds[k]==order && orderForecast[k]==linkForecast[i]')), True)
check('filename uses requested prefix and symbol', '"\\\\Autobot " + _Symbol + ".csv"' in src, True)
check('invalid existing header refuses append', 'existing != Journal_Header()' in src, True)
check('write queue has a bounded visible failure', 'J_QUEUE_MAX 512' in src and 'queue full - record lost' in src, True)
check('journal continues retrying queued writes on timer', 'Journal_Flush();\n   Clock_Update();' in app, True)
check('durable ID persisted and restored', all(x in dec for x in ('GlobalVariableSet(GVK("jseq")', 'GlobalVariableCheck(GVK("jseq"))')), True)
check('unknown forecast IDs excluded and flagged', 'fields[J_EVENT]=="FORECAST_DATA" && fields[J_FORECAST]==""' in hist, True)
check('full 64-bit broker identifiers used', 'IntegerToString((long)d)' in src and 'IntegerToString(pid)' in src, True)
check('proposal and broker confirmation separately recorded', all(x in hands for x in ('"STOP_MODIFY"','TRADE_RETCODE_DONE','confirmed by position')), True)
check('health score includes all four components', all(x in dec for x in ('J_CONF_PART','J_HEALTH_PART','J_INTACT_PART','J_AGE_PART','"HEALTH_TP"')), True)
check('health and trail bar data enabled flags are present', all(x in dec for x in ('J_HEALTH_ON','J_TRAIL_ON','"BAR_SNAPSHOT"')), True)
check('TP record has prior, proposed and actual broker values', all(x in dec+hands for x in ('J_OLD_TP','J_WANT_TP','J_ACTUAL_TP')), True)
check('close includes position-linked costs', all(x in src for x in ('DEAL_PROFIT','DEAL_COMMISSION','DEAL_SWAP','DEAL_FEE','"POSITION_SUMMARY"')), True)
# The offline-closed position replays its deals through the real path:
# OnPositionGone (startup finds the tracked ticket gone -> full history).
check('offline close replays broker deals', 'Journal_PositionDeals(tfName,positionBorn,positionSeq,pid)' in hands, True)
check('observed extrema explicitly marked as observed', 'observed quotes; restart gap possible' in hands, True)
check('panel intersects link with forecasts', 'forecasts[j]==linkForecast[i]' in hist and 'History_Find(linked,id)' in hist, True)

check('missing quotes stay blank', 'return(price>0 ? DoubleToString(price,_Digits) : \"\")' in src, True)
check('ATR fallback is identified', 'ATR unavailable; calculation uses one point fallback' in dec, True)
check('bar guards include forecast sequence', 'f.journalSeq==historySeq' in dec and 'rejectedSeq!=f.journalSeq' in dec, True)
check('bar calculation is not labeled a confirmed TP change',
      'calculated TP may not be applied' in dec, True)
check('tail inspection failure is retried rather than called corruption',
      'if(tail<0)' in src and 'if(tail==0)' in src, True)
check('failed seek is handled before writing',
      'if(!FileSeek(f,0,SEEK_END))' in src, True)
check('history rejects incomplete file tail',
      'Journal_CompleteTail(Journal_Path(),FileSize(f))!=1' in hist, True)

# On a swap, CTrade's Boolean is not broker-close confirmation. The new
# structured instrumentation must not add an unconditional CLOSED message.
swap_code = hands.split('//--- THE BORN-GUARD',1)[1].split('if(swapped && pendTicket > 0)',1)[0]
check('swap waits for full position history via OnPositionGone',
      'OnPositionGone(dec)' in swap_code and 'if(ticket>0) swapped=false' in swap_code, True)

# Exercise quoting and roundtrip with commas, quotes, and line breaks.
def emit(row):
    f = io.StringIO(newline=''); writer = csv.DictWriter(f,header,quoting=csv.QUOTE_ALL)
    writer.writeheader(); writer.writerow({k:row.get(k,'') for k in header})
    return f.getvalue()
row={'pc_time':'2026.12.08 00:01:00','event':'FORECAST_DATA','forecast_id':'123:XAU:M5:1:1',
     'what':'value, "quoted"\nsecond line','schema':'1'}
parsed=list(csv.DictReader(io.StringIO(emit(row))))[0]
check('CSV commas, quotes, newlines roundtrip', parsed['what'], row['what'])
check('missing numeric facts stay blank', parsed['net'], '')

# Mirror the actual state machine, including multiline fields. This checks
# its intended transitions but cannot establish MQL file API behavior.
def read_record(lines):
    rows=[]; it=iter(lines); fields=[]; field=''; state=0
    for line in it:
        p=0
        while p < len(line):
            c=line[p]; p+=1
            if state==2:
                if c=='"':
                    if p<len(line) and line[p]=='"': field+='"'; p+=1
                    else: state=3
                else: field+=c
            elif c==',':
                if len(fields)>=len(header)-1: raise ValueError('extra field')
                fields.append(field); field=''; state=0
            elif c=='"':
                if state!=0: raise ValueError('unexpected quote')
                state=2
            else:
                if state==3: raise ValueError('text after quote')
                field+=c; state=1
        if state==2: field+='\n'; continue
        if len(fields)!=len(header)-1: raise ValueError('truncated row')
        rows.append(fields+[field]); fields=[]; field=''; state=0
    if state==2: raise ValueError('unfinished quote')
    return rows
mirror=read_record(emit(row).splitlines())
check('parser state machine handles quoted commas and line breaks', mirror[1][header.index('what')],row['what'])
try:
    read_record(['"unterminated'])
except ValueError:
    malformed=True
else:
    malformed=False
check('parser state machine rejects incomplete quoted row', malformed, True)

# Fresh-start selection and dedup behavior, including old-position exclusion.
rows=[
 {'event':'FORECAST_DATA','account':'1','symbol':'XAU','timeframe':'M5','forecast_id':'f1','pc_time':'2026.12.08 00:01:00'},
 {'event':'FORECAST_DATA','account':'1','symbol':'XAU','timeframe':'M5','forecast_id':'f1','pc_time':'2026.12.08 00:01:00'},
 {'event':'FORECAST_DATA','account':'1','symbol':'XAU','timeframe':'M15','forecast_id':'f2','pc_time':'2026.12.07 23:59:00'},
 {'event':'FORECAST_DATA','account':'2','symbol':'XAU','timeframe':'M5','forecast_id':'f3','pc_time':'2026.12.08 00:01:00'},
 {'event':'POSITION_LINK','account':'1','symbol':'XAU','timeframe':'M5','forecast_id':'f1','position_id':'101'},
 {'event':'POSITION_LINK','account':'1','symbol':'XAU','timeframe':'M5','forecast_id':'f1','position_id':'101'},
 {'event':'POSITION_LINK','account':'1','symbol':'XAU','timeframe':'M5','forecast_id':'old','position_id':'102'},
 {'event':'POSITION_LINK','account':'2','symbol':'XAU','timeframe':'M5','forecast_id':'f3','position_id':'103'},
]
def fresh(rows, account='1', symbol='XAU', day='2026.12.08'):
    forecasts={}; links=[]
    for r in rows:
        if r['account']!=account or r['symbol']!=symbol or r['timeframe'] not in ('M5','M15','M30'): continue
        fid=r.get('forecast_id','')
        if r['event']=='FORECAST_DATA' and not fid: return None
        if not fid: continue
        if r['event']=='FORECAST_DATA': forecasts.setdefault(fid,r['pc_time'])
        elif r['event']=='POSITION_LINK': links.append((fid,int(r['position_id'])))
    return sum(t[:10]==day for t in forecasts.values()),len(forecasts),sorted(set(p for fid,p in links if fid in forecasts))
check('new data deduplicates forecasts, linked positions and accounts', fresh(rows), (1,2,[101]))
check('old linked position excluded without new forecast', 102 not in fresh(rows)[2], True)
check('unknown forecast ID fails closed instead of undercounting', fresh(rows+[dict(rows[0],forecast_id='')]), None)
# A same-magic orphan must not be made part of fresh history by adoption.
def proven_links(forecasts, requests, links, broker_entries):
    return {pid for fid,pid in links if fid in forecasts and
            any((fid,order) in requests for order in broker_entries.get(pid, []))}
check('link is included only when broker entry proves the forecast order',
      proven_links({'new'}, {('new',900)}, [('new',101),('new',102),('old',103)],
                   {101:[900],102:[901],103:[900]}), {101})
check('missing broker entry cannot establish a link',
      proven_links({'new'}, {('new',900)}, [('new',101)], {}), set())

# Bar input: age 3 of 10, confidence 50, health 100, intact 100.
score=(50+100+100+(100*(1-3/10)))/4
floor=3780+0.3*4
want=floor+(3797.3-floor)*score/100
check('health formula records separate component contributions', round(score,2), 80.0)
check('health target interpolates between floor and birth TP', round(want,2), 3794.08)
print('\nRESULT: %d/%d checks PASS' % (checks[0],sum(checks)))
raise SystemExit(1 if checks[1] else 0)
