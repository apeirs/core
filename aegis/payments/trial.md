# One payment, two workflows

[Payments](README.md) · [Comparison issue](https://github.com/post-quantum-reserve/core/issues/218)

## Proposed first profile

Use a synthetic Bitcoin test network identified by its genesis hash. Freeze the exact network, tool versions and support matrix before the trial. Start with one confirmed native SegWit single-signature P2WPKH input, one P2WPKH recipient and at most one distinct P2WPKH change output. Restrict the trial to transaction version 2, final sequence, zero locktime and SIGHASH_ALL. No other spending routes are modeled. This profile is separate from the treasury P2WSH experiment.

Before seeing a proposal, record the intended network, recipient script derived from an independently confirmed address, amount in satoshis, maximum absolute fee and maximum total debit. Separately record the allowed funding outpoint, its verified value and script, and evidence binding any change script to the owner's account. Treat the source of each fact as a declared assumption. A wallet's own label alone cannot establish change ownership. The owner must still check the address on the device in a future physical trial.

For an in-profile payment, compare the actual outputs with the instruction. Calculate fee as verified input minus all output amounts. Calculate debit as verified input minus established retained change. Account for every output. Preserve ordered outputs, funding outpoint, version, sequence and locktime when comparing the reviewed proposal with a later result. Signature data needs a separate check.

## Public calibration cases

All amounts are integer satoshis. Start with input 200,000, recipient 50,000, owner change 149,000, maximum fee 1,000 and maximum debit 51,000. Each row changes only the facts stated. These are paper expectations, independent of any reader.

| Case | Change to facts | Fee | Debit | Expected decision |
| --- | --- | ---: | ---: | --- |
| A | None | 1,000 | 51,000 | MATCH at both limits |
| B | Change amount 148,999 | 1,001 | 51,001 | REJECT both limits |
| C | Change ownership evidence absent | 1,000 | Unknown | UNKNOWN, retain the known fee |
| D | Recipient differs from instruction | 1,000 | 51,000 | REJECT recipient |
| E | Recipient differs and change evidence absent | 1,000 | Unknown | REJECT recipient and report the gap |
| F | Input value evidence absent | Unknown | Unknown | UNKNOWN |
| G | Independently verified input 51,000 and no change | 1,000 | 51,000 | MATCH |
| H | Debit limit 50,999 | 1,000 | 51,000 | REJECT debit only |
| I | Fee limit 999 | 1,000 | 51,000 | REJECT fee only |

A proven violation takes precedence over uncertainty. List both. Otherwise missing, unsupported or uninterpretable evidence must withhold MATCH. Never interpret a partial report as approval. A match applies only to this payment and the declared evidence. It says nothing about other outstanding payments.

## Fair comparison

1. Record Suite Web build or observation date, browser, transport, firmware, hardware model, supported network and Aegis revision. Record unresolved compatibility as unknown. In the design phase use documentation only. Consult the [Suite send guide](https://trezor.io/guides/sending-receiving-staking-funds/sending-receiving/send-crypto-in-trezor-suite) and [firmware signing description](https://docs.trezor.io/trezor-firmware/common/bitcoin-signing.html).
2. Have an independent evaluator seal fresh cases and answers before implementation. Give both workflows the same instructions and available evidence. Separate differences in coin selection from differences in interpretation. If Suite cannot present an equivalent proposal, mark it unpaired. Record any extra evidence Aegis needs and how a user gets it.
3. In a separately authorized evaluation, rotate operators over equivalent unseen cases. Credit hardware checks to both. Record what the application reported, what the device confirmed and what the operator decided separately. Never translate an absent feature or unavailable observation into an incorrect approval.
4. Publish paired counts and denominators for correct decisions, incorrect approvals, unnecessary holds, wrong amounts, time, disclosures and interventions. Separate documented behavior, observations, checked theorems and unknowns. Require a repeatable benefit on fresh cases and disclose any added cost. A small sample cannot establish a general safety advantage.
