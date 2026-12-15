#!/usr/bin/env python3
"""Independent zero-shared-code Continuon Aegis reference reader (aegis/reader-ref).

Uses explicit 2^N bitmask subset enumeration over pairwise-disjoint input sets,
derived solely from the written specification. Offline and stdlib-only.
"""

from __future__ import annotations


def order_debit(order: dict) -> int:
    val = int(order["verified_input_sum"]) - int(order["matched_owner_change"])
    if val < 0:
        raise ValueError("matched_owner_change exceeds verified_input_sum")
    return val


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
    combined = [cand] + live
    settled = int(case["settled_paid"])
    snap_bal = int(case["snapshot_balance"])

    max_live = enumerate_max_subset_debit(set(), live)
    max_comb = enumerate_max_subset_debit(set(), combined)
    further = enumerate_max_subset_debit(set(int(x) for x in cand["inputs"]), live)

    before = settled + max_live
    if_authorized = settled + max_comb
    min_retained = max(0, snap_bal - max_comb)

    cand_inps = [int(x) for x in cand["inputs"]]
    cand_clean = bool(cand_inps) and len(set(cand_inps)) == len(cand_inps)
    protected = set(int(x) for x in case["protected_outpoints"])
    touches_prot = any(bool(protected & set(int(x) for x in o["inputs"])) for o in combined)
    fee_viol = bool(case["fee_known"]) and int(case["fee_sats"]) > int(case["fee_cap"])
    bud_viol = if_authorized > int(case["budget"])
    floor_viol = bool(case["prevout_verified"]) and snap_bal < int(case["reserve_floor"]) + max_comb

    if (
        not case["minimal_encoding"]
        or not case["prevout_consistent"]
        or not case["recipient_matches"]
        or not case["change_script_matches"]
        or not cand_clean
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
    ):
        verdict = "UNKNOWN"
    else:
        verdict = "MATCH"

    return {
        "verdict": verdict,
        "before": before,
        "if_authorized": if_authorized,
        "further_if_confirmed": further,
        "minimum_retained": min_retained,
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
    if int(case["verified_clients"]) < min_c or min_c == 0:
        return "UNKNOWN"
    return "MATCH"


def evaluate_bip68_case(case: dict) -> bool:
    return int(case["confirm_height"]) + int(case["delay_blocks"]) <= int(case["tip_height"]) + 1
