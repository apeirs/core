# Aegis Payments

**First engineering milestone · design only · [#217](https://github.com/post-quantum-reserve/core/issues/217)**

Can someone send Bitcoin with their existing Trezor and independently check that the payment matches their original instruction? Start with one ordinary transfer. Compare the evidence with [Trezor Suite Web](https://suite.trezor.io/web/) on the same hardware. A claim of additional protection needs a named property, the conditions under which it holds and a reproducible comparison.

This phase uses synthetic evidence only. It provides no wallet, device connection, signing, broadcast or custody service. Never put personal wallet records in public fixtures.

## Verification ambition

Prove as much of the owner's actual payment decision as possible, from independent intent and original transaction bytes through the exact executable, explanation and eventual device interaction. Aim to demonstrate a strict improvement over Suite for specific harms under matched conditions. Publish the boundary even when no advantage is established.

Review the [end-to-end proof and comparison goals](verification.md#long-term-goal--prove-the-payment-decision-end-to-end) from day one. The arithmetic pilot tests the tools. Cases A and D have identical arithmetic and require opposite decisions. The full verifier must explain why.

## Start two experiments now

| Work | First deliverable | Decision |
| --- | --- | --- |
| [Payment and Suite comparison](https://github.com/post-quantum-reserve/core/issues/218) | [Hand-worked decisions and comparison protocol](trial.md) | Can the owner obtain independent evidence and make a better decision, or independently substantiate a guarantee? |
| [Aegis proof using AlphaProof Code tools](https://github.com/post-quantum-reserve/core/issues/219) | [One original fee and debit theorem](verification.md), then independent replay for the pinned executable | What can we recheck after rebuilding, at what cost and with what assumptions? |

Neither experiment depends on Core Testnet, a new asset or a new hardware device. Finish both reports even if one is inconclusive.

## Order of work

1. Freeze the payment meaning, independent evidence sources and held-out comparison. In parallel, validate selected tools on one example and prove the Aegis calculation. Extend it to the exact executable. Full Signal replay is optional. Keep independent review of the statement separate from proof generation.
2. Build two read-only readers from the approved rules. Compare reports on fresh original bytes before disclosing the answers. Resolve disagreements against separately obtained facts. Require correct known amounts and decisions, zero false matches and reachable matches. Report every hold.
3. Review the evidence. If Suite provides equivalent evidence and decisions with comparable effort, publish the results and stop expanding. If only the proof is useful, keep a standalone verifier. If only the reader helps, describe its measured behavior and leave binary assurance open.
4. Only after separate approval, test the proposed device interface in an emulator. A later physical test would use a dedicated test device and test network after compatibility review. A real-value pilot requires a new decision. No earlier result authorizes it.

## Where the device fits

In a future integration, compare the proposed transaction with an instruction captured independently of the proposal. Keep hardware confirmation mandatory. Compare the returned signed transaction with the approved payment before any separate broadcast decision. The [Connect signing interface](https://connect.trezor.io/9/methods/bitcoin/signTransaction/) is a candidate adapter. Keep it outside the mathematical core and document how each representation maps to the approved bytes.

A match describes the evidence supplied. It cannot authenticate an instruction supplied by the same compromised interface, establish what a physical screen showed, or restrict use of the device through another application. A signature may be usable as soon as it exists. Declining broadcast cannot revoke it. A receipt should identify what was checked and what remains assumed, with sensitive evidence kept local.

## Relationship to the treasury work

This plan takes priority over the ten-week Maxima schedule in [#200](https://github.com/post-quantum-reserve/core/issues/200). The [treasury trial](../trial.md) retains its original P2WSH rules, cases and [V1–V5 obligations](../verification.md). Its readers and proofs need an explicit mapping before reuse. Keep agent authority, recovery, Guard, other chains and post-quantum custody as later research. No existing proof or benchmark transfers by name.
