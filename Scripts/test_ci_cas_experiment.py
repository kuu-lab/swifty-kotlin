#!/usr/bin/env python3
"""Local mock lifecycle checks; never touch real runner scratch or caches."""
import copy
from contextlib import redirect_stdout
import errno
import io
import json
import os
from pathlib import Path
import runpy
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

import ci_cas_experiment as experiment


class CASExperimentTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name).resolve()
        self.workspace = self.root / "workspace"
        self.workspace.mkdir()
        self.runner_temp = self.root / "runner-temp"
        self.runner_temp.mkdir()
        self.build = self.workspace / ".build"
        self.cas = self.build / "out" / "CompilationCache.noindex"
        self.marker = self.runner_temp / "kswiftk-cas-pair-123-1.json"
        self.env = {"GITHUB_ACTIONS": "true", "GITHUB_RUN_ID": "123", "GITHUB_RUN_ATTEMPT": "1",
                    "GITHUB_WORKSPACE": str(self.workspace), "RUNNER_TEMP": str(self.runner_temp),
                    "SWIFT_CAS_PATH": str(self.cas)}
        self.space = patch.object(experiment.shutil, "disk_usage", return_value=type("Usage", (), {"free": 80 * experiment.GIB})())
        self.disk = self.space.start()
        self.addCleanup(self.space.stop)

    def invoke(self, operation, mode):
        return experiment.lifecycle(operation, mode, self.env, self.workspace)

    def peak_sample(self):
        times = iter(range(0, 4 * experiment.PEAK_INTERVAL_NS, experiment.PEAK_INTERVAL_NS))
        available, stops, ready = iter([80, 40, 20, 60]), iter([False, False, True]), []
        result = experiment.observe_peak(self.workspace, lambda: next(stops), lambda: ready.append(True),
                                         clock=lambda: next(times), sleep=lambda _: None, free=lambda _: next(available))
        self.assertEqual(ready, [True])
        experiment.validate_peak(result)
        return result

    def test_peak_between_endpoints(self):
        result = self.peak_sample()
        self.assertEqual((result["samples"], result["initial_available_bytes"],
                          result["minimum_available_bytes"], result["final_available_bytes"],
                          result["observed_peak_consumption_bytes"], result["max_gap_ns"]),
                         (4, 80, 20, 60, 60, experiment.PEAK_INTERVAL_NS))

    def test_peak_invalid_result(self):
        for field, value in [("samples", 1), ("samples", True), ("minimum_available_bytes", 90),
                             ("observed_peak_consumption_bytes", 0), ("max_gap_ns", experiment.PEAK_MAX_GAP_NS + 1),
                             ("max_gap_ns", 0), ("elapsed_ns", 0), ("interval_ns", 1)]:
            with self.subTest(field=field, value=value):
                result = self.peak_sample()
                result[field] = value
                with self.assertRaises(ValueError):
                    experiment.validate_peak(result)
        result = self.peak_sample()
        result.pop("samples")
        with self.assertRaises(ValueError):
            experiment.validate_peak(result)

    def test_peak_deadline(self):
        times = iter([0, experiment.PEAK_DEADLINE_NS + 1])
        with self.assertRaises(ValueError):
            experiment.observe_peak(self.workspace, lambda: False, lambda: None,
                                     clock=lambda: next(times), sleep=lambda _: None, free=lambda _: 80)

    def test_peak_missing_handshake_or_exited_child(self):
        path = self.runner_temp / "missing"
        times = iter([0, experiment.PEAK_HANDSHAKE_SECONDS + 1])
        with self.assertRaises(ValueError):
            experiment.wait_peak(path, clock=lambda: next(times), sleep=lambda _: None)
        with self.assertRaises(ValueError):
            experiment.wait_peak(path, alive=lambda: False)

    def test_peak_symlinks_rejected(self):
        root = self.marker.with_name(f"{self.marker.stem}-peak-restore")
        outside = self.root / "outside"
        outside.mkdir(mode=0o700)
        saved = outside / "saved"
        saved.write_text("preserve")
        root.symlink_to(outside, target_is_directory=True)
        with self.assertRaises(ValueError):
            self.invoke("peak-finish", "restore")
        root.unlink()
        root.mkdir(mode=0o700)
        (root / "ready").symlink_to(saved)
        with self.assertRaises(ValueError):
            experiment.peak_marker(root / "ready")
        self.assertEqual(saved.read_text(), "preserve")

    def test_peak_invalid_mode_or_runner(self):
        with self.assertRaises(ValueError):
            self.invoke("peak-start", "../bad")
        with self.assertRaises(ValueError):
            experiment.lifecycle("peak-start", "cold", dict(self.env, GITHUB_RUN_ID="../bad"), self.workspace)

    def test_peak_real_child_and_exclusive_root(self):
        with patch.dict(os.environ, self.env):
            for mode in ("restore", "cold"):
                child = self.invoke("peak-start", mode)
                output = io.StringIO()
                with redirect_stdout(output):
                    self.invoke("peak-finish", mode)
                self.assertEqual(child.wait(timeout=5), 0)
                text = output.getvalue()
                self.assertTrue(text.startswith("CAS-PAIR disk highwater "))
                self.assertNotIn(str(self.root), text)
                row = json.loads(text.removeprefix("CAS-PAIR disk highwater "))
                self.assertEqual(row.pop("mode"), mode)
                experiment.validate_peak(row)
                with self.assertRaises(OSError):
                    self.invoke("peak-start", mode)
        self.assertFalse(self.build.exists())

    def test_peak_separate_action_processes(self):
        command = [sys.executable, "-B", str(Path(experiment.__file__).resolve())]
        env = {**os.environ, **self.env}
        subprocess.run([*command, "peak-start", "cold"], cwd=self.workspace, env=env,
                       check=True, timeout=10, capture_output=True)
        result = subprocess.run([*command, "peak-finish", "cold"], cwd=self.workspace,
                                env=env, check=True, timeout=10, text=True, capture_output=True)
        row = json.loads(result.stdout.removeprefix("CAS-PAIR disk highwater "))
        self.assertEqual(row.pop("mode"), "cold")
        experiment.validate_peak(row)

    def donor(self):
        return {"total_count": 1, "actions_caches": [copy.deepcopy(experiment.DONOR)]}

    def test_pinned_donor_exact(self):
        self.assertEqual(experiment.validate_donor(self.donor()), experiment.DONOR)
        prefix = experiment.DONOR["key"].rsplit("-", 1)[0] + "-"
        self.assertEqual(experiment.donor_key(prefix), experiment.DONOR["key"])
        with self.assertRaises(ValueError):
            experiment.donor_key(prefix + "different")
        for field in experiment.DONOR:
            with self.subTest(field=field):
                data = self.donor()
                data["actions_caches"][0][field] = "wrong"
                with self.assertRaises(ValueError):
                    experiment.validate_donor(data)
        for count in (0, 2):
            data = self.donor()
            data["total_count"] = count
            data["actions_caches"] *= count
            with self.assertRaises(ValueError):
                experiment.validate_donor(data)

    def test_both_arm_orders_preserve_unowned_files(self):
        outside = self.workspace / "untouched"
        outside.write_text("preserve")
        for order in (("restore", "cold"), ("cold", "restore")):
            for mode in order:
                self.invoke("start", mode)
                self.assertTrue(self.marker.is_file())
                if mode == "restore":
                    self.cas.mkdir(parents=True)
                    (self.cas / "object").write_bytes(b"fresh restored")
                self.invoke("check-start", mode)
                if mode == "cold":
                    self.cas.mkdir(parents=True)
                    (self.cas / "object").write_bytes(b"fresh produced")
                (self.build / "artifact").write_text("product")
                self.invoke("before-tests", mode)
                self.assertFalse(self.cas.exists())
                self.assertTrue((self.build / "artifact").is_file())
                self.invoke("finish", mode)
                self.assertFalse(self.build.exists())
                self.assertFalse(self.marker.exists())
                self.assertEqual(outside.read_text(), "preserve")

    def test_fail_closed_storage(self):
        self.disk.return_value = type("Usage", (), {"free": 59 * experiment.GIB})()
        with self.assertRaises(ValueError):
            self.invoke("start", "cold")
        self.assertFalse(self.build.exists())
        self.disk.return_value.free = 80 * experiment.GIB
        self.invoke("start", "restore")
        self.cas.mkdir(parents=True)
        (self.cas / "object").write_bytes(b"restored")
        self.disk.return_value.free = 15 * experiment.GIB
        for operation in ("check-start", "before-tests"):
            with self.assertRaises(ValueError):
                self.invoke(operation, "restore")
        self.assertTrue(self.cas.is_dir())

    def test_wrong_mode_and_unowned_paths(self):
        self.build.mkdir()
        (self.build / "saved").write_text("do not delete")
        with self.assertRaises(ValueError):
            self.invoke("start", "cold")
        with self.assertRaises(ValueError):
            self.invoke("finish", "cold")
        self.assertTrue((self.build / "saved").exists())
        self.build.rename(self.workspace / "saved-build")
        self.invoke("start", "cold")
        with self.assertRaises(ValueError):
            self.invoke("finish", "restore")
        self.build.rename(self.workspace / "real-owned")
        self.build.mkdir()
        (self.build / "unowned").write_text("preserve")
        with self.assertRaises(ValueError):
            self.invoke("finish", "cold")
        self.assertTrue((self.build / "unowned").exists())

    def test_symlink_paths_are_rejected(self):
        outside = self.workspace / "outside"
        outside.mkdir()
        (outside / "saved").write_text("preserve")
        self.build.symlink_to(outside, target_is_directory=True)
        with self.assertRaises(ValueError):
            self.invoke("start", "restore")
        self.build.unlink()
        self.invoke("start", "restore")
        (self.build / "out").symlink_to(outside, target_is_directory=True)
        for operation in ("check-start", "before-tests", "finish"):
            with self.assertRaises(ValueError):
                self.invoke(operation, "restore")
        self.assertEqual((outside / "saved").read_text(), "preserve")

    def test_empty_restore_and_nonempty_cold(self):
        self.invoke("start", "restore")
        self.cas.mkdir(parents=True)
        (self.cas / "zero").touch()
        with self.assertRaises(ValueError):
            self.invoke("check-start", "restore")
        self.invoke("finish", "restore")
        self.invoke("start", "cold")
        self.cas.mkdir(parents=True)
        (self.cas / "zero").touch()
        with self.assertRaises(ValueError):
            self.invoke("check-start", "cold")

    def measure(self, operation, mode):
        output = io.StringIO()
        with redirect_stdout(output):
            self.invoke(operation, mode)
        line = output.getvalue().strip()
        self.assertTrue(line.startswith("CAS-PAIR layout "))
        return json.loads(line.removeprefix("CAS-PAIR layout "))

    def test_layout_absent_and_empty_are_measurable(self):
        self.invoke("start", "cold")
        marker = self.marker.read_bytes()
        for exists in (False, True):
            if exists:
                self.cas.mkdir(parents=True)
            result = self.measure("measure-start", "cold")
            self.assertEqual(result["exists"], exists)
            self.assertEqual(result["mode"], "cold")
            self.assertEqual(result["phase"], "post-restore-or-empty")
            for field in ("regular_paths", "unique_regular_files", "hardlink_duplicates",
                          "ignored_symlinks", "ignored_special_entries", "logical_bytes", "allocated_bytes"):
                self.assertEqual(result[field], 0)
            self.assertGreaterEqual(result["elapsed_ns"], 0)
            self.assertEqual(self.marker.read_bytes(), marker)
        self.invoke("finish", "cold")

    def test_layout_counts_sparse_and_hardlinked_inodes_without_following_links(self):
        self.invoke("start", "cold")
        self.cas.mkdir(parents=True)
        data = self.cas / "private-file-name-not-a-metric"
        with data.open("wb") as stream:
            stream.write(b"A" * 4096)
            stream.seek(64 * 1024 * 1024 - 4096)
            stream.write(b"B" * 4096)
        os.link(data, self.cas / "duplicate")
        empty = self.cas / "empty"
        empty.touch()
        outside = self.workspace / "outside"
        outside.mkdir()
        (outside / "unowned").write_bytes(b"must stay untouched")
        (self.cas / "external-dir").symlink_to(outside, target_is_directory=True)
        (self.cas / "external-file").symlink_to(outside / "unowned")
        if hasattr(os, "mkfifo"):
            os.mkfifo(self.cas / "special")
        result = self.measure("measure-before-tests", "cold")
        self.assertEqual(result["phase"], "after-build-before-cleanup")
        self.assertEqual(result["regular_paths"], 3)
        self.assertEqual(result["unique_regular_files"], 2)
        self.assertEqual(result["hardlink_duplicates"], 1)
        self.assertEqual(result["ignored_symlinks"], 2)
        self.assertEqual(result["ignored_special_entries"], int(hasattr(os, "mkfifo")))
        self.assertEqual(result["logical_bytes"], data.stat().st_size + empty.stat().st_size)
        self.assertEqual(result["allocated_bytes"], (data.stat().st_blocks + empty.stat().st_blocks) * 512)
        self.assertNotIn(data.name, json.dumps(result))
        self.assertEqual((outside / "unowned").read_bytes(), b"must stay untouched")
        self.assertTrue(data.exists())
        self.invoke("before-tests", "cold")
        self.assertFalse(self.cas.exists())
        self.invoke("finish", "cold")
        self.assertEqual((outside / "unowned").read_bytes(), b"must stay untouched")

    def test_layout_requires_owned_arm_and_rejects_symlink_root(self):
        for operation in ("measure-start", "measure-before-tests"):
            with self.assertRaises(ValueError):
                self.invoke(operation, "restore")
        self.invoke("start", "restore")
        outside = self.workspace / "outside"
        outside.mkdir()
        self.cas.parent.mkdir()
        self.cas.symlink_to(outside, target_is_directory=True)
        for operation in ("measure-start", "measure-before-tests"):
            with self.assertRaises(ValueError):
                self.invoke(operation, "restore")
        self.assertTrue(outside.exists())
        self.cas.unlink()
        self.invoke("finish", "restore")

    def test_layout_oserror_is_redacted_without_weakening_other_commands(self):
        self.invoke("start", "cold")
        self.cas.mkdir(parents=True)
        private_path = str(self.cas / "private-filename")
        error = PermissionError(errno.EACCES, "private diagnostic", private_path)
        with patch.dict(experiment.os.environ, self.env, clear=True), \
             patch.object(experiment.Path, "cwd", return_value=self.workspace):
            for operation in ("measure-start", "measure-before-tests"):
                with patch.object(experiment.sys, "argv", ["script", operation, "cold"]), \
                     patch.object(experiment.os, "walk", side_effect=error):
                    with self.assertRaises(ValueError) as raised:
                        experiment.main()
                    self.assertEqual(str(raised.exception), "CAS layout telemetry failed (errno=13)")
                    self.assertTrue(raised.exception.__suppress_context__)
                    self.assertNotIn(private_path, str(raised.exception))
                    self.assertNotIn("private diagnostic", str(raised.exception))
                    with self.assertRaises(SystemExit) as exited:
                        runpy.run_path(experiment.__file__, run_name="__main__")
                    self.assertEqual(exited.exception.code,
                                     "CAS experiment: CAS layout telemetry failed (errno=13)")
                # Ownership and runner validation failures are redacted as well.
                with patch.object(experiment.sys, "argv", ["script", operation, "cold"]), \
                     patch.object(experiment, "owned", side_effect=OSError("private diagnostic")):
                    with self.assertRaisesRegex(ValueError, r"^CAS layout telemetry failed \(errno=unknown\)$"):
                        experiment.main()
            with patch.object(experiment.sys, "argv", ["script", "before-tests", "cold"]), \
                 patch.object(experiment, "lifecycle", side_effect=error):
                with self.assertRaises(PermissionError) as raised:
                    experiment.main()
                self.assertIs(raised.exception, error)
        self.assertTrue(self.marker.exists())
        self.assertTrue(self.cas.is_dir())
        self.invoke("finish", "cold")

    def test_invalid_environment(self):
        for key, value in (("GITHUB_ACTIONS", "false"), ("GITHUB_RUN_ID", "../bad"),
                           ("GITHUB_RUN_ATTEMPT", ""), ("SWIFT_CAS_PATH", str(self.root)),
                           ("RUNNER_TEMP", str(self.workspace)), ("GITHUB_WORKSPACE", str(self.root))):
            with self.subTest(key=key):
                env = {**self.env, key: value}
                with self.assertRaises(ValueError):
                    experiment.lifecycle("start", "cold", env, self.workspace)
        self.assertFalse(self.build.exists())


if __name__ == "__main__":
    unittest.main()
