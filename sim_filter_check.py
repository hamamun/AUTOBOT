#!/usr/bin/env python3
"""Behavioral model of trade filters; not an MT5 or broker integration test."""
from pathlib import Path

passed = failed = 0

def check(name, got, want):
    global passed, failed
    if got == want:
        passed += 1
        print('PASS', name)
    else:
        failed += 1
        print('FAIL', name, 'got:', repr(got), 'want:', repr(want))

class Broker:
    def __init__(self):
        self.orders = {}  # ticket: symbol, magic
        self.positions = {}  # position identifier: magic
        self.history = {}  # ticket: state, position id
        self.active_position = {}  # partially filled active order -> position identifier
        self.reject_delete = False
        self.fill_on_delete = False
        self.next = 10
    def pending(self, magic, symbol='XAU'):
        self.next += 1
        self.orders[self.next] = (symbol, magic)
        return self.next
    def delete(self, ticket):
        symbol, magic = self.orders[ticket]
        if self.fill_on_delete:
            del self.orders[ticket]
            self.positions[900] = magic
            self.history[ticket] = ('FILLED', 900)
            return False
        if self.reject_delete:
            return False
        del self.orders[ticket]
        self.history[ticket] = ('CANCELED', 0)
        return True

class Hands:
    def __init__(self, slot, db, broker):
        self.slot, self.db, self.broker = slot, db, broker
        self.magic = 100 + slot
        self.symbol = 'XAU'
        self.tf, self.score = 0, 1
        self.born, self.votes, self.branch, self.live = 1000, 4, 'ALT', True
        self.pending_ticket = 0
        self.position = 0
        self.trigged = False
        self.tries = 0
        self.events = []
        self.noticed = None
    def key(self, suffix):
        return (self.magic, suffix)
    def configure(self, tf, score):
        if not 1 <= score <= 5:
            return False
        old_tf = self.db.get(self.key('tf'), 0)
        old_score = self.db.get(self.key('score'), 1)
        self.tf, self.score = tf, score
        if (old_tf, old_score) != (tf, score):
            self.db[self.key('cancel')] = 1
        self.db[self.key('tf')] = tf
        self.db[self.key('score')] = score
        return True
    def cancel_pending(self):
        if self.key('cancel') not in self.db:
            return True
        waiting = False
        for ticket, (symbol, magic) in list(self.broker.orders.items()):
            if symbol != self.symbol or magic != self.magic:
                continue
            if ticket == self.pending_ticket and ticket in self.broker.active_position:
                posid = self.broker.active_position[ticket]
                if posid in self.broker.positions:
                    self.position = posid
                    self.trigged = True
            if self.live and self.branch == 'ALT':
                self.db[self.key('skip')] = self.born
            if self.broker.delete(ticket):
                self.events.append('pending canceled')
            else:
                waiting = True
                self.events.append('cancel failed')
        if self.pending_ticket and self.pending_ticket not in self.broker.orders:
            if self.pending_ticket not in self.broker.history:
                return False
            state, posid = self.broker.history[self.pending_ticket]
            if state in ('FILLED', 'PARTIAL') or posid:
                if posid not in self.broker.positions:
                    return False
                self.position = posid
                self.trigged = True
                self.events.append('pending filled')
            elif state not in ('CANCELED', 'EXPIRED', 'REJECTED'):
                return False
            if self.live and self.branch == 'ALT':
                self.db[self.key('skip')] = self.born
            self.pending_ticket = 0
        if waiting:
            return False
        del self.db[self.key('cancel')]
        return True
    def open_for(self):
        if self.tf == self.slot + 1:
            why = 'tf'
        elif self.votes <= self.score:
            why = 'score'
        elif self.db.get(self.key('skip')) == self.born:
            why = 'canceled'
        else:
            self.tries += 1
            return 'opened'
        notice = (self.born, why)
        if self.noticed != notice:
            self.events.append('blocked ' + why)
            self.noticed = notice
        return 'blocked ' + why

# All scores and timeframes: filter rules independently and in combination.
for blocked in range(1, 6):
    for votes in range(1, 6):
        h = Hands(0, {}, Broker()); h.configure(0, blocked); h.votes = votes
        check('score %d blocks %d iff <= threshold' % (blocked, votes),
              h.open_for(), 'blocked score' if votes <= blocked else 'opened')
for choice in range(4):
    for slot in range(3):
        h = Hands(slot, {}, Broker()); h.configure(choice, 1)
        check('timeframe selection %d / slot %d' % (choice, slot),
              h.open_for(), 'blocked tf' if choice == slot + 1 else 'opened')
h = Hands(0, {}, Broker()); check('reject invalid score 0', h.configure(0, 0), False)
check('reject invalid score 6', h.configure(0, 6), False)
h.configure(1, 5); check('both filters block', h.open_for(), 'blocked tf')
h.open_for(); check('blocked event once per forecast and reason', h.events, ['blocked tf'])
check('blocked attempt consumes no order attempt', h.tries, 0)

# First install at default: do not silently cancel an existing pending.
db = {}; fb = Broker(); h = Hands(0, db, fb); h.pending_ticket = fb.pending(h.magic)
h.configure(0, 1)
check('default is not a change', h.cancel_pending(), True)
check('default preserves pending', h.pending_ticket in fb.orders, True)
# One filter change clears all three EA timeframes, but not foreign orders/positions.
hs = [Hands(i, db, fb) for i in range(3)]
hs[0].pending_ticket = h.pending_ticket
for q in hs[1:]: q.pending_ticket = fb.pending(q.magic)
foreign = fb.pending(999); other_symbol = fb.pending(hs[0].magic, 'EUR')
fb.positions[800] = hs[1].magic
for q in hs: q.configure(1, 1)
for q in hs: check('filter change cancellation slot %d' % q.slot, q.cancel_pending(), True)
check('all three owned pending orders canceled', len([x for x in fb.orders.values() if x[0] == 'XAU' and x[1] in (100,101,102)]), 0)
check('foreign and other symbol pending untouched', (foreign in fb.orders, other_symbol in fb.orders), (True, True))
check('open position not touched', fb.positions, {800: 101})
# Not just blocked timeframes: no cleared forecast is immediately re-placed.
check('canceled forecast remains suppressed on allowed timeframe', hs[1].open_for(), 'blocked canceled')
hs[1].born = 2000
check('new forecast may open on allowed timeframe', hs[1].open_for(), 'opened')
# Failed delete persists over restart; no duplicate open, then retry.
db = {}; fb = Broker(); h = Hands(0, db, fb); h.configure(0, 1)
h.pending_ticket = fb.pending(h.magic); fb.reject_delete = True; h.configure(0, 2)
check('rejected deletion pauses', h.cancel_pending(), False)
check('rejected order remains', h.pending_ticket in fb.orders, True)
check('cancel marker persists', db.get(h.key('cancel')), 1)
restored = Hands(0, db, fb); restored.pending_ticket = h.pending_ticket; restored.configure(0, 2)
check('marker survives reinit', restored.cancel_pending(), False)
fb.reject_delete = False
check('retry succeeds', restored.cancel_pending(), True)
check('retry removes marker', restored.key('cancel') in db, False)
check('retry will not recreate forecast', restored.open_for(), 'blocked canceled')
# Race: failed cancellation because the order filled; adopt, not cancel/close position.
db = {}; fb = Broker(); h = Hands(0, db, fb); h.configure(0, 1)
h.pending_ticket = fb.pending(h.magic); h.configure(0, 2); fb.fill_on_delete = True
check('race starts retry', h.cancel_pending(), False)
check('race adopts position and marks triggered', (h.position, h.trigged), (900, True))
check('race leaves position open', 900 in fb.positions, True)
check('race marker resolved next pass', h.cancel_pending(), True)
# A partial position remains managed even while its remaining order is rejected.
db = {}; fb = Broker(); h = Hands(0, db, fb); h.configure(0, 1)
h.pending_ticket = fb.pending(h.magic); h.configure(0, 2)
fb.active_position[h.pending_ticket] = 902; fb.positions[902] = h.magic; fb.reject_delete = True
check('partial pending rejection keeps retrying', h.cancel_pending(), False)
check('partial open position adopted despite rejection', (h.position, h.trigged, 902 in fb.positions), (902, True, True))
# A vanished order is not assumed cancelled while broker history is missing.
db = {}; fb = Broker(); h = Hands(0, db, fb); h.configure(0, 1)
h.pending_ticket = fb.pending(h.magic); h.configure(0, 2); del fb.orders[h.pending_ticket]
check('missing history waits and retains marker', (h.cancel_pending(), h.key('cancel') in db), (False, True))
# A partially filled order whose remainder was canceled must adopt the position.
db = {}; fb = Broker(); h = Hands(0, db, fb); h.configure(0, 1)
h.pending_ticket = fb.pending(h.magic); h.configure(0, 2)
del fb.orders[h.pending_ticket]; fb.history[h.pending_ticket] = ('CANCELED', 901); fb.positions[901] = h.magic
check('partial fill resolves', h.cancel_pending(), True)
check('partial position adopted', (h.position, h.trigged), (901, True))

src = Path('Modules/Hands.mqh').read_text(); app = Path('AUTOBOT.mq5').read_text()
check('MQL filters new orders before attempt counter', src.index('if(!FilterAllows(dec)) return;') < src.index('tries++;'), True)
check('MQL requires actual server delete retcode', 'sent && ret == TRADE_RETCODE_DONE && !OrderSelect(t)' in src, True)
check('MQL retains cancellation marker until successful', 'GlobalVariableDel(cancelKey)' in src and 'if(waiting) return(false);' in src, True)
check('MQL uses position identifier for cancellation races', 'POSITION_IDENTIFIER) != filledId' in src, True)
check('MQL validates score range', 'InpBlockScore < 1 || InpBlockScore > 5' in app, True)
print('\nRESULT: %d/%d checks PASS' % (passed, passed + failed))
raise SystemExit(1 if failed else 0)
