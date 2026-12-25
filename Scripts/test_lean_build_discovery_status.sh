#!/usr/bin/env bash
set -euo pipefail
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/lean-build-discovery-status.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT

# Exercise the actual shell entrypoint with a tiny synthetic producer, no Lean build.
repo="$tmp/repo"
tools="$repo/Scripts/lean_bindings"
source="$repo/Sources/LeanParser"
prefix="$tmp/toolchain"
bin="$tmp/bin"
mkdir -p "$tools" "$source/Bridge" "$source/ParserProofs/Runtime" "$prefix/bin" "$prefix/include" \
  "$bin" "$repo/Sources/CompilerCore/LeanParserResources" "$source/.lake/build/ir/ParserProofs/Runtime"
touch "$source/.lake/build/ir/ParserProofs/Runtime/Run.c"
cp "$REPO_ROOT/Scripts/build_lean.sh" "$repo/Scripts/build_lean.sh"
for path in Sema/Models/SemanticsModels.swift AST/ASTModels.swift Sema/TypeSystem/TypeModels.swift \
  Sema/NameMangler.swift Sema/DataFlow/DeclarationPositionValidation.swift \
  Parser/LeanFeatures/LeanFeaturesAnnotations.swift Parser/LeanEnumModels.swift \
  Driver/JVMProgram.swift AST/ASTExprModels.swift; do
  mkdir -p "$repo/Sources/CompilerCore/$(dirname "$path")"
  touch "$repo/Sources/CompilerCore/$path"
done
touch "$source/Bridge.c" "$source/BridgeSupport.h" "$source/Bridge/One.c" \
  "$source/lakefile.toml" "$source/lake-manifest.json" "$tools/Describe.lean"
printf 'leanprover/lean4:v4.36.0\n' > "$source/lean-toolchain"
printf 'def runVal : Nat := 1\n' > "$source/ParserProofs/Runtime/Run.lean"
cat > "$prefix/bin/lean" <<'STUB'
#!/bin/bash
case "${1:-}" in
  --print-prefix) echo "$TEST_PREFIX";;
  --version) echo 'Lean (version 4.36.0, fixture)';;
esac
STUB
cat > "$prefix/bin/lake" <<'STUB'
#!/bin/bash
exit 0
STUB
cat > "$bin/uname" <<'STUB'
#!/bin/bash
case "${1:-}" in -sm) echo 'Linux x86_64';; *) echo Linux;; esac
STUB
cat > "$bin/find" <<'STUB'
#!/bin/bash
if [[ "$TEST_FAIL" == bridge && "$*" == "Sources/LeanParser/Bridge -type f -name *.c" ]]; then
  echo 'Sources/LeanParser/Bridge/One.c'
  exit 8
fi
exec /usr/bin/find "$@"
STUB
cat > "$bin/nproc" <<'STUB'
#!/bin/bash
touch "$TEST_AFTER_BRIDGE"
exit 43
STUB
cat > "$bin/fixture-cc" <<'PY'
#!/usr/bin/env python3
import os, pathlib, sys, time
if sys.argv[1:] == ["--version"]:
    print("fixture C compiler")
    sys.exit(0)
output = pathlib.Path(sys.argv[sys.argv.index("-o") + 1])
output.write_bytes(b"partial fixture object")
marker = pathlib.Path(os.environ["TEST_OBJECT_STARTED"])
pending = marker.with_suffix(".tmp")
pending.write_text(str(output.resolve()))
pending.replace(marker)
if os.environ["TEST_FAIL"] == "compile-fail":
    sys.exit(7)
time.sleep(30)
PY
chmod +x "$prefix/bin/lean" "$prefix/bin/lake" "$bin/"*
cat > "$tools/RuntimeModules.py" <<'PY'
import os, sys
if sys.argv[-1] == 'ir':
    print("Sources/LeanParser/.lake/build/ir/ParserProofs/Runtime/Run.c")
    if os.environ["TEST_FAIL"] == "ir":
        sys.exit(7)
else:
    print("Sources/LeanParser/ParserProofs/Runtime/Run.lean")
PY
cat > "$tools/Discover.py" <<'PY'
from pathlib import Path
import sys
Path(sys.argv[sys.argv.index("--modules-output")+1]).write_text("ParserProofs.Runtime.Run\n")
Path(sys.argv[sys.argv.index("--describes-output")+1]).write_text("scalar Run.run\n")
PY
cat > "$tools/Generate.py" <<'PY'
from pathlib import Path
import sys
out = Path(sys.argv[-1])
if "--enum-codes" in sys.argv:
    names = ["GeneratedEnumCodes.lean", "GeneratedEnumCodes.swift"]
else:
    names = ["Generated.swift", "Scalar.swift", "TypedDispatch.c", "TypedScalar.c", "TypedScalar.lean"]
    names += [f"TypedDispatch{i}.lean" for i in range(8)]
for name in names:
    (out / name).touch()
PY
cat > "$tools/FFIHeader.py" <<'PY'
import os, sys
from pathlib import Path
def generated_prototype_lines(header):
    return []

def referenced_prototype_key(source, prototypes):
    return ""

if __name__ == "__main__":
    Path(os.environ["TEST_AFTER_IR"]).touch()
    if os.environ["TEST_FAIL"] == "ir":
        sys.exit(42)
    out = Path(sys.argv[sys.argv.index("--output")+1])
    out.parent.mkdir(parents=True, exist_ok=True)
    out.touch()
PY

unset LEAN_BUILD_JOBS
for stage in ir bridge; do
  after_ir="$tmp/after-ir-$stage"
  after_bridge="$tmp/after-bridge-$stage"
  status=0
  PATH="$bin:$PATH" LEAN="$prefix/bin/lean" TEST_PREFIX="$prefix" TEST_FAIL="$stage" \
    TEST_AFTER_IR="$after_ir" TEST_AFTER_BRIDGE="$after_bridge" \
    bash "$repo/Scripts/build_lean.sh" >"$tmp/log-$stage" 2>&1 || status=$?
  if [[ "$stage" == ir ]]; then
    if [[ "$status" != 7 || -e "$after_ir" ]]; then
      cat "$tmp/log-$stage" >&2
      echo "FAIL: partial IR discovery must stop before FFIHeader (status=$status)" >&2
      exit 1
    fi
  else
    if [[ "$status" != 8 || ! -e "$after_ir" || -e "$after_bridge" ]]; then
      cat "$tmp/log-$stage" >&2
      echo "FAIL: partial bridge discovery must stop before compilation (status=$status)" >&2
      exit 1
    fi
  fi
done
echo 'PASS: partial IR and bridge discovery failures propagate before downstream stages'

# Exercise the actual generated compile worker with a partial object. The
# fake compiler and build run in their own process group, never the CI group.
python3 - "$repo" "$prefix" "$bin" "$tmp" <<'PY'
import os
from pathlib import Path
import signal
import subprocess
import sys
import time

repo, prefix, bin_dir, tmp = map(Path, sys.argv[1:])
def run(mode):
    marker = tmp / ("object-started-" + mode)
    env = dict(os.environ, PATH=str(bin_dir) + ":" + os.environ["PATH"],
               LEAN=str(prefix / "bin/lean"), CC=str(bin_dir / "fixture-cc"),
               TEST_PREFIX=str(prefix), TEST_FAIL=mode,
               TEST_AFTER_IR=str(tmp / ("after-ir-" + mode)),
               TEST_AFTER_BRIDGE=str(tmp / ("after-bridge-" + mode)),
               TEST_OBJECT_STARTED=str(marker), LEAN_BUILD_JOBS="1")
    log = (tmp / ("log-" + mode)).open("wb")
    process = subprocess.Popen(["bash", str(repo / "Scripts/build_lean.sh")],
                               env=env, stdout=log, stderr=log, start_new_session=True)
    try:
        deadline = time.monotonic() + 10
        while not marker.exists():
            if process.poll() is not None or time.monotonic() >= deadline:
                raise AssertionError((tmp / ("log-" + mode)).read_text())
            time.sleep(0.01)
        owned = Path(marker.read_text())
        if mode in ("compile", "compile-int"):
            assert owned.is_file()
            unrelated = owned.with_name("unrelated.o.tmp.99999")
            unrelated.write_bytes(b"other producer temporary")
            os.killpg(process.pid, signal.SIGINT if mode == "compile-int" else signal.SIGTERM)
        status = process.wait(timeout=5)
        assert status != 0
        if mode in ("compile", "compile-int"):
            # The build and worker get the signal together; allow the worker's
            # EXIT trap to finish before asserting against its owned path.
            deadline = time.monotonic() + 2
            while owned.exists() and time.monotonic() < deadline:
                time.sleep(0.01)
            assert unrelated.read_bytes() == b"other producer temporary"
        assert not owned.exists(), f"stranded partial object: {owned}"
    finally:
        if process.poll() is None:
            os.killpg(process.pid, signal.SIGTERM)
            process.wait(timeout=5)
        log.close()

run("compile-fail")
run("compile")
run("compile-int")
PY
echo 'PASS: failed/interrupted compile workers remove only their own partial object'
