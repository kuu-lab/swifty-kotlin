#!/usr/bin/env bash
# Exercise the bundled stdlib check without building the compiler.
set -euo pipefail
scripts="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
python3 - "$scripts/check_bundled_stdlib.sh" <<'PY'
import os
from pathlib import Path
import subprocess
import sys
import tempfile

with tempfile.TemporaryDirectory() as tmp:
    mock = Path(tmp) / "kswiftc"
    mock.write_text("""#!/usr/bin/env python3
import os, pathlib, sys
args = sys.argv[1:]
assert "--stdlib-from-source" in args
assert args[args.index("--emit") + 1] == "kir"
assert "KSWIFTK_FORBID_STDLIB_BUILD_IN_TESTS" not in os.environ
assert "KSWIFTK_STDLIB_LIBRARY" not in os.environ
mode = os.environ["MODE"]
if mode == "error":
    print("Broken.kt:1:1: error KSWIFTK-SEMA-0022: Unresolved reference.", file=sys.stderr)
    sys.exit(1)
if mode == "crash":
    sys.exit(134)
print("Cast.kt:1:1: warning KSWIFTK-SEMA-UNCHECKED-CAST: Unchecked cast.", file=sys.stderr)
if mode != "no-output":
    pathlib.Path(args[args.index("-o") + 1]).write_text("KIR")
""")
    mock.chmod(0o755)

    def run(mode):
        env = {**os.environ, "KSWIFTC": str(mock), "MODE": mode,
               "KSWIFTK_FORBID_STDLIB_BUILD_IN_TESTS": "1",
               "KSWIFTK_STDLIB_LIBRARY": "/nonexistent"}
        return subprocess.run(["bash", sys.argv[1]], env=env, capture_output=True,
                              text=True, timeout=10)

    passed = "Bundled stdlib sources compiled without errors."
    warnings = run("warning")
    assert warnings.returncode == 0 and passed in warnings.stdout, warnings
    error = run("error")
    assert error.returncode == 1 and "KSWIFTK-SEMA-0022" in error.stderr, error
    assert passed not in error.stdout, error
    crash = run("crash")
    assert crash.returncode == 134 and passed not in crash.stdout, crash
    empty = run("no-output")
    assert empty.returncode != 0 and passed not in empty.stdout, empty
print("Bundled stdlib check fails on compiler errors and passes with warnings")
PY

python3 -B - "$scripts" <<'PY'
import sys

sys.path.insert(0, sys.argv[1])
import resolve_ci_test_sources as resolver

unaffected = ["Tests/CompilerCoreTests/A.swift", "Sources/Runtime/B.swift", "docs/c.md", "README.md"]
assert not resolver.requires_bundled_stdlib_check(unaffected)
for path in ("Sources/CompilerCore/Stdlib/kotlin/A.kt", "Sources/CompilerBackend/B.swift",
             "Sources/RuntimeABI/C.swift", "Sources/NewTarget/D.swift", "Package.swift",
             ".github/workflows/ci.yml", "Scripts/check_bundled_stdlib.sh"):
    assert resolver.requires_bundled_stdlib_check([*unaffected, path]), path
for base in ("", "0" * 40, "1" * 40):
    assert resolver.bundled_stdlib_check_for_comparison(resolver.REPO_ROOT, base), base
print("Bundled stdlib check is skipped only for paths that cannot affect it")
PY
