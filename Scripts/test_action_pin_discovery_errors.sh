#!/usr/bin/env bash
# Check actual action-pin CLI discovery without requiring repository mutation.
set -euo pipefail
scripts="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
python3 - "$scripts/check_action_pins.py" <<'PY'
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

with tempfile.TemporaryDirectory() as tmp:
    root = Path(tmp)
    scripts = root / "Scripts"
    scripts.mkdir()
    script = scripts / "check_action_pins.py"
    shutil.copyfile(sys.argv[1], script)
    def run():
        return subprocess.run([sys.executable, str(script)], capture_output=True, text=True, timeout=5)

    # Existing isolated fixture behavior: no .github directory is fine.
    assert run().returncode == 0
    github = root / ".github"
    hidden = github / "actions/Hidden"
    hidden.mkdir(parents=True)
    workflows = github / "workflows"
    workflows.mkdir()
    pin = "a" * 40
    (workflows / "Pinned.yaml").write_text(f"steps:\n  - uses: actions/checkout@{pin}\n")
    external = root / "External"
    external.mkdir()
    (external / "NotDiscovered.yml").write_text("steps:\n  - uses: actions/checkout@v4\n")
    (external / "Pinned.yml").write_text(f"steps:\n  - uses: actions/checkout@{pin}\n")
    (workflows / "DirectoryLink").symlink_to(external, target_is_directory=True)
    (workflows / "FileLink.yml").symlink_to(external / "Pinned.yml")
    # A nested directory symlink is not followed, a regular file symlink is
    # still checked, and the ordinary pinned workflow is accepted.
    assert run().returncode == 0
    (external / "Pinned.yml").write_text("steps:\n  - uses: actions/checkout@v4\n")
    result = run()
    assert result.returncode == 1 and "FileLink.yml:2" in result.stderr, result
    (external / "Pinned.yml").write_text(f"steps:\n  - uses: actions/checkout@{pin}\n")

    (hidden / "action.yml").write_text("runs:\n  using: composite\n  steps:\n    - uses: actions/checkout@v4\n")
    (workflows / "Earlier.yaml").write_text("steps:\n  - uses: actions/checkout@v4\n")
    (workflows / "Later.yml").write_text("steps:\n  - uses: actions/checkout@v4\n")
    result = run()
    assert result.returncode == 1, result
    assert result.stderr.index("Hidden/action.yml:4") < result.stderr.index("Later.yml:2") < result.stderr.index("Earlier.yaml:2"), result.stderr
    (workflows / "Earlier.yaml").unlink()
    (workflows / "Later.yml").unlink()

    # Deterministically raise at the os.scandir used by both recursive
    # enumerators, including privileged CI where chmod alone would not fail.
    injection = """import errno, pathlib, os, runpy, sys
from unittest.mock import patch
script, blocked = sys.argv[1:]
blocked = pathlib.Path(blocked)
real_scandir = os.scandir
def denied(path):
    if pathlib.Path(path) == blocked:
        raise PermissionError(errno.EACCES, "injected action discovery denial", str(blocked))
    return real_scandir(path)
sys.argv = [script]
with patch("os.scandir", side_effect=denied):
    runpy.run_path(script, run_name="__main__")
"""
    def fail_discovery():
        return subprocess.run([sys.executable, "-c", injection, str(script), str(hidden)],
                              capture_output=True, text=True, timeout=5)
    result = fail_discovery()
    assert result.returncode == 1 and not result.stdout, result
    assert "injected action discovery denial" in result.stderr and "Hidden" in result.stderr, result
    # Layout diagnostics still take precedence over action traversal.
    retired = root / "Tests/Example/KUU-1.swift"
    retired.parent.mkdir(parents=True)
    retired.touch()
    result = fail_discovery()
    assert result.returncode == 1 and "retired migration/ticket filename" in result.stderr, result
    assert "injected action discovery denial" not in result.stderr, result
print("GitHub action pin discovery rejects incomplete traversal")
PY
