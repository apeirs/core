"""Python dependency checks for the regtest harness.

embit: source-only install into an empty temporary directory. No build scripts.
trezor: hash-locked wheels in a throwaway virtual environment, under the written
Constitution §3.1 exception for this directory. Audited after installation.
"""
from email.parser import BytesParser
from hashlib import sha256
from pathlib import Path
import re
import sys
import tarfile
import tomllib

VERSION = '0.8.0'
ARCHIVE = '8bf4b10073c67400370ce523fb16f035fe759f6fdd987c579bdcc268d75ed770'
LICENSE = '9ad8a650264e6409ba9ebacef1414e1636fb7515665306adddf4da6b0bb0e6e6'


def check_manifest(text, allow):
    if 'MIT' not in allow or text.splitlines() != [f'embit=={VERSION} --hash=sha256:{ARCHIVE}']:
        raise ValueError('Unreviewed Python dependency, digest or license')


# Constitution §3.1 exception (maintainer decision, 2026-12-16): the unmodified trezor
# package and the pinned packages it requires may be installed into a temporary virtual
# environment for this directory's replay and emulator runs only. They are never vendored,
# redistributed, or imported outside aegis/payments/experiments/regtest/. Packages whose
# licence is outside the deny.toml allowlist are named here with the licence reviewed.
TREZOR = '0.20.2'
EXCEPTION = {
    'trezor': 'LGPL-3.0-only',
    'libusb1': 'LGPL-2.1-or-later',
    'certifi': 'MPL-2.0',
    'cffi': 'MIT-0',
    'typing-extensions': 'PSF-2.0',
}
TOOLS = {'pip', 'setuptools'}
LINE = re.compile(r'([a-z0-9-]+)==([A-Za-z0-9.]+)((?: --hash=sha256:[0-9a-f]{64})+)')
SPDX = re.compile(r'[A-Za-z0-9.+-]+(?: (?:AND|OR) [A-Za-z0-9.+-]+)*')
CLASSIFIERS = {'MIT License': 'MIT', 'Apache Software License': 'Apache-2.0',
               'Mozilla Public License 2.0 (MPL 2.0)': 'MPL-2.0'}


def normalize(name):
    return re.sub(r'[-_.]+', '-', name).lower()


def check_trezor_manifest(text):
    """Every line pins one package by version and wheel hashes. No options or includes."""
    pins = {}
    for line in text.splitlines():
        found = LINE.fullmatch(line)
        if not found or found[1] in pins:
            raise ValueError('Unreviewed trezor lock line')
        pins[found[1]] = found[2]
    if pins.get('trezor') != TREZOR or not set(EXCEPTION) <= set(pins):
        raise ValueError('Unexpected trezor lock')
    return pins


def licence_ok(expression, allow):
    return any(all(part.strip('() ') in allow for part in option.split(' AND '))
               for option in expression.split(' OR '))


def licence_of(meta):
    expression = meta.get('License-Expression') or meta.get('License') or ''
    if SPDX.fullmatch(expression.strip()):
        return expression.strip()
    found = {CLASSIFIERS.get(c.split('::')[-1].strip()) for c in meta.get_all('Classifier') or []
             if c.startswith('License ::')} - {None}
    return ' AND '.join(sorted(found))


def audit_environment(pins, allow, distributions):
    """The installed set equals the lock, and each licence is allowed or excepted."""
    installed = {}
    for dist in distributions:
        name = normalize(dist.metadata['Name'])
        if name in TOOLS:
            continue
        installed[name] = dist.metadata['Version']
        licence = licence_of(dist.metadata)
        if not licence_ok(licence, allow) and EXCEPTION.get(name) != licence:
            raise ValueError(f'Licence outside allowlist and exception: {name} {licence!r}')
    if installed != pins:
        raise ValueError('Installed packages differ from the trezor lock')


def check_metadata(raw, notice):
    meta = BytesParser().parsebytes(raw)
    if (meta['Name'] != 'embit' or meta['Version'] != VERSION or meta.get_all('Requires-Dist')
            or sha256(notice).hexdigest() != LICENSE):
        raise ValueError('Package identity, license or dependencies changed')


def install(archive, dest):
    root = Path(__file__).resolve().parent
    allow = tomllib.loads((root.parents[3]/'deny.toml').read_text())['licenses']['allow']
    check_manifest((root/'requirements.txt').read_text(),allow)
    if sha256(archive.read_bytes()).hexdigest() != ARCHIVE:
        raise ValueError('Unexpected source digest')
    dest.mkdir()
    prefix = f'embit-{VERSION}/'
    with tarfile.open(archive) as tar:
        notice = tar.extractfile(prefix+'LICENSE').read()
        check_metadata(tar.extractfile(prefix+'PKG-INFO').read(),notice)
        (dest/'LICENSE.embit').write_bytes(notice)
        for item in tar:
            if not item.name.startswith(prefix+'src/embit/') or not item.isfile():
                continue
            path = Path(item.name.removeprefix(prefix+'src/'))
            # Select Python sources only. Never load bundled native or ctypes backends.
            if path.suffix != '.py' or 'ctypes' in path.name or '..' in path.parts:
                continue
            target = dest/path
            target.parent.mkdir(parents=True,exist_ok=True)
            target.write_bytes(tar.extractfile(item).read())


def audit():
    from importlib.metadata import distributions
    root = Path(__file__).resolve().parent
    allow = tomllib.loads((root.parents[3]/'deny.toml').read_text())['licenses']['allow']
    pins = check_trezor_manifest((root/'requirements-trezor.txt').read_text())
    audit_environment(pins, allow, distributions())


if __name__ == '__main__':
    if sys.argv[1:] == ['--audit']:
        audit()
    else:
        install(Path(sys.argv[1]), Path(sys.argv[2]))
