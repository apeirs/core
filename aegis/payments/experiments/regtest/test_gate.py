"""Offline controls for the two payment decisions and the recorded adapter."""
from copy import deepcopy
from pathlib import Path
import json
import unittest
from embit.transaction import Transaction
from embit.script import Script
from adapter import check
from verify import BASE, descriptors, pre_sign, post_sign


def load(name):
    return json.loads(Path(__file__).with_name(name).read_text())


def flip(data, idx):
    b = bytearray(data)
    b[idx] ^= 1
    return bytes(b)


class Gate(unittest.TestCase):
    def setUp(self):
        self.select('fixture.json')

    def select(self, name):
        self.r = load(name)
        self.intent = self.r['instruction']
        self.desc = self.r['descriptor']
        self.signed = bytes.fromhex(self.r['signed'])
        self.approved = bytes.fromhex(self.r['approved'])
        funding = bytes.fromhex(self.r['funding'])
        self.prev = {Transaction.parse(funding).hash(): funding}

    def assess(self, **changes):
        args = dict(instruction=self.intent, descriptor=self.desc,
                    previous=self.prev, unsigned=self.approved)
        return pre_sign(**{**args, **changes})

    def deny(self, reason, **changes):
        result = self.assess(**changes)
        self.assertEqual((result.status, result.reason, result.approved),
                         ('reject', reason, None))

    def mutable(self):
        return Transaction.parse(self.approved)

    def test_equality_and_order(self):
        for name in ['one.json', 'fixture.json', 'three.json']:
            self.select(name)
            d = self.assess()
            self.assertEqual((d.status, d.fee, d.debit, d.approved),
                             ('match', 1000, 51000, self.approved))
            tx = post_sign(d.approved, self.prev, self.signed)
            self.assertEqual(tx.txid().hex(), self.r['txid'])
            other = self.mutable()
            other.vout.reverse()
            self.assertEqual(self.assess(unsigned=other.serialize()).approved, other.serialize())
            with self.assertRaisesRegex(ValueError, 'approval mismatch'):
                post_sign(other.serialize(), self.prev, self.signed)

    def test_missing(self):
        for kwargs in [dict(instruction=None),dict(descriptor=None),dict(previous={}),
                       dict(instruction={k:v for k,v in self.intent.items() if k != 'fee_cap'})]:
            d = self.assess(**kwargs)
            self.assertEqual((d.status,d.approved), ('hold',None))

    def test_policy(self):
        for field, value, reason in [
            ('network','unknown','network'), ('amount',50001,'recipient or amount'),
            ('recipient_script','0014'+'ab'*20,'recipient or amount'),
            ('recipient_script','01','recipient script'), ('change_index',7,'change ownership'),
            ('fee_cap',999,'fee cap'), ('debit_cap',50999,'debit cap'),
            ('amount',True,'amount'), ('fee_cap',-1,'fee_cap'),
            ('debit_cap',2**64,'debit_cap'), ('change_index',2**31,'account path')]:
            with self.subTest(field=field):
                self.deny(reason, instruction={**self.intent,field:value})
        # Valid alternative instructions and proposals must not depend on fixture amounts.
        tx = self.mutable()
        tx.vout[1].value -= 51
        tx.vout[0].value += 50
        d = self.assess(unsigned=tx.serialize(),
                        instruction={**self.intent,'amount':49949,'fee_cap':1001})
        self.assertEqual((d.status,d.fee,d.debit), ('match',1001,50950))

    def test_descriptor(self):
        self.deny('account descriptor',descriptor=self.desc[::-1])
        self.deny('account descriptor',descriptor=[self.desc[0][:-1], self.desc[1]])
        self.deny('account encoding',instruction={**self.intent,'account':'invalid'},
                  descriptor=descriptors('invalid'))
        other = load('one.json')
        self.deny('change ownership', instruction={**self.intent,'account':other['account']},
                  descriptor=other['descriptor'])
        with self.assertRaisesRegex(ValueError,'metadata'):
            check({**self.r,'account':'invalid'})

    def test_paths(self):
        self.select('three.json')
        self.assertEqual([v['path'][3:] for v in self.intent['inputs']],[[0,7],[1,0],[0,3]])
        for i, suffix, reason in [(0,[0,0],'input ownership'),(1,[0,1],'input ownership'),
                                   (2,[0,2],'input ownership'),(0,[2,7],'account path'),
                                   (1,[1,1],'reused input as change')]:
            intent = deepcopy(self.intent)
            intent['inputs'][i]['path'] = BASE+suffix
            self.deny(reason, instruction=intent)
        for field, v in [('vout',0),('txid','00'*32)]:
            intent = deepcopy(self.intent)
            intent['inputs'][0][field] = v
            self.deny('outpoint', instruction=intent)

    def test_unsigned(self):
        for field, value, reason in [('version',1,'version'),('locktime',1,'locktime')]:
            tx = self.mutable()
            setattr(tx, field, value)
            self.deny(reason, unsigned=tx.serialize())
        for i in range(2):
            tx = self.mutable()
            tx.vin[i].sequence -= 1
            self.deny('sequence', unsigned=tx.serialize())
            tx = self.mutable()
            tx.vout[i].script_pubkey = Script(flip(tx.vout[i].script_pubkey.data,-1))
            self.deny(['change ownership','recipient or amount'][i],unsigned=tx.serialize())
        tx = self.mutable()
        tx.vin[1] = tx.vin[0]
        self.deny('duplicate input', unsigned=tx.serialize())
        tx = self.mutable()
        tx.vin[0].script_sig = Script(bytes([1]))
        self.deny('scriptSig', unsigned=tx.serialize())
        tx = self.mutable()
        tx.vout[0].value += 1001
        self.deny('fee cap', unsigned=tx.serialize())
        tx.vout[0].value = 0
        self.deny('output amount', unsigned=tx.serialize())
        tx.vout.pop()
        self.deny('shape', unsigned=tx.serialize())
        self.deny('witness in proposal', unsigned=self.signed)
        self.deny('malformed transaction',unsigned=self.approved+b'x')

    def test_proposal_evidence(self):
        tx = self.mutable()
        tx.vout[1].script_pubkey = Script(flip(tx.vout[1].script_pubkey.data,-1))
        self.deny('recipient or amount', unsigned=tx.serialize(), previous={})
        self.assertEqual(self.assess(instruction=None, unsigned=tx.serialize()).status, 'hold')
        self.deny('transaction size', unsigned=b'')
        self.deny('transaction size', unsigned=bytearray(self.approved))
        self.deny('account path', instruction={**self.intent, 'change_index':True})
        self.deny('recipient script', instruction={**self.intent,
                  'recipient_script':tx.vout[0].script_pubkey.data.hex()})
        with self.assertRaisesRegex(ValueError, 'approval mismatch'):
            post_sign(self.approved, self.prev, flip(self.signed,-1))

    def test_adapter_paths(self):
        self.select('three.json')
        # Substitute a different internal child in a host acknowledgement only.
        # address_n (field 1) = 84'/1'/0'/1/0 versus 84'/1'/0'/1/1, as hand-encoded varints.
        account = '08d480808008' '088180808008' '088080808008'
        old, new = account+'0801'+'0800', account+'0801'+'0801'
        for pair in self.r['packets']:
            if pair[0] == 'host' and old in pair[1]:
                pair[1] = pair[1].replace(old,new)
                with self.assertRaisesRegex(ValueError,'acknowledgement mismatch'):
                    check(self.r)
                return
        self.fail('missing prior-change acknowledgement')

    def test_mismatches(self):
        self.select('three.json')
        tx = Transaction.parse(self.signed)
        for field in [item.serialize() for item in (*tx.vin,*tx.vout)]:
            with self.assertRaisesRegex(ValueError,'approval mismatch'):
                post_sign(self.approved,self.prev,self.signed.replace(field,flip(field,0)))
        for i,w in enumerate(tx.vin):
            sig,key = w.witness.items
            for data,idx,reason in [(sig,-1,'signature scope'),(key,-1,'funding script'),
                                    (sig,-2,f'invalid signature {i}')]:
                with self.subTest(i=i,reason=reason), self.assertRaisesRegex(ValueError,reason):
                    post_sign(self.approved,self.prev,self.signed.replace(data,flip(data,idx)))
        with self.assertRaisesRegex(ValueError, 'witness count'):
            post_sign(self.approved,self.prev,self.approved)

    def test_previous(self):
        (h,raw), = self.prev.items()
        changed = {h:flip(raw,-1)}
        self.deny('previous transaction hash', previous=changed)
        with self.assertRaisesRegex(ValueError,'previous transaction hash'):
            post_sign(self.approved,changed,self.signed)
        with self.assertRaisesRegex(ValueError,'missing funding'):
            post_sign(self.approved,{},self.signed)

    def test_altered_reply(self):
        for pair in self.r['packets']:
            raw = bytes.fromhex(pair[1])
            if pair[0] == 'host' and raw[:5] == b'?##\x00\x16':
                pair[1] = flip(raw, 12).hex()
                with self.assertRaisesRegex(ValueError, 'acknowledgement mismatch'):
                    check(self.r)
                return
        self.fail('fixture has no TxAck')

    def test_device_framing(self):
        # A device packet without the ?## magic must stop the trezorlib replay.
        for pair in self.r['packets']:
            if pair[0] == 'device':
                pair[1] = '00' + pair[1][2:]
                with self.assertRaisesRegex(ValueError, 'session replay'):
                    check(self.r)
                return
        self.fail('fixture has no device packet')

    def test_altered_device_signature(self):
        # Flip one bit of a recorded device signature. The replayed session must not agree.
        sig = Transaction.parse(self.signed).vin[0].witness.items[0][:-1]
        part = sig[8:16].hex()
        for pair in self.r['packets']:
            if pair[0] == 'device' and part in pair[1]:
                pair[1] = pair[1].replace(part, flip(sig[8:16], 0).hex())
                with self.assertRaisesRegex(ValueError, 'wire'):
                    check(self.r)
                return
        self.fail('fixture has no device signature')

    def test_incomplete(self):
        self.r['packets'].pop()
        with self.assertRaises(ValueError):
            check(self.r)

    def test_sign_requires_matching_decision(self):
        from adapter import sign
        from policy import Decision

        called = False

        def forbidden_call(*_args):
            nonlocal called
            called = True
            raise AssertionError('call must not run when Decision gate refuses')

        funding = bytes.fromhex(self.r['funding'])
        match_decision = self.assess()
        for bad_decision, cand in [
            (self.approved, self.approved),
            (Decision('hold', 'missing evidence'), self.approved),
            (Decision('reject', 'policy violation'), self.approved),
            (match_decision, flip(self.approved, -1)),
        ]:
            with self.assertRaises(ValueError):
                sign(forbidden_call, bad_decision, cand, funding, self.intent)
        self.assertFalse(called)


if __name__ == '__main__':
    unittest.main()
