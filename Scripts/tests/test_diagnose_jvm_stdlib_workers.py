#!/usr/bin/env python3
"""Regression controls for the opt-in JVM worker diagnostic recorder."""
import contextlib
import io
import json
import os
from pathlib import Path
import signal
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from diagnose_jvm_stdlib_workers import failure_excerpt, run  # noqa: E402


class WorkerDiagnosticTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.compiler = self.root / "kswiftc"
        self.compiler.write_text(f"#!{sys.executable}\n" + '''import os, pathlib, signal, sys, time
args = sys.argv[1:]
jobs = args[args.index("-Xfrontend") + 1]
assert args == ["--stdlib-only", "-Xfrontend", jobs, "--emit", "jar", "-o", args[-1]]
assert jobs in ("jobs=1", "jobs=4")
if os.environ.get("NO_ARTIFACT_ARM") != jobs:
    pathlib.Path(args[-1]).write_text(jobs)
print(jobs, flush=True)
print("producer stderr", file=sys.stderr)
if os.environ.get("FAIL_ARM") == jobs:
    os.kill(os.getpid(), signal.SIGTERM)
if os.environ.get("ERROR_ARM") == jobs:
    print("stdlib/ListTakeLastWhile.kt:13:26: error KSWIFTK-SEMA-0023: Unresolved function 'ArrayList'.", file=sys.stderr)
    for i in range(20):
        print(f"warning {i}", file=sys.stderr)
    sys.exit(1)
if os.environ.get("SLEEP_ARM") == jobs:
    time.sleep(10)
''')
        self.compiler.chmod(0o755)
        self.validator = self.root / "validator.py"
        self.validator.write_text('''import os, pathlib, sys
value = pathlib.Path(sys.argv[1]).read_text()
print("validator " + value)
sys.exit(1 if os.environ.get("INVALID_ARM") == value else 0)
''')
        self.out = self.root / "receipt"

    def perform(self, controls=None, timeout=3):
        code = run(self.compiler, self.validator, self.out, {"test": True},
                   {**os.environ, **(controls or {})}, producer_timeout=timeout)
        result = json.loads((self.out / "receipt.json").read_text())
        return code, result

    def test_both_pass(self):
        code, receipt = self.perform()
        self.assertEqual(code, 0)
        self.assertTrue(receipt["success"])
        self.assertEqual([item["jobs"] for item in receipt["trials"]], [1, 4])
        for trial in receipt["trials"]:
            self.assertEqual(trial["producer"]["exit_code"], 0)
            self.assertEqual(trial["validator"]["exit_code"], 0)
            self.assertIn("sha256", trial["artifact_identity"])
            self.assertFalse(trial["phase_timing"])
        self.assertIn("jobs=1", (self.out / "jobs1/producer.stdout.log").read_text())
        self.assertIn("producer stderr", (self.out / "jobs4/producer.stderr.log").read_text())

    def test_signal_does_not_mask_failure_or_skip_second_arm(self):
        code, receipt = self.perform({"FAIL_ARM": "jobs=1"})
        self.assertEqual(code, 1)
        first, second = receipt["trials"]
        self.assertEqual(first["producer"]["exit_code"], -signal.SIGTERM)
        self.assertTrue(first["artifact_present"])
        self.assertNotIn("artifact_identity", first)
        self.assertIsNone(first["validator"])
        self.assertTrue(second["success"])

    def test_validator_failure_is_not_success(self):
        code, receipt = self.perform({"INVALID_ARM": "jobs=4"})
        self.assertEqual(code, 1)
        self.assertEqual(receipt["trials"][1]["producer"]["exit_code"], 0)
        self.assertEqual(receipt["trials"][1]["validator"]["exit_code"], 1)
        self.assertFalse(receipt["success"])

    def test_missing_artifact_is_failure_even_with_exit_zero(self):
        code, receipt = self.perform({"NO_ARTIFACT_ARM": "jobs=1"})
        self.assertEqual(code, 1)
        self.assertEqual(receipt["trials"][0]["producer"]["exit_code"], 0)
        self.assertFalse(receipt["trials"][0]["artifact_present"])
        self.assertIsNone(receipt["trials"][0]["validator"])
        self.assertTrue(receipt["trials"][1]["success"])

    def test_failed_arm_console_preserves_diagnostic_before_warnings(self):
        console = io.StringIO()
        with contextlib.redirect_stdout(console):
            code, receipt = self.perform({"ERROR_ARM": "jobs=1"})
        self.assertEqual(code, 1)
        self.assertTrue(receipt["trials"][1]["success"])
        text = console.getvalue()
        self.assertIn("producer stderr: stdlib/ListTakeLastWhile.kt:13:26: error KSWIFTK-SEMA-0023", text)
        self.assertNotIn("warning 19", text)
        self.assertIn("warning 19", (self.out / "jobs1/producer.stderr.log").read_text())

    def test_failed_validator_and_missing_artifact_are_distinct_console_failures(self):
        console = io.StringIO()
        with contextlib.redirect_stdout(console):
            code, receipt = self.perform({"NO_ARTIFACT_ARM": "jobs=1", "INVALID_ARM": "jobs=4"})
        self.assertEqual(code, 1)
        text = console.getvalue()
        self.assertIn("producer exited successfully but emitted no stdlib jar", text)
        self.assertIn("validator failure: exit=1", text)
        self.assertIn("validator stdout: validator jobs=4", text)
        self.assertFalse(receipt["success"])

    def test_failure_excerpt_is_bounded_and_has_tail_fallback(self):
        path = self.root / "log"
        path.write_text("\n".join("error: " + "x" * 1000 for _ in range(20)))
        excerpt = failure_excerpt(path)
        self.assertEqual(len(excerpt), 8)
        self.assertTrue(all(len(line) <= 501 for line in excerpt))
        path.write_text("line 1\nline 2\n")
        self.assertEqual(failure_excerpt(path, limit=1), ["line 2"])

    def test_timeout_is_retained_and_second_arm_runs(self):
        code, receipt = self.perform({"SLEEP_ARM": "jobs=1"}, timeout=0.5)
        self.assertEqual(code, 1)
        self.assertTrue(receipt["trials"][0]["producer"]["timed_out"])
        self.assertTrue(receipt["trials"][1]["success"])


if __name__ == "__main__":
    unittest.main()
