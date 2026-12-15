"""Recorded-session adapter. trezorlib is test tooling only."""
import io
import json
import struct
from pathlib import Path
from bitcoin.core import CTransaction, Hash
from trezorlib import protobuf, messages as m
from verify import BASE, NETWORK, pre_sign, post_sign, require

def unpack(chunks):
    left = 0
    for sender, raw in chunks:
        data = bytes.fromhex(raw)
        require(len(data) == 64 and data[0] == 63, 'packet framing')
        if not left:
            require(data[1:3] == b'##', 'packet header')
            kind, left = struct.unpack('>HI', data[3:9])
            require(kind in (15,21,22,26,27), 'unexpected message')
            require(sender == ('device' if kind in (21,26) else 'host'), 'direction')
            direction = sender
            buf = b''
            data = data[9:]
        else:
            require(direction == sender, 'packet direction changed')
            data = data[1:]
        buf += data[:left]
        left = max(0, left-len(data))
        if not left:
            yield kind, buf
    require(not left, 'truncated message')


def responses(frames, tx, prev, intent):
    from bech32 import encode
    pay = bytes.fromhex(intent['recipient_script'])
    pending = None
    seen = set()
    # Only this profile. Check repeated answers and allow result-bearing requests.
    for k,b in frames[1:]:
        if k == 26:
            require(pending is None, 'button order')
            pending = 'button'
        elif k == 27:
            require(pending == 'button', 'button ack')
            pending = None
        elif k == 21:
            require(pending is None, 'unanswered request')
            r = protobuf.load_message(io.BytesIO(b),m.TxRequest)
            if r.request_type != m.RequestType.TXFINISHED:
                pending = r
        else:
            require(k == 22 and isinstance(pending,m.TxRequest), 'unexpected ack')
            d = pending.details
            old = d.tx_hash is not None
            require(not old or d.tx_hash == prev.GetTxid()[::-1], 'previous request')
            i = d.request_index
            kind = pending.request_type
            a = protobuf.load_message(io.BytesIO(b),m.TxAck).tx
            seen.add((old,int(kind),i))
            if kind == m.RequestType.TXMETA:
                require(i is None and old and (a.version,a.lock_time,a.inputs_cnt,a.outputs_cnt,a.extra_data_len)
                        == (prev.nVersion,prev.nLockTime,len(prev.vin),len(prev.vout),0),'meta')
            elif kind == m.RequestType.TXINPUT:
                x, = a.inputs
                v = (prev if old else tx).vin[i]
                require((x.prev_hash,x.prev_index,x.sequence) ==
                        (v.prevout.hash[::-1],v.prevout.n,v.nSequence),'input')
                if old:
                    require(x.script_sig == v.scriptSig,'previous script')
                else:
                    require(x.amount == prev.vout[v.prevout.n].nValue and
                            x.address_n == intent['inputs'][i]['path'] and x.script_type == 3,'input path or value')
            elif kind == m.RequestType.TXOUTPUT:
                if old:
                    o, = a.bin_outputs
                    v = prev.vout[i]
                    require((o.amount,o.script_pubkey) == (v.nValue,v.scriptPubKey),'previous output')
                else:
                    o, = a.outputs
                    v = tx.vout[i]
                    require(o.amount == v.nValue,'output value')
                    if o.address_n:
                        require(o.address_n == BASE+[1,intent['change_index']] and o.address is None
                                and o.script_type == 4 and v.scriptPubKey != pay,'change')
                    else:
                        h = pay[2:]
                        require(o.address == encode('bcrt',0,h) and o.script_type == 0 and
                                v.scriptPubKey == pay,'payee')
            else:
                raise ValueError('unsupported request')
            pending = None
    expected = {(True,2,None)}
    for old,t in [(True,prev),(False,tx)]:
        expected.update((old,0,i) for i in range(len(t.vin)))
        expected.update((old,1,i) for i in range(len(t.vout)))
    require(pending is None and seen == expected,'incomplete coverage')


def check(record):
    signed = bytes.fromhex(record['signed'])
    prev = bytes.fromhex(record['funding'])
    approved = bytes.fromhex(record['approved'])
    intent = record['instruction']
    require(record['account'] == intent['account'] and
            record['change_index'] == intent['change_index'], 'fixture metadata')
    previous = {CTransaction.deserialize(prev).GetTxid(): prev}
    result = pre_sign(intent, record['descriptor'], previous, approved)
    require(result.status == 'match', result.reason)
    tx = post_sign(result.approved, previous, signed)
    frames = list(unpack(record['packets']))
    require(frames[0][0] == 15 and frames[-1][0] == 21, 'session endpoints')
    hdr = protobuf.load_message(io.BytesIO(frames[0][1]), m.SignTx)
    require(hdr.serialize and hdr.coin_name == NETWORK.capitalize() and
            (hdr.inputs_count, hdr.outputs_count) == (len(tx.vin),len(tx.vout)), 'header')
    require((hdr.version,hdr.lock_time) == (tx.nVersion,tx.nLockTime),'transaction header')
    responses(frames,tx,CTransaction.deserialize(prev),intent)
    requests = [protobuf.load_message(io.BytesIO(b), m.TxRequest) for k,b in frames if k == 21]
    blob = b''
    signatures = {}
    for j,r in enumerate(requests,1):
        require((r.request_type == m.RequestType.TXFINISHED) == (j == len(requests)), 'finish')
        if r.serialized:
            blob += r.serialized.serialized_tx or b''
            if r.serialized.signature is not None:
                i = r.serialized.signature_index
                require(i is not None and i < len(tx.vin) and i not in signatures, 'signature index')
                require(r.serialized.signature == tx.wit.vtxinwit[i].scriptWitness.stack[0][:-1],
                        'wire signature')
                signatures[i] = j
    require(blob == signed and len(signatures) == len(tx.vin), 'wire result')
    print('inputs',len(tx.vin),'packets',len(record['packets']),'requests',len(requests),
          'signature positions', signatures, 'txid', tx.GetTxid()[::-1].hex())
    return tx


def replay(path):
    r = json.loads(path.read_text())
    tx = check(r)
    require(tx.GetTxid()[::-1].hex() == r['txid'], 'txid')
    require(tx.GetHash()[::-1].hex() == r['wtxid'], 'wtxid')
    proof = bytes.fromhex(r['proof'])
    require(len(proof) == 151 and proof[80:85] == bytes([2,0,0,0,2]) and
            proof[149:] == bytes([1,5]), 'expected two-leaf regtest proof')
    require(proof[117:149] == tx.GetTxid() and Hash(proof[85:149]) == proof[36:68]
            and Hash(proof[:80])[::-1].hex() == r['block'], 'block inclusion')


if __name__ == '__main__':
    for filename in ('one.json', 'fixture.json', 'three.json'):
        replay(Path(__file__).with_name(filename))
