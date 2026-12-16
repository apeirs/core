"""Trezor session for the regtest profile, through the unmodified trezorlib package.

trezorlib (LGPL-3.0-only) is an optional, separately installed test dependency of this
directory only (Constitution §3.1 exception). This file builds trezorlib message objects
from the approved bytes and replays recorded sessions through trezorlib itself. It holds
no Trezor wire or protobuf code of its own.
"""
import json
from pathlib import Path
from embit.hashes import double_sha256
from embit.networks import NETWORKS
from trezorlib import btc, exceptions, messages as m, models
from trezorlib.client import AppManifest
from trezorlib.protocol_v1 import SessionV1, TrezorClientV1
from trezorlib.transport import Transport
from policy import Decision
from verify import BASE, NETWORK, parse, pre_sign, post_sign, require

COIN = 'Regtest'


def request(approved, funding, intent):
    """trezorlib inputs, outputs and previous transaction for already approved bytes."""
    tx, prev = parse(approved), parse(funding)
    require(len(intent['inputs']) == len(tx.vin), 'input facts')
    inputs = []
    for v, fact in zip(tx.vin, intent['inputs']):
        require(v.txid == prev.txid() and v.vout < len(prev.vout), 'fixture funding')
        inputs.append(m.TxInputType(address_n=fact['path'], prev_hash=v.txid,
                                    prev_index=v.vout, amount=prev.vout[v.vout].value,
                                    sequence=v.sequence,
                                    script_type=m.InputScriptType.SPENDWITNESS))
    outputs = []
    for o in tx.vout:
        if o.script_pubkey.data == bytes.fromhex(intent['recipient_script']):
            outputs.append(m.TxOutputType(
                amount=o.value, address=o.script_pubkey.address(NETWORKS[NETWORK])))
        else:
            # pre_sign has already tied this script to the change index.
            outputs.append(m.TxOutputType(
                amount=o.value, address_n=BASE+[1, intent['change_index']],
                script_type=m.OutputScriptType.PAYTOWITNESS))
    previous = m.TransactionType(
        version=prev.version, lock_time=prev.locktime,
        inputs=[m.TxInputType(prev_hash=v.txid, prev_index=v.vout,
                              script_sig=v.script_sig.data, sequence=v.sequence)
                for v in prev.vin],
        bin_outputs=[m.TxOutputBinType(amount=o.value, script_pubkey=o.script_pubkey.data)
                     for o in prev.vout])
    return inputs, outputs, {prev.txid(): previous}


def _sign_tx(session, approved, funding, intent):
    inputs, outputs, previous = request(approved, funding, intent)
    tx = parse(approved)
    return btc.sign_tx(session, COIN, inputs, outputs, prev_txes=previous,
                       version=tx.version, lock_time=tx.locktime, serialize=True)


def sign(session, decision, candidate, funding, intent):
    """Release bytes to the device only through a matching Decision. Records the packets."""
    require(isinstance(decision, Decision), 'decision required')
    approved = decision.before_sign(candidate)
    transport = session.client.transport
    write, read = transport.write_chunk, transport.read_chunk
    recording = []

    def send(chunk, **kw):
        recording.append(('host', bytes(chunk).hex()))
        return write(chunk, **kw)

    def receive(*args, **kw):
        chunk = read(*args, **kw)
        recording.append(('device', bytes(chunk).hex()))
        return chunk

    transport.write_chunk, transport.read_chunk = send, receive
    try:
        signatures, signed = _sign_tx(session, approved, funding, intent)
    finally:
        transport.write_chunk, transport.read_chunk = write, read
    return signed, signatures, recording


class Recorded(Transport):
    """Serves recorded device packets and requires each host packet to equal the recording."""
    PATH_PREFIX = 'recorded'
    CHUNK_SIZE = 64

    def __init__(self, packets):
        self.packets = list(packets)
        self.position = 0

    def take(self, sender):
        require(self.position < len(self.packets), 'truncated recording')
        who, data = self.packets[self.position]
        self.position += 1
        require(who == sender, 'truncated or reversed packet')
        return bytes.fromhex(data)

    def write_chunk(self, chunk, /):
        require(bytes(chunk) == self.take('host'), 'acknowledgement mismatch')

    def read_chunk(self, *, timeout=None):
        return self.take('device')

    def get_path(self):
        return self.PATH_PREFIX

    def is_open(self):
        return True

    def _open(self):
        pass

    def _close(self):
        pass


class Observed(TrezorClientV1):
    """Counts TxRequests and notes where each signature arrives."""

    def __init__(self, transport):
        super().__init__(AppManifest(app_name='aegis-regtest-replay'), transport,
                         model=models.T2T1, mapping=None)
        self.requests = 0
        self.positions = {}

    def _read(self, session, timeout=None):
        msg = super()._read(session, timeout)
        if isinstance(msg, m.TxRequest):
            self.requests += 1
            if msg.serialized and msg.serialized.signature_index is not None:
                self.positions[msg.serialized.signature_index] = self.requests
        return msg


def check(record):
    signed = bytes.fromhex(record['signed'])
    prev = bytes.fromhex(record['funding'])
    approved = bytes.fromhex(record['approved'])
    intent = record['instruction']
    require(record['account'] == intent['account'] and
            record['change_index'] == intent['change_index'], 'fixture metadata')
    previous = {parse(prev).hash(): prev}
    result = pre_sign(intent, record['descriptor'], previous, approved)
    tx = post_sign(result.before_sign(approved), previous, signed)
    # Replay the session through trezorlib: every host packet trezorlib writes for the
    # approved bytes must equal the recording, and the recorded device replies must
    # yield exactly the signed transaction.
    transport = Recorded(record['packets'])
    client = Observed(transport)
    session = SessionV1(client, id=bytes(32))
    client._last_active_session = session  # The recording starts at SignTx.
    try:
        signatures, wire = _sign_tx(session, approved, prev, intent)
    except (exceptions.TrezorException, AssertionError) as exc:
        raise ValueError(f'session replay: {exc}') from exc
    require(transport.position == len(transport.packets) and wire == signed, 'wire result')
    for i, sig in enumerate(signatures):
        require(sig == tx.vin[i].witness.items[0][:-1], 'wire signature')
    print('inputs', len(tx.vin), 'requests', client.requests, 'signature positions',
          client.positions, 'txid', tx.txid().hex())
    return tx


def replay(path):
    r = json.loads(path.read_text())
    tx = check(r)
    require(tx.txid().hex() == r['txid'], 'txid')
    require(double_sha256(tx.serialize())[::-1].hex() == r['wtxid'], 'wtxid')
    proof = bytes.fromhex(r['proof'])
    require(len(proof) == 151 and proof[80:85] == bytes([2,0,0,0,2]) and
            proof[149:] == bytes([1,5]), 'expected two-leaf regtest proof')
    require(proof[117:149] == tx.hash() and double_sha256(proof[85:149]) == proof[36:68]
            and double_sha256(proof[:80])[::-1].hex() == r['block'], 'block inclusion')


if __name__ == '__main__':
    for filename in ('one.json', 'fixture.json', 'three.json'):
        replay(Path(__file__).with_name(filename))
