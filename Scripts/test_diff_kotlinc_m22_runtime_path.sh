#!/usr/bin/env bash
# An existing literal runtime filename must name one JVM classpath element.
set -euo pipefail
scripts="$(cd "$(dirname "$0")" && pwd)"
repo="$(mktemp -d)"
trap 'rm -rf "$repo"' EXIT
mkdir -p "$repo/Scripts" "$repo/bin" "$repo/lib"
cp "$scripts/diff_kotlinc.sh" "$repo/Scripts/"
# Tiny generated public no-op main. Only the *split* official path contains
# this class in the rejection witness, not the literal colon-named JAR or
# consumer product. No Kotlin compiler or javac is required.
python3 - "$repo" <<'PY'
from pathlib import Path
import struct
import sys
import zipfile

root = Path(sys.argv[1])
def u2(n): return struct.pack(">H", n)
def u4(n): return struct.pack(">I", n)
def utf(s): return b"\x01" + u2(len(s)) + s.encode()
cp = (utf("demo/HelloKt") + b"\x07" + u2(1)
      + utf("java/lang/Object") + b"\x07" + u2(3)
      + utf("main") + utf("([Ljava/lang/String;)V") + utf("Code"))
body = (b"\xca\xfe\xba\xbe" + u2(0) + u2(52) + u2(8) + cp
        + u2(0x21) + u2(2) + u2(4) + u2(0) + u2(0) + u2(1)
        + u2(0x09) + u2(5) + u2(6) + u2(1)
        + u2(7) + u4(13) + u2(0) + u2(1) + u4(1) + b"\xb1"
        + u2(0) + u2(0) + u2(0))
for name, contains_class in (
    ("lib/kotlin-stdlib.jar", True), ("lib/kotlin-reflect.jar", False),
    ("lib/kotlin-stdlib.jar:missing-runtime.jar", False),
    ("own.jar", False), ("empty-consumer.jar", False), ("valid-consumer.jar", True),
):
    with zipfile.ZipFile(root / name, "w") as archive:
        archive.writestr("META-INF/MANIFEST.MF", "Manifest-Version: 1.0\n\n")
        if contains_class:
            archive.writestr("demo/HelloKt.class", body)
PY
literal="$repo/lib/kotlin-stdlib.jar:missing-runtime.jar"
[[ -f "$literal" && ! "$literal" -ef "$repo/lib/kotlin-stdlib.jar" ]]
[[ ! -e "$repo/missing-runtime.jar" ]]
export TRACE="$repo/trace"
cat > "$repo/bin/kotlinc" <<'TOOL'
#!/usr/bin/env bash
set -euo pipefail
echo stock >> "$TRACE"
while [[ $# -gt 0 ]]; do
    if [[ "$1" == -d ]]; then cp "$CONSUMER" "$2"; exit 0; fi
    shift
done
exit 2
TOOL
cat > "$repo/bin/compiler" <<'TOOL'
#!/usr/bin/env bash
set -euo pipefail
echo candidate >> "$TRACE"
while [[ $# -gt 0 ]]; do
    if [[ "$1" == -o ]]; then mkdir -p "$2"; unzip -q "$CONSUMER" -d "$2"; exit 0; fi
    shift
done
exit 2
TOOL
cat > "$repo/bin/java" <<'TOOL'
#!/usr/bin/env bash
set -euo pipefail
printf 'java %s\n' "$*" >> "$TRACE"
[[ "${*: -1}" == demo.HelloKt ]]
if [[ -n "${DIFF_M22_REAL_JAVA:-}" ]]; then
    exec "$DIFF_M22_REAL_JAVA" "$@"
fi
TOOL
chmod +x "$repo/bin/"*
export KSWIFTC="$repo/bin/compiler" KOTLINC="$repo/bin/kotlinc" JAVA_BIN="$repo/bin/java"
export DIFF_BACKEND=jvm DIFF_KSWIFTC_FLAGS="" KOTLINC_CLASSPATH=""
unset KOTLINC_COROUTINES_JAR DIFF_ORACLE_CACHE_DIR JAVA_TOOL_OPTIONS JDK_JAVA_OPTIONS _JAVA_OPTIONS JDK_AOT_VM_OPTIONS
: > "$repo/probe.out"
run() {
    (cd "$repo" && bash "$repo/Scripts/diff_kotlinc.sh" "$repo/probe.kt")
}
for mode in m22-own-stock-only m22-own-class; do
    printf '// DIFF_JVM\n// DIFF_JVM_RUNTIME_PARITY: %s\npackage demo\nfun main() {}\n' "$mode" > "$repo/probe.kt"
    export CONSUMER="$repo/empty-consumer.jar" DIFF_JVM_STDLIB_JAR="$literal"
    : > "$TRACE"
    status=0
    run > "$repo/out" 2> "$repo/err" || status=$?
    if [[ ${1:-} == old-witness ]]; then
        [[ "$status" == 0 ]]
        grep -F "JVM M22 self-hosted runtime parity, $mode" "$repo/out"
        grep '^java ' "$TRACE" | grep -F -- ":$literal demo.HelloKt"
        continue
    fi
    [[ "$status" == 1 && ! -s "$TRACE" ]]
    grep -F 'ambiguous M22 self-hosted runtime classpath' "$repo/out"
    if [[ -n "${DIFF_M22_REAL_JAVA:-}" ]]; then
        # With real Java, the empty consumer and ordinary empty own JAR
        # cannot launch the main. Only the split official JAR had it.
        export DIFF_JVM_STDLIB_JAR="$repo/own.jar"
        : > "$TRACE"
        status=0
        run > "$repo/out" 2> "$repo/err" || status=$?
        [[ "$status" == 1 ]]
        grep -F 'ClassNotFoundException: demo.HelloKt' "$repo/out"
    fi
    # A normal distinct runtime, also through a regular symlink, remains
    # valid; now the actual consumer product itself contains the main.
    export CONSUMER="$repo/valid-consumer.jar"
    for own in "$repo/own.jar" "$repo/own-link.jar"; do
        ln -sf "$repo/own.jar" "$repo/own-link.jar"
        export DIFF_JVM_STDLIB_JAR="$own"
        : > "$TRACE"
        run > "$repo/out"
        grep -F "JVM M22 self-hosted runtime parity, $mode" "$repo/out"
        grep '^java ' "$TRACE" | grep -F -- ":$own demo.HelloKt"
    done
done
if [[ ${1:-} == old-witness ]]; then
    echo 'Old M22 routes interpreted a distinct literal colon filename as multiple runtime entries'
else
    echo 'M22 own runtime classpath identity preserved'
fi
