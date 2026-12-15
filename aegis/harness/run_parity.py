#!/usr/bin/env python3
"""Differential parity referee comparing Lean-exported vectors, reader-rust, and reader-ref."""

from __future__ import annotations

import json
from pathlib import Path
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "aegis" / "reader-ref"))
import reader_ref  # noqa: E402


def fmt_order(o: dict) -> str:
    inps = ",".join(str(x) for x in o["inputs"])
    return f"{o['order_id']}:{inps}:{o['verified_input_sum']}:{o['matched_owner_change']}"


def parse_opt_int(tok: str) -> int | None:
    return None if tok == "null" else int(tok)


def main() -> int:
    vectors_path = ROOT / "vectors" / "aegis_vectors.json"
    manifest_path = ROOT / "aegis" / "manifests" / "trial-manifest.json"
    vectors = json.loads(vectors_path.read_text(encoding="utf-8"))
    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    assert manifest["bounds"]["max_live_orders"] == 16

    rust_manifest = ROOT / "aegis" / "reader-rust" / "Cargo.toml"
    subprocess.run(
        ["cargo", "build", "--release", "--locked", "--manifest-path", str(rust_manifest)],
        check=True,
    )
    rust_bin = ROOT / "aegis" / "reader-rust" / "target" / "release" / "aegis-reader"

    for case in vectors["trial_decision_vectors"]:
        ref_out = reader_ref.evaluate_trial_case(case)
        expected = {
            "verdict": case["verdict"],
            "candidate_debit": case["candidate_debit"],
            "before": case["before"],
            "if_authorized": case["if_authorized"],
            "further_if_confirmed": case["further_if_confirmed"],
            "minimum_retained": case["minimum_retained"],
        }
        if ref_out != expected:
            raise AssertionError(f"reader-ref mismatch on {case['label']}: {ref_out} != {expected}")

        prot = ",".join(str(x) for x in case["protected_outpoints"]) or "-"
        live = ";".join(fmt_order(o) for o in case["live_orders"]) or "-"
        settled_and_cand = f"{case['settled_paid']}/{fmt_order(case['candidate'])}"
        cmd = [
            str(rust_bin),
            "trial",
            str(case["budget"]),
            str(case["reserve_floor"]),
            str(case["fee_cap"]),
            prot,
            str(case["in_profile"]).lower(),
            str(case["minimal_encoding"]).lower(),
            str(case["prevout_verified"]).lower(),
            str(case["prevout_consistent"]).lower(),
            str(case["recipient_matches"]).lower(),
            str(case["change_script_matches"]).lower(),
            str(case["change_control_known"]).lower(),
            str(case["fee_known"]).lower(),
            str(case["fee_sats"]),
            str(case["inventory_complete"]).lower(),
            str(case["within_order_cap"]).lower(),
            str(case["snapshot_balance"]),
            settled_and_cand,
            live,
        ]
        raw = subprocess.check_output(cmd, text=True).strip().split("|")
        rust_out = {
            "verdict": raw[0],
            "candidate_debit": parse_opt_int(raw[1]),
            "before": parse_opt_int(raw[2]),
            "if_authorized": parse_opt_int(raw[3]),
            "further_if_confirmed": parse_opt_int(raw[4]),
            "minimum_retained": parse_opt_int(raw[5]),
        }
        if rust_out != expected:
            raise AssertionError(f"reader-rust mismatch on {case['label']}: {rust_out} != {expected}")

    for fw in vectors["authority_firewall_vectors"]:
        ref_v = reader_ref.evaluate_firewall_case(fw)
        rust_v = subprocess.check_output(
            [
                str(rust_bin),
                "firewall",
                str(fw["current_height"]),
                str(fw["verified_clients"]),
                str(fw["min_required_clients"]),
                str(fw["total_minted"]),
                str(fw["locked_backing"]),
                fw["payload_tag"],
            ],
            text=True,
        ).strip()
        if ref_v != fw["verdict"] or rust_v != fw["verdict"]:
            raise AssertionError(f"firewall mismatch on {fw['label']}: lean={fw['verdict']} ref={ref_v} rust={rust_v}")

    for b68 in vectors["bip68_recovery_vectors"]:
        ref_b = reader_ref.evaluate_bip68_case(b68)
        rust_b = (
            subprocess.check_output(
                [
                    str(rust_bin),
                    "bip68",
                    str(b68["confirm_height"]),
                    str(b68["delay_blocks"]),
                    str(b68["tip_height"]),
                ],
                text=True,
            ).strip()
            == "true"
        )
        if ref_b != b68["next_block_eligible"] or rust_b != b68["next_block_eligible"]:
            raise AssertionError(f"bip68 mismatch on {b68['label']}")

    print(
        f"Aegis 3-way parity PASSED: {len(vectors['trial_decision_vectors'])} trial cases, "
        f"{len(vectors['authority_firewall_vectors'])} firewall cases, "
        f"{len(vectors['bip68_recovery_vectors'])} BIP68 cases match across Lean 4, reader-rust, and reader-ref."
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
