# Before any signature leaves the emulator

Candidate contract for [#227](https://github.com/post-quantum-reserve/core/issues/227). Review this change before writing the universal proof. Freeze HandoffSpec.lean and the [#233 observation](https://github.com/post-quantum-reserve/core/blob/bccd6738283dd4e1cc33a04b1b0887047dd398ef/aegis/payments/experiments/regtest/fixture.json) at their reviewed revisions. Approval of this PR requires independent review. The repository's automated spec lock currently does not cover this directory.

## Review target

Require both AllPrefixes and BeforeRelease of a separate implementation, with its actual initial state and event transition. For every input history, compare the complete host emissions at every step with the reference, including silence. There is no successful-completion hypothesis. A correct proposal must be able to progress. A blanket refusal fails this contract. A signature can arrive in any request or finish, including the very first receive. AllPrefixes covers finish and interrupted histories as well. BeforeRelease states the nonterminal case separately. It never infers release timing from the sample.

The first offer is SignTx. The reference then requires a 27-request schedule selected by approved output order including three normal-channel button acknowledgements. Each accepted offer equals the entire framed encoding computed from the approved facts, with no missing, duplicate or extra fields. A wrong epoch, wrong order, unknown request, cancellation or mismatch permanently closes the session. Parse failures map to abort. Each fresh attempt requires a new approval. Repeated requests at different positions get the same answer. The result field confers no authority. The result assembler remains responsible for returned chunks and signatures.

## What reviewers must challenge

* **Approval.** Scope is exactly the two-input Regtest template of #233, including both output orders, paths, prior transaction structure and amounts. A separate trusted validator must bind the authenticated instruction, account, unsigned bytes, funding transaction, path ownership and reserved change index to the immutable fields before SignTx. Require 32-byte hashes, uint32 indices and 22-byte witness scripts. The Lean reference is total on arbitrary values. Only validated values represent payments. It does not establish authentication or these Bitcoin facts.
* **Parsing.** Verify that current and previous requests, indices, transaction hashes, confirmation types and result fields are classified faithfully. Request keys assume a checked prior hash. The typed event theorem alone cannot establish protobuf decoder fidelity.
* **Enforcement.** No bytes of an unverified message may cross the writer boundary, including the first packet. A transport error can leave a prefix of an authorized message. Close the session on error. Exclusive transport, single-threaded execution, fresh epochs, packet integrity and an honest device remain assumptions. Another writer, an untrusted approval source or a compromised process can invalidate the claim. A button acknowledgement carries no evidence of human consent.
* **Limits.** This is host output safety. It cannot prove which digest firmware signs, prevent a device releasing a signature, or retract one. Signing the approved payment additionally requires device interpretation, signature scope and independent intent binding. No wallet comparison follows.

## Public compatibility test

Use Lean 4.35.0 and python-bitcoinlib 0.12.2. Run `lean HandoffSpec.lean` and `python3 replay.py /path/to/fixture.json` from here. The script checks SHA-256 2caf3f698a8cf8f6f955ab3ba0911514e1e3e74750397227fed0488176627b88 before reading facts. The reference matched all 28 recorded outgoing messages including padding. This executable example checks neither the universal propositions nor the origin of approval. It is public author data. Keep independent tests separate under #231.

### Second observation before review

The first draft assumed that both outputs precede the two recipient prompts. A fresh emulator run with recipient first disproved that assumption. Run `python3 replay.py recipient-first.json` for the second public observation (SHA-256 f9870e01b3b4fb8bdba289b3f35953c2bffb74f0ed99349d6f0c23929279b80a). It uses the same #233 harness with shuffling disabled to force that order. Both confirm_output requests occur directly after the recipient and before the change request. The reference now selects only the appropriate sequence for each approved order. Freeze both fixtures at the reviewed revision. No independent review has been counted.
