#!/usr/bin/env python3
"""Regression controls for the opt-in JVM worker diagnostic recorder."""
import contextlib
import io
import json
import os
from pathlib import Path
import signal
import struct
import subprocess
import sys
import tempfile
import time
import unittest
import zipfile
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from diagnose_jvm_stdlib_workers import capture, failure_excerpt, run  # noqa: E402


class WorkerDiagnosticTests(unittest.TestCase):
    def setUp(self):
        grace = patch("diagnose_jvm_stdlib_workers.TERMINATION_GRACE_SECONDS", 0.15, create=True)
        grace.start()
        self.addCleanup(grace.stop)
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.compiler = self.root / "kswiftc"
        self.compiler.write_text(f"#!{sys.executable}\n" + '''import os, pathlib, signal, sys, time
args = sys.argv[1:]
jobs = args[args.index("-Xfrontend") + 1]
assert args == ["--stdlib-only", "-Xfrontend", jobs, "--emit", "jar", "-o", args[-1]]
assert jobs in ("jobs=1", "jobs=4")
if os.environ.get("SYMLINK_ARM") == jobs:
    pathlib.Path(args[-1]).symlink_to(os.environ["EXTERNAL_JAR"])
elif os.environ.get("NO_ARTIFACT_ARM") != jobs:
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

    def test_symlink_artifact_rejected_without_skipping_second_arm(self):
        external = self.root / "existing.jar"
        external.write_text("jobs=1")
        console = io.StringIO()
        with contextlib.redirect_stdout(console):
            code, receipt = self.perform({"SYMLINK_ARM": "jobs=1", "EXTERNAL_JAR": str(external)})
        self.assertEqual(code, 1)
        first, second = receipt["trials"]
        self.assertEqual(first["producer"]["exit_code"], 0)
        self.assertFalse(first["artifact_present"])
        self.assertIn("symlink", first["artifact_error"])
        self.assertNotIn("artifact_identity", first)
        self.assertIsNone(first["validator"])
        self.assertFalse(first["success"])
        self.assertTrue(second["success"])
        self.assertIn("producer output is a symlink", console.getvalue())
        self.assertEqual(external.read_text(), "jobs=1")

    def test_actual_validator_does_not_make_external_symlink_a_produced_jar(self):
        # Tiny valid JVM class with no member references; actual validator
        # needs no javap/toolchain. The producer is a deterministic stand-in.
        def utf8(value):
            data = value.encode("utf-8")
            return b"\x01" + struct.pack(">H", len(data)) + data
        classfile = (bytes.fromhex("cafebabe000000340005") + utf8("kotlin/Fixture")
                     + bytes.fromhex("070001") + utf8("java/lang/Object")
                     + bytes.fromhex("0700030021000200040000000000000000"))
        external = self.root / "existing-class.jar"
        with zipfile.ZipFile(external, "w") as jar:
            jar.writestr("kotlin/Fixture.class", classfile)
        self.compiler.write_text(f"#!{sys.executable}\n" + """import os, pathlib, shutil, sys
target = pathlib.Path(sys.argv[-1])
if os.environ["LINK_ARTIFACT"] == "1":
    target.symlink_to(os.environ["EXTERNAL_JAR"])
else:
    shutil.copyfile(os.environ["EXTERNAL_JAR"], target)
""")
        self.validator = Path(__file__).resolve().parents[1] / "validate_jvm_stdlib.py"
        original = external.read_bytes()
        code, receipt = self.perform({"LINK_ARTIFACT": "0", "EXTERNAL_JAR": str(external)})
        self.assertEqual(code, 0)
        self.assertTrue(receipt["success"])
        self.assertTrue(all(trial["validator"]["exit_code"] == 0 for trial in receipt["trials"]))
        self.out = self.root / "symlink-receipt"
        code, receipt = self.perform({"LINK_ARTIFACT": "1", "EXTERNAL_JAR": str(external)})
        self.assertEqual(code, 1)
        self.assertFalse(receipt["success"])
        self.assertEqual(len(receipt["trials"]), 2)
        for trial in receipt["trials"]:
            self.assertEqual(trial["producer"]["exit_code"], 0)
            self.assertFalse(trial["artifact_present"])
            self.assertIsNone(trial["validator"])
            self.assertNotIn("artifact_identity", trial)
        self.assertEqual(external.read_bytes(), original)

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

    def test_failure_excerpt_reuses_printable_line_and_retains_late_error(self):
        class ObservedLine(str):
            reads = 0

            def strip(self):
                return ObservedLine(super().strip())

            def __iter__(self):
                for char in super().__iter__():
                    type(self).reads += 1
                    yield char

        line = ObservedLine("π🚋 warning " + "value " * 10000 + "error: late")
        with patch.object(Path, "open", return_value=contextlib.nullcontext([line])):
            self.assertEqual(failure_excerpt(self.root / "log", width=20),
                             ["π🚋 warning value val…"])
        self.assertEqual(ObservedLine.reads, 0)

    def test_failure_excerpt_keeps_control_replacement_and_full_line_matching(self):
        path = self.root / "log"
        # A late diagnostic must still be preferred after replacing controls.
        path.write_bytes(("  π🚋 " + chr(0) + "X" + chr(27) + " " * 40
                          + "error: late" + chr(10) + "warning only" + chr(10)).encode("utf-8"))
        self.assertEqual(failure_excerpt(path, width=8), ["π🚋  X   …"])
        # Invalid UTF-8 is decoded with the same replacement, not dropped.
        path.write_bytes(bytes([255]) + b" x" + bytes([0, 9]) + b"y" + bytes([10, 10]))
        self.assertEqual(failure_excerpt(path), ["� x  y"])
        path.write_bytes(b"  " + bytes([9, 10, 10]))
        self.assertEqual(failure_excerpt(path), [])

    def test_timeout_cleans_term_ignoring_descendant_even_when_leader_exits(self):
        leader = self.root / "leader.py"
        worker = self.root / "descendant.py"
        leader_info = self.root / "leader.json"
        ready = self.root / "descendant.json"
        escaped = self.root / "descendant-escaped"
        release = self.root / "release-descendant"
        worker.write_text(
            "import json, os, pathlib, signal, sys, time\n"
            "signal.signal(signal.SIGTERM, signal.SIG_IGN)\n"
            "ready, release, escaped = map(pathlib.Path, sys.argv[1:])\n"
            "pending = ready.with_suffix('.tmp')\n"
            "pending.write_text(json.dumps([os.getpid(), os.getpgrp()]))\n"
            "pending.replace(ready)\n"
            "deadline = time.monotonic() + 6\n"
            "while not release.exists() and time.monotonic() < deadline: time.sleep(0.01)\n"
            "if release.exists(): escaped.write_text('descendant survived')\n"
        )
        leader.write_text(
            "import json, os, pathlib, subprocess, sys, time\n"
            "info = pathlib.Path(sys.argv[1])\n"
            "info.write_text(json.dumps([os.getpid(), os.getpgrp()]))\n"
            "subprocess.Popen([sys.executable, *sys.argv[2:]])\n"
            "time.sleep(30)\n"
        )
        sent = []
        real_killpg = os.killpg

        def inspect_group(pgid, sig):
            # On platforms exposing waitid/WNOWAIT, establish that the leader
            # has exited but is still our unreaped child at escalation.
            if sig == signal.SIGKILL and all(hasattr(os, name) for name in (
                "waitid", "P_PID", "WEXITED", "WNOHANG", "WNOWAIT",
            )):
                status = os.waitid(os.P_PID, pgid, os.WEXITED | os.WNOHANG | os.WNOWAIT)
                self.assertIsNotNone(status)
                self.assertEqual(status.si_pid, pgid)
                self.assertEqual(status.si_status, signal.SIGTERM)
            sent.append((pgid, sig))
            real_killpg(pgid, sig)

        with patch("diagnose_jvm_stdlib_workers.os.killpg", side_effect=inspect_group), patch(
            "diagnose_jvm_stdlib_workers.TERMINATION_GRACE_SECONDS", 0.5, create=True
        ):
            result = capture(
                [sys.executable, str(leader), str(leader_info), str(worker), str(ready), str(release), str(escaped)],
                self.root / "timeout.stdout", self.root / "timeout.stderr", os.environ.copy(), timeout=2,
            )
        leader_pid, leader_group = json.loads(leader_info.read_text())
        worker_pid, worker_group = json.loads(ready.read_text())
        self.assertEqual(leader_pid, leader_group)
        self.assertEqual(worker_group, leader_group)
        self.assertNotEqual(worker_pid, leader_pid)
        self.assertNotEqual(leader_group, os.getpgrp())
        self.assertTrue(result["timed_out"])
        self.assertEqual(result["exit_code"], -signal.SIGTERM)
        # Release the bounded worker only after capture returns. The old
        # implementation leaves it alive and it will write this witness.
        release.touch()
        deadline = time.monotonic() + 1
        while not escaped.exists() and time.monotonic() < deadline:
            time.sleep(0.01)
        self.assertFalse(escaped.exists(), "timed-out descendant kept running after its leader exited")
        self.assertEqual(sent, [(leader_group, signal.SIGTERM), (leader_group, signal.SIGKILL)])

    def test_timeout_is_retained_and_second_arm_runs(self):
        code, receipt = self.perform({"SLEEP_ARM": "jobs=1"}, timeout=0.5)
        self.assertEqual(code, 1)
        self.assertTrue(receipt["trials"][0]["producer"]["timed_out"])
        self.assertTrue(receipt["trials"][1]["success"])


class WorkerDiagnosticWorkflowTests(unittest.TestCase):
    """Pin the opt-in handoff before ordinary stdlib producers can fail."""

    @classmethod
    def setUpClass(cls):
        workflow = Path(__file__).resolve().parents[2] / ".github/workflows/nightly-full.yml"
        cls.workflow = workflow.read_text()

    def job(self, key):
        job = self.workflow.split(f"\n  {key}:\n", 1)[1]
        lines = []
        for line in job.splitlines():
            if line.startswith("  ") and not line.startswith("    ") and line.endswith(":"):
                break
            lines.append(line)
        return "\n".join(lines) + "\n"

    def step(self, job, name):
        step = job.split(f"      - name: {name}\n", 1)[1]
        return step.split("\n      - ", 1)[0]

    def shell(self, step):
        script = step.split("        run: |\n", 1)[1]
        lines = []
        for line in script.splitlines():
            if line and not line.startswith("          "):
                break
            lines.append(line[10:])
        return "\n".join(lines) + "\n"

    def test_snapshot_is_manual_only_and_precedes_ordinary_producers(self):
        release = self.job("build-release-kswiftc")
        names = [
            "Build release kswiftc",
            "Package compiler-only JVM worker diagnostic artifact",
            "Upload compiler-only JVM worker diagnostic artifact",
            "Build packaged Native stdlib", "Build packaged Wasm stdlib",
            "Package release compiler and resources", "Upload release compiler artifact",
        ]
        positions = [release.index(f"      - name: {name}\n") for name in names]
        self.assertEqual(positions, sorted(positions))
        package = self.step(release, names[1])
        upload = self.step(release, names[2])
        manual = "github.event_name == 'workflow_dispatch' && inputs.jvm_stdlib_worker_diagnostic"
        self.assertIn(f"        if: {manual}\n", package)
        self.assertIn(f"        if: {manual} && steps.package_jvm_worker_compiler.outcome == 'success'\n", upload)
        for step in (package, upload):
            self.assertIn("        continue-on-error: true\n", step)
            self.assertIn("        timeout-minutes: 10\n", step)
        for name in (names[0], names[3], names[4], names[5], names[6]):
            self.assertNotIn("continue-on-error:", self.step(release, name))
        self.assertIn("jvm_worker_compiler_outcome: ${{ steps.build_release_compiler.outcome }}", release)
        self.assertIn("jvm_worker_compiler_artifact_id: ${{ steps.upload_jvm_worker_compiler.outputs.artifact-id }}", release)
        self.assertIn("name: kswiftc-jvm-worker-compiler-${{ github.run_id }}-${{ github.run_attempt }}", upload)
        self.assertIn("kswiftc-release-${{ github.run_id }}", self.step(release, names[6]))

    def test_diagnostic_depends_on_compiler_outcome_not_later_producer_status(self):
        job = self.job("diagnose-jvm-stdlib-workers")
        condition = next(line.strip()[4:] for line in job.splitlines() if line.startswith("    if: "))
        terms = condition.removeprefix("${{ ").removesuffix(" }}").split(" && ")
        expected = [
            "!cancelled()", "github.event_name == 'workflow_dispatch'",
            "inputs.jvm_stdlib_worker_diagnostic",
            "needs.build-release-kswiftc.outputs.jvm_worker_compiler_outcome == 'success'",
        ]
        self.assertEqual(terms, expected)
        for event in ("schedule", "workflow_dispatch"):
            for requested in (False, True):
                for cancelled in (False, True):
                    for compiled in (False, True):
                        for producer in ("success", "failure"):
                            values = dict(zip(expected, (not cancelled, event == "workflow_dispatch", requested, compiled)))
                            self.assertEqual(all(values[term] for term in terms),
                                             not cancelled and event == "workflow_dispatch" and requested and compiled,
                                             (event, requested, cancelled, compiled, producer))
        download = self.step(job, "Download compiler-only JVM worker diagnostic artifact")
        self.assertIn("artifact-ids: ${{ needs.build-release-kswiftc.outputs.jvm_worker_compiler_artifact_id }}", download)
        self.assertNotIn("name: kswiftc-release-", download)
        verify = self.step(job, "Verify and extract compiler-only JVM worker diagnostic artifact")
        self.assertIn('sha256sum --check "$archive_name.sha256"', verify)
        self.assertIn('tar -I zstd -xf "$artifact_dir/$archive_name"', verify)
        require = self.shell(self.step(job, "Require compiler-only JVM worker diagnostic artifact"))
        for artifact_id in ("", "0", "not-an-id", "17"):
            result = subprocess.run(
                ["bash", "-e", "-c", require], capture_output=True,
                env={**os.environ, "JVM_WORKER_COMPILER_ARTIFACT_ID": artifact_id},
            )
            self.assertEqual(result.returncode == 0, artifact_id == "17")

    def test_compiler_only_snapshot_shell_selects_required_resources(self):
        release = self.job("build-release-kswiftc")
        script = self.shell(self.step(release, "Package compiler-only JVM worker diagnostic artifact"))
        syntax = subprocess.run(["bash", "-n"], input=script, text=True, capture_output=True)
        self.assertEqual(syntax.returncode, 0, syntax.stderr)
        aliases = ("KSwiftK_CompilerCore.resources", "CompilerCore_CompilerCore.resources")
        for resources in ((), (aliases[0],), (aliases[1],), aliases):
            with self.subTest(resources=resources), tempfile.TemporaryDirectory() as temp:
                root = Path(temp)
                release_bin = root / "release"
                release_bin.mkdir()
                compiler = release_bin / "kswiftc"
                compiler.write_bytes(b"compiler")
                compiler.chmod(0o755)
                for resource in resources:
                    (release_bin / resource / "Stdlib").mkdir(parents=True)
                    (release_bin / resource / "LeanParserResources").mkdir()
                    (release_bin / resource / "LeanParserResources/liblean_parser.so").write_bytes(b"lean")
                # A stale packaged artifact must never enter this snapshot.
                (release_bin / "KSwiftKStdlib.kklib").mkdir()
                (release_bin / "wasm-stdlib").mkdir()
                commands = root / "bin"
                commands.mkdir()
                mocks = {
                    "swift": 'assert sys.argv[1:] == ["build", "-c", "release", "--show-bin-path"]\nprint(os.environ["TEST_RELEASE_BIN"])\n',
                    "tar": 'a = sys.argv[1:]\nassert a[:3] == ["-I", "zstd -T0 -1", "-cf"]\nassert a[4:6] == ["-C", os.environ["TEST_RELEASE_BIN"]]\nassert a[6:] == ["kswiftc", os.environ["TEST_RESOURCE"]]\nPath(a[3]).write_text(json.dumps(a[6:]))\n',
                    "sha256sum": 'assert len(sys.argv) == 2\np = Path(sys.argv[1])\nprint(hashlib.sha256(p.read_bytes()).hexdigest() + "  " + p.name)\n',
                }
                for command, source in mocks.items():
                    path = commands / command
                    path.write_text(f"#!{sys.executable}\nimport os, sys, json, hashlib\nfrom pathlib import Path\n" + source)
                    path.chmod(0o755)
                env = {**os.environ, "RUNNER_TEMP": temp, "PATH": f"{commands}{os.pathsep}{os.environ['PATH']}",
                       "TEST_RELEASE_BIN": str(release_bin), "TEST_RESOURCE": resources[0] if len(resources) == 1 else ""}
                result = subprocess.run(["bash", "-e", "-c", script], env=env, text=True, capture_output=True)
                archive = root / "jvm-worker-compiler/kswiftc-jvm-worker-compiler.tar.zst"
                self.assertEqual(result.returncode == 0, len(resources) == 1, result.stderr)
                if len(resources) == 1:
                    self.assertEqual(json.loads(archive.read_text()), ["kswiftc", resources[0]])
                    self.assertTrue(archive.with_name(archive.name + ".sha256").is_file())
                else:
                    self.assertFalse(archive.exists())


if __name__ == "__main__":
    unittest.main()
