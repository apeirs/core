"""G0 companion for the Aegis regtest harness. Runs without third-party imports."""
import ast
from hashlib import sha256
import importlib.util
from pathlib import Path
import sys
import tomllib
import unittest

ROOT = Path(__file__).resolve().parents[1]
HERE = ROOT / 'aegis/payments/experiments/regtest'
SPEC = importlib.util.spec_from_file_location('dependency',HERE / 'dependency.py')
dep = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(dep)


def imports(src):
    names = set()
    for node in ast.walk(ast.parse(src)):
        if isinstance(node,ast.Import):
            names.update(alias.name.split('.')[0] for alias in node.names)
        elif isinstance(node,ast.ImportFrom) and node.module:
            names.add(node.module.split('.')[0])
    return names


class PythonDependencies(unittest.TestCase):
    def test_reviewed_manifest_and_imports(self):
        allow = tomllib.loads((ROOT/'deny.toml').read_text())['licenses']['allow']
        lock = (HERE/'requirements.txt').read_text()
        dep.check_manifest(lock,allow)
        self.assertEqual({HERE/'requirements.txt'},set(HERE.rglob('*requirements*.txt')))
        modules = {f.stem for f in HERE.glob('*.py')}
        allowed = sys.stdlib_module_names | modules | {'embit'}
        for file in HERE.rglob('*.py'):
            self.assertFalse(imports(file.read_text()) - allowed,file.name)
        for extra in ['trezor==0.20.2','python-bitcoinlib==0.12.2','-r other.txt']:
            with self.assertRaises(ValueError):
                dep.check_manifest(lock+extra+'\n',allow)
        with self.assertRaises(ValueError):
            dep.check_manifest(lock,[])
        self.assertEqual(imports('import trezorlib as x\nfrom bitcoin.core import y') - allowed,
                         {'trezorlib','bitcoin'})

    def test_unapproved_transitive_and_notice(self):
        from unittest.mock import patch
        meta = b'Name: embit\nVersion: 0.8.0\n'
        with patch.object(dep,'LICENSE',sha256(b'test').hexdigest()):
            dep.check_metadata(meta,b'test')
            with self.assertRaises(ValueError):
                dep.check_metadata(meta+b'Requires-Dist: another\n',b'test')
            with self.assertRaises(ValueError):
                dep.check_metadata(meta,b'changed')
