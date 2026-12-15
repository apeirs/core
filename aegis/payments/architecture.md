# Aegis Payments decision draft 1

For #222, #218 and #217. Synthetic design review only. No signing or payment authorization.

**Build a standalone offline reader first.** Use a native process for reproducibility. Test the same design on a separately administered display when the composition host is outside the trust boundary. Keep Suite as the comparison workflow. The first useful screen answers “Does this pay the recipient I recorded?” Cases A and D cost exactly the same.

| Placement | What it can establish under its assumptions | Cost and residual trust |
| --- | --- | --- |
| Native on the composition host | Recompute a proposal against an earlier record if the OS, storage and display are honest | Least friction. Shared OS can replace both the record and report. Local files expose payment history. |
| Browser or WASM | Same limited consistency check if the delivery origin, runtime and UI are honest | Easy distribution. Shared origin, updates and clipboard weaken separation. Needs separate artifact evidence. |
| Separate offline reader | Independent comparison if the payee channel, reader, import path for intent and its display are trusted | Additional device, update procedure and transcription work. Transfers disclose the proposal to another machine. |

A second window is insufficient. If one source supplies both the instruction and proposal, a world where the owner intended X and a world where they intended Y can give the reader identical bytes for X. Any deterministic reader returns the same answer in both worlds. Without independent intent, show consistency at most and withhold MATCH.

## Proposed frozen synthetic profile v1

Use this candidate for paper review. Freeze a real genesis value, address prefix, clock policy, test tooling and supported devices before an observed trial. Do not import personal records. Network identity comes from local configuration and independently authenticated evidence. Transaction bytes alone cannot establish it.

All custom frames start with four ASCII bytes identifying type and version, followed by a little-endian u32 payload byte count. Fixed integers are unsigned little-endian. Use raw 32-byte identifiers, outpoints in Bitcoin serialization order (32 bytes plus u32 index), scripts as exactly 22 bytes, satoshis as u64 bounded by 2,100,000,000,000,000. Reject noncanonical lengths, duplicate frames, trailing data and unknown tags. Bound the complete input to 4096 bytes before allocation. Each optional field starts with 00 absent or 01 present followed by its fixed value. Never default missing data to zero.

1. **Instruction AI01.** Before composition, the owner verifies the full address and amount over a separate payee channel on the trusted reader. Record in order genesis, instruction ID, monotonic u64 revision, u64 start and expiry (UTC seconds, start inclusive, expiry exclusive), allowed outpoint, u8 address length plus ASCII address, recipient script, payment, absolute fee cap, absolute debit cap, u8 change policy (0 forbid, 1 allow one verified output). Require positive payment, start below expiry and current local revision. Invalidate the old revision on edits. Read back the full address, amount, budgets and network. A hash alone authenticates no source.
2. **Proposal AP01.** Exact unsigned, non-witness Bitcoin serialization. Require version 2, one input with empty scriptSig and final sequence, one or two outputs, locktime zero. Minimal single-byte CompactSize counts and lengths only. The first output pays the recipient. A second must be distinct and independently established as change. This deliberate ordering restriction makes D and E unambiguous. Other arrangements are unsupported. Require positive amounts and bounded sums. For this profile the payload is 82 or 113 bytes. Preserve original bytes separately. No implicit signature mode is observable here.
3. **Evidence AE01.** In order, optional independently verified funding record (genesis, outpoint, amount, script, confirmation block ID), optional retained-output record (genesis, script, owner account ID), optional trusted current time u64 and optional locally current revision u64. Bind each record to the instruction ID by prefixing that ID to the payload. A separate trusted adapter must establish confirmation, spendability, input ownership, change derivation for the selected account and freshness. An uploaded assertion or wallet label cannot supply these premises. Missing provenance counts as absent. Record conflicts explicitly.
4. **Address rule.** Require the locally configured lowercase ASCII Bech32 prefix, separator, witness version zero, valid original Bech32 checksum, strict unpadded conversion to exactly 20 program bytes and exact canonical re-encoding. At most 90 characters. Compare the complete script 00 14 followed by that program with the instruction and output. A shared address prefix does not identify the chain.

## Obligations before implementation

| Claim | Proposed assertion and first missing evidence |
| --- | --- |
| T1 | Each accepted byte string decodes uniquely, consumes every byte and re-encodes identically. Preserve outpoint, ordered scripts and values, version, sequence and locktime. Parser and address refinement open. |
| T2 | For an authenticated current instruction, recipient agreement iff network, full script and amount agree. Prove substitution of any different supported first script forces rejection, even with missing change evidence. Provenance and display remain human assumptions. |
| T3 | Account for every output once. A single-output proposal establishes zero retained change. With a second output require permission and independent ownership. Unknown ownership leaves debit unknown. Contrary evidence rejects. |
| T4 | Fee equals verified input less all outputs. Debit equals verified input less established retention. Negative fee rejects and yields no consumable calculation. #223 handles limit flags only for established numbers. |
| T5 | MATCH iff supported, complete, consistent, current, permitted and within both inclusive caps. Preserve the sets of known failures and missing facts independently. Prove soundness and completeness, including reachable equality. |

For malformed or unsupported frames stop with INVALID or UNSUPPORTED and no actionable result. For decoded evidence retain all reliable facts. Conflicts invalidate the affected fact and add a violation. Compare the permitted outpoint, network, recipient, payment, policy, current revision and time independently. A known violation gives REJECT even alongside gaps. Otherwise any gap gives UNKNOWN. Only then can MATCH occur. Missing input hides fee and debit. Missing ownership still permits checking the fee from all outputs. Never call the five-word guard with invented values. A separate partial-information theorem is needed here.

## Two paper readings of the public controls

Reading 1 subtracts all outputs from the input for fee and retained value from input for debit. Reading 2 starts with the payment and solves payment + retained + fee = input, then adds fee to payment for debit only with established retention. For C and E the second output is visible for balancing even though ownership is unknown. Both readings also compare the full destination independently of cost.

| Case | Difference from A | Fee / debit by subtraction | Fee / debit by balancing | Verdict and retained reasons |
| --- | --- | --- | --- | --- |
| A | 200000 in, 50000 paid, 149000 retained, caps 1000 and 51000 | 1000 / 51000 | 1000 / 51000 | MATCH at equality |
| B | 148999 retained | 1001 / 51001 | 1001 / 51001 | REJECT fee and debit |
| C | Missing ownership | 1000 / ? | 1000 / ? | UNKNOWN ownership |
| D | Other recipient | 1000 / 51000 | 1000 / 51000 | REJECT recipient |
| E | D plus missing ownership | 1000 / ? | 1000 / ? | REJECT recipient, retain ownership gap |
| F | Missing funding value | ? / ? | ? / ? | UNKNOWN funding |
| G | 51000 in, one output | 1000 / 51000 | 1000 / 51000 | MATCH |
| H | Debit cap 50999 | 1000 / 51000 | 1000 / 51000 | REJECT debit |
| I | Fee cap 999 | 1000 / 51000 | 1000 / 51000 | REJECT fee |

These are same-author calculations. Require two independent readers of sealed original evidence and adjudication of any disagreement before closing #222. Do not score public examples as held-out results.

## Output, device boundary and decision to proceed

Proposed local receipt AR01 uses the same framing with a 4096-byte maximum payload. Include in order u32 policy version, SHA-256 of verifier artifact, SHA-256 of each complete AI01, AP01 and AE01 frame in that order, decision byte (0 INVALID, 1 UNSUPPORTED, 2 REJECT, 3 UNKNOWN, 4 MATCH), u32 violation and gap masks, optional fee and optional debit. Assign bits from zero in order to network, outpoint, funding, recipient, payment, change policy, ownership, time, revision, totals, fee, debit and provenance. Reject reserved bits. For framing errors issue only a local diagnostic. Keep original frames in memory for the review. Recompute and compare the whole receipt before display. A digest binds bytes under hash assumptions and cannot attest to the running binary.

Render the full expected and observed destinations, network, ordered outputs, funding reference, transaction fields, satoshis and caps, missing facts, violations, revision and unsigned scope. Require a checked renderer and consumer preserving every field and explicit unknowns. Clear stale displays on interruption, truncation, mismatched frames or missing originals. No partial MATCH. Default to local deletion when the session ends. Export only by owner choice. Even digests can link payments. OS, pixels, human comparison and evidence adapters remain trusted.

**T6 is separate.** No assurance continues into a device request today. A future trial must bind the exact reviewed fields to every request, require physical Trezor confirmation, and independently check returned serialization, expected witness and key, signature validity and SIGHASH_ALL commitment with the verified prevout. On change require fresh review. On cancellation, interruption or ambiguous return invalidate the session and treat signature existence as unknown. Withholding broadcast cannot revoke a signature.

**T7 is per artifact.** #221 covers a valid-only subtraction symbol. #223 targets two AArch64 decision symbols. Neither proves original frame I/O, loading, caller, display or device behavior. Record the compiler, code digest, ISA and checker pins, assumptions, time, memory and operator per replay. No coverage transfers to another build. The first missing link from the owner is evidence provenance, followed by T1 decoding.

**Next theorem** is T2 plus the T5 recipient rule over decoded facts. Hold every amount fixed and prove A/D separation and C/E gap preservation. Then discharge the decoding assumptions. More arithmetic alone cannot distinguish those pairs.

Use the [paired protocol](https://github.com/post-quantum-reserve/core/issues/218#issuecomment-7739187394) on the same supported hardware and versions. Compare ordinary Suite, Suite with identical independent intent and checklist, and the standalone reader with that record. Credit information gains to the checklist. Measure wrong approvals, holds, omissions, time and disclosures on unseen matched cases. Require zero false matches, correct known fields, reachable valid decisions and repeatable incremental value over the checklist. Stop at the checklist if it ties. Keep the reader standalone if it suffices. No comparative result has been observed.
