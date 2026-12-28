#!/usr/bin/env bash
# More shards than suites cannot increase static assignment work.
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
    (root / "bin").mkdir()
    (root / "Tests").mkdir()
    shutil.copy(scripts / "shard_swift_tests.sh", root)
    shutil.copy(scripts / "lib/common.sh", root / "lib")
    # A guard in the test only prevents the old witness from allocating an
    # enormous AWK table; the production assignment still runs real AWK.
    real_awk = shutil.which("awk")
    assert real_awk
    (root / "bin/awk").write_text("""#!/usr/bin/env bash
for arg in "$@"; do
    case "$arg" in
        shard_total=*)
            count=${arg#shard_total=}
            printf '%s\\n' "$count" >> "$AWK_TRACE"
            if (( count > 1000 )); then exit 91; fi ;;
    esac
done
exec "$REAL_AWK" "$@"
""")
    (root / "bin/awk").chmod(0o755)
    (root / "swift_test.sh").write_text("""#!/usr/bin/env bash
while [[ $# -gt 0 ]]; do
    if [[ "$1" == --filter ]]; then printf '%s\\n' "$2" >> "$TRACE"; exit 0; fi
    shift
done
exit 2
""")
    traces = [root / "trace", root / "awk-trace"]
    env = {**os.environ, "PATH": str(root / "bin") + os.pathsep + os.environ["PATH"],
           "REAL_AWK": real_awk, "TRACE": str(traces[0]), "AWK_TRACE": str(traces[1]),
           "SWIFT_BUILD_SYSTEM": "native", "KSWIFTK_CI_FAST_BUILD": "0",
           "SWIFT_ENABLE_COMPILE_CACHE": "0"}
    def run(count, index, required=False):
        for path in traces:
            path.write_text("")
        cmd = ["bash", str(root / "shard_swift_tests.sh"), "--mode", "static",
               "--tests-dir", str(root / "Tests"), "--target-prefix", "RuntimeTests",
               "--shard-count", str(count), "--shard-index", str(index)]
        if required:
            cmd += ["--require-matches"]
        with subprocess.Popen(cmd, env=env, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                              text=True, start_new_session=True) as child:
            try:
                stdout, stderr = child.communicate(timeout=15)
            except subprocess.TimeoutExpired:
                os.killpg(child.pid, signal.SIGKILL)
                child.communicate()
                raise
            return child.returncode, traces[0].read_text(), traces[1].read_text(), stderr
    def expected(weights, count):
        loads = [0] * count
        assignments = [[] for _ in loads]
        for name, weight in sorted(weights.items(), key=lambda x: (-x[1], x[0])):
            shard = min(range(count), key=loads.__getitem__)
            assignments[shard].append(name)
            loads[shard] += weight
        return [sorted(names) for names in assignments]
    def check(count, index, names, total, required=False):
        status, trace, awk_trace, stderr = run(count, index, required)
        if names:
            assert status == 0, (status, stderr)
            assert trace == "^RuntimeTests\\.(" + "|".join(names) + ")(/|$)\n", trace
        else:
            assert status == int(required) and not trace, (status, trace, stderr)
        assert awk_trace == f"{min(count, total)}\n", awk_trace
        assert f"shard {index}/{count} owns {len(names)} of {total} " in stderr, stderr
    # Distinct weights and ties, including the positive one-unit empty suite.
    weights = {"SuiteA": 4, "SuiteB": 1, "SuiteC": 3, "SuiteD": 3, "SuiteE": 1}
    for name, weight in weights.items():
        (root / "Tests" / (name + ".swift")).write_text(
            "@Suite struct " + name + " {\n" +
            "".join(f" @Test func method{i}() {{}}\n" for i in range(weight - 1)) + "}\n")
    # Actual large valid coordinates must not reach AWK as a load-table size.
    huge = 999_999_999_999_999
    check(huge, 0, ["SuiteA"], len(weights), True)
    check(huge, len(weights) - 1, ["SuiteE"], len(weights))
    check(huge, len(weights), [], len(weights))
    check(huge, huge - 1, [], len(weights), True)
    for count in range(1, 10):
        for index, names in enumerate(expected(weights, count)):
            check(count, index, names, len(weights))
            if not names:
                check(count, index, names, len(weights), True)
    # No suites remains the original catch-all last shard (unless required).
    for path in (root / "Tests").glob("*.swift"):
        path.unlink()
    status, trace, awk_trace, stderr = run(huge, huge - 1)
    assert status == 0 and trace == "^RuntimeTests\\.\n" and not awk_trace, (status, trace, stderr)
    status, trace, awk_trace, stderr = run(huge, 0)
    assert status == 0 and not trace and not awk_trace, (status, trace, stderr)
    status, trace, awk_trace, stderr = run(huge, huge - 1, True)
    assert status == 1 and not trace and not awk_trace, (status, trace, stderr)
print("Static Swift shard assignment is bounded by suite count")
PY
