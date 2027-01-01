#!/usr/bin/env bash
# Exercise the actual CI verification script without building the compiler.
set -euo pipefail
scripts="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
python3 - "$scripts/check_stdlib_free_ci.sh" <<'PY'
import os
from pathlib import Path
import subprocess
import sys
import tempfile

with tempfile.TemporaryDirectory() as tmp:
    root = Path(tmp)
    mock = root / "kswiftc"
    trace = root / "trace"
    mock.write_text("""#!/usr/bin/env python3
import os, pathlib, signal, sys
args = sys.argv[1:]
assert os.environ["KSWIFTK_FORBID_STDLIB_BUILD_IN_TESTS"] == "1"
assert "KSWIFTK_STDLIB_LIBRARY" not in os.environ
if "--no-stdlib" in args:
    pathlib.Path(os.environ["KSWIFTK_STDLIB_CACHE_DIR"]).mkdir()
    pathlib.Path(args[args.index("-o") + 1]).write_text("KIR")
    stage = "no-stdlib"
elif "--stdlib-only" in args and args[args.index("--emit") + 1] == "jar":
    assert not any(arg.endswith(".kt") for arg in args)
    stage = "jvm-stdlib"
else:
    stage = ("source" if "--stdlib-from-source" in args else
             "stdlib" if "--stdlib-only" in args else "artifact")
with open(os.environ["TRACE"], "a") as stream:
    stream.write(stage + "\\n")
if stage == "no-stdlib":
    sys.exit(0)
mode = os.environ["BAD_STATUS"] if stage == os.environ["BAD_GUARD"] else "1"
if mode != "missing":
    diagnostic = ("forbids StdlibArtifactBuilder.build()" if stage == "artifact"
                  else "KSWIFTK-SOURCE-0104")
    print(diagnostic, file=sys.stderr, flush=True)
if mode == "signal":
    os.kill(os.getpid(), signal.SIGTERM)
if mode == "artifact-file":
    pathlib.Path(args[args.index("-o") + 1]).write_text("unexpected artifact")
if mode == "cache-manifest":
    (pathlib.Path(os.environ["KSWIFTK_STDLIB_CACHE_DIR"]) / "manifest.json").write_text("{}")
sys.exit(1 if mode in ("missing", "artifact-file", "cache-manifest") else int(mode))
""")
    mock.chmod(0o755)
    script = sys.argv[1]
    stages = ["no-stdlib", "source", "stdlib", "jvm-stdlib", "artifact"]
    def run(stage="", status="1"):
        trace.write_text("")
        env = {**os.environ, "KSWIFTC": str(mock), "TRACE": str(trace),
               "BAD_GUARD": stage, "BAD_STATUS": status}
        result = subprocess.run(["bash", script], env=env, capture_output=True, text=True, timeout=10)
        return result, trace.read_text().splitlines()

    normal, calls = run()
    assert normal.returncode == 0 and "Stdlib-free compilation passed" in normal.stdout, normal
    assert calls == stages, calls
    for stage in stages[1:]:
        success, _ = run(stage, "0")
        assert success.returncode == 1 and "Expected compiler to reject guarded invocation" in success.stderr, success
        missing, _ = run(stage, "missing")
        assert missing.returncode == 1 and "Missing guard diagnostic" in missing.stderr, missing
    for stage, mode in [("source", "artifact-file"), ("source", "cache-manifest"), ("jvm-stdlib", "artifact-file")]:
        invalid_output, _ = run(stage, mode)
        assert invalid_output.returncode == 1 and "Stdlib-free compilation passed" not in invalid_output.stdout, invalid_output
    failures = []
    for stage in stages[1:]:
        for mode, status in (("7", 7), ("signal", 143)):
            result, calls = run(stage, mode)
            expected = stages[:stages.index(stage) + 1]
            if not (result.returncode == 1 and f"Expected compiler rejection exit 1, got {status}" in result.stderr
                    and "Stdlib-free compilation passed" not in result.stdout and calls == expected):
                failures.append((stage, mode, result.returncode, result.stdout, result.stderr, calls))
    assert not failures, failures
print("Stdlib-free CI requires ordinary diagnostic rejection, not arbitrary compiler failure")
PY
