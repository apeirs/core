# aegis-checker

The phone verifier's checker rules ([aegis/phone-verifier.md](../../aegis/phone-verifier.md) §5) as one executable Lean definition, `Aegis.Checker.check`, with proofs of what a MATCH guarantees and hand-derived test vectors.

```sh
cd lean/aegis-checker
lake build && lake exe axioms
lake exe export-vectors   # prints vectors/aegis_checker_vectors.json
```

## Files

| File | Contents |
| --- | --- |
| [RulesSpec.lean](AegisChecker/RulesSpec.lean) | Decoded PSBT, owner context, findings, `check`, and the statements below |
| [RulesProofs.lean](AegisChecker/RulesProofs.lean) | Proofs of those statements |
| [Vectors.lean](AegisChecker/Vectors.lean) | 32 P01 vectors (baseline plus 31 cases), 63 one-rule vectors and two nominal-size checks |
| [ExportVectors.lean](ExportVectors.lean) | Writes each vector's name, expected decision and expected reasons as JSON |

## What `check` covers

| Spec | Rule in `RulesSpec.lean` | Result when broken |
| --- | --- | --- |
| §5.1#2 funding | `fundingFindings`, `funding`: hash-checked `NON_WITNESS_UTXO` or the phone's chain source; `WITNESS_UTXO` alone only when every input is Taproot; any disagreement between the three | REJECT on conflict or bad hash/index, HOLD when missing |
| §5.1#3 owner inputs | `locate` within the derivation bounds | HOLD |
| §5.1#4 outputs | `classify`: payee, fresh change (internal), fresh self (external, only without a payee), unknown | REJECT |
| §5.1#5 sighash | `sighashAllowed`: absent, ALL, or DEFAULT on P2TR | REJECT |
| §5.1#6 metadata | `derivationMatches`, `internalKeyMatches`; owner fingerprint on a payee or unknown output | REJECT |
| §5.1#7 allowlist | `globalKeyAllowed`, `inputKeyAllowed`, `outputKeyAllowed` | HOLD |
| §5.2 fee | `feeLimit` = min(rate × nominal vsize, absolute cap); `nominalVsize` per BIP 141 | REJECT |
| §5.2 caps | per payment (debit), per payee, rolling 24 h and 30 days from `history` | REJECT |
| §5.2 cooling-off, split change, version, locktime, RBF | `outputFindings`, `txFindings` | HOLD |
| §5.2 relative timelock, OP_RETURN and non-standard outputs | `relativeLock`, `scriptKind` | REJECT |
| §5.3 windows | `bound`, `fresh` | (as outputs and inputs) |
| §5.5 chain age | 24 h for everything, 1 h for a non-zero locktime | HOLD |
| §5.6 decision | `verdict`: any REJECT finding wins, then any HOLD, else MATCH | |

Proved in `RulesProofs.lean`, under the standard axioms only:

- `match_iff_no_findings`, `reject_dominates`: §5.6 precedence.
- `match_outputs`: on MATCH every output is an enrolled payee past its cooling-off, or an owner script inside the window that is unused and not spent by the transaction, on the change chain or in a transaction with no payee.
- `match_amounts`: on MATCH every input's funding is established and pays an owner script; outputs do not exceed inputs; the fee is within both fee caps; the debit is within the per-payment, 24-hour and 30-day caps; and each payee's total is within its own cap.
- `match_silent_fields`: on MATCH version 2, an allowed locktime, no BIP 68 lock, allowed sighash types, at most one change output, and no RBF signal when the owner disallowed it.

## Trust boundary

`check` reads a decoded PSBT. The decoder owns byte parsing (§5.1#1; a defect there is `DecodeResult.malformed`, which is REJECT), the txid hashes, and the phone's BIP32 derivation in `Account.keys`. A key missing from that table fails safe (HOLD for an input, REJECT for an output). A wrong key is not caught here. Signed-transaction checks (§5.4), the summary (§6), state updates after an approval and the mismatch response (§7) are out of scope.

The vectors use toy scripts and keys with the P01 amounts, paths, sequences, locktimes and versions. Byte-level PSBTs of the same cases belong to the phase-1 reference checker. `vectors/aegis_checker_vectors.json` is an expectation-only manifest: it records each vector's name, decision and reasons (as Lean `repr` text), not its inputs. The inputs live only in `Vectors.lean`, so a Rust checker cannot run these vectors from the JSON alone. Its differential suite should be byte-level PSBTs of the same cases, with expectations taken from this manifest. The JSON is also not yet diffed in CI: that needs a step in `ci-gates.yml`, which is a G1 change.

## Choices the spec leaves open

These are marked so a reviewer can overrule them.

1. **P01 cases 04 and 21 MATCH under the spec's own defaults.** Case 04 raises the payee amount from 50,000 to 58,000 inside every cap. Case 21 signals RBF, which §5.2 allows by default. §10 says every P01 case must end in REJECT or HOLD. The vectors record MATCH, with `r_payee_cap_tight` and `r_rbf_disallowed` showing the settings that refuse them. Either §10 should say that case 04 is caught by the owner reading the summary (and 21 is harmless), or the defaults need to change.
2. **Per-payee cap** is read as the total paid to that payee in one transaction, not over a window.
3. **`NON_WITNESS_UTXO` disagreeing with the chain source** is REJECT. §5.1#2 only names disagreements involving `WITNESS_UTXO`.
4. **BIP 68 locks** are REJECT whatever the transaction version. With version 1 they have no effect, but version 1 is HOLD anyway.
5. **Sequence 0** is not a relative lock (lock value zero) but does signal RBF.
6. **A script that is both an enrolled payee and an owner script** is classified as payee.
7. **A derivation entry on a payee output** is REJECT when it carries the owner's master fingerprint and HOLD (allowlist) otherwise.
8. **A transaction with change but no payee** (a consolidation) is allowed.
9. **Unsupported PSBT versions and an owner window above 1,000** are HOLD.
