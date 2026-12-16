"""Optional test peer through trezorlib. Disposable local T2T1 only. No hardware discovery."""
from contextlib import contextmanager
import hashlib
import os
from pathlib import Path
import secrets

from embit.bip39 import mnemonic_from_bytes
from trezorlib import btc, debuglink, messages as m
from trezorlib._internal.emulator import CoreEmulator
from policy import require

PIN = 'abe661791ad467b534c645e2d0508ee0b83c22012ce286cfdfb3005b8113e27a'
WITNESS = m.InputScriptType.SPENDWITNESS


@contextmanager
def emulator(root):
    """Yield a trezorlib session on a fresh emulator loaded with a random synthetic seed."""
    exe = Path(os.environ['EMULATOR']).resolve()
    require(hashlib.sha256(exe.read_bytes()).hexdigest() == PIN, 'emulator digest')
    wrapper = root/'start'
    wrapper.write_text('#!/bin/sh\nexec /lib64/ld-linux-x86-64.so.2 "$AEGIS_EMU" "$@"\n')
    wrapper.chmod(0o700)
    os.environ['AEGIS_EMU'] = str(exe)
    em = CoreEmulator(wrapper, str(root), headless=True, port=23941, logfile=os.devnull)
    em.start()
    try:
        c = em.client
        f = c.features
        require((f.major_version, f.minor_version, f.patch_version) == (2, 10, 0)
                and not f.initialized, 'fresh T2T1 required')
        words = mnemonic_from_bytes(secrets.token_bytes(16))
        debuglink.load_device(c.get_seedless_session(), words, None, False, 'Private regtest')
        yield c.get_session()
    finally:
        em.stop()


def public(session, indices, account=False):
    if account:
        return btc.get_public_node(session, indices, coin_name='Regtest', script_type=WITNESS,
                                   ignore_xpub_magic=True).xpub
    return btc.get_address(session, 'Regtest', indices, script_type=WITNESS)
