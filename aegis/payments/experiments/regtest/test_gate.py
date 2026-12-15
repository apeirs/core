"""Negative controls against the exact gate called before payment submission."""
from verify import CTransaction, verify, check
from pathlib import Path
from copy import deepcopy
import json
import unittest


class Gate(unittest.TestCase):
    def setUp(self):
        self.r = json.loads(Path(__file__).with_name('fixture.json').read_text())
        self.signed = bytes.fromhex(self.r['signed'])
        self.approved = bytes.fromhex(self.r['approved'])
        funding = bytes.fromhex(self.r['funding'])
        self.prev = {CTransaction.deserialize(funding).GetTxid():funding}

    def test_approved(self):
        self.assertEqual(verify(self.approved,self.signed,self.prev).GetTxid()[::-1].hex(),
                         self.r['txid'])

    def test_mismatches(self):
        tx = CTransaction.deserialize(self.signed)
        for field in [tx.vout[0].serialize(), tx.vout[1].serialize(),
                      tx.vin[0].serialize(), tx.vin[1].serialize()]:
            with self.assertRaisesRegex(ValueError, 'approval mismatch'):
                verify(self.approved,self.signed.replace(field,flip(field,0)),self.prev)
        for i,w in enumerate(tx.wit.vtxinwit):
            sig,key = w.scriptWitness.stack
            for data,idx,reason in [(sig,-1,'signature scope'),(key,-1,'funding script'),
                                    (sig,-2,f'invalid signature {i}')]:
                with self.subTest(i=i,reason=reason), self.assertRaisesRegex(ValueError,reason):
                    verify(self.approved,self.signed.replace(data,flip(data,idx)),self.prev)

    def test_previous(self):
        (h,raw), = self.prev.items()
        with self.assertRaisesRegex(ValueError,'previous transaction hash'):
            verify(self.approved,self.signed,{h:flip(raw,-1)})

    def test_incomplete(self):
        r = deepcopy(self.r)
        r['packets'].pop()
        with self.assertRaises(ValueError):
            check(r)


def flip(data,idx):
    b = bytearray(data)
    b[idx] ^= 1
    return bytes(b)


if __name__ == '__main__':
    unittest.main()
