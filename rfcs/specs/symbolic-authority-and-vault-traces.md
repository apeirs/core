# Specification: Symbolic Trace & Coalition Verification for Delegated Authority & Multi-Lender Vaults

- **Status:** Draft Specification for Independent Review (`AGENTS.md` §1.7) — Off-Consensus Custody, Handover & Vault Formalization
- **Linked Issues & Context:** [`#183`](https://github.com/post-quantum-reserve/core/issues/183), [`#198`](https://github.com/post-quantum-reserve/core/issues/198), [`#189`](https://github.com/post-quantum-reserve/core/issues/189), [`#190`](https://github.com/post-quantum-reserve/core/issues/190), [`#165`](https://github.com/post-quantum-reserve/core/issues/165), and Continuon Aegis `V4` / future `Guard` ([`PR #199`](https://github.com/post-quantum-reserve/core/pull/199)); companions: [`comparator-and-closure-verification.md`](./comparator-and-closure-verification.md) and [`aarch64-binary-and-effects-verification.md`](./aarch64-binary-and-effects-verification.md)
- **Governance Anchor:** [`CONSTITUTION.md`](../../CONSTITUTION.md) §§1.3–1.4, 2.2, 3.1–3.3 and [`ARCHITECTURE.md`](../../ARCHITECTURE.md) §§4.4, 8. Pre-launch: no coin exists yet. All models here describe off-consensus wallet/handover verification over existing Bitcoin or Testnet v0 spend rules and require **zero** L1 smart contracts or consensus changes.

---

## 1. Problem & Why Static Subset Accounting Is Not Enough

Finite subset-sum models (such as `JointSpendSpec` in [`PR #196`](https://github.com/post-quantum-reserve/core/pull/196) and `V1` in [`PR #199`](https://github.com/post-quantum-reserve/core/pull/199)) prove exact maximum pending debit over a **known, fixed inventory of orders at one snapshot**. However, three core Continuon Aegis and Vault problems evolve **across time, missing information, and adversarial coalitions**:

1. **Adversarial Agent Persistence & Withheld Orders (`#183`, Aegis `V4`):** When an owner replaces an AI agent and the original wallet provider disappears, revoking an API credential does not erase private keys or pre-signed partially signed transactions (`PSBT`s) the former agent already received. Worse, the former agent, vanished coordinator, and current agent may collude—withholding operating orders, reordering broadcasts, or waiting for block heights to advance across relative timelocks (`BIP-68` `h_confirm + D` or PQR `min_input_age_blocks`).
2. **Multi-Lender Collection Starvation (`#198` Continuon Vaults):** Even when aggregate retained value (`80` units across outputs `X = 40` and `Y = 40`) equals aggregate matured obligations (`40` owed to Lender `A` and `40` owed to Lender `B`), permitting an asymmetric fallback route (`A → Y`, `B → X`, **and** `A → X`) creates an execution order where `A` consumes `X` first, leaving `B` with `0` while `Y` sits uncollectable by `B`. Aggregate balance floors cannot detect per-claimant starvation.
3. **Epistemic Indistinguishability (`UNKNOWN` vs. False `MATCH`, `#189`, `#198`, `Case C`):** When an off-chain order, recovery-key custody fact, or competing bid is omitted from a handover export, two distinct real-world histories $\tau_1, \tau_2$ produce the **exact same observable reader bytes** $\mathcal{O}(\tau_1) = \mathcal{O}(\tau_2)$ while supporting different true exposure maxima (`71,000` vs. `40,000` satoshis, or `(40, 80)` vs. `(80, 80)` Vault payouts). Any deterministic verifier claiming to be sound MUST provably abstain (`UNKNOWN`)—or reject if a lower-bound breach witness is already visible—whenever indistinguishable worlds disagree.

Inspired by AlphaProof Code's symbolic trace-refinement methodology using [`BobDyLean/dylean`](https://github.com/BobDyLean/dylean) (`Apache-2.0`), this specification formalizes a **Dolev–Yao Symbolic Authority & Settlement Trace Model** in Lean 4 without polluting workspace toolchains.

---

## 2. Two-Stage Toolchain Isolation Rule (Preventing Version & Mathlib Churn)

Upstream `BobDyLean/dylean` actively tracks bleeding-edge Lean releases (including `v4.37.0-rc1`) and carries warns-on-breaking-changes notices, whereas `post-quantum-reserve/core` is standardizing on **`leanprover/lean4:v4.36.0`** ([`#83`](https://github.com/post-quantum-reserve/core/issues/83), [`#188`](https://github.com/post-quantum-reserve/core/pull/188)) to align with `Charon + Aeneas` ([`#80`](https://github.com/post-quantum-reserve/core/issues/80), [`#113`](https://github.com/post-quantum-reserve/core/pull/113)). To prevent `.olean` ABI conflicts and Mathlib build bloat in core CI:

1. **Stage 1 (Default — Zero-Dependency Pure-Lean `v4.36.0` Symbolic Trace Core):** Implement the Dolev–Yao trace, monotonic coalition-knowledge closure $\mathcal{K}(\tau)$, UTXO/timelock transition relation, and epistemic observation projection directly in a lightweight, self-contained Lake package (`lean/authority-traces/` or `aegis/lean/`) depending **only** on Lean `v4.36.0` `Init`/`Std` and [`lean/CoreLemmas`](../../lean/CoreLemmas). Zero external git dependencies, `< 15 s` clean build time, and 100% compatible with [`comparator-and-closure-verification.md`](./comparator-and-closure-verification.md) (`G2+`).
2. **Stage 2 (Optional — Isolated Pinned `dylean` Workspace for Multi-Party `Guard` Protocols):** Only when verifying interactive cryptographic message-passing protocols requiring user-defined equational theories (for example, an Aegis `Guard` hardware co-signer challenge-response protocol or hash-based handover attestations), pin an explicit `Apache-2.0` commit SHA of `BobDyLean/dylean` ported/aligned to `v4.36.0` inside an **isolated off-consensus Lake workspace** outside default consensus `G2`.

---

## 3. Formal Transition & Coalition-Knowledge Model (Tier-1 Spec Contract)

### 3.1 Strict Separation of Physical Transitions from Safety Conclusions

To prevent circular specifications (where "permitted transitions" are accidentally defined as transitions that preserve the owner's reserve), every Tier-1 symbolic model MUST define physical ledger and signing mechanics **strictly independently** of the target reserve/solvency theorem:

- ** Principals & Roles:** `Owner`, `OldAgent`, `NewAgent`, `Provider`, and finite `Lender i`. The **Adversarial Coalition** is parameterized explicitly per world (default handover coalition: $\mathcal{C} = \{\texttt{OldAgent}, \texttt{NewAgent}, \texttt{Provider}\}$).
- **Outputs (`Outpoint`):** Tuple `(id, value_atoms, spend_policy, confirm_height)` where `spend_policy` enumerates concrete spending branches:
  - `Immediate(quorum : Finset KeyId)` — spendable at any height $h \ge \text{confirm\_height}$ when all keys in `quorum` sign;
  - `RelativeTimelock(delay_blocks : Nat, quorum : Finset KeyId)` — spendable at candidate block height $h_{\text{next}}$ **if and only if** $h_{\text{next}} \ge \text{confirm\_height} + \text{delay\_blocks}$ (`BIP-68` / PQR inclusive height-lock semantics) and all keys in `quorum` sign.
- **Monotonic Coalition Knowledge $\mathcal{K}(\tau)$:** Across an append-only event trace $\tau = [e_1, \dots, e_k]$, the coalition's knowledge set $\mathcal{K}(\tau)$ contains:
  1. All secret keys `KeyId` initially assigned or later leaked (`Event.LeakKey k`) to any member of $\mathcal{C}$;
  2. Every pre-signed authorization / PSBT `Auth(inputs, outputs, fee, branch, signers)` ever issued (`Event.IssueOrder` or `Event.DelegateSign`) to any member of $\mathcal{C}$—**Crucially, `Event.ReplaceAgent` or `Event.ProviderOffline` removes zero items from $\mathcal{K}(\tau)$**;
  3. Any fresh transaction `Tx` constructible by the coalition from unspent outputs whose selected `spend_policy` branch has `quorum` entirely derivable from keys and matching `SIGHASH_ALL` authorizations in $\mathcal{K}(\tau)$ at current height $h(\tau)$.
- **Ledger State Transitions (`Step s e s'`):**
  - `Tick`: Advances chain tip $h \mapsto h + 1$ without mutating live UTXOs (potentially enabling `RelativeTimelock` branches once $h + 1 \ge \text{confirm\_height} + D$).
  - `IssueOrder` / `LeakKey` / `Handover`: Updates $\mathcal{K}(\tau)$ without mutating on-chain UTXOs.
  - `Settle tx`: Valid iff `tx.inputs` is nonempty, every input is currently live in `s.utxos`, $\sum \text{inputs} = \sum \text{outputs} + \text{fee}$ (checked natural/integer arithmetic, zero minting), every input branch is satisfied at height $h(s) + 1$ (either by an honest principal action or by coalition capability in $\mathcal{K}(\tau)$), removing `tx.inputs` from `s.utxos` (automatically invalidating conflicting orders) and inserting new outputs with `confirm_height := h(s) + 1`.

---

## 4. Four Required Theorem Classes (`T1`–`T4`)

Every symbolic authority or Vault package MUST register and prove the following theorem families under `std3` axioms only, audited via [`comparator-and-closure-verification.md`](./comparator-and-closure-verification.md):

### `T1` · Funding-Time Reserve Confinement Across Arbitrary Coalition Traces (Aegis `V4`)
Under explicit **Isolated World** premises—(1) opening balance $B_0 = R_0 + O_0$ is split into distinct initial outputs `utxo_reserve` ($R_0$, e.g. `940,000`) and `utxo_operating` ($O_0$, e.g. `60,000`), (2) for every branch of `utxo_reserve` (both normal and `RelativeTimelock` cold-recovery branches maturing within horizon $H_{\max}$, e.g. tip `100,000 → 112,960 → 125,920`), at least one required `KeyId` lies outside $\mathcal{K}(\tau_0)$ and no reserve `Auth` exists in $\mathcal{K}(\tau_0)$, and (3) no new owner reserve signature or key leak occurs during `[h_0, H_{\max}]`:
- **Theorem (`reserve_confined_across_handover`):** By induction over **every** reachable trace $\tau$ of arbitrary length up to $H_{\max}$—regardless of withheld operating PSBTs, duplicate copies, coalition transaction reordering, change recycling into agent-controlled scripts, or `OldAgent + NewAgent + Provider` collusion—`utxo_reserve` remains unspent (or exclusively owner-recovered) and total original value leaving owner control is bounded above by $O_0$ (`≤ 60,000`, fees included).
- **Mandatory Non-Vacuity Trace (`V4_nonvacuous`):** Kernel-checked existence of a valid multi-step trace reaching: initial funding $\to$ `OldAgent` operating spend $\to$ `Handover` (`ProviderOffline` + `NewAgent`) $\to$ `Tick` past `112,960` recovery maturity $\to$ owner cold recovery at `125,920`.

### `T2` · Concrete Coalition Breach & Creditor Starvation Witnesses (`Shared` & `#198` Vaults)
1. **Shared-Authority Refutation (`shared_world_breaches_ceiling`):** Exhibit a kernel-checked reachable trace in the **Shared World** (where a prior authorization in $\mathcal{K}(\tau_0)$ touches `20,000` outside `utxo_operating`) proving total coalition extraction reaches `80,000 > 60,000`, falsifying the isolation ceiling when premise (2) fails.
2. **Multi-Lender Vault Solvency & Starvation Characterization (`#198`):** For a state with matured lender claims $\{L_1, \dots, L_m\}$ and permitted collection routes $G \subseteq \text{Lenders} \times \text{UTXOs}$ under maximal progress (each step settles one available route until none remain, each output and lender used at most once):
   - **Universal Non-Starvation (`vault_all_paid_iff_hall_no_blocking_edge`):** Prove necessary and sufficient conditions on route graph $G$ (and signer availability) under which **every** maximal settlement trace pays 100% of matured lenders (`min_paid = max_paid = ∑ claims`).
   - **Starvation Witness Emitter (`vault_starvation_trace_exists`):** Whenever `min_paid < ∑ claims` (such as `G = {A → Y, B → X, A → X}` where `A` taking `X` leaves `B` unpaid at `40 < 80`), return and verify a concrete valid trace $\tau_{\text{starve}}$ witnessing the exact unpaid claimant and stranded output.

### `T3` · Epistemic Indistinguishability & `UNKNOWN` Soundness (`#189`, `#198`, Aegis `Case C` / `Unresolved`)
Define an explicit **Reader Observation Function** $\mathcal{O}(\tau)$ mapping a ground-truth history $\tau$ to the exact local evidence bundle supplied to an offline reader (snapshot UTXOs, policy, disclosed PSBTs, and independently evidenced key-custody facts, excluding undisclosed items in $\mathcal{K}(\tau)$):
- **Impossibility / Abstention Theorem (`sound_reader_must_report_unknown`):** For any deterministic reader $f(\text{obs}) \in \{\texttt{Exact}(v), \texttt{Ceiling}(c), \texttt{Unknown}\}$, if there exist two valid ground-truth traces $\tau_1, \tau_2$ with $\mathcal{O}(\tau_1) = \mathcal{O}(\tau_2)$ whose true worst-case coalition debits (or Vault minimum payouts, or lowest eligible offer prices in [`#189`](https://github.com/post-quantum-reserve/core/issues/189)) differ, then **no** deterministic reader can output an exact value (or unbreached ceiling) that is sound in both worlds; any sound reader MUST output `UNKNOWN` (unless an already-disclosed feasible subset in $\mathcal{O}(\tau_1)$ exceeds the policy limit, in which case `REJECT` with a lower-bound witness is sound in **every** extension $\tau' \supseteq_{\mathcal{O}} \tau_1$).
- **Application to `Unresolved` Recovery Key (`aegis/threat-model.md`):** Prove that withholding independent evidence of exclusive cold-recovery key control creates two observation-identical traces ($\tau_{\text{owner-only}}$ vs. $\tau_{\text{coalition-recovery}}$) that diverge once $h_{\text{next}} \ge 112,960$, forcing `UNKNOWN` for the horizon isolation ceiling **even when evaluated at height `105,000` before the timelock matures**.

### `T4` · Refinement Bridge to `aegis-verify.elf` (`V2`/`V3`/`V5` Integration)
Connect the symbolic trace model directly to the executable reader in [`aarch64-binary-and-effects-verification.md`](./aarch64-binary-and-effects-verification.md):
- Prove that whenever `aegis-verify` consumes an observation bundle $e = \mathcal{O}(\tau)$ satisfying its explicitly stated completeness or funding-isolation flags and emits `MATCH` (or an `Isolated` ceiling $c$), the pure decision function agrees with the `T1`–`T3` trace bounds across **every** ground-truth trace $\tau$ consistent with $e$ and those stated premises—and emits `UNKNOWN` whenever a required completeness or key-exclusivity flag lacks supporting evidence in $e$.

---

## 5. Falsification & Exit Gate

Run the Stage 1 symbolic trace proofs alongside the Q1/Q2 Aegis blind paper and regtest comparison ([`PR #199`](https://github.com/post-quantum-reserve/core/pull/199)) and the Continuon Vaults handover check ([`#198`](https://github.com/post-quantum-reserve/core/issues/198)):
1. **Value Test:** Does the trace-verified reader identify at least one non-obvious multi-order, timelock-maturation (`112,958` vs. `112,959`), or multi-lender starvation hazard (`A → X` blocking `B → X`) that baseline human/wallet review misses, **with zero false `MATCH` outcomes**?
2. **Simplicity Exit Rule:** If ordinary separate UTXO funding and plain wallet descriptors enable independent human readers to reach identical decisions across all held-out `Isolated`, `Shared`, `Unresolved`, and Vault-routing test cases without specialized software, publish the verified Lean trace theorems (`T1`–`T3`) as an open public reference and **do not** introduce proprietary handover formats or extra wallet infrastructure.

---

*Assisted-by: Google Antigravity (Gemini)*
