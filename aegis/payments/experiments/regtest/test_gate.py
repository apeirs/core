"""Offline controls for the two payment decisions and the recorded adapter."""
from copy import deepcopy
from pathlib import Path
import json
import unittest
from bitcoin.core import CTransaction, CMutableTransaction
from bitcoin.core.script import CScript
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
        self.prev = {CTransaction.deserialize(funding).GetTxid(): funding}

    def assess(self, **changes):
        args = dict(instruction=self.intent, descriptor=self.desc,
                    previous=self.prev, unsigned=self.approved)
        return pre_sign(**{**args, **changes})

    def deny(self, reason, **changes):
        result = self.assess(**changes)
        self.assertEqual((result.status, result.reason, result.approved),
                         ('reject', reason, None))

    def mutable(self):
        return CMutableTransaction.from_tx(CTransaction.deserialize(self.approved))

    def test_equality_and_order(self):
        for name in ['one.json', 'fixture.json', 'three.json']:
            self.select(name)
            d = self.assess()
            self.assertEqual((d.status, d.fee, d.debit, d.approved),
                             ('match', 1000, 51000, self.approved))
            tx = post_sign(d.approved, self.prev, self.signed)
            self.assertEqual(tx.GetTxid()[::-1].hex(), self.r['txid'])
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
        tx.vout[1].nValue -= 51
        tx.vout[0].nValue += 50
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
        for field, value, reason in [('nVersion',1,'version'),('nLockTime',1,'locktime')]:
            tx = self.mutable()
            setattr(tx, field, value)
            self.deny(reason, unsigned=tx.serialize())
        for i in range(2):
            tx = self.mutable()
            tx.vin[i].nSequence -= 1
            self.deny('sequence', unsigned=tx.serialize())
            tx = self.mutable()
            tx.vout[i].scriptPubKey = CScript(flip(tx.vout[i].scriptPubKey,-1))
            self.deny(['change ownership','recipient or amount'][i],unsigned=tx.serialize())
        tx = self.mutable()
        tx.vin[1] = tx.vin[0]
        self.deny('duplicate input', unsigned=tx.serialize())
        tx = self.mutable()
        tx.vin[0].scriptSig = CScript([1])
        self.deny('scriptSig', unsigned=tx.serialize())
        tx = self.mutable()
        tx.vout[0].nValue += 1001
        self.deny('fee cap', unsigned=tx.serialize())
        tx.vout[0].nValue = 0
        self.deny('output amount', unsigned=tx.serialize())
        tx.vout.pop()
        self.deny('shape', unsigned=tx.serialize())
        self.deny('witness in proposal', unsigned=self.signed)
        self.deny('malformed transaction',unsigned=self.approved+b'x')

    def test_proposal_evidence(self):
        tx = self.mutable()
        tx.vout[1].scriptPubKey = CScript(flip(tx.vout[1].scriptPubKey,-1))
        self.deny('recipient or amount', unsigned=tx.serialize(), previous={})
        self.assertEqual(self.assess(instruction=None, unsigned=tx.serialize()).status, 'hold')
        self.deny('transaction size', unsigned=b'')
        self.deny('transaction size', unsigned=bytearray(self.approved))
        self.deny('account path', instruction={**self.intent, 'change_index':True})
        self.deny('recipient script', instruction={**self.intent,
                  'recipient_script':tx.vout[0].scriptPubKey.hex()})
        with self.assertRaisesRegex(ValueError, 'approval mismatch'):
            post_sign(self.approved, self.prev, flip(self.signed,-1))

    def test_adapter_paths(self):
        self.select('three.json')
        # Substitute a different internal child in a host acknowledgement only.
        from trezorlib import messages as m, protobuf
        import io
        from adapter import unpack
        records = self.r['packets']
        for j,(sender,raw) in enumerate(records):
            if sender != 'host' or not raw.startswith('3f23230016'):
                continue
            n = int(raw[10:18],16)
            if n <= 55:
                continue
            (_,body), = unpack(records[j:j+2])
            ack = protobuf.load_message(io.BytesIO(body),m.TxAck)
            if ack.tx.inputs and ack.tx.inputs[0].address_n == BASE+[1,0]:
                ack.tx.inputs[0].address_n[-1] = 1
                out = io.BytesIO()
                protobuf.dump_message(out,ack)
                b = out.getvalue()
                self.assertEqual(len(b), n)
                records[j][1] = raw[:18]+b[:55].hex()
                records[j+1][1] = '3f'+b[55:].ljust(63,bytes(1)).hex()
                with self.assertRaisesRegex(ValueError,'input path or value'):
                    check(self.r)
                return
        self.fail('missing prior-change acknowledgement')

    def test_mismatches(self):
        self.select('three.json')
        tx = CTransaction.deserialize(self.signed)
        for field in [item.serialize() for item in (*tx.vin,*tx.vout)]:
            with self.assertRaisesRegex(ValueError,'approval mismatch'):
                post_sign(self.approved,self.prev,self.signed.replace(field,flip(field,0)))
        for i,w in enumerate(tx.wit.vtxinwit):
            sig,key = w.scriptWitness.stack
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

    def test_incomplete(self):
        self.r['packets'].pop()
        with self.assertRaises(ValueError):
            check(self.r)


if __name__ == '__main__':
    unittest.main()
