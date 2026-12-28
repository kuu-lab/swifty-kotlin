#!/usr/bin/env bash
set -euo pipefail
scripts="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
python3 -B - "$scripts" <<'PY'
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile

scripts = Path(sys.argv[1])
sys.path.insert(0, str(scripts))
from check_lean import LeanCheck, parse_manifest
from resolve_ci_test_sources import SourceScanCache, method_pattern, resolve

with tempfile.TemporaryDirectory() as directory:
    root = Path(directory)
    local = root / "Scripts"
    (local / "lean_bindings").mkdir(parents=True)
    for name in ("resolve_ci_test_sources.py", "check_lean.py", "lean_bindings/RuntimeModules.py"):
        shutil.copyfile(scripts / name, local / name)
    target = root / "Tests/ExampleTests"
    for subdir, name in (("A", "foo"), ("B", "fooLong"), ("C", "other")):
        parent = target / subdir
        parent.mkdir(parents=True)
        (parent / "Same.swift").write_text(
            f"extension FooTests {{ @Test func {name}() {{}} }}\n", encoding="utf-8")
    (target / "Primary.swift").write_text(
        "struct FooTests { @Test func root() {} }\n", encoding="utf-8")
    targets = [{"type": "test", "name": "ExampleTests", "path": "Tests/ExampleTests",
                "exclude": [], "resources": []}]
    tools = root / "bin"
    tools.mkdir()
    swift = tools / "swift"
    swift.write_text("#!/bin/sh\n"
                     '[ "$*" = "package dump-package" ] || exit 9\n'
                     "printf '%s\\n' '" + json.dumps({"targets": targets}) + "'\n",
                     encoding="utf-8")
    swift.chmod(0o700)

    prefix = r"^ExampleTests\.FooTests/"
    whole = {"ExampleTests": ["A/Same.swift", "B/Same.swift", "C/Same.swift", "Primary.swift"]}
    both = {"ExampleTests": ["A/Same.swift", "B/Same.swift", "Primary.swift"]}
    longer = {"ExampleTests": ["B/Same.swift", "Primary.swift"]}
    cache = SourceScanCache()
    # Discovery uses complete test IDs, not bare method names. The dot can
    # match the opening parenthesis after foo even though it also matches
    # a real name character in fooLong.
    assert re.search(prefix + "foo.", "ExampleTests.FooTests/foo()")
    assert re.search(prefix + "foo.", "ExampleTests.FooTests/fooLong()")
    for suffix, expected in (
        ("foo.", whole), ("foo", both), ("fooLong", longer),
        ("foo.*", both), ("(fooLong|root)", longer),
        ("(?:fooLong|root)", longer), ("(fooLong)", longer),
        (r"foo\(", whole), ("foo$", whole), ("foo[.(]", whole),
        ("((fooLong|root))", whole), ("føø", whole),
        (r"foo\w", whole), ("^foo", whole), ("", whole),
    ):
        manifest = local / "lean_checks.tsv"
        manifest.write_text("ffi\t" + prefix + suffix + "\n", encoding="utf-8")
        checks = parse_manifest(manifest)
        observed = subprocess.run(
            [sys.executable, "-B", str(local / "resolve_ci_test_sources.py")],
            env={**os.environ, "PATH": str(tools) + os.pathsep + os.environ["PATH"]},
            cwd=root, capture_output=True, text=True, timeout=10,
        )
        assert observed.returncode == 0, observed.stderr
        assert json.loads(observed.stdout) == expected, (suffix, observed.stdout, expected)
        for source_cache in (None, cache):
            assert resolve(root, targets, checks, source_cache=source_cache) == expected, suffix
    try:
        method_pattern(prefix + "foo[")
    except re.error:
        pass
    else:
        raise AssertionError("invalid method regex accepted")
    print("PASS signature-sensitive regexes retain the suite; literal prefixes and cache selection remain exact")
PY
