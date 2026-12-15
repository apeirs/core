"""Optional comparison with independently generated Google protobuf classes."""
from messages_bitcoin_pb2 import (
    SignTx, TxRequest, TxAckInput, TxAckOutput, TxAckPrevMeta, TxAckPrevInput,
    TxAckPrevOutput, TxAck,
)
from oracle import fixture


def verify(kind, raw):
    msg = kind.FromString(raw)
    assert msg.IsInitialized()
    msg.DiscardUnknownFields()
    assert msg.SerializeToString(deterministic=True) == raw
    return msg


for two in (False, True):
    _, _, header, rows = fixture(two)
    assert verify(SignTx, header).outputs_count == 1 + int(two)
    kinds = [TxAckInput, TxAckOutput] + ([TxAckOutput] if two else [])
    kinds += [TxAckPrevMeta, TxAckPrevInput, TxAckPrevOutput]
    for cls, (req, ack) in zip(kinds, rows, strict=True):
        verify(TxRequest, req)
        verify(cls, ack)
        verify(TxAck, ack)
assert verify(TxRequest, bytes([8, 3])).request_type == 3
print("Pinned schema agrees on both headers, eleven requests, typed and generic replies and finish")
