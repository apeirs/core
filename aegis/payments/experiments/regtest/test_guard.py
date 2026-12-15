"""Exercise all packet boundaries and every single-byte replacement on sends."""
import json
import sys
from copy import copy
from pathlib import Path
from guard import Guard, authorize, require, CTransaction, frame, num, blob


def reject(g, epoch, sending, data, sink):
    before = len(sink)
    try:
        g.packet(epoch,sending,data)
    except ValueError:
        require(g.closed and len(sink) == before, 'failure forwarded bytes or remained live')
        return
    raise AssertionError('unexpected acceptance')


def exercise(path):
    record = json.loads(path.read_text())
    tx = bytes.fromhex(record['approved'])
    prev = bytes.fromhex(record['funding'])
    old = CTransaction.deserialize(prev)
    owned = tuple(bytes(o.scriptPubKey) for o in old.vout)
    back, = [bytes(o.scriptPubKey) for o in CTransaction.deserialize(tx).vout if o.nValue == 149000]
    # This is fixture replay only. The live test uses pre-composition derivations.
    def permit(raw):
        return authorize(7,raw,prev,old.GetTxid()[::-1],owned,back)
    for i in range(len(tx)):
        raw = tx[:i]+bytes([tx[i]^1])+tx[i+1:]
        try:
            permit(raw)
        except Exception:
            continue
        raise AssertionError(f'changed proposal accepted at {i}')
    sink = []
    g = Guard(permit(tx),sink.append)
    # Inject a result on the first request. It cannot choose the response.
    early = copy(g)
    early_sink = []
    early.write = early_sink.append
    header, = early.permit.start
    early.packet(7,True,header)
    wrong = copy(early)
    out_of_order, = frame(21, num(1,1)+blob(2,num(1,0))+blob(3,blob(3,b'')))
    reject(wrong,7,False,out_of_order,early_sink)
    result = num(1,0)+blob(2,b'synthetic')+blob(3,b'data')
    for chunk in frame(21,num(1,0)+blob(2,num(1,0))+blob(3,result)):
        early.packet(7,False,chunk)
    require(early_sink == [header] and early.pending == g.permit.turns[0][2],
            'incoming result changed authority')
    def failed_write(_):
        raise OSError('simulated disconnect')
    broken = copy(g)
    broken.write = failed_write
    try:
        broken.packet(7,True,header)
    except OSError:
        require(broken.closed, 'transport failure did not close')
    else:
        raise AssertionError('disconnect ignored')
    expected = []
    mutants = 0
    messages = 0
    start = 0
    for side,raw in record['packets']:
        data = bytes.fromhex(raw)
        send = side == 'host'
        cancelled = copy(g)
        cancelled.abort()
        reject(cancelled,7,send,data,sink)
        stale = copy(g)
        reject(stale,8,send,data,sink)
        reject(stale,7,send,data,sink)
        reject(copy(g),7,not send,data,sink)
        if send:
            if not g.buffer:
                start = len(sink)
            require(len(sink) == start, 'partial message escaped')
            for i,original in enumerate(data):
                for v in range(256):
                    if v != original:
                        bad = data[:i]+bytes([v])+data[i+1:]
                        reject(copy(g),7,True,bad,sink)
                        mutants += 1
            expected.append(data)
        g.packet(7,send,data)
        if send and not g.buffer:
            messages += 1
            require(sink == expected,'incorrect emission')
    require(g.finished and g.closed and messages == 28 and sink == expected,'completion')
    reject(g,7,True,expected[0],sink)
    print(path.name, messages, 'messages,', mutants, 'outgoing byte replacements blocked,',
          len(tx), 'altered proposals refused')


if __name__ == '__main__':
    exercise(Path(__file__).with_name('fixture.json'))
    for arg in sys.argv[1:]:
        exercise(Path(arg))
