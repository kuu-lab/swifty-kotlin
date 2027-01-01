#!/usr/bin/env python3
"""Local mock lifecycle checks; never touch real runner scratch or caches."""
import copy
import json
from pathlib import Path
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
        experiment.lifecycle(operation, mode, self.env, self.workspace)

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
