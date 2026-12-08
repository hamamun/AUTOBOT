#!/usr/bin/env python3
"""Hand-checked history model; this is not a MetaTrader integration test."""
import csv
import io
from datetime import datetime, timedelta
from pathlib import Path

passed = failed = 0

def check(label, got, want):
    global passed, failed
    if got == want:
        passed += 1
        print('PASS', label)
    else:
        failed += 1
        print('FAIL', label, 'got', repr(got), 'want', repr(want))

def signals(text, pc_date, account='1', symbol='XAU'):
    forecasts={}
    for row in csv.DictReader(io.StringIO(text)):
        if row['event'] != 'FORECAST_DATA' or row['account'] != account or row['symbol'] != symbol:
            continue
        if row['timeframe'] not in ('M5','M15','M30'):
            continue
        if not row['forecast_id']:
            return None
        forecasts.setdefault(row['forecast_id'], row['pc_time'])
    return sum(pc[:10] == pc_date for pc in forecasts.values()), len(forecasts)

def pc_window(pc_now, sv_now):
    pc_midnight = pc_now.replace(hour=0, minute=0, second=0, microsecond=0)
    start = pc_midnight - (pc_now - sv_now)
    return start, start + timedelta(days=1)

def history(deals, active, symbol, linked, start, end, digits=2):
    # Only positions linked to new-record forecasts, independent of magic changes.
    ids = {d['id'] for d in deals if d['id'] and d['symbol'] == symbol and
           d['id'] in linked and d['entry'] == 'IN'}
    groups = {i: dict(opened=0.0, closed=0.0, net=0.0, last=None, ambiguous=False) for i in ids}
    for d in deals:
        if d['id'] not in groups: continue
        p = groups[d['id']]
        p['net'] += d['profit'] + d['commission'] + d['swap'] + d['fee']
        if d['type'] not in ('BUY', 'SELL'): continue
        if d['entry'] == 'IN': p['opened'] += d['volume']
        elif d['entry'] in ('OUT', 'OUT_BY'):
            p['closed'] += d['volume']
            if p['last'] is None or d['time'] > p['last']: p['last'] = d['time']
        elif d['entry'] == 'INOUT': p['ambiguous'] = True
    def aggregate(today_only):
        count = win = loss = be = 0
        net = 0.0
        for i, p in groups.items():
            if p['ambiguous'] or i in active or p['opened'] <= 0 or p['last'] is None or p['closed'] + 1e-8 < p['opened']:
                continue
            if today_only and not start <= p['last'] < end: continue
            amount = round(p['net'], digits)
            count += 1
            win += amount > 0
            loss += amount < 0
            be += amount == 0
            net += amount
        return count, win, loss, be, round(net, digits)
    return aggregate(True), aggregate(False)

def deal(id, entry, time, *, magic=100, symbol='XAU', volume=1, profit=0, commission=0, swap=0, fee=0, type='BUY'):
    return dict(id=id, entry=entry, time=datetime.fromisoformat(time), magic=magic, symbol=symbol,
                volume=volume, profit=profit, commission=commission, swap=swap, fee=fee, type=type)

csvtext = """pc_time,event,account,symbol,timeframe,forecast_id
2026.12.07 23:59:00,FORECAST_DATA,1,XAU,M5,one
2026.12.08 00:01:00,FORECAST_DATA,1,XAU,M15,two
2026.12.08 10:00:00,FORECAST_DATA,1,XAU,M30,three
2026.12.08 10:00:00,FORECAST_DATA,1,XAU,M30,three
2026.12.08 10:00:00,REFUSED,1,XAU,M5,four
2026.12.08 10:00:00,FORECAST_DATA,1,XAU,H4,five
2026.12.08 10:00:00,FORECAST_DATA,2,XAU,M5,six
"""
check('signal uses PC date, account and new unique forecast IDs', signals(csvtext, '2026.12.08'), (2, 3))
check('signal prior PC day', signals(csvtext, '2026.12.07'), (1, 3))

start,end=pc_window(datetime(2026,12,8,12,0), datetime(2026,12,8,6,0))
check('local midnight is previous UTC day 18:00', start, datetime(2026,12,7,18))
check('next local midnight', end, datetime(2026,12,8,18))
start2,end2=pc_window(datetime(2026,12,8,12),datetime(2026,12,8,17))
check('negative-offset local midnight', start2, datetime(2026,12,8,5))
D = [
    # A win at local 00:00, with a manual close and both-side charges.
    deal(1,'IN','2026-12-07 17:00',commission=-0.5),
    deal(1,'OUT','2026-12-07 18:00',magic=0,profit=11,commission=-0.5,swap=-1,fee=-1),
    # Yesterday: loss, must be excluded from today but included in all.
    deal(2,'IN','2026-12-07 10:00',magic=101),
    deal(2,'OUT','2026-12-07 17:59:59',magic=0,profit=-4),
    # A partially closed position still open: not a closed trade.
    deal(3,'IN','2026-12-08 01:00',magic=102),
    deal(3,'OUT','2026-12-08 02:00',magic=0,volume=.5,profit=3),
    # Closed in multiple parts: final close in the next local day.
    deal(4,'IN','2026-12-07 16:00'),
    deal(4,'OUT','2026-12-08 10:00',volume=.5,profit=1),
    deal(4,'OUT','2026-12-08 18:00',volume=.5,profit=1),
    # Exactly break-even after a cost.
    deal(5,'IN','2026-12-08 02:00',commission=-1),
    deal(5,'OUT','2026-12-08 03:00',profit=1),
    # Other symbol, other EA, and unpaired archived exit are excluded.
    deal(6,'IN','2026-12-08 02:00',symbol='EUR'), deal(6,'OUT','2026-12-08 03:00',symbol='EUR',profit=100),
    deal(7,'IN','2026-12-08 02:00',magic=999), deal(7,'OUT','2026-12-08 03:00',magic=0,profit=100),
    deal(8,'OUT','2026-12-08 03:00',magic=100,profit=100),
]
today, all_time = history(D, {3}, 'XAU', {1,2,3,4,5}, start, end)
check('today closed trades, net includes entry and exit costs', today, (2, 1, 0, 1, 8.0))
check('all closed trades include prior and next local day', all_time, (4, 2, 1, 1, 6.0))
check('partial open is excluded regardless of reported volume', history(D, {3, 4}, 'XAU', {1,2,3,4,5}, start, end)[1], (3, 1, 1, 1, 4.0))
check('linked older position counts even after magic changes', history(D,set(),'XAU',{7},start,end)[0], (1,1,0,0,100.0))
check('unlinked earlier trade is excluded', history(D,set(),'XAU',set(),start,end)[1], (0,0,0,0,0.0))
check('local midnight exclusive end', history(D, set(), 'XAU', {1,2,3,4,5}, start, end)[0], (2, 1, 0, 1, 8.0))
D2 = [deal(9,'IN','2026-12-08 01:00'),deal(9,'OUT','2026-12-08 02:00',profit=-.004)]
check('rounded account currency break-even', history(D2,set(),'XAU',{d['id'] for d in D2},start,end)[0], (1,0,0,1,0.0))
D2 = [deal(10,'IN','2026-12-08 01:00'),deal(10,'INOUT','2026-12-08 02:00',profit=4)]
check('ambiguous reversal is not misclassified', history(D2,set(),'XAU',{d['id'] for d in D2},start,end)[1], (0,0,0,0,0.0))
source=Path('Modules/TradeHistory.mqh').read_text(); clock=Path('Modules/MarketClock.mqh').read_text(); app=Path('AUTOBOT.mq5').read_text()
check('clock uses PC and estimated server time', 'datetime pcNow = TimeLocal();' in clock and 'datetime svNow = TimeTradeServer();' in clock, True)
check('clock fails closed when not connected', 'TERMINAL_CONNECTED' in clock, True)
check('only fully closed matching positions are counted', 'p[i].openNow' in source and 'p[i].closed + 0.00000001 < p[i].opened' in source, True)
check('both opening and closing deal costs counted', all(x in source for x in ('DEAL_PROFIT','DEAL_SWAP','DEAL_COMMISSION','DEAL_FEE')), True)
check('currency and currency digits are read from account', 'ACCOUNT_CURRENCY_DIGITS' in source and 'ACCOUNT_CURRENCY)' in source, True)
check('unavailable data prints placeholders', '| T:-- | W:-- | L:-- | BE:-- | P/L:--' in source, True)
check('secondary panel states signal-history scope', 'S/trades: linked new records and available history' in app, True)
check('history section is appended after plan', app.index('rows2hdr(r2, c2, n2);') < app.index('T R A D I N G  H I S T O R Y'), True)
print('\nRESULT: %d/%d checks PASS' % (passed, passed + failed))
raise SystemExit(1 if failed else 0)
