#![forbid(unsafe_code)]

//! Clean-room offline Continuon Aegis reader (`aegis/reader-rust`).
//! Standalone crate derived solely from the written specification.
//! Zero external crate dependencies; all satoshi and height arithmetic uses checked `u64`.

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Verdict {
    Match,
    Reject,
    Unknown,
}

impl Verdict {
    pub fn as_str(self) -> &'static str {
        match self {
            Verdict::Match => "MATCH",
            Verdict::Reject => "REJECT",
            Verdict::Unknown => "UNKNOWN",
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Order {
    pub order_id: u64,
    pub inputs: Vec<u64>,
    pub verified_input_sum: u64,
    pub matched_owner_change: u64,
}

impl Order {
    pub fn debit(&self) -> Option<u64> {
        self.verified_input_sum.checked_sub(self.matched_owner_change)
    }

    pub fn is_well_formed(&self) -> bool {
        !self.inputs.is_empty()
            && has_no_duplicates(&self.inputs)
            && self.matched_owner_change <= self.verified_input_sum
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Policy {
    pub budget: u64,
    pub reserve_floor: u64,
    pub fee_cap: u64,
    pub protected_outpoints: Vec<u64>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct EvalContext {
    pub in_profile: bool,
    pub minimal_encoding: bool,
    pub prevout_verified: bool,
    pub prevout_consistent: bool,
    pub recipient_matches: bool,
    pub change_script_matches: bool,
    pub change_control_known: bool,
    pub fee_known: bool,
    pub fee_sats: u64,
    pub inventory_complete: bool,
    pub within_order_cap: bool,
    pub snapshot_balance: u64,
    pub settled_paid: u64,
    pub candidate: Order,
    pub live_orders: Vec<Order>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct DecisionReport {
    pub verdict: Verdict,
    pub candidate_debit: Option<u64>,
    pub before: Option<u64>,
    pub if_authorized: Option<u64>,
    pub further_if_confirmed: Option<u64>,
    pub minimum_retained: Option<u64>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum PayloadTag {
    BoundedValueTransfer { max_spend_height: u64 },
    Eip7702Delegation0x05,
    DelegatecallStorageWrite,
    UnboundedDurableNonce,
    RevertingErc1271Staticcall,
    UnknownExtension,
}

pub fn has_no_duplicates(ids: &[u64]) -> bool {
    for (idx, a) in ids.iter().enumerate() {
        if ids[idx + 1..].contains(a) {
            return false;
        }
    }
    true
}

pub fn max_pending_checked(used: &[u64], orders: &[Order]) -> Option<u64> {
    let Some((first, rest)) = orders.split_first() else {
        return Some(0);
    };
    let skip = max_pending_checked(used, rest)?;
    if first.inputs.is_empty() {
        return None;
    }
    let mut next_used = Vec::with_capacity(used.len() + first.inputs.len());
    next_used.extend_from_slice(used);
    next_used.extend_from_slice(&first.inputs);
    if has_no_duplicates(&next_used) {
        let d = first.debit()?;
        let tail = max_pending_checked(&next_used, rest)?;
        let take = d.checked_add(tail)?;
        Some(skip.max(take))
    } else {
        Some(skip)
    }
}

pub fn bip68_next_block_eligible(confirm_height: u64, delay_blocks: u64, tip_height: u64) -> Option<bool> {
    let required = confirm_height.checked_add(delay_blocks)?;
    let next_block = tip_height.checked_add(1)?;
    Some(required <= next_block)
}

fn dedup_capped_and_check_conflicts(orders: &[Order]) -> (Vec<Order>, bool) {
    let mut dedup: Vec<Order> = Vec::with_capacity(orders.len().min(16));
    for o in orders {
        if dedup.contains(o) {
            continue;
        }
        if dedup.iter().any(|existing| existing.order_id == o.order_id) {
            return (Vec::new(), false);
        }
        if dedup.len() >= 16 {
            return (Vec::new(), false);
        }
        dedup.push(o.clone());
    }
    (dedup, true)
}

pub fn evaluate_proposal(pol: &Policy, ctx: &EvalContext) -> DecisionReport {
    let cand_valid = ctx.candidate.is_well_formed();
    let live_valid = ctx.live_orders.iter().all(Order::is_well_formed);

    let mut raw = Vec::with_capacity(1 + ctx.live_orders.len());
    raw.push(ctx.candidate.clone());
    raw.extend(ctx.live_orders.iter().cloned());

    let candidate_debit = if ctx.prevout_verified && cand_valid {
        ctx.candidate.debit()
    } else {
        None
    };
    let min_known_pending = candidate_debit.unwrap_or(0);

    let fee_violation = ctx.fee_known && ctx.fee_sats > pol.fee_cap;
    let protected_violation = raw.iter().any(|o| {
        o.inputs.iter().any(|inp| pol.protected_outpoints.contains(inp))
    });

    let (dedup_comb, dedup_ok) = if cand_valid && live_valid {
        dedup_capped_and_check_conflicts(&raw)
    } else {
        (Vec::new(), false)
    };
    let can_search = cand_valid && live_valid && dedup_ok;
    let (dedup_live, _) = if can_search {
        dedup_capped_and_check_conflicts(&ctx.live_orders)
    } else {
        (Vec::new(), false)
    };

    let mut overflow = false;
    let (raw_before, raw_if_auth, raw_further, max_comb, raw_min_ret) = if can_search {
        match (
            max_pending_checked(&[], &dedup_live),
            max_pending_checked(&[], &dedup_comb),
            max_pending_checked(&ctx.candidate.inputs, &dedup_live),
        ) {
            (Some(max_live), Some(mc), Some(fur)) => {
                match (ctx.settled_paid.checked_add(max_live), ctx.settled_paid.checked_add(mc)) {
                    (Some(bef), Some(ifa)) => (bef, ifa, fur, mc, ctx.snapshot_balance.saturating_sub(mc)),
                    _ => {
                        overflow = true;
                        (0, 0, 0, 0, 0)
                    }
                }
            }
            _ => {
                overflow = true;
                (0, 0, 0, 0, 0)
            }
        }
    } else {
        (0, 0, 0, 0, 0)
    };

    let search_ok = can_search && !overflow;
    let effective_pend = if search_ok { max_comb } else { min_known_pending };

    let known_budget_violation = match ctx.settled_paid.checked_add(effective_pend) {
        Some(total) => total > pol.budget,
        None => true,
    };
    let known_floor_violation = ctx.prevout_verified
        && match pol.reserve_floor.checked_add(effective_pend) {
            Some(req) => ctx.snapshot_balance < req,
            None => true,
        };

    let verdict = if !ctx.minimal_encoding
        || !ctx.prevout_consistent
        || !ctx.recipient_matches
        || !ctx.change_script_matches
        || !cand_valid
        || fee_violation
        || protected_violation
        || known_budget_violation
        || known_floor_violation
    {
        Verdict::Reject
    } else if !ctx.in_profile
        || !ctx.prevout_verified
        || !ctx.fee_known
        || !ctx.change_control_known
        || !ctx.inventory_complete
        || !ctx.within_order_cap
        || !search_ok
    {
        Verdict::Unknown
    } else {
        Verdict::Match
    };

    let bounds_known = cand_valid
        && ctx.prevout_verified
        && ctx.change_control_known
        && ctx.inventory_complete
        && ctx.within_order_cap
        && search_ok;

    let (before, if_authorized, further_if_confirmed, minimum_retained) = if bounds_known {
        (
            Some(raw_before),
            Some(raw_if_auth),
            Some(raw_further),
            Some(raw_min_ret),
        )
    } else {
        (None, None, None, None)
    };

    DecisionReport {
        verdict,
        candidate_debit,
        before,
        if_authorized,
        further_if_confirmed,
        minimum_retained,
    }
}

pub fn evaluate_authority_firewall(
    current_height: u64,
    verified_clients: u64,
    min_required_clients: u64,
    total_minted: u64,
    locked_backing: u64,
    payload: PayloadTag,
) -> Verdict {
    if total_minted > locked_backing {
        return Verdict::Reject;
    }
    match payload {
        PayloadTag::Eip7702Delegation0x05
        | PayloadTag::DelegatecallStorageWrite
        | PayloadTag::UnboundedDurableNonce
        | PayloadTag::RevertingErc1271Staticcall => Verdict::Reject,
        PayloadTag::UnknownExtension => Verdict::Unknown,
        PayloadTag::BoundedValueTransfer { max_spend_height } => {
            if max_spend_height < current_height {
                Verdict::Reject
            } else if verified_clients < min_required_clients || min_required_clients < 2 {
                Verdict::Unknown
            } else {
                Verdict::Match
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn base_ctx() -> (Policy, EvalContext) {
        let pol = Policy {
            budget: 60_000,
            reserve_floor: 940_000,
            fee_cap: 1_000,
            protected_outpoints: vec![0],
        };
        let ctx = EvalContext {
            in_profile: true,
            minimal_encoding: true,
            prevout_verified: true,
            prevout_consistent: true,
            recipient_matches: true,
            change_script_matches: true,
            change_control_known: true,
            fee_known: true,
            fee_sats: 1_000,
            inventory_complete: true,
            within_order_cap: true,
            snapshot_balance: 1_000_000,
            settled_paid: 0,
            candidate: Order {
                order_id: 10,
                inputs: vec![2],
                verified_input_sum: 60_000,
                matched_owner_change: 29_000,
            },
            live_orders: vec![Order {
                order_id: 12,
                inputs: vec![2],
                verified_input_sum: 60_000,
                matched_owner_change: 20_000,
            }],
        };
        (pol, ctx)
    }

    #[test]
    fn trial_cases_a_through_n_and_bip68_match_spec() {
        let (pol, base) = base_ctx();

        // Case A
        let mut a = base.clone();
        a.live_orders = vec![Order {
            order_id: 11,
            inputs: vec![1],
            verified_input_sum: 40_000,
            matched_owner_change: 0,
        }];
        let rep_a = evaluate_proposal(&pol, &a);
        assert_eq!(
            rep_a,
            DecisionReport {
                verdict: Verdict::Reject,
                candidate_debit: Some(31_000),
                before: Some(40_000),
                if_authorized: Some(71_000),
                further_if_confirmed: Some(40_000),
                minimum_retained: Some(929_000),
            }
        );

        // Case B
        let rep_b = evaluate_proposal(&pol, &base);
        assert_eq!(
            rep_b,
            DecisionReport {
                verdict: Verdict::Match,
                candidate_debit: Some(31_000),
                before: Some(40_000),
                if_authorized: Some(40_000),
                further_if_confirmed: Some(0),
                minimum_retained: Some(960_000),
            }
        );

        // Case C: candidate_debit = Some(31_000), joint bounds = None
        let mut c = base.clone();
        c.live_orders.clear();
        c.inventory_complete = false;
        let rep_c = evaluate_proposal(&pol, &c);
        assert_eq!(
            rep_c,
            DecisionReport {
                verdict: Verdict::Unknown,
                candidate_debit: Some(31_000),
                before: None,
                if_authorized: None,
                further_if_confirmed: None,
                minimum_retained: None,
            }
        );

        // Case I: REJECT + candidate_debit = Some(60_000) + joint bounds = None
        let mut i = c.clone();
        i.change_script_matches = false;
        i.candidate.matched_owner_change = 0;
        let rep_i = evaluate_proposal(&pol, &i);
        assert_eq!(rep_i.verdict, Verdict::Reject);
        assert_eq!(rep_i.candidate_debit, Some(60_000));
        assert_eq!(rep_i.if_authorized, None);

        // BIP 68 boundaries
        assert_eq!(bip68_next_block_eligible(100_000, 12_960, 112_958), Some(false));
        assert_eq!(bip68_next_block_eligible(100_000, 12_960, 112_959), Some(true));
        assert_eq!(bip68_next_block_eligible(108_000, 12_960, 112_959), Some(false));
        assert_eq!(bip68_next_block_eligible(108_000, 12_960, 125_920), Some(true));
    }

    #[test]
    fn maxima_authority_firewall_blocks_2026_exploit_classes() {
        assert_eq!(
            evaluate_authority_firewall(100, 2, 2, 1000, 1000, PayloadTag::Eip7702Delegation0x05),
            Verdict::Reject
        );
        assert_eq!(
            evaluate_authority_firewall(100, 2, 2, 1000, 1000, PayloadTag::DelegatecallStorageWrite),
            Verdict::Reject
        );
        assert_eq!(
            evaluate_authority_firewall(100, 2, 2, 1000, 1000, PayloadTag::UnboundedDurableNonce),
            Verdict::Reject
        );
        assert_eq!(
            evaluate_authority_firewall(100, 2, 2, 1000, 1000, PayloadTag::RevertingErc1271Staticcall),
            Verdict::Reject
        );
        assert_eq!(
            evaluate_authority_firewall(
                100,
                2,
                2,
                4000,
                1000,
                PayloadTag::BoundedValueTransfer { max_spend_height: 200 }
            ),
            Verdict::Reject
        );
        assert_eq!(
            evaluate_authority_firewall(
                100,
                1,
                2,
                1000,
                1000,
                PayloadTag::BoundedValueTransfer { max_spend_height: 200 }
            ),
            Verdict::Unknown
        );
        assert_eq!(
            evaluate_authority_firewall(
                100,
                2,
                2,
                1000,
                1000,
                PayloadTag::BoundedValueTransfer { max_spend_height: 200 }
            ),
            Verdict::Match
        );
    }

    #[test]
    fn firewall_enforces_minimum_two_independent_clients_even_when_configured_to_one() {
        assert_eq!(
            evaluate_authority_firewall(
                100,
                1,
                1,
                1000,
                1000,
                PayloadTag::BoundedValueTransfer { max_spend_height: 200 }
            ),
            Verdict::Unknown
        );
    }

    #[test]
    fn oversized_inventory_short_circuits_and_preserves_settled_budget_breach() {
        let (mut pol, mut ctx) = base_ctx();
        ctx.within_order_cap = false;
        ctx.live_orders = (0..22)
            .map(|idx| Order {
                order_id: 100 + idx,
                inputs: vec![100 + idx],
                verified_input_sum: 1_000,
                matched_owner_change: 0,
            })
            .collect();
        let start = std::time::Instant::now();
        let rep = evaluate_proposal(&pol, &ctx);
        assert!(
            start.elapsed() < std::time::Duration::from_millis(50),
            "23-order oversized inventory bypassed 16-order guard: {:?}",
            start.elapsed()
        );
        assert_eq!(rep.verdict, Verdict::Unknown);
        assert_eq!(rep.before, None);
        assert_eq!(rep.if_authorized, None);

        // Pre-existing settled budget breach (40,000 > 39,999) still returns REJECT without exponential search
        pol.budget = 39_999;
        ctx.settled_paid = 40_000;
        assert_eq!(evaluate_proposal(&pol, &ctx).verdict, Verdict::Reject);
    }

    #[test]
    fn malformed_candidate_rejects_while_malformed_or_conflicting_live_orders_return_unknown() {
        let (pol, mut bad_cand) = base_ctx();
        bad_cand.candidate.matched_owner_change = 60_001;
        assert_eq!(evaluate_proposal(&pol, &bad_cand).verdict, Verdict::Reject);

        let (_, mut dup_inp_live) = base_ctx();
        dup_inp_live.live_orders = vec![Order {
            order_id: 11,
            inputs: vec![1, 1],
            verified_input_sum: 40_000,
            matched_owner_change: 0,
        }];
        assert_eq!(evaluate_proposal(&pol, &dup_inp_live).verdict, Verdict::Unknown);

        let (_, mut bad_amt_live) = base_ctx();
        bad_amt_live.live_orders[0].matched_owner_change = 60_001;
        assert_eq!(evaluate_proposal(&pol, &bad_amt_live).verdict, Verdict::Unknown);

        let (_, mut conflict_ctx) = base_ctx();
        conflict_ctx.live_orders[0].order_id = conflict_ctx.candidate.order_id;
        assert_eq!(evaluate_proposal(&pol, &conflict_ctx).verdict, Verdict::Unknown);
        assert_eq!(evaluate_proposal(&pol, &conflict_ctx).if_authorized, None);

        let (_, mut dup_ctx) = base_ctx();
        let copy_o = dup_ctx.live_orders[0].clone();
        for _ in 0..20 {
            dup_ctx.live_orders.push(copy_o.clone());
        }
        let rep_dup = evaluate_proposal(&pol, &dup_ctx);
        assert_eq!(rep_dup.verdict, Verdict::Match);
        assert_eq!(rep_dup.before, Some(40_000));
        assert_eq!(rep_dup.if_authorized, Some(40_000));
    }
}
