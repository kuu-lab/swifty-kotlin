#!/usr/bin/env bash
# Static discovery must reject unreadable special sources instead of hanging.
set -euo pipefail
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
python3 - "$script_dir" <<'PY'
import os
from pathlib import Path
import shutil
import signal
import subprocess
import sys
import tempfile

scripts = Path(sys.argv[1])
with tempfile.TemporaryDirectory() as tmp:
    root = Path(tmp)
    (root / "lib").mkdir()
    tests = root / "Tests"
    tests.mkdir()
    shutil.copy(scripts / "shard_swift_tests.sh", root)
    shutil.copy(scripts / "lib/common.sh", root / "lib")
    (root / "swift_test.sh").write_text('printf "%s\\n" "$*" >> "$TRACE"\n')
    trace = root / "trace"
    (tests / "A.swift").write_text("@Suite struct SuiteA { @Test func testOne() {} }\n")
    (root / "B.swift").write_text("@Suite struct SuiteB { @Test func testTwo() {} }\n")
    (tests / "B.swift").symlink_to(root / "B.swift")
    excluded = tests / "Excluded"
    excluded.mkdir()
    os.mkfifo(excluded / "ignored.swift")
    env = {**os.environ, "TRACE": str(trace), "SWIFT_BUILD_SYSTEM": "native",
           "KSWIFTK_CI_FAST_BUILD": "0", "SWIFT_ENABLE_COMPILE_CACHE": "0"}
    cmd = ["bash", str(root / "shard_swift_tests.sh"), "--mode", "static",
           "--require-matches", "--tests-dir", str(tests), "--target-prefix", "RuntimeTests",
           "--exclude-subdirectory", "Excluded"]

    def run():
        trace.write_text("")
        with subprocess.Popen(cmd, env=env, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                              text=True, start_new_session=True) as child:
            try:
                stdout, stderr = child.communicate(timeout=5)
            except subprocess.TimeoutExpired:
                os.killpg(child.pid, signal.SIGKILL)
                child.communicate()
                raise AssertionError("static Swift discovery blocked on a special source") from None
            return child.returncode, trace.read_text(), stderr

    def valid():
        status, invoked, stderr = run()
        assert status == 0 and "SuiteA|SuiteB" in invoked, (status, invoked, stderr)

    valid()
    fifo = root / "fifo"
    os.mkfifo(fifo)
    case = tests / "Invalid.swift"
    for kind in ("fifo", "symlink-fifo", "broken-symlink", "directory"):
        if kind == "fifo":
            os.mkfifo(case)
        elif kind == "symlink-fifo":
            case.symlink_to(fifo)
        elif kind == "broken-symlink":
            case.symlink_to(root / "missing")
        else:
            case.mkdir()
        status, invoked, stderr = run()
        assert status == 1 and not invoked, (kind, status, invoked, stderr)
        assert "not a regular Swift source:" in stderr and str(case) in stderr, stderr
        assert "static suite discovery failed." in stderr, stderr
        if kind == "directory":
            case.rmdir()
        else:
            case.unlink()
    valid()
print("Static Swift shard special-file discovery verified")
PY
