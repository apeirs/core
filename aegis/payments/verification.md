# What does the payment proof cover?

[Payments](README.md) · [Pilot issue](https://github.com/post-quantum-reserve/core/issues/219)

All targets are open. The first result should be small enough for an independent operator to repeat without a hosted prover.

| Claim | Required evidence |
| --- | --- |
| T1 · Interpretation | Original bytes determine the reported input, ordered outputs, values and transaction fields under the frozen profile. |
| T2 · Intent | The reported recipient and amount agree with the independently recorded instruction for the selected network. |
| T3 · Retained change | Every output is accounted for. The ownership relation is explicit and application requires evidence. |
| T4 · Accounting | Fee and debit equal the exact mathematical differences. Invalid totals cannot produce a successful calculation. |
| T5 · Policy | MATCH requires all checks. Complete supported payments satisfying them must match. Preserve known violations alongside missing facts. |
| T6 · Signed result | In a future signing trial, independently establish signature validity, commitment scope and equality of approved transaction fields. |
| T7 · Executable | Name the exact artifact and subset of T1–T6 established by a machine-code theorem from input to complete output under stated assumptions. |

## Long-term goal · prove the payment decision end to end

Maximize the consequential payment properties a third party can check, minimize the assumptions needed to apply them, and establish exactly where Aegis adds assurance over Suite Web. Start the full statement review alongside the arithmetic pilot. All goals below remain open.

### Specify the complete claim first

Let I be an independently authenticated instruction and policy, E the available wallet and funding evidence, B the original transaction proposal, and X the exact verifier executable. Define the intended Bitcoin payment relation independently of X. Quantify over every input in a published bounded profile and define failure behavior outside it.

- **Soundness.** Whenever a consumer accepts a complete MATCH from X, every interpretation consistent with the established evidence satisfies the instruction. Require at least one consistent interpretation. Prove network context, recipient, amount, funding, change, fee, debit, all outputs and policy together. Network identity needs independent context because ordinary transaction bytes alone do not identify the chain.
- **Usefulness.** Every fully evidenced, supported, compliant payment reaches MATCH within the stated resource bound. Prove that known violations survive missing unrelated facts and that ambiguous evidence cannot silently become approval. Give reachable examples of all three decisions.
- **Faithful explanation.** Carry the same facts, units, conditions and unknowns through report serialization, parsing by the consumer and formatting for review. Prove agreement of what was checked and what the formatter emits. Separate that result from physical display and human comprehension.
- **Continuity through signing.** In a later authorized phase, relate the reviewed transaction to the actual device request, signing commitment, returned signatures, exact signed transaction and bytes submitted for broadcast. Specify event order and bind approvals to the same instruction, policy revision and transaction. Prove that cancellation, changed evidence or incomplete output cannot lead to a success report or submission by the covered program. State separately what prevents an unauthorized signature before it exists. A post-sign check alone cannot do so.
- **Executable coverage.** Compose these results at each real interface. For each binary show that its loaded instructions implement the relation, including error paths, effects and termination under named assumptions. Prove bounded memory and permitted I/O for the offline core. Specify what data the receipt can reveal. Track external libraries, cryptographic contracts, adapter, browser, OS and device separately. A proof about one static ELF does not cover a different distributed application.

Make uncertainty a formal result. For example, exhibit two worlds with identical available evidence but different change ownership. If the policy depends on ownership, prove that a reader seeing only those facts cannot soundly certify both. Identify the least extra evidence that resolves the ambiguity. If a host can supply both the instruction and the proposal without an independent trust anchor, limit the claim to their consistency.

### What would prove an advantage over Suite?

Freeze a versioned comparison with the same hardware, firmware, owner policy, independent information, user confirmation behavior and allowed actions. Define a common space of payment scenarios. For a named harm H, let Bad(W,H) contain scenarios where workflow W can produce H. Distinguish a misleading report, a policy-inconsistent signing request, an actual signature and a broadcast. They are different outcomes.

1. Prove an absolute guarantee for Aegis first. For a comparative claim prove Bad(Aegis,H) is a subset of Bad(Suite,H) under the same assumptions. A strict improvement additionally requires a checked witness in the difference. Include Trezor's own protections in both workflows. Require reachable correct completion on compliant payments and report availability costs.
2. A comparison of abstract models applies only to those models. To claim a real strict difference, justify coverage of Aegis behaviors and actual reachability of the Suite outcome in the pinned workflow. An overapproximation of Suite alone cannot establish reachability. A missing public proof, an unavailable feature or an unpaired observation cannot supply the witness.
3. If Aegis needs an extra trusted instruction channel, isolate its contribution by repeating the comparison with equivalent information, or name the stronger premise in the claim. If a comparison cannot be substantiated, publish the absolute guarantee alone. User error rates and operational tradeoffs require the [paired trial](trial.md). No percentage reduction in loss follows from theorem counts.

### Reuse the published tools for Aegis

Use the [published study](https://google-deepmind.github.io/code-verification/) and [released artifacts](https://github.com/google-deepmind/code-verification) as separate references. The first milestone is a new, independently checkable Aegis theorem. Full Signal replay is optional. Spend time on it only if it resolves a specific tooling question. Regenerating the Signal proofs is out of scope.

| Candidate | Smallest useful experiment | Decision |
| --- | --- | --- |
| [Lean comparator](https://github.com/leanprover/comparator) and DeepMind challenge layout | Use the integrated Lake tools on one frozen statement. Change an underlying definition while retaining the theorem name. Require comparison to fail for that reason. | Start here. Keep the reference outside the prover tree. |
| DeepMind AArch64 semantics and ELF loading | Check whether an isolated arithmetic routine can be related to its loaded bytes without pulling in the Signal application. | Evaluate before committing to a compiler target. Name any assumed caller or loader behavior. |
| Export, replay and trusted dependency checks | Recheck one Aegis theorem from the bundle on a second machine with no network after acquisition. | Record exactly which checker accepted which statement. |
| Signal protocol models and proofs | Read as examples of proof organization and stated assumptions. | Keep application-specific dependencies out of the payment core. |

For each candidate record the revision, dependency closure, license review, compatible tools and outcome before adoption. Keep experiments isolated from Core's pins. An unavailable upstream example should be recorded and replaced with a minimal tool control so the Aegis theorem can proceed.

| Level | Evidence to retain |
| --- | --- |
| Tool validation | Try one representative published example and record deviations or blockers. Label a local substitute separately. |
| Independent generation | Have a separate prover generate a new proof against a held-out Aegis statement. Record tools, human amendments, failures and cost. Replaying released proofs does not establish access to the original agents. |
| Executable refinement | Extend the first arithmetic ELF to original bytes, full decisions and formatted output. Require case A and case D to separate despite identical amounts. Repeat after compiler and implementation changes. |
| Protocol and cryptography | Model the sequence of owner, verifier and device events. Separate symbolic assumptions from computational bounds for the precise signature and hash properties relied on. Track each primitive implementation against its contract. State where the link to actual firmware ends. |
| Independent acceptance | Rebuild offline, compare every headline statement and transitive definition against the approved reference, audit axioms and replay with an independent checker where supported. Publish disagreements and unsupported features. |

For each release maintain a claim table with one row per user-visible guarantee. Record the strongest proved boundary, executable digest, assumptions, independent replay status, unresolved interface, owner of the next proof and measured repair cost. Prioritize the largest remaining gap between the theorem and the owner's decision. No overall safety score.

## First theorem to review

Attempt T4 and the two limit comparisons from T5 on decoded amounts. Start with five unsigned 64-bit integers in a fixed 40-byte little-endian frame. They represent verified input I, recipient amount P, retained change C, fee limit F and debit limit D, respectively. Zero change here means established absence. Missing facts cannot be encoded as zero. The caller must establish these premises before applying any result.

Use natural numbers for the independent reference. If P + C exceeds I, return INVALID without reporting a fee or debit. Otherwise compute fee = I − P − C and debit = I − C. Report both amounts and the two independent comparisons fee ≤ F and debit ≤ D. The result is an arithmetic report, never a payment MATCH. In particular, it cannot decide [case D](trial.md). Prove termination and exact outputs for every supported frame including equality and sums beyond 64 bits. Freeze output encoding, malformed-frame handling, resource bounds, error exits and the consumer's rejection of incomplete output before starting proof search.

### Arithmetic argument for independent review

For nonnegative amounts, first check C ≤ I. Only then form R = I − C and check P ≤ R. Both checks pass exactly when P + C ≤ I over natural numbers. Indeed, if C > I, adding P cannot reduce C. Otherwise I = R + C, so adding C to both sides of P ≤ R gives the desired equivalence. In the valid branch debit is R and fee is R − P. Both differences fit in the original word size. No machine addition of P and C is needed.

Let M = 2^64 − 1. These are arithmetic controls, not Bitcoin amounts for an actual payment. In the last two columns, true means within the limit.

| I | P | C | F | D | Fee | Debit | Fee ≤ F | Debit ≤ D |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 200000 | 50000 | 149000 | 1000 | 51000 | 1000 | 51000 | true | true |
| 200000 | 50000 | 149000 | 999 | 51000 | 1000 | 51000 | false | true |
| 200000 | 50000 | 149000 | 1000 | 50999 | 1000 | 51000 | true | false |
| M | M | 1 | M | M | INVALID | — | — | — |
| 0 | 0 | 1 | 0 | 0 | INVALID | — | — | — |
| M | 1 | M − 1 | 0 | 1 | 0 | 1 | true | true |

This argument still needs kernel checking and an executable refinement proof. After arithmetic, compare the recipient to the independent instruction to separate A from D. This step tests whether the proof can address a distinction an owner cares about.

## Aegis proof sequence

1. Select the smallest reusable component for the Aegis claim and pin its toolchain. Record exactly what replays. Evaluate the proposed [comparison and machine profiles](https://github.com/post-quantum-reserve/core/pull/215) independently. No assumption of access to the original generation service.
2. Retain the approved statement and all reachable definitions outside the prover workspace. Compare the kernel-checked theorem to that reference and audit transitive axioms. A deliberate statement change must fail comparison. Route amendments back through independent review.
3. Use [case A](trial.md) to distinguish inclusive limits from strict ones. Require a checked witness for the different rule, an accepted equivalent implementation and reachable passing and failing results. A failed proof search is inconclusive.
4. Pin the static AArch64 ELF digest, loaded bytes, instruction semantics, entry, calling convention, memory, loader and I/O assumptions. Establish the relation between the executed code and the frozen arithmetic report. Source or intermediate-language refinement and matching builds are useful separate results.
5. Give a second operator a complete offline bundle with statement, definitions, build pins, checker, proof objects, artifact and instructions. Rebuild, compare bytes and replay without the original prover. Change compiler version and repeat for the new artifact. Record discrepancies, wall time, memory, proof repair and residual assumptions. If only a model replays, publish that boundary.

Track setup, generation, checking and repair separately. Record wall time, peak memory, operator time, model usage and actual spend when known. Mark unavailable figures unknown. Compare the cost of the next property with the first.

For each result publish claim IDs, scope, approved reference and artifact digests, checker versions, reviewer, date, assumptions, exclusions, and outcome (checked proof, checked disproof or inconclusive). Keep observations separate. No inference extends to Connect, the browser, operating system, device firmware, physical display, network state or the authenticity of the original intent.
