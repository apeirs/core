#!/usr/bin/env python3
"""Enforce Continuon Aegis clean-room isolation, zero-network offline bounds, and manifest integrity."""

from __future__ import annotations

import json
from pathlib import Path
import re
import tomllib
import unittest

ROOT = Path(__file__).resolve().parents[1]

FORBIDDEN_RUST_PATTERNS = [
    r"\bstd::net\b",
    r"\bTcpStream\b",
    r"\bUdpSocket\b",
    r"\bCommand\b",
    r"\breqwest\b",
    r"\bureq\b",
    r"\bhyper\b",
    r"\bcore_types\b",
    r"\bcrypto_diff\b",
    r"reader-ref",
]

FORBIDDEN_PY_PATTERNS = [
    r"\burllib\.request\b",
    r"\bhttp\.client\b",
    r"\bsocket\b",
    r"\bsubprocess\b",
    r"\bos\.system\b",
    r"\bos\.popen\b",
    r"\brequests\b",
    r"\bhttpx\b",
    r"reader-rust",
]


class AegisCleanroomIsolationTests(unittest.TestCase):
    def test_trial_manifest_and_vectors_are_valid_and_off_repo_exam_enforced(self) -> None:
        manifest_path = ROOT / "aegis" / "manifests" / "trial-manifest.json"
        vectors_path = ROOT / "vectors" / "aegis_vectors.json"
        self.assertTrue(manifest_path.is_file(), "Missing G1-locked aegis/manifests/trial-manifest.json")
        self.assertTrue(vectors_path.is_file(), "Missing Lean-exported vectors/aegis_vectors.json")

        manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
        self.assertEqual(manifest["held_out_evaluator_manifest"], "OFF_REPO_MAINTAINER_ONLY")
        self.assertEqual(manifest["bounds"]["max_live_orders"], 16)
        self.assertGreaterEqual(
            manifest["maxima_authority_firewall"]["min_independent_snapshot_clients_for_guard"], 2
        )

        vectors = json.loads(vectors_path.read_text(encoding="utf-8"))
        self.assertGreaterEqual(len(vectors["trial_decision_vectors"]), 20)
        self.assertGreaterEqual(len(vectors["authority_firewall_vectors"]), 9)
        self.assertGreaterEqual(len(vectors["bip68_recovery_vectors"]), 4)

    def test_reader_rust_is_offline_safe_and_isolated_from_consensus_crates(self) -> None:
        rust_dir = ROOT / "aegis" / "reader-rust"
        self.assertFalse((rust_dir / "build.rs").exists(), "build.rs is forbidden in isolated aegis/reader-rust")

        cargo_raw = (rust_dir / "Cargo.toml").read_text(encoding="utf-8")
        cargo_parsed = tomllib.loads(cargo_raw)
        for dep_table in ("dependencies", "dev-dependencies", "build-dependencies"):
            self.assertEqual(
                cargo_parsed.get(dep_table, {}),
                {},
                f"aegis/reader-rust/Cargo.toml [{dep_table}] must remain empty unless explicitly reviewed",
            )

        rs_files = sorted(
            p for p in rust_dir.rglob("*.rs") if "target" not in p.relative_to(rust_dir).parts
        )
        self.assertTrue(rs_files)
        for path in rs_files:
            text = path.read_text(encoding="utf-8")
            if path.name in ("lib.rs", "main.rs"):
                self.assertIn("#![forbid(unsafe_code)]", text, f"{path} must declare #![forbid(unsafe_code)]")
            for pat in FORBIDDEN_RUST_PATTERNS:
                self.assertIsNone(
                    re.search(pat, text),
                    f"Forbidden network, process, or cross-workspace reference {pat!r} in {path}",
                )

    def test_reader_ref_is_offline_stdlib_and_zero_shared_code(self) -> None:
        ref_dir = ROOT / "aegis" / "reader-ref"
        py_files = sorted(ref_dir.rglob("*.py"))
        self.assertTrue(py_files)
        for path in py_files:
            text = path.read_text(encoding="utf-8")
            for pat in FORBIDDEN_PY_PATTERNS:
                self.assertIsNone(
                    re.search(pat, text),
                    f"Forbidden network, subprocess, or cross-reader reference {pat!r} in {path}",
                )


if __name__ == "__main__":
    unittest.main()
