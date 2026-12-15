# Trezor handoff experiment

For [#227](https://github.com/post-quantum-reserve/core/issues/227), building on [#228](../wire/README.md). Offline synthetic data only. No client, transport, signing or broadcast.

**Question.** Could one complete exchange agree with two different unsigned transactions given the same approved instruction and trusted evidence? For the restricted payload language below, Lean proves the answer is no. The recipient response carries an address whose decoded script agrees with the independent instruction and the original transaction bytes. The proof also requires consistent previous-transaction, input and change responses.

**Scope.** This is a checker for an unsigned projection of the [Trezor protocol](https://docs.trezor.io/trezor-firmware/common/bitcoin-signing.html). It has never observed a device session. A typed host-library fixture is not a capture. A valid trace does not establish that the device received it, displayed it, or produced a signature. Do not connect this experiment to funds.

## Fixed profile

- Reference target for later evaluation is Trezor Model T, Core source [7661efd](https://github.com/trezor/trezor-firmware/tree/7661efdaaccfb548edd40c2760092f370f1eac09), [Bitcoin schema](https://github.com/trezor/trezor-firmware/blob/7661efdaaccfb548edd40c2760092f370f1eac09/common/protob/messages-bitcoin.proto), host Python package trezor 0.20.2. Model choice is a research assumption. Firmware binary and device behavior remain unverified.
- Coin string Testnet, lowercase tb, witness v0, 20-byte program. Network 1 is a **synthetic** domain tag. It establishes no chain identity. No live chain, genesis, UTXO or test coins. The previous transaction is another synthetic version-2 payload with one output, referenced at index 0. Both have one input, empty scriptSig, final sequence and zero locktime.
- The synthetic account starts at 84'/1'/0'. Public child 0/0 funds the input and 1/0 receives change. The oracle starts from a fixed public point and synthetic chain code, then computes two non-hardened child steps per path using [BIP 32](https://bips.dev/32/) and [BIP 84](https://bips.dev/84/). It does not establish a device account or derive any hardened key. No private key is supplied.
- Message type and direction are fixed by the enclosing slot. The model compares exact protobuf **payloads**, with no USB framing. Other legal protobuf encodings may be unsupported. No automatic normalization or retry after a mismatch.

| Slot | Expected fields |
| --- | --- |
| SignTx (15) | Output count, one input, Testnet, version 2, locktime 0, amount unit 0, staking flag false, serialize true |
| TxRequest (21) | Kind and details, index for inputs and outputs, reversed wire txid only for previous requests. Metadata only for the previous transaction |
| TxAck (22), current input | Funding path, reversed wire txid, index 0, final sequence, SPENDWITNESS, verified amount, explicit zero coinjoin flags |
| Current output 0 | PAYTOADDRESS, exact recipient amount and canonical 42-byte address with no path |
| Optional output 1 | PAYTOWITNESS, retained amount and change path with no address |
| Previous replies | Metadata including zero extra length, one input including explicit empty scriptSig, one binary output with amount and script |
| Finish | Only the two-byte TXFINISHED marker 08 03. This is a synthetic end marker, never a signing success signal |

All other fields are absent. In particular, **serialized chunks, signatures and even an empty serialized submessage are unsupported**. A real exchange may carry signed data before completion. Never strip it to obtain a passing trace. Establish separate bounded assembly, signature verification, commitment scope, cancellation and release rules before extending the language.

## What is proved

1. [Bech.lean](Bech.lean) implements the fixed [BIP 173](https://bips.dev/173/) profile. Parsing succeeds exactly for the canonical encoding of a 160-bit program. It recovers the 32 base-32 digits and rechecks the full address including checksum. Both directions use the same checksum definition. Compare it independently with the standard.
2. [Protocol.lean](Protocol.lean) generates protobuf bytes from a prepared plan. Freezing requires a decoded previous transaction, matching digest, previous amount, script at the funding path, recipient address and, when present, script at the change path. Missing bindings fail. The digest and path functions are explicit assumptions. The digest returns raw double-SHA256 bytes in Bitcoin wire order.
3. [Prefix.lean](Prefix.lean) predicts an acknowledgment only from a matching unfinished history with a single allowed answer. Cancellation, invalid history, stale epoch, mismatched header, exhaustion and unknown request bytes block prediction. A repeated request must have the same reply.
4. [Session.lean](Session.lean) requires the same epoch, complete coverage, no cancellation, correct end marker and at most 32 exchanges. Requests may repeat and reorder. The local epoch is not authenticated by protobuf. A trusted caller must supply fresh epochs, immutable tables and append-only history. It must never reuse an expired approval.
5. [Unique.lean](Unique.lean) proves uniqueness of the reviewed bytes for one accepted trace with fixed epoch, instruction, evidence and context. It proves the change amount survives the nested protobuf encoding, then applies the earlier agreement theorem. This is conditional uniqueness, not a generic decoder for arbitrary Trezor traffic.
6. [Transcripts.lean](Transcripts.lean) checks both complete tables against [literal host-library payloads](Oracle.lean) and exercises acceptance, repeats, reordering, missing or changed evidence, cancellation, stale epochs, missing coverage, bad replies and the exchange cap. The examples are public, same-author controls. No independent pre-proof freeze is claimed.

## Reproduce

Run [the isolated Lean replay](../README.md#rebuild-in-isolation). It checks the committed bytes without installing a wallet library. The optional external comparison uses CPython 3.12 in a separate environment. The host library is LGPL-3.0-only. No part is vendored or linked to Core. Use only its message classes and protobuf codec. The hash pins cover that subset, not a complete client installation.

From this directory run the following commands.

```bash
python3 -m venv /tmp/aegis-oracle
/tmp/aegis-oracle/bin/python -m pip install --only-binary=:all: --no-deps --require-hashes -r oracle-requirements.txt
/tmp/aegis-oracle/bin/python -I oracle.py --check
```

[oracle.py](oracle.py) produces the typed payloads, decodes them through the generic TxAck layout, checks previous bytes and hash, recomputes script bindings and reconstructs both reviewed payloads byte for byte. The generic writer can add defaults, so exact reserialization is required of the typed codec only.

For an additional comparison use a disposable Python environment with the same oracle packages plus grpcio-tools 1.76.0 and protobuf 6.33.6. Set SCHEMA to an empty temporary directory. Download only the pinned data schemas. Generated Python files stay outside the repository.

```bash
set -eu
rev=7661efdaaccfb548edd40c2760092f370f1eac09
for f in messages-bitcoin messages-common options; do
  curl -fsSL "https://raw.githubusercontent.com/trezor/trezor-firmware/$rev/common/protob/$f.proto" -o "$SCHEMA/$f.proto"
done
(cd "$SCHEMA" && sha256sum -c - <<'PINS'
4c9457405fecd111c46f660490c70da3a2d8fb8fefa79cb4e6376fa21991f63e  messages-bitcoin.proto
5f7332d9cfda43cc725f26a08598b9780bf45e128fa90e0f7757526dab4301b6  messages-common.proto
91cdd9232d1e08fef809b9814e33ab07a5a0e4885ea10ee71a1f9785106d27a7  options.proto
PINS
)
python -m grpc_tools.protoc -I"$SCHEMA" --python_out="$SCHEMA" "$SCHEMA"/*.proto
PYTHONPATH="$SCHEMA" python schema_check.py
```

The [schema comparison](schema_check.py) requires initialized fields and identical bytes after discarding unknown fields and reserializing each generated message. This checks examples only. Remaining work includes independently reviewed semantics, a pinned firmware emulator, real request ordering and chunk handling, verified clock and account evidence, physical confirmation, the signed result and exact executable coverage. No guarantee transfers to a live device.
