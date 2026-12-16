# Bitcoin payment checks on isolated regtest

[Payment sprint #217](https://github.com/post-quantum-reserve/core/issues/217) · [Host integration #227](https://github.com/post-quantum-reserve/core/issues/227)

The host evaluates an instruction before calling SignTx. After signing, it checks that the returned transaction spends exactly the approved inputs and pays exactly the ordered outputs, then verifies every witness signature before submitting the payment to the private node. No mainnet, user wallet, physical device or external node.

## Reproduce

Run `bash replay.sh` here with Python 3.12 and curl. This checks the committed recordings and negative controls. For completely offline replay set AEGIS_CACHE to an absolute directory containing embit-0.8.0.tar.gz and the wheels pinned in [requirements-trezor.txt](requirements-trezor.txt). Otherwise the script fetches them from PyPI.

For fresh confirmations on disposable Linux x86_64 with glibc, SDL2, SDL2_image, tar and sha256sum, supply an independently obtained [T2T1 2.10.0](https://data.trezor.io/dev/firmware/releases/emulators-new/T2T1/trezor-emu-core-T2T1-v2.10.0) test target.

```sh
EMULATOR=/absolute/path/to/T2.10.0 bash replay.sh
```

The live run checks the emulator digest and fetches and checks [Core 29.0](https://bitcoincore.org/bin/bitcoin-core-29.0/) unless the cache also supplies bitcoin-29.0-x86_64-linux-gnu.tar.gz. Use an isolated host without devices or other listeners on 28443 and 23941–23943. Each case uses a temporary profile, synthetic account, automated debug confirmation and private regtest chain on loopback with peer networking disabled. AEGIS_OUTPUT may name an unused absolute directory for one.json, two.json and three.json. Fresh hashes and signatures vary.

## Dependencies and provenance

[dependency.py](dependency.py) checks the reviewed MIT notice, archive digest, allowlist and absence of declared runtime dependencies. The isolated interpreter loads only the selected Python sources of embit 0.8.0 and skips site packages, build hooks and bundled native backends. This experiment trusts Python, the host and those sources. The pure Python backend is for public fixture verification and synthetic tests only.

The harness talks to the emulator through the unmodified [trezor](https://pypi.org/project/trezor/) package (trezorlib 0.20.2, LGPL-3.0-only). It has no Trezor wire or protobuf code of its own. The written exception in [Constitution §3.1](../../../../CONSTITUTION.md) covers this directory only. replay.sh installs trezorlib and its requirements from hash-pinned wheels into a throwaway virtual environment. `dependency.py --audit` then checks that the installed set equals the lock and that each licence is in the deny.toml allowlist or named in the exception (trezor and libusb1 under LGPL, certifi under MPL-2.0, cffi under MIT-0, typing-extensions under PSF-2.0). Nothing is vendored or redistributed. Only adapter.py and emulator.py may import trezorlib, and the required repository test job fails if any other file in the repository imports it. Product code must not rely on this exception. The optional firmware emulator is a separate interoperability target that we neither import nor distribute. Its own terms still apply.

Offline replay runs each recording through trezorlib itself. A recorded transport serves the device packets and requires every host packet trezorlib writes for the approved bytes to equal the recording. The recorded device replies must then yield exactly the signed transaction and its signatures.

## The checked boundary

[verify.py](verify.py) takes plain transaction bytes. Its two functions have no transport dependency. A later PSBT reader would need to extract and validate the same inputs.

* `pre_sign(instruction, descriptor, previous, unsigned)` returns match with immutable approved bytes, fee and debit, hold for missing evidence or reject for conflicting data. Only match may proceed. The instruction fixes the network, account, recipient script, amount in satoshis, inclusive fee and debit caps, change index and ordered outpoints with full paths. Previous transaction bytes are keyed by raw txid in wire order. The record stores human-readable txid hex. The selected output's script and value come from the hash-checked previous transaction.
* The supported descriptors are exactly the checksummed external and internal wpkh ranges for one Regtest BIP84 account tpub at m/84'/1'/0'. The validator checks both descriptors and derives all funding scripts and the change script offline with embit. During live replay Core validates the descriptors and derives addresses independently of the emulator. The last two indices may refer to an external or previous internal output. The account origin above the exported key is assumed.
* The unsigned profile requires version 2, locktime zero, final sequences, empty scriptSigs, no witness, one to three distinct inputs and exactly one payment plus one change output in either order. Fee is input total minus output total. Debit is input total minus owned change. The chosen output order is frozen at match.
* `post_sign(approved, previous, signed)` checks exact witness-stripped identity, previous hashes and selected outputs, compressed public keys and each BIP143 SIGHASH_ALL signature. Version, sequence and locktime are already bound by byte identity. It cannot stop use of a signature already released.

[run.py](run.py) creates synthetic instructions and funds, runs the checks around the emulator and verifies mempool acceptance, confirmation and inclusion. [adapter.py](adapter.py) replays recorded sessions through trezorlib and checks the result chunks and signatures separately. The adapter is outside the checked core. No firmware protocol theorem is assumed.

## Public observations

Request numbers include TXFINISHED. Paths below omit the account prefix.

| Capture | Input paths | Requests | Signature positions |
| --- | --- | ---: | --- |
| [One](one.json) | 0/12 | 14 | 14 |
| [Two](fixture.json) | 0/0, 0/1 | 25 | 24, 25 |
| [Three](three.json) | 0/7, 1/0, 0/3 | 38 | 36, 37, 38 |

The original two-input [recording](https://github.com/post-quantum-reserve/core/blob/bccd6738283dd4e1cc33a04b1b0887047dd398ef/aegis/payments/experiments/regtest/fixture.json) has added instruction and descriptor metadata reconstructed from the original test settings. Its packets and transaction bytes are unchanged. The three-input test spends a funded internal-branch output. Its path alone cannot establish how an earlier payment was authorized.

These are observations on one emulator build. The normal-channel recordings include packet framing, prompts, acknowledgements and serialized results. They exclude debugging, initialization and RPC credentials. Prompt names and ordering do not establish screen contents or human consent. The offline inclusion check binds the txid to a recorded two-leaf block header. Live Core establishes confirmation in the isolated chain.

The instruction, funding facts and account are explicit test inputs in one process. There is no independent authentication, protection against a compromised adapter, durable change reservation, proof of chain history, verified production executable or measured advantage over Suite or Sparrow. The post-sign gate governs only this host's broadcast.

## Regression coverage

The required repository Python test job discovers `scripts/test_aegis_regtest.py` without third-party packages. It exercises the same decision, change identification and limit checks used by the host. It does not install the wallet dependencies. Run the separate replay above for descriptor derivation, parsing, signatures, session checks and live confirmations. The lesson entries L-261215-aln6 and L-261215-stfm track those boundaries.

The same job discovers [dependency checks](../../../../scripts/test_aegis_dependencies.py) for static imports and the exact manifest (L-261215-enhj). Dynamic loading, external executables and the archive itself require separate review or replay.
