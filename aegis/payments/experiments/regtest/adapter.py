"""Regtest fixture profile. Build an immutable request/response dictionary from facts."""
import json
from pathlib import Path
from embit.hashes import double_sha256
from embit.networks import NETWORKS
from verify import BASE, NETWORK, parse, pre_sign, post_sign, require
from wire import fields, path, decode, receive


def table(unsigned, funding, intent):
    tx, prev = parse(unsigned), parse(funding)
    header = fields((1,len(tx.vout)),(2,len(tx.vin)),(3,NETWORK.capitalize().encode()),
                    (4,tx.version),(5,tx.locktime),(11,0),(12,0),(13,1))
    rows = {}
    def add(kind, index, data, old=False):
        detail = b'' if index is None else fields((1,index))
        if old:
            detail += fields((2,prev.txid()))
        rows[kind,detail] = fields((1,data))

    add(2,None,fields((1,prev.version),(4,prev.locktime),(6,len(prev.vin)),
                      (7,len(prev.vout)),(9,0)),True)
    for i,v in enumerate(prev.vin):
        item = fields((2,v.txid),(3,v.vout),(4,v.script_sig.data),
                      (5,v.sequence),(6,0),(20,0))
        add(0,i,fields((2,item)),True)
    for i,o in enumerate(prev.vout):
        add(1,i,fields((3,fields((1,o.value),(2,o.script_pubkey.data)))),True)
    for i,v in enumerate(tx.vin):
        require(v.txid == prev.txid(), 'fixture funding')
        item = path(1,intent['inputs'][i]['path']) + fields(
            (2,v.txid),(3,v.vout),(5,v.sequence),(6,3),(8,prev.vout[v.vout].value),(20,0))
        add(0,i,fields((2,item)))
    for i,o in enumerate(tx.vout):
        if o.script_pubkey.data == bytes.fromhex(intent['recipient_script']):
            address = o.script_pubkey.address(NETWORKS[NETWORK])
            item = fields((1,address.encode()),(3,o.value),(4,0))
        else:
            item = path(2,BASE+[1,intent['change_index']])+fields((3,o.value),(4,4))
        add(1,i,fields((5,item)))
    return header,rows


class Exchange:
    def __init__(self, approved, funding, intent):
        self.header,self.rows = table(approved,funding,intent)
        self.count = len(intent['inputs'])
        self.covered = set()
        self.signatures = {}
        self.chunks = bytearray()
        self.requests = 0
        self.done = False

    def answer(self, body):
        self.requests += 1
        require(not self.done and self.requests <= 64, 'unexpected request')
        msg = decode(body)
        require(set(msg) == {1,2,3},'request fields')
        result = decode(msg[3])
        require(set(result) in ({3},{1,2,3}) and isinstance(result[3],bytes),'result fields')
        self.chunks.extend(result[3])
        if 1 in result:
            i = result[1]
            require(i in range(self.count) and i not in self.signatures,'signature index')
            self.signatures[i] = (self.requests,result[2])
        if msg[1] == 3:
            require(msg[2] == b'' and self.covered == self.rows.keys()
                    and len(self.signatures) == self.count,'incomplete finish')
            self.done = True
            return None
        key = msg[1],msg[2]
        require(key in self.rows, 'unsupported request')
        self.covered.add(key)
        return self.rows[key]


def sign(call, approved, funding, intent):
    x = Exchange(approved,funding,intent)
    recording = []
    kind, data = 15,x.header
    while not x.done:
        tag,body = call(kind,data,recording)
        require(tag == 21,'expected request')
        kind,data = 22,x.answer(body)
    return bytes(x.chunks),recording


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
    x = Exchange(approved,prev,intent)
    chunks = iter(record['packets'])

    def read(sender):
        def packet():
            pair = next(chunks,None)
            require(pair is not None and pair[0] == sender, 'truncated or reversed packet')
            return bytes.fromhex(pair[1])
        return receive(packet)

    require(read('host') == (15,x.header),'header')
    while not x.done:
        kind,body = read('device')
        if kind == 26:
            require(read('host') == (27,b''), 'button acknowledgement')
            continue
        require(kind == 21,'unexpected message')
        reply = x.answer(body)
        if reply is not None:
            require(read('host') == (22,reply),'acknowledgement mismatch')
    require(next(chunks,None) is None and bytes(x.chunks) == signed,'wire result')
    for i,(_,sig) in x.signatures.items():
        require(sig == tx.vin[i].witness.items[0][:-1],'wire signature')
    print('inputs',len(tx.vin),'requests',x.requests,'signature positions',
          {i:j for i,(j,_) in x.signatures.items()},'txid',tx.txid().hex())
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
