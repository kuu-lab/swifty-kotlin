#!/usr/bin/env bash
# The manual merge planner must not publish a plan for partial source discovery.
set -euo pipefail
scripts="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
python3 - "$scripts" <<'PY'
import errno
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
    (scripts / "lean_bindings").mkdir()
    for name in ("merge_lean_domains.py", "check_lean_native_decide.py", "lean_bindings/RuntimeModules.py"):
        shutil.copyfile(Path(sys.argv[1]) / name, scripts / name)
    source = root / "Sources/LeanParser"
    (source / "ParserProofs/Runtime").mkdir(parents=True)
    (source / "ParserProofs/Contracts").mkdir()
    (source / "ParserProofs/.lake").mkdir()
    (source / "lakefile.toml").write_text(
        'name = "fixture"\n[[lean_lib]]\nname = "ParserRuntime"\nglobs = ["ParserProofs.Runtime.+"]\n')
    (source / "ParserProofs/Runtime/Run.lean").write_text("def run : Nat := 1\n")
    (source / "ParserProofs/Runtime/TypedScalar.lean").write_text("def generated : Nat := 2\n")
    (source / "ParserProofs/Visible.lean").write_text("theorem visible : True := by trivial\n")
    (source / "ParserProofs/Contracts/Hidden.lean").write_text("theorem hidden : True := by trivial\n")
    (source / "ParserProofs/.lake/Ignored.lean").write_text("def ignored := 1\n")
    (source / "Bridge.c").write_text("/* fixture */\n")
    external = root / "External"
    external.mkdir()
    (external / "Outside.lean").write_text("def outside := 0\n")
    (source / "ParserProofs/Contracts/Linked").symlink_to(external, target_is_directory=True)
    script = scripts / "merge_lean_domains.py"
    plan = root / ".audit/lean-domain-merge-plan.txt"
    normal = subprocess.run([sys.executable, str(script)], capture_output=True, text=True, timeout=10)
    assert normal.returncode == 0 and "files 3 -> 3" in normal.stdout, normal
    expected = plan.read_bytes()
    assert expected == normal.stdout.encode()
    # Exercise real os.walk with deterministic scandir failure even when
    # CI has privileged filesystem access. Never run --apply.
    injected = """import errno, os, pathlib, runpy, sys
from unittest.mock import patch
script, blocked = sys.argv[1:]
blocked = pathlib.Path(blocked)
real_scandir = os.scandir
def failing_scandir(path):
    if pathlib.Path(path) == blocked:
        raise PermissionError(errno.EACCES, "injected domain traversal denial", str(blocked))
    return real_scandir(path)
sys.argv = [script]
sys.path.insert(0, str(pathlib.Path(script).parent))
with patch("os.scandir", side_effect=failing_scandir):
    runpy.run_path(script, run_name="__main__")
"""
    def run_denied(path):
        return subprocess.run([sys.executable, "-c", injected, str(script), str(path)],
                              capture_output=True, text=True, timeout=10)
    # The deliberately pruned .lake directory is not part of source discovery.
    ignored = run_denied(source / "ParserProofs/.lake")
    assert ignored.returncode == 0 and ignored.stdout == normal.stdout, ignored
    failure = run_denied(source / "ParserProofs/Contracts")
    assert failure.returncode != 0 and not failure.stdout, failure
    assert "injected domain traversal denial" in failure.stderr and "Contracts" in failure.stderr, failure
    assert plan.read_bytes() == expected, "failed scan overwrote previous complete plan"
print("Lean domain planner rejects incomplete source inventory before plan publication")
PY
