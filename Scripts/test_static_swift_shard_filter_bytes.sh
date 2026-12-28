#!/usr/bin/env bash
# Static filter arguments obey the existing 64-KiB per-argument budget.
set -euo pipefail
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
python3 - "$script_dir" "${1:-}" <<'PY'
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

scripts = Path(sys.argv[1])
with tempfile.TemporaryDirectory() as tmp:
    root = Path(tmp)
    (root / "lib").mkdir()
    (root / "Tests").mkdir()
    shutil.copy(scripts / "shard_swift_tests.sh", root)
    shutil.copy(scripts / "lib/common.sh", root / "lib")
    trace = root / "trace"
    (root / "swift_test.sh").write_text("""#!/usr/bin/env bash
exec "$PYTHON" - "$@" <<'RUNNER'
import json, os, sys
args = sys.argv[1:]
with open(os.environ["TRACE"], "a") as trace:
    trace.write(json.dumps(args, ensure_ascii=False) + "\\n")
RUNNER
""")
    env = {**os.environ, "TRACE": str(trace), "PYTHON": sys.executable,
           "SWIFT_BUILD_SYSTEM": "native", "KSWIFTK_CI_FAST_BUILD": "0",
           "SWIFT_ENABLE_COMPILE_CACHE": "0"}
    def source(names):
        (root / "Tests/Suites.swift").write_text("".join(
            "@Suite struct " + name + " {\n @Test func method() {}\n}\n" for name in names))
    def run(prefix="RuntimeTests", serial=False):
        trace.write_text("")
        cmd = ["bash", str(root / "shard_swift_tests.sh"), "--mode", "static",
               "--tests-dir", str(root / "Tests"), "--target-prefix", prefix]
        if serial:
            cmd += ["--", "--no-parallel"]
        result = subprocess.run(cmd, env=env, text=True, capture_output=True, timeout=20)
        return result, [json.loads(line) for line in trace.read_text().splitlines()]
    def check(names, prefix="RuntimeTests", serial=False, require_byte_cap=True):
        source(names)
        result, calls = run(prefix, serial)
        assert result.returncode == 0, result.stderr
        found = []
        for args in calls:
            value = args[args.index("--filter") + 1]
            if require_byte_cap:
                assert len(value.encode()) + 1 <= 65536, len(value.encode())
            start, end = "^" + prefix + "\\.(", ")(/|$)"
            assert value.startswith(start) and value.endswith(end), value[:80]
            chunk = value[len(start):-len(end)].split("|")
            assert len(chunk) <= (50 if serial else 300)
            found.extend(chunk)
        assert found == sorted(names), (len(found), len(names))
        return [len(args[args.index("--filter") + 1].encode()) + 1 for args in calls]
    long_names = [f"Suite{i:03d}" + "a" * 500 for i in range(300)]
    if len(sys.argv) > 2 and sys.argv[2] == "old-witness":
        source(long_names)
        result, calls = run()
        assert result.returncode == 126 and not calls and "Argument list too long" in result.stderr
        print("Old static long filter fails with actual E2BIG")
        sys.exit(0)
    # 153k original filter; actual real Bash exec now works in bounded chunks.
    assert len(check(long_names)) > 1
    assert len(check(long_names, serial=True)) == 6
    # A multibyte prefix is measured in bytes, not characters.
    prefix = "界" * 20000
    assert len(check(long_names[:20], prefix)) > 1
    # Ordinary short filters retain the original count cap.
    names = [f"Suite{i:03d}" for i in range(301)]
    assert len(check(names)) == 2
    assert len(check(names, serial=True)) == 7
    # Exact upper bound and one beyond. A late oversized identifier
    # must prevent even a prior fully formed filter from running.
    prefix = "RuntimeTests"
    overhead = len(("^" + prefix + "\\.(" + ")(/|$)").encode()) + 1
    limit = 65536 - overhead
    assert check(["A" * limit]) == [65536]
    source(["A" * limit, "Z" * (limit + 1)])
    result, calls = run()
    assert result.returncode == 1 and not calls and "exceeds filter byte budget" in result.stderr
    source(["Suite"])
    result, calls = run("x" * 65536)
    assert result.returncode == 1 and not calls and "static filter prefix exceeds filter byte budget" in result.stderr
    # Preserve catch-all literal prefix, and reject prefix-only overflow
    # before any execution. Exactly 64 KiB including NUL is accepted.
    source([])
    prefix = "a" * (65536 - 4)
    result, calls = run(prefix)
    assert result.returncode == 0 and len(calls) == 1
    value = calls[0][calls[0].index("--filter") + 1]
    assert value == "^" + prefix + "\\." and len(value.encode()) + 1 == 65536
    result, calls = run(prefix + "a")
    assert result.returncode == 1 and not calls and "static catch-all filter exceeds filter byte budget" in result.stderr
print("Static Swift suite filters stay within byte and count budgets")
PY
