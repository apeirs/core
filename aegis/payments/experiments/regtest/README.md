# A confirmed Bitcoin payment on private regtest

[Handoff #227](https://github.com/post-quantum-reserve/core/issues/227) · [Wallet comparison #218](https://github.com/post-quantum-reserve/core/issues/218) · [Earlier experiments #232](https://github.com/post-quantum-reserve/core/pull/232)

**The first signature appeared before the end of the conversation.** In [the capture](fixture.json), request 24 of 25 carries input 0's signature while asking for input 1. Request 25 finishes and carries input 1's signature. A verifier that waits for TXFINISHED has missed a release. The earlier one-input fixtures returned their only signature at finish. Neither timing is a universal rule.

## Reproduce

Use a disposable Linux x86_64 environment with glibc, SDL2, SDL2_image, curl, tar, sha256sum, Python 3.12 and no connected hardware. Run these commands in this directory. The first line assumes a fresh virtual environment.

```sh
python3 -m pip install trezor==0.20.2 python-bitcoinlib==0.12.2 bech32==1.2.0 cryptography==51.0.1
bash replay.sh
```

The script verifies the fixture, runs negative controls and checks pinned hashes before starting [Bitcoin Core 29.0](https://bitcoincore.org/bin/bitcoin-core-29.0/) and [Trezor T2T1 2.10.0](https://data.trezor.io/dev/firmware/releases/emulators-new/T2T1/trezor-emu-core-T2T1-v2.10.0). For offline replay set AEGIS_CACHE to an absolute directory containing bitcoin-29.0-x86_64-linux-gnu.tar.gz and T2.10.0. Leave local ports 28443 and 23941–23943 free. The test uses fresh temporary directories, disabled peer networking, regtest RPC and emulator loopback traffic. No external node, recipient, wallet, hardware or key input. Use a trusted isolated host. Dependencies and the debugger are trusted. Transitive packages are not locked.

To retain a new public test record, set AEGIS_OUTPUT to an unused absolute file path. The temporary profiles are deleted. Random wallet keys, output order, signatures, block hashes and transaction IDs can differ. To check only the published evidence run `python3 verify.py` and `python3 test_gate.py`.

## What happened

1. A fresh disposable emulator exported a public test account at m/84'/1'/0'. Core derived native witness addresses from its tpub via descriptors. The harness compared them with emulator derivations.
2. Core mined mature coins, created a two-input, three-output funding transaction and mined it. Output zero used change branch index 0. The harness located outputs 1 and 2 by script, checked the txid without witnesses and queried the confirmed UTXOs for 120,000 and 80,000 sats.
3. The host constructed a version 2 payment with two native witness inputs, a synthetic 50,000 sat recipient and 149,000 sat change. It searched this fresh account's sole previous transaction for the next unused change script (1/1), shuffled outputs and froze the unsigned bytes before signing. The published example has change first. The fee is 1,000 sats.
4. trezorlib drove SignTx with serialization enabled, answered the emulator and auto-confirmed prompts. The fixture preserves every 64-byte normal-channel packet from SignTx through TXFINISHED, including button messages, directions, padding, repeated requests and result fields. The 72 packets represent 56 protobuf messages. Initialization, account export, debug traffic and RPC authentication are excluded. Only the disposable account's public data is included.
5. Before submitting the payment the harness checked byte identity after stripping witnesses, the funding txid, both output references, witness key hashes, both BIP143 SIGHASH_ALL signatures with the selected funding amounts and the fee. It replayed relevant fields of each request and response, checked coverage and verified the reassembled chunks and indexed signatures against the returned transaction. Any error stops execution. Core then ran testmempoolaccept, accepted the payment, mined one block and verified a transaction inclusion proof.
6. The recorded txid is `93a2f308d409b6f813a9031126b520ba9aef7317f5138e924ebf934b72e76fa9`. Offline replay checks both transaction identifiers and the two-leaf inclusion proof against the recorded block header. This establishes internal consistency. Confirmation on the private chain is observed during live replay. The fixture alone cannot establish chain history.

## Limits and next specification

This is a test host. The payment template stands in for approval. The synthetic instruction and proposal share a process. No authenticated user instruction, human observation, arbitrary account discovery, concurrency handling, reliable address reservation or production transport is implemented. The offline checker relies on the live derivation checks for ownership. The decoded field checks are profile-specific and do not enforce canonical protobuf. The payment gate can stop this host submitting a mismatch. It cannot revoke a signature or constrain another broadcaster.

The [#229 model](https://github.com/post-quantum-reserve/core/blob/11399eaa7dbfe4aa4f5720b9f6dbede311680825/aegis/payments/pilot/trezor/Session.lean) requires a bare finish. Its Oracle.lean and oracle.py describe synthetic one-input Testnet tables. Keep those historical tests. Neither can represent this two-input Regtest exchange. Do not erase serialized fields to make a fixture pass. Use these observations to require a new reference decoder to preserve result fields, answer coverage and exact order. Test interruption and cancellation before extending the proof. The authority must be checked before sending any response capable of releasing a signature, including earlier releases than observed here.

Use trezorlib (LGPL-3.0-only) only as external test tooling. No Rust dependency or license policy change. A release needs a separately reviewed transport and schema implementation. Freeze the next statement and fixture scope separately before proof work, with independent review under #231. These observations were collected by the implementer and are public development cases. No comparative wallet result follows.

## Experimental writer guard for #227

See the [separate candidate Lean contract](https://github.com/post-quantum-reserve/core/tree/18b46348b1cf31b798e029bb77daab71d8601c79/aegis/payments/handoff). The original capture is unchanged. The guard runs before the normal-channel writer in this harness. It independently encodes a fixed public instruction and validates the composer's unsigned bytes against the two approved funding outputs, owned scripts, transaction template and change. It freezes the session epoch and all permitted responses before SignTx. Offer bytes never define the response table. The recipient, amounts and paths are fixed test data. The composer chooses between the two permitted orders once. A real approval authority must authenticate and bind the chosen order, account, prior facts, freshness and intent outside the composing process.

The emulator requests confirmation immediately after the recipient. The guard checks the order appropriate to the approved bytes. It handles transaction requests carrying result data without deriving any permission from those results. It checks length-delimited incoming message contents and retains unused incoming packet tails in the recording. Every outgoing packet including padding must match. The complete outbound message is buffered before its first packet is written. A mismatch, cancellation or transport exception permanently closes this instance. A write failure can leave part of an authorized message on the transport. Treat the transport and approval as single use. This test assumes synchronous exclusive access, a non-reentrant writer, and a new isolated profile. The host controls the epoch. There is no physical interlock, durable replay prevention or guarantee against another process.

The post-release checker still handles transaction assembly and signatures. A signature could already exist at any receive. The guard constrains the host's contribution up to that point. It cannot establish what the device signed. The Python implementation and transport are outside the Lean kernel.

Run `python3 test_guard.py` for the original capture and optionally pass the path to recipient-first.json from the linked revision as a second argument after the script name. For each recording the test checks all 255 alternative values at every outgoing byte position on the recorded prefix, all packet boundaries for cancellation, wrong direction and stale epochs, a synthetic early result, transport failure, and one bit change at each unsigned byte. It checks that no packet from a rejected message reached the writer. This finite test does not cover arbitrary histories, authorize arbitrary payments, or replace the independent statement review and proof.
