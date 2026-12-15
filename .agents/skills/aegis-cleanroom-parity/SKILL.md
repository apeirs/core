---
name: aegis-cleanroom-parity
description: Use when building, proving, or reviewing Continuon Aegis readers, Lean 4 V1-V5 obligations, Maxima authority-firewall rules, or Guard firmware under aegis/ and lean/aegis/. Enforces zero-shared-decoder isolation, G1 manifest/spec locking, and 3-way differential parity.
---
# Continuon Aegis Clean-Room & Formal Parity

Operationalizes [`aegis/README.md`](../../../aegis/README.md), [`aegis/verification.md`](../../../aegis/verification.md), [`aegis/SPRINT-10-WEEK-DAG.md`](../../../aegis/SPRINT-10-WEEK-DAG.md), and [`ARCHITECTURE.md`](../../../ARCHITECTURE.md) §8 for parallel multi-model agent swarms.

## 1. Zero-Shared-Decoder & Offline Clean-Room Isolation

1. **Disjoint ownership trees:**
   - `aegis/reader-rust/` — `#![forbid(unsafe_code)]` Rust reader (target authoring family: Track A / Anthropic).
   - `aegis/reader-ref/` — Independent reference reader in a second language (target authoring family: Track B / OpenAI).
   - `lean/aegis/` — G1-locked `*Spec.lean` obligations (`V1`–`V5` + `AuthorityFirewall`) and sharded `*Proofs.lean` modules.
   - *Provenance note (`L008`):* The initial `AEGIS-01` (`#200`) decoded-accounting skeletons were scaffolded in one session to wire 3-way CI parity; downstream byte-level decoders (`#201` vs. `#202`, `#204`, `#206`) must be authored in separate isolated sessions by distinct model families before claiming two-implementer decoder independence.
2. **Hard firewall (`scripts/test_aegis_isolation.py`):**
   - `reader-rust` and `reader-ref` must **never** share application decoders, import from one another, spawn subprocesses, include `build.rs`, or import consensus internals from `crates/`.
   - Neither reader may import network clients (`TcpStream`, `reqwest`, `ureq`, `urllib.request`, `socket`), wallet secret/seed stores, or signing APIs.
3. **Off-repo blind exam:** Never commit or hardcode the held-out 100-case Evaluator Manifest into git. All agent PRs validate against public synthetic fixtures in [`aegis/manifests/trial-manifest.json`](../../../aegis/manifests/trial-manifest.json) and [`vectors/aegis_vectors.json`](../../../vectors/aegis_vectors.json).

## 2. Sharded Spec-Lock & Anti-Vacuity (`Gate G1` / `Gate G2`)

- `lean/aegis/Aegis/*Spec.lean` and `aegis/manifests/*` are `G1`-locked (`spec-lock-approved` required). Never weaken a `*Spec.lean` definition to pass a proof.
- Every new `*Spec.lean` obligation must ship with **distinguishing positive and negative control theorems** (proving reachable `MATCH`, `REJECT` precedence over missing evidence as in `Case I`, and `UNKNOWN` fail-closed handling so an always-`UNKNOWN` or vacuous definition fails to compile).
- Every `lean/aegis` PR must pass:
  ```bash
  (cd lean/aegis && lake build && lake exe axioms)
  (cd lean/aegis && lake exe export-vectors) | diff -u vectors/aegis_vectors.json -
  ```

## 3. Maxima Typed Authority & Multi-Client Guardrails

- Operational `Guard` and `Verify` profiles must reject standing-authority mutations (`0x05` `EIP-7702` delegations, `delegatecall` storage writes, unbounded `durable nonces`, reverting `ERC-1271` `staticcall`s) and unbacked cross-chain supply inflation (`total_minted > locked_backing`).
- Require height-bounded expiry (`max_spend_height`) on off-chain orders and at least `2` independent client snapshots before emitting an operational `Guard` `MATCH`.

## 4. Mandatory Pre-PR Verification

```bash
cargo test --manifest-path aegis/reader-rust/Cargo.toml --locked
cargo test --manifest-path aegis/reader-rust/Cargo.toml --locked --release
python3 -I aegis/harness/run_parity.py
python3 -I scripts/repo_lint.py --verbose
python3 -m unittest discover -s scripts -p 'test_*.py' -v
```
