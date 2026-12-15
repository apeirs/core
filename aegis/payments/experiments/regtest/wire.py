"""Bounded Regtest interoperability subset. See the message map in README.md."""
from policy import require


def varint(n):
    require(type(n) is int and 0 <= n < 2**64, 'integer range')
    return bytes([n]) if n < 128 else bytes([128+n%128])+varint(n//128)


def fields(*pairs):
    result = bytearray()
    for tag, value in pairs:
        if type(value) is bytes:
            result.extend(varint(tag*8+2)+varint(len(value))+value)
        else:
            result.extend(varint(tag*8)+varint(value))
    return bytes(result)


def path(tag, indices):
    return fields(*[(tag, i) for i in indices])


def decode(body, skip=()):
    """Only singular varints and strings used by inbound fixture messages."""
    i = 0

    def read():
        nonlocal i
        start = i
        n = 0
        for shift in range(0,70,7):
            require(i < len(body), 'truncated integer')
            v = body[i]
            i += 1
            n += (v & 127) << shift
            if v < 128:
                require(body[start:i] == varint(n), 'noncanonical integer')
                return n
        raise ValueError('integer overflow')

    result = {}
    while i < len(body):
        tag, typ = divmod(read(),8)
        require(tag and typ in (0,2) and tag not in result, 'field shape')
        v = read()
        if typ == 2:
            require(i+v <= len(body), 'truncated string')
            if tag not in skip:
                result[tag] = body[i:i+v]
            i += v
        else:
            if tag not in skip:
                result[tag] = v
    return result


def packets(kind, body):
    raw = b'##'+kind.to_bytes(2,'big')+len(body).to_bytes(4,'big')+body
    return [b'?'+raw[i:i+63].ljust(63,b'\0') for i in range(0,len(raw),63)]


def receive(next_packet):
    first = next_packet()
    require(len(first) == 64 and first[:3] == b'?##','framing')
    n = int.from_bytes(first[5:9],'big')
    require(n <= 4096, 'message size')
    buf = first[9:]
    while len(buf) < n:
        nxt = next_packet()
        require(len(nxt) == 64 and nxt[:1] == b'?', 'continuation')
        buf += nxt[1:]
    return int.from_bytes(first[3:5],'big'), buf[:n]
