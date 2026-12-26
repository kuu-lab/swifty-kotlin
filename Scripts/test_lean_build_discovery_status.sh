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
  "$bin" "$repo/Sources/CompilerCore/LeanParserResources"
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
if sys.argv[1] == "--enum-codes":
    out = Path(sys.argv[-1])
    names = ["GeneratedEnumCodes.lean", "GeneratedEnumCodes.swift"]
else:
    out = Path(sys.argv[1])
    if len(sys.argv) == 4:
        directives = Path(sys.argv[3])
        if (sys.argv[2] != "--expected-directives"
                or directives != out / "describe-directives.txt"
                or not directives.is_file()):
            raise SystemExit("unexpected generator directive contract")
    elif len(sys.argv) != 2:
        raise SystemExit("unexpected generator arguments")
    names = ["Generated.swift", "Scalar.swift", "TypedDispatch.c", "TypedScalar.c", "TypedScalar.lean"]
    names += [f"TypedDispatch{i}.lean" for i in range(8)]
for name in names:
    (out / name).touch()
PY
cat > "$tools/FFIHeader.py" <<'PY'
import os, sys
from pathlib import Path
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

# A successful discovery proceeds to actual worker dispatch. Capture xargs
# without running a native compiler/linker, and verify autodetection cannot
# accidentally select xargs' unlimited "-P 0" mode.
mkdir -p "$source/.lake/build/ir/ParserProofs/Runtime"
touch "$source/.lake/build/ir/ParserProofs/Runtime/Run.c"
cat > "$tools/FFIHeader.py" <<'PYFIXTURE'
from pathlib import Path
import sys
def generated_prototype_lines(_): return {}
def referenced_prototype_key(*_): return ""
if __name__ == "__main__":
    out = Path(sys.argv[sys.argv.index("--output")+1])
    out.parent.mkdir(parents=True, exist_ok=True)
    out.touch()
PYFIXTURE
cat > "$bin/nproc" <<'STUB'
#!/bin/bash
echo 0
STUB
cat > "$bin/sysctl" <<'STUB'
#!/bin/bash
echo 3
STUB
cat > "$bin/xargs" <<'STUB'
#!/bin/bash
printf '%s\n' "$*" > "$TEST_XARGS"
exit 44
STUB
chmod +x "$bin/nproc" "$bin/sysctl" "$bin/xargs"
status=0
PATH="$bin:$PATH" LEAN="$prefix/bin/lean" TEST_PREFIX="$prefix" TEST_FAIL=none \
  TEST_XARGS="$tmp/xargs" bash "$repo/Scripts/build_lean.sh" >"$tmp/log-jobs" 2>&1 || status=$?
if [[ "$status" != 44 ]] || ! grep -Fq -- '-P 3 ' "$tmp/xargs"; then
    cat "$tmp/log-jobs" >&2
    cat "$tmp/xargs" >&2
    echo "FAIL: unsuccessful worker detection must fall back to a positive count (status=$status)" >&2
    exit 1
fi
echo 'PASS: invalid nproc output falls back to sysctl without unlimited C workers'
