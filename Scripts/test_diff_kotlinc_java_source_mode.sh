#!/usr/bin/env bash
# Ordinary manifest class arguments must never select Java source-file mode.
set -euo pipefail
scripts="$(cd "$(dirname "$0")" && pwd)"
repo="$(mktemp -d)"
trap 'rm -rf "$repo"' EXIT
mkdir -p "$repo/Scripts" "$repo/bin"
cp "$scripts/diff_kotlinc.sh" "$repo/Scripts/"
python3 - "$repo" <<'PY'
from pathlib import Path
import struct,sys,zipfile
root=Path(sys.argv[1])
def u2(x): return struct.pack(">H",x)
def u4(x): return struct.pack(">I",x)
def utf(s):
    b=s.encode()
    return b"\x01"+u2(len(b))+b
def cls(i): return b"\x07"+u2(i)
def pair(tag,a,b): return bytes([tag])+u2(a)+u2(b)
def classfile(owner,status):
    pool=[utf(owner),cls(1),utf("java/lang/Object"),cls(3),utf("main"),
          utf("([Ljava/lang/String;)V"),utf("Code"),utf("java/lang/System"),cls(8),
          utf("exit"),utf("(I)V"),pair(12,10,11),pair(10,9,12)]
    hdr=b"\xca\xfe\xba\xbe"+u2(0)+u2(52)+u2(len(pool)+1)+b"".join(pool)
    header=u2(0x21)+u2(2)+u2(4)+u2(0)+u2(0)+u2(1)
    code=bytes([0x10,status,0xb8,0,13,0xb1])
    body=u2(1)+u2(1)+u4(len(code))+code+u2(0)+u2(0)
    method=u2(9)+u2(5)+u2(6)+u2(1)+u2(7)+u4(len(body))+body
    return hdr+header+method+u2(0)
for name,owner,status in (("zero","Probe",0),("one","Probe",1),("source-name","External/java",7),
                          ("uppercase","External/JAVA",7)):
    with zipfile.ZipFile(root/(name+".jar"),"w") as z:
        z.writestr("META-INF/MANIFEST.MF",f"Manifest-Version: 1.0\nMain-Class: {owner.replace('/','.')}\n\n")
        z.writestr(owner+".class",classfile(owner,status))
with zipfile.ZipFile(root/"runtime.jar","w") as z:
    z.writestr("META-INF/MANIFEST.MF","Manifest-Version: 1.0\n\n")
PY
export TRACE="$repo/trace"
cat > "$repo/bin/kotlinc" <<'TOOL'
#!/usr/bin/env bash
set -euo pipefail
echo stock >> "$TRACE"
[[ "$*" != *compile_fail* ]] || exit 1
while [[ $# -gt 0 ]]; do
    if [[ "$1" == -d ]]; then cp "$REFERENCE_JAR" "$2"; exit 0; fi
    shift
done
exit 2
TOOL
cat > "$repo/bin/compiler" <<'TOOL'
#!/usr/bin/env bash
set -euo pipefail
echo candidate >> "$TRACE"
[[ "$*" != *compile_fail* ]] || exit 1
while [[ $# -gt 0 ]]; do
    if [[ "$1" == -o ]]; then cp "$CANDIDATE_JAR" "$2"; exit 0; fi
    shift
done
exit 2
TOOL
cat > "$repo/bin/java" <<'TOOL'
#!/usr/bin/env bash
set -euo pipefail
if [[ "$*" == *candidate.jar* ]]; then echo candidate-run >> "$TRACE"; else echo reference-run >> "$TRACE"; fi
if [[ -n "$REAL_JAVA" ]]; then exec "$REAL_JAVA" "$@"; fi
# Trace-only fallback retains the expected ordinary class statuses.
case "${*: -1}" in External.java|External.JAVA) exit 7;; *) exit "${MOCK_PROBE_STATUS:-0}";; esac
TOOL
chmod +x "$repo/bin/"*
export KSWIFTC="$repo/bin/compiler" KOTLINC="$repo/bin/kotlinc" JAVA_BIN="$repo/bin/java"
REAL_JAVA="${DIFF_SOURCE_MODE_REAL_JAVA:-}"
if [[ -n "$REAL_JAVA" ]]; then
    if ! "$REAL_JAVA" -version >/dev/null 2>&1; then
        echo "DIFF_SOURCE_MODE_REAL_JAVA is not a working Java launcher" >&2
        exit 1
    fi
else
    REAL_JAVA="$(command -v java || true)"
    if [[ "$(uname -s)" == Darwin && "$REAL_JAVA" == /usr/bin/java ]]; then
        if java_home=$(/usr/libexec/java_home -F 2>/dev/null) &&
           [[ -x "$java_home/bin/java" ]]; then
            REAL_JAVA="$java_home/bin/java"
        else
            REAL_JAVA=""
        fi
    fi
    if [[ -n "$REAL_JAVA" ]] && ! "$REAL_JAVA" -version >/dev/null 2>&1; then
        REAL_JAVA=""
    fi
fi
export REAL_JAVA
if [[ -n "$REAL_JAVA" ]]; then
    echo "Using real JRE for Java source-mode collision controls"
else
    echo "No JRE available; using mock Java trace for source-mode guard controls"
fi
export DIFF_BACKEND=jvm DIFF_JVM_STDLIB_JAR="$repo/runtime.jar"
unset DIFF_KSWIFTC_FLAGS KOTLINC_CLASSPATH KOTLINC_COROUTINES_JAR DIFF_ORACLE_CACHE_DIR
cd "$repo"
probe() {
    if [[ "$1" == 0 ]]; then printf '// DIFF_JVM\nfun main() {}\n' > "$repo/probe.kt"
    else printf '// DIFF_JVM\n// DIFF_EXPECT_EXIT: %s\nfun main() {}\n' "$1" > "$repo/probe.kt"; fi
}
run() {
    export REFERENCE_JAR="$repo/$1.jar" CANDIDATE_JAR="$repo/$2.jar"
    : > "$TRACE"
    rc=0
    bash "$repo/Scripts/diff_kotlinc.sh" "$repo/probe.kt" >"$repo/out" 2>"$repo/err" || rc=$?
}
pass() {
    run "$1" "$2"
    [[ "$rc" == 0 ]] || { cat "$repo/out" "$repo/err"; return 1; }
    grep -F 'Summary: total=1 failed=0 passed=1' "$repo/out"
    [[ "$(cat "$TRACE")" == $'stock\nreference-run\ncandidate\ncandidate-run' ]]
}
reject_collision() {
    run "$1" "$2"
    [[ "$rc" == 1 ]] || { cat "$repo/out" "$repo/err"; return 1; }
    grep -F "$3 Main-Class selects an existing Java source-file path" "$repo/out"
    [[ "$(cat "$TRACE")" == "$4" ]]
}
reject_both() {
    local candidate="${1:-source-name}"
    reject_collision zero "$candidate" 'candidate JVM jar' $'stock\nreference-run\ncandidate'
    reject_collision "$candidate" zero 'kotlinc jar' stock
}
# A valid dotted binary name ending .java is still launchable without a
# colliding existing path. The real generated class deliberately exits 7.
probe 7
pass source-name source-name
ln -s "$repo/absent-source.java" "$repo/External.java"
pass source-name source-name
rm "$repo/External.java"
# Uppercase suffix names also remain valid binary names without a path.
pass uppercase uppercase
probe 0
printf 'ordinary path, not a .java argument\n' > "$repo/Probe"
pass zero zero
# A real source whose exit differs from the declared JAR class previously
# produced a false success on either leg. Never execute that owned source.
printf 'class SourceMain { public static void main(String[] args) { System.exit(0); } }\n' > "$repo/External.java"
reject_both
mv "$repo/External.java" "$repo/owned-source.java"
ln -s "$repo/owned-source.java" "$repo/External.java"
reject_both
rm "$repo/External.java"
mkdir "$repo/External.java"
reject_both
rmdir "$repo/External.java"
# JLI_HasSuffix uses case-insensitive comparison on the launcher side.
printf 'class SourceMain { public static void main(String[] args) { System.exit(0); } }\n' > "$repo/External.JAVA"
reject_both uppercase
# Java's source-mode decision occurs after option/argument-file parsing.
# Keep those separate diagnostics, including when such a path exists.
(
    source <(sed -n '/^main_class_selects_source_file() {$/,/^}$/p' "$scripts/diff_kotlinc.sh")
    : > "$repo/-option.java"; : > "$repo/@args.java"
    ! main_class_selects_source_file -option.java
    ! main_class_selects_source_file @args.java
    # All ASCII case spellings of the suffix are launcher source paths.
    for j in j J; do for a in a A; do for v in v V; do for b in a A; do
        path="Mode.$j$a$v$b"; : > "$path"
        main_class_selects_source_file "$path"
        rm "$path"
        ! main_class_selects_source_file "$path"
    done; done; done; done
    : > Mode.jav; : > Mode.javax
    ! main_class_selects_source_file Mode.jav
    ! main_class_selects_source_file Mode.javax
)
echo 'PASS ordinary reference/candidate Java source-file collisions rejected before launch'

# The generated JARs both own an ordinary Probe class which exits 1. A
# literal TMPDIR colon can prepend a different real JAR which exits 0 and
# make both launches falsely agree. A colon-free symlink to that directory
# must retain its literal classpath spelling and execute the owned classes.
probe 0
colon_tmp="$repo/zero.jar:/actual"
mkdir -p "$colon_tmp"
ln -s "$colon_tmp" "$repo/plain-temp"
for tmp in "$repo" "$repo/plain-temp"; do
    export TMPDIR="$tmp" MOCK_PROBE_STATUS=1
    run one one
    [[ "$rc" == 1 ]] || { cat "$repo/out" "$repo/err"; exit 1; }
    grep -F 'run kotlinc=1 kswiftc=1 expected=0' "$repo/out"
    [[ "$(cat "$TRACE")" == $'stock\nreference-run\ncandidate\ncandidate-run' ]]
done
export TMPDIR="$repo/plain-temp" MOCK_PROBE_STATUS=1
export KOTLINC_CLASSPATH="$repo/runtime.jar:$repo/zero.jar"
run one one
[[ "$rc" == 1 ]]
grep -F 'run kotlinc=1 kswiftc=1 expected=0' "$repo/out"
[[ "$(cat "$TRACE")" == $'stock\nreference-run\ncandidate\ncandidate-run' ]]
unset KOTLINC_CLASSPATH
export TMPDIR="$colon_tmp"
unset MOCK_PROBE_STATUS
reject_colon() {
    local file="$1" rc=0
    : > "$TRACE"
    bash "$repo/Scripts/diff_kotlinc.sh" "$file" > "$repo/out" 2> "$repo/err" || rc=$?
    [[ "$rc" == 1 ]] || { cat "$repo/out" "$repo/err"; return 1; }
    grep -F 'ordinary JVM classpath output path contains a colon' "$repo/out"
    [[ ! -s "$TRACE" ]]
}
reject_colon "$repo/probe.kt"
# Even a configured oracle cache must not be consulted under an ambiguous
# generated path. This fixture helper records any invocation.
cat > "$repo/Scripts/diff_oracle_cache.py" <<'CACHE'
import os
with open(os.environ["TRACE"], "a") as trace:
    trace.write("oracle-cache\n")
raise SystemExit(1)
CACHE
export DIFF_ORACLE_CACHE_DIR="$repo/oracle-cache"
reject_colon "$repo/probe.kt"
unset DIFF_ORACLE_CACHE_DIR
# The Native and WASI candidates do not use a Java classpath, but their
# ordinary stock reference still does. Neither case compiler should run.
export DIFF_BACKEND=native DIFF_NATIVE_STDLIB_MODE=source
reject_colon "$repo/probe.kt"
mkdir -p "$repo/artifact/inline-kir"
printf '%s\n' '{"formatVersion":2,"sourceVarargStorageABI":"array-v1","target":"wasm32-unknown-wasi","libraryKind":"stdlib","moduleName":"stdlib","stdlibManifestHash":"test","inlineKIRDir":"inline-kir","bundledMemberIndex":"bundled-members.bin"}' > "$repo/artifact/manifest.json"
# Current empty compact metadata index and declaration-owned KKMI fixture.
printf 'kklib-metadata-v3\n\000\000\000\000\001\000\000\000\004\000\000\000\120\000\000\000\000\000\000\000' > "$repo/artifact/metadata.bin"
printf 'KKMI\002\000\000\000\000\000\000\000' > "$repo/artifact/bundled-members.bin"
printf '// DIFF_WASM\nfun main() {}\n' > "$repo/wasm.kt"
unset DIFF_NATIVE_STDLIB_MODE
export DIFF_BACKEND=wasm DIFF_ENGINE=node NODE_BIN="$repo/bin/java" DIFF_WASM_STDLIB="$repo/artifact"
reject_colon "$repo/wasm.kt"
# Compile-fail is Native-only and never launches the generated JAR.
export DIFF_BACKEND=native DIFF_NATIVE_STDLIB_MODE=source
mkdir -p "$repo/compile_fail"
printf 'fun main() { unknown() }\n' > "$repo/compile_fail/reject.kt"
: > "$TRACE"
bash "$repo/Scripts/diff_kotlinc.sh" "$repo/compile_fail/reject.kt" > "$repo/out" 2> "$repo/err"
grep -F 'Summary: total=1 failed=0 passed=1' "$repo/out"
[[ "$(cat "$TRACE")" == $'stock\ncandidate' ]]
echo 'PASS ordinary generated classpath colon rejected before case tools/cache on all three backends'
