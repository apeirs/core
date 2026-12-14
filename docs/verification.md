# Verifying a replacement client

**Goal.** A new operator should be able to establish which monetary rules a replacement client preserves, even if the original maintainer, AI provider and build service disappear. This is an engineering objective under [Architecture §8](../ARCHITECTURE.md#8-evidence-register--lean-proof-bar). Full client equivalence remains open.

## What to include with a new or changed claim

Put the following four items in the PR description or link to the relevant source and test. Reuse the [existing inventory](../lean/formalization.yaml). One record can cover a group of theorems sharing the same assumptions and tests. Routine edits without a verification claim need no form.

| Item | Evidence a second reader needs |
| --- | --- |
| Rule | Link to the approved revision, theorem name and the definitions that give the statement meaning. Name the decision it protects, input domain, assumptions and exclusions. Identify any proposed changes separately. |
| Scope | Identify the actual object checked, such as a mathematical model, extracted Rust function or exact executable. For a partial result, list what remains to connect it to validation. |
| Controls | Give a reachable positive case and a case that distinguishes the intended rule from a plausible alternative. For a replacement, also show equivalent behavior through a different derivation or implementation. Explain any inapplicable control. |
| Replay | Give a reproducible command or CI run, toolchain pin, revision, covered declarations, axiom report, results and missing checks. When an export is used, record its digest and how it was derived from those sources. |

**Worked example.** A bound on issuance can hold for two different schedules. In the [legacy fixture](../lean/monetary-invariants/MonetaryInvariants/EmissionSpec.lean), a shorter halving interval can still satisfy the cap. A reviewer must check the interval definition and indexing convention as well as the proof. The [Testnet target](../rfcs/specs/wave2-tier1-consensus.md) uses a different formula. For that target, check a correct alternate expression, an offset that moves one atom at height 6,253 and the 21 anchor pairs [discussed in #142](https://github.com/post-quantum-reserve/core/issues/142#issuecomment-7705456411). Passing examples alone cannot establish agreement at every height.

## Who decides what was proved?

1. **A human approves the claim.** Before accepting a proof, identify a reviewer-controlled reference outside the candidate's control, including the statement, transitive definitions, imports, domain assumptions and permitted axioms. A digest supplied by the proof author alone cannot establish approval. New specifications follow G1 and independent review. Pending proposals must say so.
2. **Any contributor can produce evidence.** Split large tasks into reusable lemmas. Give each a named statement and a way to check its premises. If the target needs an amendment, record the reason, old and proposed meaning, a distinguishing example or argument, and changes to prior coverage. Return it for the original approval process. Do not let the proof author silently change the target.
3. **A reviewer checks meaning and replay separately.** Start from the trusted base as in [REVIEW.md](../REVIEW.md#2-anti-slop-independence--safety-guardrails). Examine the dependencies that determine meaning. Check whether ordinary successful executions can satisfy the premises. Look for an implementation that always refuses valid work or silently narrows the input domain. Keep tests, kernel acceptance, reference comparison and a formal disproof distinct. A timeout, missing input or failed environment is inconclusive about mathematical truth.
4. **Preserve the actual boundary.** Run the applicable G0–G3 checks. Keep independent review on the current head. Archive the source and replay instructions with the evidence. An independent person should be able to regenerate it without the author’s model. No tool vendor, hosted prover or online approval service becomes part of block validation.

## From an abstract rule to a released client

| Claim | Additional evidence needed |
| --- | --- |
| Model | The statement follows from the declared assumptions. Include reachable examples or satisfiability arguments. A function used as an abstract primitive needs its own implementation evidence under §8(b). |
| Rust implementation | Connect the actual source to the model. For extraction, pin the translator, source inputs and configuration, regenerate and compare, then prove equivalence and state any assumptions about translations or external calls. Vectors and bounded checks keep their own scope. |
| Compiled implementation | Bind the theorem to the loaded bytes and platform semantics. Record build inputs, compiler flags, target, resource limits, runtime and external assumptions. Prove termination and the required output on the supported domain. Explain how the real caller reaches these bytes and uses the result. A reproducible build establishes byte identity only. |
| Replacement client | For the same network, supported state and raw input, establish the same valid and invalid decisions and resulting consensus state under the same approved rules. Include the origin of the state, chainwork and rollback followed by replay. Account separately for unavailable data, local clock deferral, resource failures and choices left to local policy. Only claim the coverage actually demonstrated. |

The last two rows are research goals. Neither is an additional Testnet admission condition. Repeating a claim for a new build requires showing that its evidence still applies.

## First measurements

- **Reference comparison ([#83](https://github.com/post-quantum-reserve/core/issues/83)).** Compare the current checks, [#81](https://github.com/post-quantum-reserve/core/pull/81) and [Lake Comparator](https://lean-lang.org/doc/reference/latest/Build-Tools-and-Distribution/Lake/) on the same named challenge. Check both altered definitions and alternate correct solutions. Establish sandbox support and default-target coverage separately. Add a blocking check only through a separate reviewed decision if the extra evidence justifies the cost.
- **Binary experiment ([#190](https://github.com/post-quantum-reserve/core/issues/190)).** Check a proposed cumulative supply using multiplication and inequalities. First prove a small Rust routine on one static AArch64 Linux build. Then rebuild with a changed compiler and repeat. The checker still needs a source of candidate answers. Avoid adding a consensus field. Measure work to produce, review, replay and repair the proof, peak memory and assumptions. Stop if the result cannot be tied to shipped bytes or reproduced independently at reasonable cost.
- **Recovery drill ([#71](https://github.com/post-quantum-reserve/core/issues/71)).** Give independent operators a replacement implementation, an equivalent optimization and an intentional rule difference. With the original service offline, record which rules they can check, which difference they can identify, and all unknowns. Keep the existing drill criteria.

The method draws on [Google DeepMind’s AlphaProof Code work](https://google-deepmind.github.io/code-verification/) on a specific Signal executable. Its [published artifacts](https://github.com/google-deepmind/code-verification/tree/72cffaefbd014bdc9dea1765251eb851cf02914a) are a reference. Evaluate licenses per component under G0 before any reuse. No dependency is introduced here.
