#!/usr/bin/env bash
set -euo pipefail
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
python3 - "$script_dir/validate_jvm_stdlib.py" <<'PY'
import errno
import os
from pathlib import Path
import runpy
import subprocess
import sys
import tempfile
from unittest.mock import patch
import zipfile

script = Path(sys.argv[1])
classes_in = runpy.run_path(str(script))["classes_in"]

def utf8(value):
    raw = value.encode()
    return b"\x01" + len(raw).to_bytes(2, "big") + raw

def class_bytes(name):
    # Valid minimal Java 8 class with no member references, no JDK needed.
    return (bytes.fromhex("cafebabe000000340005") + utf8(name)
            + bytes.fromhex("070001") + utf8("java/lang/Object")
            + bytes.fromhex("0700030021000200040000000000000000"))

def run(path):
    return subprocess.run([sys.executable, str(script), str(path)],
                          capture_output=True, text=True, timeout=10)

with tempfile.TemporaryDirectory() as temp:
    root = Path(temp) / "classes"
    (root / "kotlin").mkdir(parents=True)
    for name in ("B", "A"):
        (root / "kotlin" / (name + ".class")).write_bytes(class_bytes("kotlin/" + name))
    # Preserve a leaf symlink to a class and ignore a nested directory symlink.
    outside = Path(temp) / "outside"
    outside.mkdir()
    (outside / "Leaf.class").write_bytes(class_bytes("kotlin/Leaf"))
    (outside / "Broken.class").write_bytes(b"invalid")
    (root / "kotlin" / "Leaf.class").symlink_to(outside / "Leaf.class")
    (root / "linked").symlink_to(outside, target_is_directory=True)
    (root / "ignored.txt").write_text("irrelevant")
    assert [info.name for info in classes_in(root)] == ["kotlin/A", "kotlin/B", "kotlin/Leaf"]
    valid = run(root)
    assert valid.returncode == 0 and "Checked 3 classes" in valid.stdout, valid
    root_alias = Path(temp) / "alias"
    root_alias.symlink_to(root, target_is_directory=True)
    assert run(root_alias).stdout == valid.stdout
    archive = Path(temp) / "valid.jar"
    with zipfile.ZipFile(archive, "w") as jar:
        jar.writestr("kotlin/A.class", class_bytes("kotlin/A"))
    assert "Checked 1 classes" in run(archive).stdout

    hidden = root / "hidden"
    hidden.mkdir()
    (hidden / "Broken.class").write_bytes(b"invalid")
    accessible = run(root)
    assert accessible.returncode != 0 and "Invalid class magic" in accessible.stderr
    real_scandir = os.scandir
    def failing_scan(path):
        if Path(path) == hidden:
            raise PermissionError(errno.EACCES, "injected discovery error", str(path))
        return real_scandir(path)
    # Deterministic even when the test is run with elevated filesystem access.
    with patch("os.scandir", side_effect=failing_scan):
        try:
            classes_in(root)
        except PermissionError as error:
            assert "injected discovery error" in str(error)
        else:
            raise AssertionError("unreadable subtree was silently omitted")
    hidden.chmod(0)
    try:
        if not os.access(hidden, os.R_OK | os.X_OK):
            failed = run(root)
            assert failed.returncode != 0 and not failed.stdout, failed
            assert "PermissionError" in failed.stderr, failed.stderr
    finally:
        hidden.chmod(0o700)
    (hidden / "Broken.class").unlink()
    hidden.rmdir()
    # A matching directory must still be rejected rather than silently skipped.
    (root / "directory.class").mkdir()
    assert run(root).returncode != 0
print("PASS JVM class directory discovery errors and existing directory/JAR controls")
PY
