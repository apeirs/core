#!/usr/bin/env python3
"""Independent zero-shared-code Continuon Aegis reference reader (aegis/reader-ref).

Uses explicit 2^N bitmask subset enumeration over pairwise-disjoint input sets,
derived solely from the written specification. Offline and stdlib-only.
"""

from __future__ import annotations


def canonical_order_tuple(order: dict) -> tuple[int, tuple[int, ...], int, int]:
    return (
        int(order["order_id"]),
        tuple(int(x) for x in order["inputs"]),
        int(order["verified_input_sum"]),
        int(order["matched_owner_change"]),
    )


def is_order_well_formed(order: dict) -> bool:
    inps = [int(x) for x in order["inputs"]]
    return (
        bool(inps)
        and len(set(inps)) == len(inps)
        and int(order["matched_owner_change"]) <= int(order["verified_input_sum"])
    )


def order_debit(order: dict) -> int:
    val = int(order["verified_input_sum"]) - int(order["matched_owner_change"])
    if val < 0:
        raise ValueError("matched_owner_change exceeds verified_input_sum")
    return val


def reconcile_distinct_orders(orders: list[dict]) -> tuple[list[dict], bool]:
    seen_by_id: dict[int, tuple[int, tuple[int, ...], int, int]] = {}
    distinct: list[dict] = []
    for o in orders:
        tup = canonical_order_tuple(o)
        oid = tup[0]
        if oid in seen_by_id:
            if seen_by_id[oid] != tup:
                return [], False
            continue
        if len(distinct) >= 16:
            return [], False
        seen_by_id[oid] = tup
        distinct.append(o)
    return distinct, True


def enumerate_max_subset_debit(excluded_inputs: set[int], orders: list[dict]) -> int:
    if len(orders) > 16:
        raise ValueError("order count exceeds 16-order cap")
    best = 0
    n = len(orders)
    for mask in range(1 << n):
        seen = set(excluded_inputs)
        valid = True
        total = 0
        for idx in range(n):
            if not (mask & (1 << idx)):
                continue
            inps = [int(x) for x in orders[idx]["inputs"]]
            if not inps or len(set(inps)) != len(inps) or (seen & set(inps)):
                valid = False
                break
            seen.update(inps)
            total += order_debit(orders[idx])
        if valid and total > best:
            best = total
    return best


def evaluate_trial_case(case: dict) -> dict:
    cand = case["candidate"]
    live = list(case["live_orders"])
    raw = [cand] + live

    cand_valid = is_order_well_formed(cand)
    live_valid = all(is_order_well_formed(o) for o in live)

    settled = int(case["settled_paid"])
    snap_bal = int(case["snapshot_balance"])

    candidate_debit = (
        order_debit(cand) if (bool(case["prevout_verified"]) and cand_valid) else None
    )
    min_known_pending = candidate_debit if candidate_debit is not None else 0

    if cand_valid and live_valid:
        dedup_comb, dedup_ok = reconcile_distinct_orders(raw)
    else:
        dedup_comb, dedup_ok = [], False

    can_search = cand_valid and live_valid and dedup_ok
    if can_search:
        dedup_live, _ = reconcile_distinct_orders(live)
        max_live = enumerate_max_subset_debit(set(), dedup_live)
        max_comb = enumerate_max_subset_debit(set(), dedup_comb)
        further = enumerate_max_subset_debit(set(int(x) for x in cand["inputs"]), dedup_live)
        raw_before = settled + max_live
        raw_if_auth = settled + max_comb
        raw_min_ret = max(0, snap_bal - max_comb)
    else:
        max_comb = 0
        raw_before = 0
        raw_if_auth = 0
        further = 0
        raw_min_ret = 0

    effective_pend = max_comb if can_search else min_known_pending

    protected = set(int(x) for x in case["protected_outpoints"])
    touches_prot = any(bool(protected & set(int(x) for x in o["inputs"])) for o in raw)
    fee_viol = bool(case["fee_known"]) and int(case["fee_sats"]) > int(case["fee_cap"])
    bud_viol = (settled + effective_pend) > int(case["budget"])
    floor_viol = bool(case["prevout_verified"]) and (
        snap_bal < int(case["reserve_floor"]) + effective_pend
    )

    if (
        not case["minimal_encoding"]
        or not case["prevout_consistent"]
        or not case["recipient_matches"]
        or not case["change_script_matches"]
        or not cand_valid
        or fee_viol
        or touches_prot
        or bud_viol
        or floor_viol
    ):
        verdict = "REJECT"
    elif (
        not case["in_profile"]
        or not case["prevout_verified"]
        or not case["fee_known"]
        or not case["change_control_known"]
        or not case["inventory_complete"]
        or not case["within_order_cap"]
        or not can_search
    ):
        verdict = "UNKNOWN"
    else:
        verdict = "MATCH"

    bounds_known = (
        cand_valid
        and bool(case["prevout_verified"])
        and bool(case["change_control_known"])
        and bool(case["inventory_complete"])
        and bool(case["within_order_cap"])
        and can_search
    )

    return {
        "verdict": verdict,
        "candidate_debit": candidate_debit,
        "before": raw_before if bounds_known else None,
        "if_authorized": raw_if_auth if bounds_known else None,
        "further_if_confirmed": further if bounds_known else None,
        "minimum_retained": raw_min_ret if bounds_known else None,
    }


def evaluate_firewall_case(case: dict) -> str:
    if int(case["total_minted"]) > int(case["locked_backing"]):
        return "REJECT"
    tag = case["payload_tag"]
    if tag in ("EIP7702_0x05", "DELEGATECALL_WRITE", "UNBOUNDED_DURABLE_NONCE", "REVERTING_ERC1271"):
        return "REJECT"
    if not tag.startswith("BOUNDED_TRANSFER:"):
        return "UNKNOWN"
    max_h = int(tag.split(":", 1)[1])
    if max_h < int(case["current_height"]):
        return "REJECT"
    min_c = int(case["min_required_clients"])
    if int(case["verified_clients"]) < min_c or min_c < 2:
        return "UNKNOWN"
    return "MATCH"


def evaluate_bip68_case(case: dict) -> bool:
    return int(case["confirm_height"]) + int(case["delay_blocks"]) <= int(case["tip_height"]) + 1
