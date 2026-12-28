#!/usr/bin/env bash
set -euo pipefail
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
python3 - "$script_dir" <<'PY'
import os
from pathlib import Path
import shutil
import subprocess
import sys
import time

sys.path.insert(0, sys.argv[1])
from diff_wasm_js_exports import run

# Same GNU timeout/gtimeout lookup as the actual standalone lane.
timeout = shutil.which("timeout") or shutil.which("gtimeout")
assert timeout, "GNU timeout or gtimeout is required by wasm-js"
def child(code, seconds):
    started = time.monotonic()
    result = run(timeout, seconds, [sys.executable, "-c", code])
    return result, time.monotonic() - started

result, _ = child("import sys; print('ok'); print('diagnostic', file=sys.stderr); sys.exit(7)", 5)
assert (result.returncode, result.stdout, result.stderr) == (7, b"ok\n", b"diagnostic\n")
result, _ = child("print('success')", 5)
assert (result.returncode, result.stdout, result.stderr) == (0, b"success\n", b"")

# A TERM-responsive process keeps the original ordinary timeout status
# and captured diagnostic. The sleep is finite even with an old script.
result, elapsed = child(
    "import signal, sys, time; "
    "signal.signal(signal.SIGTERM, lambda *_: (print('term', flush=True), sys.exit(0))); "
    "print('ready', flush=True); time.sleep(5)", 1)
assert result.returncode == 124 and result.stdout == b"ready\nterm\n", result
print(f"PASS normal status/output and TERM-responsive timeout ({elapsed:.2f}s)")

# The completion marker makes the old-red independent of exact wall timing
# under scheduler contention; a finite child protects the test on old code.
result, elapsed = child(
    "import signal, time; signal.signal(signal.SIGTERM, signal.SIG_IGN); "
    "print('ready', flush=True); time.sleep(5); print('ignored timeout', flush=True)", 1)
assert result.returncode != 0 and result.stdout == b"ready\n", (result, elapsed)
print(f"PASS TERM-ignoring child stopped before completing ({elapsed:.2f}s)")
PY
