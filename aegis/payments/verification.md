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

## First theorem to review

Attempt T4 and the two limit comparisons from T5 on decoded amounts. Start with five unsigned 64-bit integers in a fixed 40-byte little-endian frame. They represent verified input I, recipient amount P, retained change C, fee limit F and debit limit D, respectively. Zero change here means established absence. Missing facts cannot be encoded as zero. The caller must establish these premises before applying any result.

Use natural numbers for the independent reference. If P + C exceeds I, return INVALID without reporting a fee or debit. Otherwise compute fee = I − P − C and debit = I − C. Report both amounts and the two independent comparisons fee ≤ F and debit ≤ D. The result is an arithmetic report, never a payment MATCH. In particular, it cannot decide [case D](trial.md). Prove termination and exact outputs for every supported frame including equality and sums beyond 64 bits. Freeze output encoding, malformed-frame handling, resource bounds, error exits and the consumer's rejection of incomplete output before starting proof search.

## Reproduction sequence

1. Pin one small, license-reviewed [DeepMind artifact](https://github.com/google-deepmind/code-verification) and its toolchain. Record exactly what replays. Evaluate the proposed [comparison and machine profiles](https://github.com/post-quantum-reserve/core/pull/215) independently. No assumption of access to the original generation service.
2. Retain the approved statement and all reachable definitions outside the prover workspace. Compare the kernel-checked theorem to that reference and audit transitive axioms. A deliberate statement change must fail comparison. Route amendments back through independent review.
3. Use [case A](trial.md) to distinguish inclusive limits from strict ones. Require a checked witness for the different rule, an accepted equivalent implementation and reachable passing and failing results. A failed proof search is inconclusive.
4. Pin the static AArch64 ELF digest, loaded bytes, instruction semantics, entry, calling convention, memory, loader and I/O assumptions. Establish the relation between the executed code and the frozen arithmetic report. Source or intermediate-language refinement and matching builds are useful separate results.
5. Give a second operator a complete offline bundle with statement, definitions, build pins, checker, proof objects, artifact and instructions. Rebuild, compare bytes and replay without the original prover. Change compiler version and repeat for the new artifact. Record discrepancies, wall time, memory, proof repair and residual assumptions. If only a model replays, publish that boundary.

For each result publish claim IDs, scope, approved reference and artifact digests, checker versions, reviewer, date, assumptions, exclusions, and outcome (checked proof, checked disproof or inconclusive). Keep observations separate. No inference extends to Connect, the browser, operating system, device firmware, physical display, network state or the authenticity of the original intent.
