#!/usr/bin/env python3
"""Unit tests for scripts/check_review_passes.py §1.7 path classification and AGENTS.md parity."""

from __future__ import annotations

from pathlib import Path
import re
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
import check_review_passes


REPO_ROOT = Path(__file__).resolve().parent.parent
HEAD_SHA = "a" * 40


class _FakeGitHub:
    """Minimal offline GitHub API stub for check_review_passes.evaluate()."""

    def __init__(self, files: list[str], labels: list[str] | None = None) -> None:
        self._files = files
        self._labels = labels or []

    def request(self, method: str, path: str, body: dict | None = None):
        if method == "GET" and path.endswith("/pulls/1"):
            return {
                "head": {"sha": HEAD_SHA},
                "labels": [{"name": name} for name in self._labels],
                "user": {"login": "alice"},
                "body": "Assisted-by: Antigravity (Gemini 3 Pro)",
            }
        if method == "GET" and "/collaborators/" in path:
            return {"role_name": "read"}
        raise AssertionError(f"Unexpected request: {method} {path}")

    def pages(self, path: str) -> list:
        if path.endswith("/pulls/1/files"):
            return [{"filename": f} for f in self._files]
        if path.endswith("/pulls/1/commits"):
            return [
                {
                    "author": {"login": "alice"},
                    "committer": {"login": "alice"},
                    "commit": {"message": "chore: test\n\nAssisted-by: Antigravity (Gemini 3 Pro)"},
                }
            ]
        if path.endswith("/pulls/1/reviews") or path.endswith("/issues/1/comments"):
            return []
        raise AssertionError(f"Unexpected paginated request: {path}")


class CheckReviewPassesCategoryTests(unittest.TestCase):
    def test_domain_merkle_spec_requires_g1_maintainer_review(self) -> None:
        spec = "lean/domain-merkle/DomainMerkle/DomainMerkleSpec.lean"
        for path, locked in ((spec, True), (spec.replace("Spec.", "Proofs."), False)):
            with self.subTest(path=path):
                result = check_review_passes.evaluate(_FakeGitHub([path]), "post-quantum-reserve/core", 1)
                self.assertEqual(result["touches_g1"], locked)

    def test_newly_covered_skill_lesson_and_lint_paths_require_two_passes_without_label(self) -> None:
        newly_covered_cases = {
            "claude_bridge": "CLAUDE.md",
            "lessons_doc": "LESSONS.md",
            "agents_skill": ".agents/skills/cross-model-review/SKILL.md",
            "claude_skill_mirror": ".claude/skills/cross-model-review",
            "lesson_entry": "lessons/entries/L001.json",
            "lesson_replay": "lessons/replay/L001.mersenne31.rs",
            "repo_lint_script": "scripts/repo_lint.py",
            "lesson_id_script": "scripts/lesson_id.py",
            "review_passes_script": "scripts/check_review_passes.py",
        }
        for label, changed_path in newly_covered_cases.items():
            with self.subTest(family=label, path=changed_path):
                gh = _FakeGitHub([changed_path])
                result = check_review_passes.evaluate(gh, "post-quantum-reserve/core", 1)
                self.assertTrue(
                    result["in_category"],
                    f"Expected unlabeled PR touching '{changed_path}' to be classified in §1.7 category",
                )
                self.assertEqual(result["state"], "failure")
                self.assertIn("0/2", result["description"])

    def test_non_category_paths_remain_outside_without_label(self) -> None:
        for non_cat_path in ("LEDGER.json", "crates/pq-bench/README.md"):
            with self.subTest(path=non_cat_path):
                gh = _FakeGitHub([non_cat_path])
                result = check_review_passes.evaluate(gh, "post-quantum-reserve/core", 1)
                self.assertFalse(result["in_category"])
                self.assertEqual(result["state"], "success")

    def test_agents_md_section_1_7_category_paths_match_checker_globs(self) -> None:
        agents_text = (REPO_ROOT / "AGENTS.md").read_text(encoding="utf-8")
        m = re.search(
            r"7\.\s+\*\*Multi-Pass Review[^*]*\*\*[^\n]*?The category covers ([^\n]+?) and consensus-rule changes in `crates/`",
            agents_text,
        )
        self.assertIsNotNone(m, "Could not locate §1.7 'The category covers ...' sentence in AGENTS.md")
        listed_tokens = re.findall(r"`([^`]+)`", m.group(1))
        normalized_from_doc = [tok + "*" if tok.endswith("/") else tok for tok in listed_tokens]
        self.assertEqual(
            sorted(normalized_from_doc),
            sorted(check_review_passes.CATEGORY_GLOBS),
            "AGENTS.md §1.7 path list and check_review_passes.CATEGORY_GLOBS must stay synchronized",
        )


class SessionAndProvenanceTests(unittest.TestCase):
    def _parse_ai(self, session: str):
        body = (
            f"Reviewer: @bob via Gemini Web + GitHub MCP (Gemini 3 Pro), session {session} — non-author\n"
            f"Commit Reviewed: {HEAD_SHA}\n"
            "Verdict: APPROVE (non-blocking)\n"
        )
        return check_review_passes.parse_pass(body, "https://example.test/c/1", "bob", "2026-12-13T15:00:00Z")

    def test_accepts_concrete_cli_api_uuid_and_web_chat_session_ids(self) -> None:
        valid_sessions = (
            "1a26b163-c4e2-8b02-8000-096fd0b87194",
            "session_012Ev8jrqrKKrrAwk4JtU285",
            "`session_012Ev8jrqrKKrrAwk4JtU285`",
            "msg_01XYZ987654321",
            "https://gemini.google.com/app/9f8e7d6c5b4a3210",
            "https://gemini.google.com/app/abcdefuvwxyzpqrs",
            "https://claude.ai/chat/0193c4e2-7b3a-7000-8000-1a2b3c4d5e6f",
            "https://chatgpt.com/c/675c1a2b-3c4d-8000-9000-abcdef123456",
            "https://github.com/post-quantum-reserve/core/actions/runs/49115634417",
        )
        for session in valid_sessions:
            with self.subTest(session=session):
                parsed = self._parse_ai(session)
                self.assertIsNotNone(parsed)
                self.assertEqual(parsed.problems, [])
                self.assertEqual(parsed.session, session.strip("`"))

    def test_rejects_placeholder_date_and_bare_homepage_sessions(self) -> None:
        invalid_sessions = (
            "<session-id>",
            "`<session-id>`",
            "[session-id]",
            "{session_id}",
            "unavailable",
            "unverified",
            "unspecified",
            "unknown",
            "not-exposed",
            "not-available",
            "no-session-id",
            "fresh-session",
            "mcp-session",
            "web-session",
            "placeholder",
            "advisory-only",
            "2026-12-13",
            "1234567890",
            "https://gemini.google.com/",
            "https://gemini.google.com/app",
            "https://gemini.google.com/app/unavailable",
            "https://gemini.google.com/app?id=unverified",
            "https://claude.ai/new",
            "https://github.com/post-quantum-reserve/core/actions/runs",
        )
        for session in invalid_sessions:
            with self.subTest(session=session):
                parsed = self._parse_ai(session)
                self.assertIsNotNone(parsed)
                self.assertTrue(
                    any("session id" in prob for prob in parsed.problems),
                    f"Expected session problem for {session!r}, got {parsed.problems!r}",
                )

    def test_backtick_wrapped_session_still_matches_authoring_session_disclosure(self) -> None:
        authoring_session = "https://claude.ai/code/session_012Ev8jrqrKKrrAwk4JtU285"

        class _BacktickSessionGitHub(_FakeGitHub):
            def request(self, method: str, path: str, body: dict | None = None):
                if method == "GET" and path.endswith("/pulls/1"):
                    return {
                        "head": {"sha": HEAD_SHA},
                        "labels": [],
                        "user": {"login": "alice"},
                        "body": f"Assisted-by: OpenAI Codex (GPT-6)\nSession-Ref: {authoring_session}",
                    }
                return super().request(method, path, body)

            def pages(self, path: str) -> list:
                if path.endswith("/pulls/1/commits"):
                    return [
                        {
                            "author": {"login": "alice"},
                            "committer": {"login": "alice"},
                            "commit": {"message": "chore: test\n\nAssisted-by: OpenAI Codex (GPT-6)"},
                        }
                    ]
                if path.endswith("/issues/1/comments"):
                    return [
                        {
                            "html_url": "https://example.test/c/2",
                            "user": {"login": "bob", "type": "User"},
                            "created_at": "2026-12-13T15:05:00Z",
                            "body": (
                                f"Reviewer: @bob via Claude Code (Claude Opus 5.5), session `{authoring_session}` — non-author\n"
                                f"Commit Reviewed: {HEAD_SHA}\n"
                                "Verdict: APPROVE\n"
                            ),
                        }
                    ]
                return super().pages(path)

        result = check_review_passes.evaluate(_BacktickSessionGitHub(["REVIEW.md"]), "post-quantum-reserve/core", 1)
        self.assertEqual(result["counted"], [])
        self.assertEqual(len(result["not_counted"]), 1)
        self.assertTrue(any("authoring session" in prob for prob in result["not_counted"][0]["problems"]))

    def test_advisory_ai_provenance_header_is_ignored_without_parse_error(self) -> None:
        advisory_body = (
            "AI Review (Advisory / Uncounted): @richardmentormatch via Gemini Web + GitHub MCP (Gemini 4 Carbon) "
            "— no platform session ID exposed\n"
            f"Commit Reviewed: {HEAD_SHA}\n"
            "Review Focus: Regular\n"
            "Recommendation: REQUEST CHANGES (blocking)\n"
        )
        self.assertIsNone(
            check_review_passes.parse_pass(
                advisory_body, "https://example.test/c/3", "richardmentormatch", "2026-12-13T15:10:00Z"
            )
        )


if __name__ == "__main__":
    unittest.main()
