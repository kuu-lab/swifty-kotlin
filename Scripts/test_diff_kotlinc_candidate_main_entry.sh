#!/usr/bin/env bash
# Real JRE when available, tiny hand-written JVM bytecode and fake compiler producers.
set -euo pipefail
scripts="$(cd "$(dirname "$0")" && pwd)"
repo="$(mktemp -d)"
trap 'rm -rf "$repo"' EXIT
mkdir -p "$repo/Scripts" "$repo/bin"
cp "$scripts/diff_kotlinc.sh" "$repo/Scripts/"
python3 - "$repo" <<'PY'
from pathlib import Path
import struct, sys, warnings, zipfile
root=Path(sys.argv[1])
def u2(x): return struct.pack(">H",x)
def u4(x): return struct.pack(">I",x)
def utf(s):
    b=s.encode()
    return b"\x01"+u2(len(b))+b
def cls(i): return b"\x07"+u2(i)
def pair(tag,a,b): return bytes([tag])+u2(a)+u2(b)
def classfile(code, owner="Probe"):
    pool=[utf(owner),cls(1),utf("java/lang/Object"),cls(3),utf("main"),
          utf("([Ljava/lang/String;)V"),utf("Code"),utf("java/lang/System"),cls(8),
          utf("exit"),utf("(I)V"),pair(12,10,11),pair(10,9,12)]
    hdr=b"\xca\xfe\xba\xbe"+u2(0)+u2(52)+u2(len(pool)+1)+b"".join(pool)
    header=u2(0x21)+u2(2)+u2(4)+u2(0)+u2(0)+u2(1)
    body=u2(1)+u2(1)+u4(len(code))+code+u2(0)+u2(0)
    method=u2(9)+u2(5)+u2(6)+u2(1)+u2(7)+u4(len(body))+body
    return hdr+header+method+u2(0)
code=b"\x04\xb8\x00\x0d\xb1"
good=classfile(code)
def jar(name, main, members):
    with zipfile.ZipFile(root/(name+".jar"),"w") as z:
        z.writestr("META-INF/MANIFEST.MF", f"Manifest-Version: 1.0\nMain-Class: {main}\n\n")
        for entry, data in members:
            z.writestr(entry,data)
for name,contents in (("reference",good),("good",good),("missing",None),
                      ("empty-runtime",None),("external-runtime",good)):
    jar(name, "Probe", [] if contents is None else [("Probe.class",contents)])
for name, owner in (("package", "pkg/Probe"), ("unicode", "日本語")):
    jar(name,owner.replace("/","."),[(owner+".class",classfile(code,owner))])
with warnings.catch_warnings():
    warnings.simplefilter("ignore", UserWarning)
    jar("duplicate","Probe",[("Probe.class",good),("Probe.class",good)])
jar("crc","Probe",[("Probe.class",good)])
crc=root/"crc.jar"
raw=crc.read_bytes()
assert raw.count(good)==1
crc.write_bytes(raw.replace(good,good[:-1]+b"\x01"))
# The next controls exercise Info-ZIP's literal pattern handling, not the
# legality of unusual binary names in the Java command-line launcher.
for name, main, neighbor in (
    ("star","A*","AX"), ("question","A?","AX"), ("bracket","A[","AX"),
    ("backslash","A\\","A"), ("dash","-main","-other"),
    ("case","Case","case"), ("combined","A[*][?]\\","AXY"),
):
    jar(name+"-exact",main,[(main+".class",b"mock"),(neighbor+".class",b"mock")])
    jar(name+"-neighbor",main,[(neighbor+".class",b"mock")])
jar("nested","Probe",[("nested/Probe.class",good)])
jar("directory","Probe",[("Probe.class/",b"")])
jar("newline","Probe",[("prefix\nProbe.class",good)])
# Both launchers must reject option-like manifest values, even if the
# archive has an exact member under the declared class-name spelling.
zero=classfile(b"\x03\xb8\x00\x0d\xb1")
jar("zero","Probe",[("Probe.class",zero)])
jar("option","-version",[("-version.class",b"mock")])
jar("option-missing","-version",[])
with zipfile.ZipFile(root/"option-folded.jar","w") as z:
    z.writestr("META-INF/MANIFEST.MF", "Manifest-Version: 1.0\r\nMain-Class: -ver\r\n sion\r\n\r\n")
    z.writestr("-version.class",b"mock")
# Only harmless Java version output would be requested if the launcher
# expanded this owned argument file. No guest class would execute.
argument_file=root/"args"
argument_file.write_text("-version\n")
arg_main="@"+str(argument_file)
jar("argfile",arg_main,[(arg_main.replace(".","/")+".class",b"mock")])
jar("escaped-arg","@@Probe",[("@@Probe.class",b"mock")])

PY
export TRACE="$repo/trace" REFERENCE_JAR="$repo/reference.jar"
cat > "$repo/bin/kotlinc" <<'TOOL'
#!/usr/bin/env bash
set -euo pipefail
echo stock >> "$TRACE"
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
while [[ $# -gt 0 ]]; do
    if [[ "$1" == -o ]]; then cp "$CANDIDATE_JAR" "$2"; exit 0; fi
    shift
done
exit 2
TOOL
chmod +x "$repo/bin/"*
cat > "$repo/bin/java" <<'TOOL'
#!/usr/bin/env bash
set -euo pipefail
if [[ "$*" == *candidate.jar* ]]; then echo candidate-run >> "$TRACE"; else echo reference-run >> "$TRACE"; fi
if [[ "${MOCK_JAVA:-0}" == 1 ]]; then exit "${MOCK_JAVA_EXIT:-1}"; fi
exec "$REAL_JAVA" "$@"
TOOL
chmod +x "$repo/bin/java"
export KSWIFTC="$repo/bin/compiler" KOTLINC="$repo/bin/kotlinc" JAVA_BIN="$repo/bin/java"
REAL_JAVA="${DIFF_ENTRY_REAL_JAVA:-}"
if [[ -n "$REAL_JAVA" ]]; then
    if ! "$REAL_JAVA" -version >/dev/null 2>&1; then
        echo "DIFF_ENTRY_REAL_JAVA is not a working Java launcher" >&2
        exit 1
    fi
else
    REAL_JAVA="$(command -v java || true)"
    # The macOS system java executable may be only an installation stub.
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
export REAL_JAVA MOCK_JAVA=0
if [[ -n "$REAL_JAVA" ]]; then
    echo "Using real JRE for ordinary candidate entry controls"
else
    export MOCK_JAVA=1
    echo "No JRE available; using mock Java trace for exact archive entry controls"
fi
export DIFF_BACKEND=jvm
unset DIFF_KSWIFTC_FLAGS KOTLINC_CLASSPATH KOTLINC_COROUTINES_JAR DIFF_ORACLE_CACHE_DIR
printf '// DIFF_JVM\n// DIFF_EXPECT_EXIT: 1\nfun main() {}\n' >"$repo/probe.kt"
check() {
    local case_name="$1" expected="$2" runtime="${3:-empty-runtime}" rc=0
    export CANDIDATE_JAR="$repo/$case_name.jar" DIFF_JVM_STDLIB_JAR="$repo/$runtime.jar"
    : > "$TRACE"
    bash "$repo/Scripts/diff_kotlinc.sh" "$repo/probe.kt" >"$repo/out" 2>"$repo/err" || rc=$?
    [[ "$rc" == "$expected" ]] || { cat "$repo/out" "$repo/err"; return 1; }
    if [[ "$expected" == 0 ]]; then
        grep -F 'Summary: total=1 failed=0 passed=1' "$repo/out"
        [[ "$(cat "$TRACE")" == $'stock\nreference-run\ncandidate\ncandidate-run' ]]
    else
        grep -F 'candidate JVM jar lacks one readable Main-Class entry' "$repo/out"
        [[ "$(cat "$TRACE")" == $'stock\nreference-run\ncandidate' ]]
    fi
}
# Real JVM successful deliberate exits, with actual package and UTF-8 names.
check good 0
check package 0
check unicode 0
# A declared missing entry either fails at startup or loads from the runtime.
# Both paths previously produced a matching exit 1; neither owns the class.
check missing 1
check missing 1 external-runtime
check duplicate 1
check crc 1
# Stock reference entry must also be present in that reference JAR, not
# resolved from an external dependency or a matching startup error status.
reject_reference_entry() {
    local reference="$1" rc=0
    export REFERENCE_JAR="$repo/$reference.jar" CANDIDATE_JAR="$repo/good.jar"
    export DIFF_JVM_STDLIB_JAR="$repo/empty-runtime.jar"
    : > "$TRACE"
    bash "$repo/Scripts/diff_kotlinc.sh" "$repo/probe.kt" >"$repo/out" 2>"$repo/err" || rc=$?
    [[ "$rc" == 1 ]] || { cat "$repo/out" "$repo/err"; return 1; }
    [[ "$(cat "$TRACE")" == stock ]]
    grep -F 'kotlinc jar lacks one readable Main-Class entry' "$repo/out"
}
reject_reference_entry missing
export KOTLINC_CLASSPATH="$repo/external-runtime.jar"
reject_reference_entry missing
# A real owned reference class remains valid with the same dependency present.
export REFERENCE_JAR="$repo/reference.jar"
check good 0
unset KOTLINC_CLASSPATH
reject_reference_entry duplicate
reject_reference_entry crc
export REFERENCE_JAR="$repo/package.jar"
check good 0
export REFERENCE_JAR="$repo/unicode.jar"
check good 0
export REFERENCE_JAR="$repo/reference.jar"
echo 'PASS ordinary stock reference own Main-Class entry required before Java'
# Use the unmarked ordinary exit-zero contract. Java -version (including
# an @argument-file containing it) previously returned zero with no stdout.
export REFERENCE_JAR="$repo/zero.jar" MOCK_JAVA_EXIT=0
printf '// DIFF_JVM\nfun main() {}\n' >"$repo/probe.kt"
check zero 0
reject_launcher_argument() {
    local reference="$1" candidate="$2" message="$3" expected_trace="$4" rc=0
    export REFERENCE_JAR="$repo/$reference.jar" CANDIDATE_JAR="$repo/$candidate.jar"
    export DIFF_JVM_STDLIB_JAR="$repo/empty-runtime.jar"
    : > "$TRACE"
    bash "$repo/Scripts/diff_kotlinc.sh" "$repo/probe.kt" >"$repo/out" 2>"$repo/err" || rc=$?
    [[ "$rc" == 1 ]] || { cat "$repo/out" "$repo/err"; return 1; }
    [[ "$(cat "$TRACE")" == "$expected_trace" ]]
    grep -F "$message Main-Class is a Java launcher option or argument file" "$repo/out"
}
for name in option option-folded argfile escaped-arg; do
    reject_launcher_argument zero "$name" 'candidate JVM jar' $'stock\nreference-run\ncandidate'
    reject_launcher_argument "$name" zero 'kotlinc jar' stock
done
# Even if the option-like member is absent, report the launcher argument
# before trying the candidate archive entry check.
reject_launcher_argument zero option-missing 'candidate JVM jar' $'stock\nreference-run\ncandidate'
echo 'PASS ordinary reference/candidate Main-Class launcher options and argument files rejected before Java'
export REFERENCE_JAR="$repo/reference.jar"
unset MOCK_JAVA_EXIT
printf '// DIFF_JVM\n// DIFF_EXPECT_EXIT: 1\nfun main() {}\n' >"$repo/probe.kt"
# Verify selection of literal members. Use fake Java because these archive
# pathname controls are not claims about valid Java launcher binary names.
export MOCK_JAVA=1 UNZIP=-C ZIPINFO=-C
# A leading dash is no longer a launchable manifest argument. Retain
# the independent literal Info-ZIP selection control without invoking Java.
(
    source <(sed -n '/^jar_main_entry() {$/,/^}$/p' "$scripts/diff_kotlinc.sh")
    jar_main_entry "$repo/dash-exact.jar" -main
    ! jar_main_entry "$repo/dash-neighbor.jar" -main
)
for name in star question bracket backslash case combined; do
    check "$name-exact" 0
    check "$name-neighbor" 1
done
for name in nested directory newline; do check "$name" 1; done
echo 'PASS ordinary JVM candidate Main-Class entry must be present, unique and readable in its own JAR'
