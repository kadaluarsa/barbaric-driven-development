"""Executable client/maintainer contract tests using real disposable Git histories."""
import datetime as dt
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

SCRIPT = Path(__file__).resolve().parents[1] / "autonomy.sh"
RUNTIME_IMAGE = os.environ.get("BDD_AUTONOMY_TEST_IMAGE")
IMAGE = RUNTIME_IMAGE or "python@sha256:" + "1" * 64


class ScopedAutonomy(unittest.TestCase):
    def setUp(self):
        root = tempfile.TemporaryDirectory()
        self.addCleanup(root.cleanup)
        self.repo = Path(root.name)
        self.git("init", "-q", "--initial-branch=main")
        self.git("config", "user.name", "BDD Test")
        self.git("config", "user.email", "bdd@example.invalid")
        self.put("docs/cascade/envelope.md", "# Product laws\n")
        self.put("src/value.txt", "1\n")
        self.put("src-other/value.txt", "1\n")
        self.put(".bdd/checks/value.sh", 'test "$(cat value.txt 2>/dev/null || cat src/value.txt)" = 2\n')
        self.grant = {
            "goal": "Set the approved value",
            "expires": (dt.datetime.now(dt.timezone.utc) + dt.timedelta(days=1)).isoformat(),
            "paths": ["src/"],
            "max_files": 3,
            "image": IMAGE,
            "checks": [{"id": "value-is-two", "script": ".bdd/checks/value.sh", "timeout_seconds": 20}],
        }
        self.write_policy()
        self.base = self.commit("Trusted grant")

    def git(self, *args):
        return subprocess.check_output(["git", "-C", self.repo, *args], text=True).strip()

    def put(self, path, data):
        f = self.repo / path
        f.parent.mkdir(exist_ok=True, parents=True)
        f.write_text(data)

    def write_policy(self):
        self.put(".bdd/autonomy.json", json.dumps({"version": 1, "grants": {"42": self.grant}}))

    def commit(self, message):
        self.git("add", "-A")
        self.git("commit", "-qm", message)
        return self.git("rev-parse", "HEAD")

    def run_cli(self, head, mode="plan", pr="42", base=None):
        return subprocess.run(["bash", SCRIPT, mode, "--repo", self.repo, "--base",
                               base or self.base, "--head", head, "--pr", pr],
                              capture_output=True, text=True, timeout=60)

    def test_committed_valid_scope_is_preview_not_pass(self):
        self.put("src/value.txt", "2\n")
        candidate = self.commit("Product work")
        # Uncommitted edits cannot affect the exact commit being judged.
        self.put("src/value.txt", "3\n")
        out = self.run_cli(candidate)
        self.assertEqual(out.returncode, 0, out.stderr)
        data = json.loads(out.stdout)
        self.assertEqual(data["verdict"], "PLAN_ONLY")
        self.assertEqual(data["changed_paths"], ["src/value.txt"])
        self.assertEqual(data["head"], candidate)
        self.assertEqual(len(data["policy_sha256"]), 64)

    def test_scope_checks_directory_boundary(self):
        self.put("src-other/value.txt", "2\n")
        out = self.run_cli(self.commit("Other product"))
        self.assertEqual(out.returncode, 2)
        self.assertIn("outside granted scope", out.stderr)

    def test_protected_verifier_cannot_be_part_of_an_autonomous_change(self):
        self.put(".bdd/checks/value.sh", "test -f src/value.txt\n")
        out = self.run_cli(self.commit("Proposed verifier maintenance"))
        self.assertEqual(out.returncode, 2)
        self.assertIn("protected", out.stderr)

    def test_cannot_use_another_pr_grant(self):
        self.put("src/value.txt", "2\n")
        out = self.run_cli(self.commit("Product work"), pr="43")
        self.assertEqual(out.returncode, 2)
        self.assertIn("no valid grant", out.stderr)

    def test_expired_grant_stops(self):
        self.grant["expires"] = "2000-01-01T00:00:00Z"
        self.write_policy()
        self.base = self.commit("Closed grant")
        self.put("src/value.txt", "2\n")
        out = self.run_cli(self.commit("Late product work"))
        self.assertEqual(out.returncode, 2)
        self.assertIn("grant expired", out.stderr)

    def test_different_base_needs_rebase(self):
        self.put("src/value.txt", "2\n")
        head = self.commit("Candidate")
        self.git("switch", "-qc", "base-update", self.base)
        self.put("README.md", "New base\n")
        out = self.run_cli(head, base=self.commit("Base update"))
        self.assertEqual(out.returncode, 2)
        self.assertIn("rebase", out.stderr)

    def test_limits_changed_files(self):
        for name in ("a", "b", "c", "d"):
            self.put("src/" + name, name)
        out = self.run_cli(self.commit("Too many changed files"))
        self.assertEqual(out.returncode, 2)
        self.assertIn("file budget", out.stderr)

    def test_reuses_shard_without_a_second_check_definition(self):
        self.grant["checks"] = []
        self.write_policy()
        self.put("docs/cascade/laws/product.md",
                 '### D4 — Approved value stays two\n'
                 'check: test "$(cat src/value.txt)" = 2\n'
                 'break: test "$(cat src/value.txt)" = 3\n')
        self.base = self.commit("Maintainer installs reusable law")
        self.put("src/value.txt", "2\n")
        head = self.commit("Product meets law")
        out = self.run_cli(head)
        self.assertEqual(out.returncode, 0, out.stderr)
        plan = json.loads(out.stdout)
        self.assertEqual(plan["checks"], [])
        self.assertEqual([law["id"] for law in plan["laws"]], ["D4"])
        inventory = subprocess.run(["bash", SCRIPT, "inventory", "--repo", self.repo,
                                    "--base", self.base], capture_output=True, text=True, timeout=10)
        self.assertEqual(inventory.returncode, 0, inventory.stderr)
        self.assertEqual(json.loads(inventory.stdout)["laws"], plan["laws"])
        if RUNTIME_IMAGE:
            ok = self.run_cli(head, mode="gate")
            self.assertEqual(ok.returncode, 0, ok.stderr)
            self.assertIn("PASS invariant D4", ok.stdout)

    def test_duplicate_law_requires_maintainer_resolution(self):
        self.put("docs/cascade/envelope.md", "### D1 — First rule\ncheck: true\nbreak: false\n")
        self.put("docs/cascade/laws/product.md", "### D1 — Another rule\ncheck: true\nbreak: false\n")
        self.base = self.commit("Conflicting laws")
        self.put("src/value.txt", "2\n")
        out = self.run_cli(self.commit("Product work"))
        self.assertEqual(out.returncode, 2)
        self.assertIn("duplicate D1", out.stderr)

    def test_incomplete_existing_law_is_not_silently_skipped(self):
        self.put("docs/cascade/envelope.md", "### D1 — Pending rule\ncheck: TODO\nbreak: false\n")
        self.base = self.commit("Law not operational yet")
        self.put("src/value.txt", "2\n")
        out = self.run_cli(self.commit("Product work"))
        self.assertEqual(out.returncode, 2)
        self.assertIn("D1 is incomplete", out.stderr)

    @unittest.skipUnless(RUNTIME_IMAGE, "install a pinned Docker image to test the real runtime")
    def test_real_container_trusted_invariant_pass_and_fail(self):
        self.put("src/value.txt", "2\n")
        ok = self.run_cli(self.commit("Candidate passes"), mode="gate")
        self.assertEqual(ok.returncode, 0, ok.stderr)
        self.assertIn('"verdict": "PASS"', ok.stdout)
        self.put("src/value.txt", "3\n")
        bad = self.run_cli(self.commit("Candidate violates the invariant"), mode="gate")
        self.assertEqual(bad.returncode, 2, bad.stdout)
        self.assertIn("invariant value-is-two failed", bad.stderr)
        self.assertNotIn('"verdict": "PASS"', bad.stdout)


if __name__ == "__main__":
    unittest.main(verbosity=2)
