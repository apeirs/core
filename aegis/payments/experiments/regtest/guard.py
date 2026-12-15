"""Fail-closed normal-channel writer for the #233 disposable Regtest profile."""
from dataclasses import dataclass
import io
import struct
from bitcoin.core import CTransaction
from trezorlib import messages as m, protobuf
from verify import require

# Independent test policy. No recipient or amount supplied by the composer.
PAYEE = b'bcrt1qqypqxpq9qcrsszg2pvxq6rs0zqg3yyc5phstwt'
PAY_SCRIPT = bytes([0,20])+bytes(range(1,21))


def var(v):
    require(0 <= v < 2**64, 'integer')
    return bytes([v]) if v < 128 else bytes([128+v%128])+var(v//128)


def num(i,v):
    return var(i*8)+var(v)


def blob(i,b):
    return var(i*8+2)+var(len(b))+b


def frame(kind,b):
    body = b'##'+struct.pack('>HI',kind,len(b))+b
    return tuple(b'?'+body[i:i+63].ljust(63,b'\0') for i in range(0,len(body),63))


def ack(field,b):
    return frame(22,blob(1,blob(field,b)))


def path(tag,branch,i):
    return b''.join(num(tag,v) for v in [2147483732,2147483649,2147483648,branch,i])


@dataclass(frozen=True)
class Permit:
    epoch: int
    start: tuple
    turns: tuple


def authorize(epoch, unsigned, funding, confirmed_id, owned, returned):
    """Trust the independent account and confirmed outpoint adapter, never the offers."""
    prev = CTransaction.deserialize(funding)
    tx = CTransaction.deserialize(unsigned)
    require(prev.serialize() == funding and prev.GetTxid()[::-1] == confirmed_id, 'funding id')
    require(len(prev.vin) == 2 and len(prev.vout) == 3 and prev.nVersion == 2
            and prev.nLockTime == 0 and all(not v.scriptSig and v.nSequence == 4294967293
                                           for v in prev.vin), 'previous profile')
    require([o.nValue for o in prev.vout] == [9999799000,120000,80000] and
            tuple(bytes(o.scriptPubKey) for o in prev.vout) == owned, 'funding outputs')
    require(len(set((*owned,returned,PAY_SCRIPT))) == 5 and
            all(len(s) == 22 and s[:2] == b'\x00\x14' for s in (*owned,returned)), 'scripts')
    require(tx.serialize(dict(include_witness=False)) == unsigned and tx.nVersion == 2
            and tx.nLockTime == 0 and len(tx.vin) == len(tx.vout) == 2, 'unsigned profile')
    actual = [(bytes(o.scriptPubKey),o.nValue) for o in tx.vout]
    expected = [(PAY_SCRIPT,50000),(returned,149000)]
    require(actual in [expected,expected[::-1]], 'recipient, change or amount')
    require(epoch > 0, 'epoch')
    start = frame(15,num(1,2)+num(2,2)+blob(3,b'Regtest')+num(4,2)+num(5,0)
                  +num(11,0)+num(12,0)+num(13,1))

    def turn(kind,i,reply,prior=False):
        details = b'' if i is None else num(1,i)
        if prior:
            details += blob(2,confirmed_id)
        return (21,num(1,kind)+blob(2,details),reply)

    inputs = []
    for i,v in enumerate(tx.vin):
        require(v.prevout.hash == prev.GetTxid() and v.prevout.n == i+1 and
                not v.scriptSig and v.nSequence == 0xffffffff, 'unapproved input')
        inputs.append(turn(0,i,ack(2,path(1,0,i)+blob(2,confirmed_id)+num(3,i+1)+
                          num(5,v.nSequence)+num(6,3)+num(8,prev.vout[i+1].nValue)+num(20,0))))
    pay = ack(5,blob(1,PAYEE)+num(3,50000)+num(4,0))
    change = ack(5,path(2,1,1)+num(3,149000)+num(4,4))
    outs = [turn(1,i,pay if s == PAY_SCRIPT else change) for i,(s,_) in enumerate(actual)]
    meta = frame(22,blob(1,num(1,2)+num(4,0)+num(6,2)+num(7,3)+num(9,0)))
    old = [turn(2,None,meta,True)]
    for i,v in enumerate(prev.vin):
        old.append(turn(0,i,ack(2,blob(2,v.prevout.hash[::-1])+num(3,v.prevout.n)+
                                blob(4,b'')+num(5,v.nSequence)+num(6,0)+num(20,0)),True))
    for i,o in enumerate(prev.vout):
        old.append(turn(1,i,ack(3,num(1,o.nValue)+blob(2,bytes(o.scriptPubKey))),True))
    buttons = [(26,num(1,k)+num(2,1)+blob(4,name),frame(27,b''))
               for k,name in [(3,b'confirm_output')]*2+[(8,b'confirm_total')]]
    review = outs+buttons if actual[0][0] == returned else outs[:1]+buttons[:2]+outs[1:]+buttons[2:]
    turns = inputs+review+[inputs[0]]+old+[inputs[1]]+old+inputs+outs+inputs
    return Permit(epoch,start,tuple(turns))


def request(packets,kind,key):
    raw = b''.join(p[1:] for p in packets)
    n = int.from_bytes(raw[4:8],'big')
    b = raw[8:8+n]
    # Incoming final packet tails are unspecified. Keep them in the capture.
    require(len(b) == n and raw[:4] == b'##'+kind.to_bytes(2,'big'), f'framing {raw[:8].hex()} expected {kind}')
    if kind == 26:
        require(b == key,'button request')
        return
    q = protobuf.load_message(io.BytesIO(b),m.TxRequest)
    r = q.serialized
    require(r is not None and r.serialized_tx is not None, 'missing result')
    part = b''
    if r.signature_index is not None or r.signature is not None:
        require(r.signature_index in (0,1) and r.signature, 'signature pair')
        part = num(1,r.signature_index)+blob(2,r.signature)
    require(b == key+blob(3,part+blob(3,r.serialized_tx)), 'request or result encoding')


class Guard:
    """Synchronous single-use monitor. A failure poisons this instance."""
    def __init__(self, permit, write):
        self.permit = permit
        self.write = write
        self.position = 0
        self.pending = permit.start
        self.buffer = ()
        self.closed = False
        self.finished = False

    def abort(self):
        self.closed = True
        self.buffer = ()
        self.pending = None

    def packet(self, epoch, sending, data):
        try:
            require(not self.closed and self.permit.epoch == epoch, 'expired session')
            require(sending == (self.pending is not None), 'wrong direction')
            require(len(data) == 64 and data[0] == 63, 'packet')
            self.buffer += (bytes(data),)
            if sending:
                require(self.buffer == self.pending[:len(self.buffer)], 'unapproved message')
                if self.buffer == self.pending:
                    approved = self.pending
                    self.buffer, self.pending = (), None
                    # No first packet crosses until even the last padding byte agrees.
                    for packet in approved:
                        self.write(packet)
                return
            size = int.from_bytes(self.buffer[0][5:9],'big')
            require(size <= 244, 'oversize')
            if 63*len(self.buffer) < size+8:
                return
            if self.position == len(self.permit.turns):
                request(self.buffer,21,num(1,3)+blob(2,b''))
                self.finished = True
                self.abort()
                return
            kind,key,answer = self.permit.turns[self.position]
            request(self.buffer,kind,key)
            self.position += 1
            self.pending, self.buffer = answer, ()
        except BaseException:
            self.abort()
            raise
