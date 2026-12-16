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


# Constitution §3.1 exception: only these harness files may import trezorlib.
TREZOR_USERS = {'adapter.py', 'emulator.py'}


class Dist:
    def __init__(self, name, version, licence):
        self.metadata = {'Name': name, 'Version': version, 'License-Expression': licence}


class PythonDependencies(unittest.TestCase):
    def test_reviewed_manifest_and_imports(self):
        allow = tomllib.loads((ROOT/'deny.toml').read_text())['licenses']['allow']
        lock = (HERE/'requirements.txt').read_text()
        dep.check_manifest(lock,allow)
        self.assertEqual({HERE/'requirements.txt', HERE/'requirements-trezor.txt'},
                         set(HERE.rglob('*requirements*.txt')))
        modules = {f.stem for f in HERE.glob('*.py')}
        allowed = sys.stdlib_module_names | modules | {'embit'}
        for file in HERE.rglob('*.py'):
            extra = {'trezorlib'} if file.name in TREZOR_USERS else set()
            self.assertFalse(imports(file.read_text()) - allowed - extra,file.name)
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


class TrezorException(unittest.TestCase):
    """The LGPL trezorlib stays an optional, separately installed harness dependency."""

    def test_lock(self):
        pins = dep.check_trezor_manifest((HERE/'requirements-trezor.txt').read_text())
        self.assertEqual(pins['trezor'], dep.TREZOR)
        line = 'mnemonic==0.21 --hash=sha256:' + '0'*64
        lock = (HERE/'requirements-trezor.txt').read_text()
        for bad in ['-r other.txt', 'mnemonic==0.21', '--index-url https://example.invalid',
                    'mnemonic>=0.21 --hash=sha256:' + '0'*64, line + ' # note']:
            with self.subTest(bad=bad), self.assertRaises(ValueError):
                dep.check_trezor_manifest(lock + bad + '\n')
        with self.assertRaises(ValueError):
            dep.check_trezor_manifest(lock + line + '\n' + line + '\n')
        with self.assertRaises(ValueError):
            dep.check_trezor_manifest(lock.replace('trezor==0.20.2', 'trezor==0.20.1'))

    def test_audit(self):
        allow = tomllib.loads((ROOT/'deny.toml').read_text())['licenses']['allow']
        pins = {'trezor': '0.20.2', 'click': '8.5.1', 'slip10': '1.1.0', 'cryptography': '51.0.1'}
        good = [Dist('trezor', '0.20.2', 'LGPL-3.0-only'), Dist('click', '8.5.1', 'BSD-3-Clause'),
                Dist('slip10', '1.1.0', 'BSD-3-Clause AND MIT'),
                Dist('cryptography', '51.0.1', 'Apache-2.0 OR BSD-3-Clause'),
                Dist('pip', '26.0', 'MIT')]
        dep.audit_environment(pins, allow, good)
        for bad in [Dist('click', '8.5.1', 'GPL-3.0-only'),
                    Dist('click', '8.5.1', 'BSD-3-Clause AND GPL-2.0-only'),
                    Dist('trezor', '0.20.2', 'GPL-3.0-only')]:
            dists = [d for d in good if d.metadata['Name'] != bad.metadata['Name']] + [bad]
            with self.subTest(bad=bad.metadata), self.assertRaises(ValueError):
                dep.audit_environment(pins, allow, dists)
        with self.assertRaises(ValueError):
            dep.audit_environment(pins, allow, good + [Dist('extra', '1.0', 'MIT')])
        with self.assertRaises(ValueError):
            dep.audit_environment(pins, allow, good[1:])

    def test_not_imported_or_vendored_elsewhere(self):
        skip = {'.git', 'target', '.lake', 'node_modules'}
        for file in ROOT.rglob('*.py'):
            rel = file.relative_to(ROOT)
            if skip & set(rel.parts):
                continue
            self.assertNotIn('trezorlib', rel.parts, str(rel))
            if HERE in file.parents:
                continue
            try:
                found = imports(file.read_text())
            except (SyntaxError, UnicodeDecodeError):
                continue
            self.assertFalse(found & {'trezorlib', 'trezor'}, str(rel))
