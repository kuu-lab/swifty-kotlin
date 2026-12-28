#!/usr/bin/env bash
set -euo pipefail
scripts="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
python3 -B - "$scripts" <<'PY'
import io
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
from contextlib import redirect_stderr
from unittest.mock import patch

scripts = Path(sys.argv[1])
sys.path.insert(0, str(scripts))
import resolve_ci_test_sources as resolver

with tempfile.TemporaryDirectory() as directory:
    root = Path(directory)
    def git(*args):
        return subprocess.check_output(["git", "-C", str(root), *args], text=True).strip()
    def write(path, body):
        file = root/path
        file.parent.mkdir(parents=True, exist_ok=True)
        file.write_text(body, encoding="utf-8")
    git("init", "-q")
    git("config", "user.email", "test@example.invalid")
    git("config", "user.name", "CI fixture")
    git("config", "commit.gpgsign", "false")
    git("config", "tag.gpgsign", "false")
    write("Sources/Runtime/Fixture.swift", "old")
    git("add", ".")
    git("commit", "-qm", "base")
    base = git("rev-parse", "HEAD")
    git("tag", "-a", "-m", "base", "base-tag")
    tag = git("rev-parse", "refs/tags/base-tag")
    write("Sources/Runtime/Fixture.swift", "new")
    git("add", ".")
    git("commit", "-qm", "runtime change")
    head = git("rev-parse", "HEAD")
    tree = git("rev-parse", "HEAD^{tree}")
    blob = git("rev-parse", "HEAD:Sources/Runtime/Fixture.swift")
    # A tag resolving to a tree is not a comparison commit either.
    git("tag", "-a", "-m", "tree", "tree-tag", tree)
    tree_tag = git("rev-parse", "refs/tags/tree-tag")
    cases = [
        (base, True, False), (tag, True, False), (head, False, False),
        (tree, True, True), (tree_tag, True, True), (blob, True, True),
        ("f"*40, True, True), ("bad", True, True), ("0"*40, True, True),
    ]
    refs = git("show-ref")
    index = (root/".git/index").read_bytes()
    config = (root/".git/config").read_bytes()
    for oid, expected, fallback in cases:
        stderr = io.StringIO()
        with patch.object(resolver.subprocess, "check_output", wraps=subprocess.check_output) as calls, redirect_stderr(stderr):
            assert resolver.runtime_abi_parity_for_comparison(root, oid) == expected, oid
            assert calls.call_count == (0 if oid in ("bad", "0"*40) else 1), oid
        assert ("include Runtime ABI parity" in stderr.getvalue()) == fallback, (oid, stderr.getvalue())
    assert git("show-ref") == refs
    assert (root/".git/index").read_bytes() == index
    assert (root/".git/config").read_bytes() == config

    # Exercise the actual script entry point with the same Git objects and
    # a small, mocked SwiftPM target dump; no product build is needed.
    local = root/"Scripts"
    (local/"lean_bindings").mkdir(parents=True)
    for name in ("resolve_ci_test_sources.py", "check_lean.py", "lean_bindings/RuntimeModules.py"):
        shutil.copyfile(scripts/name, local/name)
    write("Scripts/lean_checks.tsv", r"ffi" + "\t" + r"^ExampleTests\.FooTests/" + "\n")
    write("Tests/ExampleTests/Primary.swift", "struct FooTests { @Test func works() {} }")
    write("Tests/RuntimeTests/ABI.swift",
          "struct ABIMismatchRuntimeExportParityTests { @Test func a() {} }\n"
          "struct ABIMismatchTests { @Test func b() {} }")
    targets = [{"type": "test", "name": name, "exclude": []} for name in ("ExampleTests", "RuntimeTests")]
    tools = root/"bin"
    tools.mkdir()
    swift = tools/"swift"
    swift.write_text("#!/bin/sh\n"
                     '[ "$*" = "package dump-package" ] || exit 9\n'
                     "printf '%s\\n' '" + json.dumps({"targets": targets}) + "'\n", encoding="utf-8")
    swift.chmod(0o700)
    env = {**os.environ, "PATH": str(tools) + os.pathsep + os.environ["PATH"]}
    for oid, expected, fallback in cases:
        result = subprocess.run(
            [sys.executable, "-B", str(local/"resolve_ci_test_sources.py"), "--comparison-base", oid],
            env=env, capture_output=True, text=True, timeout=10)
        assert result.returncode == 0, result.stderr
        selection = {"ExampleTests": ["Primary.swift"]}
        if expected:
            selection["RuntimeTests"] = ["ABI.swift"]
        assert json.loads(result.stdout) == selection, (oid, result.stdout, selection)
        assert ("include Runtime ABI parity" in result.stderr) == fallback, result.stderr
    for extra, expected in (([], False), (["--runtime-abi-parity"], True)):
        result = subprocess.run(
            [sys.executable, "-B", str(local/"resolve_ci_test_sources.py"), *extra],
            env=env, capture_output=True, text=True, timeout=10)
        assert result.returncode == 0, result.stderr
        assert ("RuntimeTests" in json.loads(result.stdout)) == expected, result.stdout
    assert git("show-ref") == refs
    assert (root/".git/index").read_bytes() == index
    assert (root/".git/config").read_bytes() == config
    print("PASS Runtime ABI parity requires a commit-resolving comparison base and preserves single-command fallback")
PY
