# Continuon Aegis — 10-Week Token-Accelerated Sprint to "Aegis Maxima"

**Baseline Spec:** [README.md](README.md) · [trial.md](trial.md) · [threat-model.md](threat-model.md) · [verification.md](verification.md) · [implementation-plan.md](implementation-plan.md)  
**Locked Manifest:** [manifests/trial-manifest.json](manifests/trial-manifest.json) · **Lean Package:** [`lean/aegis/`](../lean/aegis/Aegis.lean) · **Agent Skill:** [`.agents/skills/aegis-cleanroom-parity/SKILL.md`](../.agents/skills/aegis-cleanroom-parity/SKILL.md)

This document shards the 10-week sprint from the `v0.1` read-only regtest baseline to the full 5-pillar **Aegis Maxima** release candidate into **15 conflict-free, single-directory GitHub Issues** with pre-assigned authoring and reviewing model families under [`AGENTS.md` §1.7](../AGENTS.md).

---

## 1. Model-Family Isolation & Zero-Deadlock Review Matrix

To prevent shared decoder bugs and guarantee instant `2/2` non-author review eligibility on every PR:

| Track | Directory Ownership (Exclusive) | Authoring Family | Primary Reviewers (`AGENTS.md` §1.7) |
| --- | --- | --- | --- |
| **Track A — Rust Reader & Binary Core** | `aegis/reader-rust/` | **Anthropic (Claude)** | OpenAI (Codex) + Google (Gemini) |
| **Track B — Clean-Room Reference & Harness** | `aegis/reader-ref/`, `aegis/harness/` | **OpenAI (Codex / GPT)** | Anthropic (Claude) + DeepSeek |
| **Track C — Lean 4 Specs & Proofs (`V1`–`V5`)** | `lean/aegis/Aegis/*Proofs.lean` | **Google (Gemini) + Lean Provers** | Anthropic (Claude) + DeepSeek |
| **Track D — Emulated `#![no_std]` `Guard` Firmware (`QEMU`)** | `aegis/guard-firmware/` | **Anthropic (Claude)** | OpenAI (Codex) + DeepSeek |
| **Track E — Human Gates (`G1` & Blind Exam)** | `lean/aegis/Aegis/*Spec.lean`, `aegis/manifests/*`, off-repo 100-case key | **Human Maintainer** (`spec-lock-approved`) | Cross-family `SR` audit (Claude + Gemini + DeepSeek) |

---

## 2. The 15-Issue Conflict-Free Sprint DAG (Weeks 1–10, 100% Cloud / Emulator-First)

> **100% Cloud / Emulator-First Policy:** All 15 sprint issues run end-to-end inside cloud Linux VMs with zero physical hardware required. `AEGIS-11` and `AEGIS-12` target `#![no_std]` ARM Cortex-M + `RISC-V` `QEMU` targets and deterministic flash-tearing fault-injection / software signer emulators, explicitly reporting results as *emulator-verified* (never claiming physical silicon support per [`implementation-plan.md`](implementation-plan.md) line 55; physical MCU + retail hardware-wallet bench sign-off is deferred to a post-sprint hardware phase).

| ID | Weeks | Issue Title & Deliverables | Exclusive Paths Touched | Depends On | Tier |
| --- | :---: | --- | --- | --- | :---: |
| **AEGIS-01** | W1 | **Foundation Scaffold (Built in this branch):** `G1`-locked `trial-manifest.json`, sharded `lean/aegis/` (`V1`, `V2`, `V4`, `AuthorityFirewall` specs + 9 zero-`sorry` theorems), `vectors/aegis_vectors.json`, clean-room `reader-rust` + `reader-ref` skeletons, and CI gates | `lean/aegis/*`, `aegis/manifests/*`, `aegis/reader-*`, `aegis/harness/*`, `.github/workflows/ci-gates.yml` | PR #199, #188, #196 | `G1` Maintainer |
| **AEGIS-02** | W1–2 | **Strict PSBTv2 / BIP-141 / BIP-143 Byte Decoder (Rust):** Canonical 14-field BIP 174/370 parser, minimal `CompactSize`, wire-order `PREVIOUS_TXID`, `0x0020 ‖ SHA256(witness_script)` check, and `SIGHASH_ALL` BIP-143 preimage in `#![no_std]` Rust + Kani & `cargo-mutants` | `aegis/reader-rust/src/psbt.rs`, `aegis/reader-rust/src/bip143.rs` | AEGIS-01 | `T2` |
| **AEGIS-03** | W1–2 | **Independent Clean-Room PSBTv2 Decoder & Malformed Corpus (Ref):** Separate Python/Go PSBTv2 + BIP-143 decoder + 200 synthetic regtest byte fixtures (Cases `A`–`N`, nonminimal CompactSize, omitted defaults, contradictory `WITNESS_UTXO`, non-palindromic txid) | `aegis/reader-ref/psbt_ref.py`, `aegis/harness/fixtures/` | AEGIS-01 | `T2` |
| **AEGIS-04** | W2–3 | **Lean `V3` Byte-to-Report Parser Bijectivity Spec & Proof:** Lock `V3CodecSpec.lean` (`G1`) and prove in `V3CodecProofs.lean` that every complete report (`MATCH` / `REJECT` / `UNKNOWN`) uniquely reflects the canonical PSBT bytes, BIP-143 digest, and human-summary fields | `lean/aegis/Aegis/V3CodecSpec.lean`, `lean/aegis/Aegis/V3CodecProofs.lean` | AEGIS-01, AEGIS-02 | `T2` |
| **AEGIS-05** | W2–3 | **Multi-Chain Typed Authority Firewall Decoders (Maxima Pillar 2):** Pure byte parsers rejecting `0x05` `EIP-7702` authorizations, EVM `delegatecall` proxy/module writes, reverting `ERC-1271` responses, and unbounded Solana `AdvanceNonceAccount` durable nonces; enforce `max_spend_height` | `aegis/reader-rust/src/firewall.rs`, `aegis/reader-ref/firewall_ref.py` | AEGIS-01 | `T2` |
| **AEGIS-06** | W3–4 | **2025–2026 Post-Mortem & `DeFiHackLabs` Exploit Replay Gate:** Deterministic offline replay fixtures reproducing Binance (`EIP-7702`), Bitget (forged risk flags), Drift (`durable nonce`), Gnosis Pay (`ERC-1271`), Liquid/ApeChain (supply inflation), Kelp (1-of-1 client), and Bankr/Grok (unapproved LLM recipient) | `aegis/harness/exploit_replays/` | AEGIS-05 | `T2` |
| **AEGIS-07** | W3–4 | **Multi-Client Snapshot Reconciler & Supply-Conservation Checker (Maxima Pillar 4):** Require $m$-of-$n$ ($\ge 2$) heterogeneous node snapshots (`Bitcoin Core` + independent header/UTXO parser; L1/L2 backing conservation $\text{minted} \le \text{locked}$) before emitting `MATCH` | `aegis/reader-rust/src/snapshot.rs`, `aegis/reader-ref/snapshot_ref.py` | AEGIS-02, AEGIS-03 | `T2` |
| **AEGIS-08** | W4–5 | **Capability-Confined AI Agent Policy & Zero-Residual-Approval Checker (Maxima Pillar 3):** Out-of-band owner-signed policy manifest verifier, atomic post-condition assertions, and handover input-consumption / session-epoch revocation proofs | `aegis/reader-rust/src/agent_policy.rs`, `lean/aegis/Aegis/AgentPolicyProofs.lean` | AEGIS-04, AEGIS-05 | `T2` |
| **AEGIS-09** | W4–6 | **Pinned `#![no_std]` AArch64 & RISC-V ELF Reproducible Build + `V5` Stage-3 Accounting Binary Proof:** Deterministic container build pinning ELF SHA-256 + Charon/Aeneas & ISA-level refinement proof from input frame to output frame on bounded accounting binary | `aegis/reader-rust/src/bin/aegis_core.rs`, `aegis/harness/repro_build/` | AEGIS-02, AEGIS-04 | `T3` |
| **AEGIS-10** | W5–7 | **End-to-End `V5` Stage-4 Binary Proof & Offline Multi-Kernel Replay Bundle:** Extend binary verification across PSBT/firewall decoding + human-summary formatter; package offline replay bundle checked by `lean4lean` and `nanoda` with zero network access | `lean/aegis/Aegis/V5BinaryProofs.lean`, `aegis/harness/replay_bundle.py` | AEGIS-09 | `T3` |
| **AEGIS-11** | W4–6 | **Cloud-Emulated `#![no_std]` `Guard` Firmware (`QEMU` ARM Cortex-M & `RISC-V`) — Commit-Reveal Entropy & Durable Monotonic Counter (Maxima Pillar 1):** `#![no_std]` firmware running in `qemu-system-arm` and `qemu-system-riscv32` mixing external commit-reveal entropy with simulated TRNG and persisting crash-safe journaled monotonic budget reservations + velocity circuit-breakers | `aegis/guard-firmware/` | AEGIS-01 | `T3` |
| **AEGIS-12** | W6–7 | **Deterministic Flash-Tearing Fault-Injection & Multi-Signer `QEMU` Co-Sign Harness:** Cloud harness injecting 10,000+ byte-level flash-write tears/resets mid-co-sign across `QEMU` `Guard` + two distinct software signer emulators on regtest 2-of-3 PSBTs (`emulator-verified` scope; physical silicon bench deferred post-sprint) | `aegis/harness/guard_emu_bench/` | AEGIS-11 | `T3` |
| **AEGIS-13** | W6–8 | **PQR Post-Quantum Custody Parity (`PQR-PSBT`, Streaming `SLH-DSA-128s` & `PQR-AE-SLH` Anti-Exfil):** Extend Aegis `Verify` and `QEMU`-emulated `Guard` to PQR's `227 B` `O(1)` `SighashPreimage`, dual-family (`SHA2-128s` + `SHAKE-128s`) `0x01 ThresholdMultisig`, `0x02 DelayedVault` clawbacks, and two-hash `PQR-AE-SLH` nonce anti-exfiltration | `aegis/reader-rust/src/pqr_psbt.rs`, `aegis/guard-firmware/slh_dsa_stream/` | AEGIS-08, AEGIS-11 | `T3` |
| **AEGIS-14** | W8–9 | **180-Day Provider-Loss Regtest Recovery & Double-Replacement Rehearsal:** Automated + human-operated `25,920`-block regtest blackout across *Isolated*, *Shared*, *Unresolved*, and *Refilled* worlds, ending with a third team performing a clean offline rebuild and recovery using standard tools | `aegis/harness/recovery_180d/` | AEGIS-07, AEGIS-10, AEGIS-12 | `T2` |
| **AEGIS-15** | W9–10 | **Blind 100-Case Human Handover Scorecard & Public `T4` Executable Red-Team Soak:** Run 2 human replacement teams + non-AI control against the maintainer's off-repo 100-case Evaluator Manifest (`0` false `MATCH`es required) alongside a public executable Red-Team break window | `aegis/scorecard/` | AEGIS-13, AEGIS-14 | Maintainer + External |
