"""Offline oracle. No client, transport, private keys or signing operations."""
import hashlib
import hmac
import io
from pathlib import Path
import struct
import sys

from bech32 import encode, decode
from ecdsa import SECP256k1 as curve, ellipticcurve as ec
from trezorlib import messages as m, protobuf

if not __debug__:
    raise RuntimeError("Assertions must be enabled")


def sha(data):
    return hashlib.sha256(data).digest()


ACCOUNT = [0x80000054, 0x80000001, 0x80000000]
FUND = ACCOUNT + [0, 0]
CHANGE = ACCOUNT + [1, 0]
DEST = bytes(range(1, 21))
FINAL = 0xffffffff


def program(path):
    # Synthetic public account point. No wallet or root derivation is assumed.
    assert path[:3] == ACCOUNT and len(path) == 5
    point = ec.PointJacobi.from_bytes(curve.curve, b'\x02' + bytes.fromhex(
        '49ec4e03ecb9a7e70d2e0082022217e02efd7db5c6dd0950da810ebd725e2f62'))
    chain = sha(b'Aegis #227 synthetic account')
    for i in path[3:]:
        assert 0 <= i < 2**31
        data = point.to_bytes('compressed') + struct.pack('>I', i)
        raw = hmac.digest(chain, data, 'sha512')
        tweak = int.from_bytes(raw[:32], 'big')
        assert tweak < curve.order
        point = point + tweak * curve.generator
        assert point != ec.INFINITY
        chain = raw[32:]
    return hashlib.new('ripemd160', sha(point.to_bytes('compressed'))).digest()


def dump(msg):
    out = io.BytesIO()
    protobuf.dump_message(out, msg)
    return out.getvalue()


def load(cls, data):
    msg = protobuf.load_message(io.BytesIO(data), cls)
    assert dump(msg) == data
    return msg


def tx(prev, amounts):
    raw = struct.pack('<IB32sIBIB', 2, 1, prev, 0, 0, FINAL, len(amounts))
    for n, script in amounts:
        assert len(script) == 22
        raw += struct.pack('<QB', n, 22) + script
    return raw + bytes(4)


def script(program_bytes):
    return bytes([0, 20]) + program_bytes


def fixture(two):
    amount = 200000 if two else 51000
    funding = script(program(FUND))
    ancestor = bytes(range(32))
    previous = tx(ancestor, [(amount, funding)])
    txid = sha(sha(previous))[::-1]
    outs = [(50000, script(DEST))]
    if two:
        outs.append((149000, script(program(CHANGE))))
    reviewed = tx(txid[::-1], outs)
    addr = encode('tb', 0, DEST)
    start = m.SignTx(outputs_count=len(outs), inputs_count=1, coin_name='Testnet', version=2)
    assert start.MESSAGE_WIRE_TYPE == 15 and m.TxRequest.MESSAGE_WIRE_TYPE == 21
    rows = []

    def add(kind, idx, prev, ack):
        details = m.TxRequestDetailsType(request_index=idx, tx_hash=txid if prev else None)
        req = m.TxRequest(request_type=m.RequestType(kind), details=details)
        assert ack.MESSAGE_WIRE_TYPE == 22
        load(m.TxRequest, dump(req))
        load(type(ack), dump(ack))
        rows.append((dump(req), dump(ack)))

    add(0, 0, False, m.TxAckInput(tx=m.TxAckInputWrapper(input=m.TxInput(
        address_n=FUND, prev_hash=txid, prev_index=0, amount=amount,
        script_type=m.InputScriptType.SPENDWITNESS))))
    add(1, 0, False, m.TxAckOutput(tx=m.TxAckOutputWrapper(
        output=m.TxOutput(address=addr, amount=50000))))
    if two:
        add(1, 1, False, m.TxAckOutput(tx=m.TxAckOutputWrapper(output=m.TxOutput(
            address_n=CHANGE, amount=149000, script_type=m.OutputScriptType.PAYTOWITNESS))))
    add(2, None, True, m.TxAckPrevMeta(tx=m.PrevTx(
        version=2, lock_time=0, inputs_count=1, outputs_count=1)))
    add(0, 0, True, m.TxAckPrevInput(tx=m.TxAckPrevInputWrapper(input=m.PrevInput(
        prev_hash=ancestor[::-1], prev_index=0, script_sig=b'', sequence=FINAL))))
    add(1, 0, True, m.TxAckPrevOutput(tx=m.TxAckPrevOutputWrapper(
        output=m.PrevOutput(amount=amount, script_pubkey=funding))))

    # Decode through the alternate generic TxAck layout and reconstruct both payloads.
    header = load(m.SignTx, dump(start))
    assert (header.coin_name, header.version, header.lock_time, header.inputs_count,
            header.outputs_count) == ('Testnet', 2, 0, 1, len(outs))
    acks = [protobuf.load_message(io.BytesIO(response), m.TxAck).tx for _, response in rows]
    meta, vin, vout = acks[-3], acks[-2].inputs[0], acks[-1].bin_outputs[0]
    assert (meta.version, meta.lock_time, meta.inputs_cnt, meta.outputs_cnt) == (2, 0, 1, 1)
    assert (vin.prev_index, vin.sequence, vin.script_sig) == (0, FINAL, b'')
    restored = tx(vin.prev_hash[::-1], [(vout.amount, vout.script_pubkey)])
    inp = acks[0].inputs[0]
    assert restored == previous and sha(sha(restored))[::-1] == inp.prev_hash
    assert (inp.prev_index, inp.sequence, inp.amount, inp.script_type) == (0, FINAL, vout.amount, 3)
    assert inp.address_n == FUND and script(program(inp.address_n)) == vout.script_pubkey
    recipient = acks[1].outputs[0]
    version, payload = decode('tb', recipient.address)
    assert version == 0 and encode('tb', version, payload) == recipient.address
    assert not recipient.address_n and recipient.script_type == 0
    rebuilt = [(recipient.amount, script(bytes(payload)))]
    if two:
        change = acks[2].outputs[0]
        assert change.address is None and change.address_n == CHANGE and change.script_type == 4
        rebuilt.append((change.amount, script(program(change.address_n))))
    assert tx(inp.prev_hash[::-1], rebuilt) == reviewed
    return reviewed, previous, dump(start), rows


def render():
    lines = ['-- Synthetic offline oracle. Reproduce with oracle.py.', 'import Wire',
             'namespace Aegis.Wire.Oracle']
    for name, raw in [('fund', program(FUND)), ('change', program(CHANGE)),
                      ('address', encode('tb', 0, DEST).encode())]:
        lines.append(f'def {name} : Bytes := {list(raw)}')
    for tag, two in [('one', False), ('two', True)]:
        bs, prev, header, rows = fixture(two)
        for label, data in [('Raw', bs), ('Prev', prev), ('Header', header)]:
            lines.append(f'def {tag}{label} : Bytes := {list(data)}')
        entries = [f'({list(req)}, {list(ack)})' for req, ack in rows]
        lines.append(f'def {tag}Rows : List (Bytes × Bytes) := [\n  ' + ',\n  '.join(entries) + ']')
    return '\n'.join(lines + ['end Aegis.Wire.Oracle', ''])


if __name__ == '__main__':
    text = render()
    if sys.argv[1:] == ['--check']:
        assert text == Path(__file__).with_name('Oracle.lean').read_text()
        print('Both transcripts and reconstructed payloads agree')
    else:
        print(text, end='')
