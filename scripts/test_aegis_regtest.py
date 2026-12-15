"""Run real payment policy functions under the existing stdlib-only CI test command."""
import importlib.util
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
SPEC = importlib.util.spec_from_file_location(
    'aegis_policy', ROOT / 'aegis/payments/experiments/regtest/policy.py')
policy = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(policy)


class PaymentPolicy(unittest.TestCase):
    def test_no_bytes_on_refusal(self):
        for status in ('hold', 'reject'):
            with self.assertRaises(ValueError):
                policy.Decision(status, 'blocked', b'proposal')
            with self.assertRaises(ValueError):
                policy.Decision(status, 'blocked').before_sign(b'proposal')
        with self.assertRaises(ValueError):
            policy.Decision('match', 'empty')
        match = policy.Decision('match', 'checked', b'approved')
        self.assertEqual(match.before_sign(b'approved'), b'approved')
        with self.assertRaises(ValueError):
            match.before_sign(b'changed')

    def test_change_is_identified_by_script(self):
        intent = dict(amount=37)
        pay, back = (b'pay', 37), (b'own', 53)
        for outputs in [(pay,back), (back,pay)]:
            self.assertEqual(policy.check_outputs(intent, outputs, b'pay', b'own'), 53)
        for outs in [(pay,(b'other',53)), ((b'other',37),back), ((b'pay',38),back),
                     (pay,pay), (pay,back,back), (pay,(b'own',0))]:
            with self.assertRaises(ValueError):
                policy.check_outputs(intent, outs, b'pay', b'own')

    def test_independent_inclusive_caps(self):
        intent = dict(amount=37, fee_cap=10, debit_cap=47)
        self.assertEqual(policy.check_totals(intent, 100, 53), (10,47))
        for change in [dict(fee_cap=9), dict(debit_cap=46)]:
            with self.assertRaises(ValueError):
                policy.check_totals({**intent, **change}, 100, 53)
        with self.assertRaises(ValueError):
            policy.check_totals(intent, 89, 53)
