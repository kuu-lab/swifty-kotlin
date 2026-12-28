#!/usr/bin/env bash
# A partial manifest extraction result is not a successful class-name read.
set -euo pipefail
scripts="$(cd "$(dirname "$0")" && pwd)"
repo="$(mktemp -d)"
trap 'rm -rf "$repo"' EXIT
mkdir -p "$repo/Scripts" "$repo/bin"
cp "$scripts/diff_kotlinc.sh" "$repo/Scripts/"
# Tiny independent no-op JVM class, no javac or actual Kotlin compiler.
# The persistent test uses real ZIP/unzip and a fake Java invocation trace;
# an optional explicit local JRE runs the same class for additional evidence.
python3 - "$repo" <<'PY'
from pathlib import Path
import struct
import sys
import zipfile
import warnings

root = Path(sys.argv[1])
def u2(n): return struct.pack(">H", n)
def u4(n): return struct.pack(">I", n)
def utf(s): return b"\x01" + u2(len(s)) + s.encode()
cp = (utf("HelloKt") + b"\x07" + u2(1)
      + utf("java/lang/Object") + b"\x07" + u2(3)
      + utf("main") + utf("([Ljava/lang/String;)V") + utf("Code"))
body = (b"\xca\xfe\xba\xbe" + u2(0) + u2(52) + u2(8) + cp
        + u2(0x21) + u2(2) + u2(4) + u2(0) + u2(0) + u2(1)
        + u2(0x09) + u2(5) + u2(6) + u2(1)
        + u2(7) + u4(13) + u2(0) + u2(1) + u4(1) + b"\xb1"
        + u2(0) + u2(0) + u2(0))
def cls(i): return b"\x07"+u2(i)
def pair(tag,a,b): return bytes([tag])+u2(a)+u2(b)
pool=[utf("OtherKt"),cls(1),utf("java/lang/Object"),cls(3),utf("main"),
      utf("([Ljava/lang/String;)V"),utf("Code"),utf("java/lang/System"),cls(8),
      utf("exit"),utf("(I)V"),pair(12,10,11),pair(10,9,12)]
code=b"\x10\x07\xb8\x00\x0d\xb1"
other=(b"\xca\xfe\xba\xbe"+u2(0)+u2(52)+u2(len(pool)+1)+b"".join(pool)
       +u2(0x21)+u2(2)+u2(4)+u2(0)+u2(0)+u2(1)
       +u2(9)+u2(5)+u2(6)+u2(1)+u2(7)+u4(12+len(code))
       +u2(1)+u2(1)+u4(len(code))+code+u2(0)+u2(0)+u2(0))
valid = "Manifest-Version: 1.0\nMain-Class: HelloKt\nComment: CORRUPT-ME-UNIQUE\n\n"
# Long valid trailing sections must be drained even though they do not
# contribute a launcher; corrupt the last stored section only.
trailer = "".join(f"Name: entry-{i}\nComment: {'x' * 50}\n\n" for i in range(5000))
large = "Manifest-Version: 1.0\nMain-Class: HelloKt\n\n" + trailer + "Name: HelloKt.class\nComment: TRAILER-CRC-UNIQUE\n\n"
for name, manifest in (
    ("good", valid), ("bad", valid),
    ("duplicate-manifest", valid), ("case-manifest", valid),
    ("case-directory", valid), ("manifest-neighbors", valid),
    ("lowercase-member-only", None),
    ("folded", "Manifest-Version: 1.0\r\nMain-Class: Hello\r\n Kt\r\n\r\n"),
    ("no-main", "Manifest-Version: 1.0\n\n"), ("no-manifest", None),
    ("entry-only", "Manifest-Version: 1.0\n\nName: HelloKt.class\nMain-Class: HelloKt\n\n"),
    ("entry-folded", "Manifest-Version: 1.0\r\n\r\nName: HelloKt.class\r\nMain-Class: Hello\r\n Kt\r\n\r\n"),
    ("global-folded-entry", "Manifest-Version: 1.0\r\nMain-Class: Hello\r\n Kt\r\n\r\nName: HelloKt.class\r\nMain-Class: NoSuchClass\r\n\r\n"),
    ("global-empty-entry", "Manifest-Version: 1.0\nMain-Class: \n\nName: HelloKt.class\nMain-Class: HelloKt\n\n"),
    ("large-trailer", large), ("bad-trailer", large),
    ("duplicate-separated", "Manifest-Version: 1.0\nMain-Class: HelloKt\nComment: between\nMain-Class: OtherKt\n\n"),
    ("duplicate-mixed", "Manifest-Version: 1.0\r\nMain-Class: HelloKt\r\nComment: between\r\nmAiN-cLaSs: Other\r\n Kt\r\n\r\n"),
    ("duplicate-adjacent", "Manifest-Version: 1.0\nMain-Class: HelloKt\nMain-Class: HelloKt\n\n"),
    ("lowercase-only", "Manifest-Version: 1.0\nmain-class: HelloKt\n\n"),
    ("similar-attribute", "Manifest-Version: 1.0\nMain-Class: HelloKt\nX-Main-Class: OtherKt\nComment: decoy\n Main-Class: OtherKt\n\n"),
):
    jar = root / (name + ".jar")
    with zipfile.ZipFile(jar, "w") as archive:
        if manifest is not None:
            archive.writestr("META-INF/MANIFEST.MF", manifest)
        not_main = "Manifest-Version: 1.0\nMain-Class: MissingKt\n\n"
        if name == "duplicate-manifest":
            with warnings.catch_warnings():
                warnings.simplefilter("ignore", UserWarning)
                archive.writestr("META-INF/MANIFEST.MF", not_main)
        elif name == "case-manifest":
            archive.writestr("META-INF/manifest.mf", not_main)
        elif name == "case-directory":
            archive.writestr("meta-inf/MANIFEST.MF", not_main)
        elif name == "manifest-neighbors":
            archive.writestr("META-INF/MANIFEST.MF.backup", not_main)
            archive.writestr("nested/META-INF/MANIFEST.MF", not_main)
            archive.writestr("META-INF/MANIFEST.MF/", b"")
        elif name == "lowercase-member-only":
            archive.writestr("META-INF/manifest.mf", valid)
        archive.writestr("HelloKt.class", body)
        archive.writestr("OtherKt.class", other)
    if name == "bad":
        raw = jar.read_bytes()
        assert raw.count(b"CORRUPT-ME-UNIQUE") == 1
        jar.write_bytes(raw.replace(b"CORRUPT-ME-UNIQUE", b"CORRUPT-ME-BROKEN"))
    elif name == "bad-trailer":
        raw = jar.read_bytes()
        assert raw.count(b"TRAILER-CRC-UNIQUE") == 1
        jar.write_bytes(raw.replace(b"TRAILER-CRC-UNIQUE", b"TRAILER-CRC-BROKEN"))
PY
# The corrupt file still emits a valid class name before unzip reports CRC.
status=0
unzip -p "$repo/bad.jar" META-INF/MANIFEST.MF > "$repo/manifest" 2> "$repo/unzip-error" || status=$?
[[ "$status" != 0 ]]
grep -Fq 'Main-Class: HelloKt' "$repo/manifest"
grep -Fq 'CRC' "$repo/unzip-error"
status=0
unzip -p "$repo/bad-trailer.jar" META-INF/MANIFEST.MF > "$repo/manifest" 2> "$repo/unzip-error" || status=$?
[[ "$status" != 0 ]]
grep -Fq 'Main-Class: HelloKt' "$repo/manifest"
grep -Fq 'TRAILER-CRC-BROKEN' "$repo/manifest"
grep -Fq 'CRC' "$repo/unzip-error"
export TRACE="$repo/trace"
cat > "$repo/bin/kotlinc" <<'TOOL'
#!/usr/bin/env bash
set -euo pipefail
echo stock >> "$TRACE"
while [[ $# -gt 0 ]]; do
    if [[ "$1" == -d ]]; then cp "$REFERENCE" "$2"; exit 0; fi
    shift
done
exit 2
TOOL
cat > "$repo/bin/compiler" <<'TOOL'
#!/usr/bin/env bash
set -euo pipefail
echo candidate >> "$TRACE"
while [[ $# -gt 0 ]]; do
    if [[ "$1" == -o ]]; then cp "$CANDIDATE" "$2"; exit 0; fi
    shift
done
exit 2
TOOL
cat > "$repo/bin/java" <<'TOOL'
#!/usr/bin/env bash
set -euo pipefail
[[ "${*: -1}" == HelloKt ]]
if [[ "$*" == *candidate.jar* ]]; then
    echo candidate-run >> "$TRACE"
else
    echo reference-run >> "$TRACE"
fi
if [[ -n "${DIFF_MANIFEST_REAL_JAVA:-}" ]]; then
    exec "$DIFF_MANIFEST_REAL_JAVA" "$@"
fi
TOOL
chmod +x "$repo/bin/"*
export KSWIFTC="$repo/bin/compiler" KOTLINC="$repo/bin/kotlinc" JAVA_BIN="$repo/bin/java"
export DIFF_BACKEND=jvm DIFF_JVM_STDLIB_JAR="$repo/good.jar"
unset DIFF_KSWIFTC_FLAGS KOTLINC_CLASSPATH KOTLINC_COROUTINES_JAR DIFF_ORACLE_CACHE_DIR
printf '// DIFF_JVM\nfun main() {}\n' > "$repo/probe.kt"
check() {
    local ref="$1" candidate="$2" expected="$3" trace="$4" message="$5"
    export REFERENCE="$repo/$ref.jar" CANDIDATE="$repo/$candidate.jar"
    : > "$TRACE"
    local rc=0
    bash "$repo/Scripts/diff_kotlinc.sh" "$repo/probe.kt" > "$repo/out" 2> "$repo/err" || rc=$?
    [[ "$rc" == "$expected" ]]
    [[ "$(cat "$TRACE")" == "$trace" ]]
    grep -F "$message" "$repo/out"
}
full=$'stock\nreference-run\ncandidate\ncandidate-run'
if [[ ${1:-} == old-witness ]]; then
    check bad good 0 "$full" 'Summary: total=1 failed=0 passed=1'
    check good bad 0 "$full" 'Summary: total=1 failed=0 passed=1'
    echo 'Old differential runner accepted actual corrupt manifests on both legs'
    exit 0
fi
check bad good 1 stock 'could not read kotlinc jar manifest'
check good bad 1 $'stock\nreference-run\ncandidate' 'could not read candidate JVM jar manifest'
check no-manifest good 1 stock 'could not read kotlinc jar manifest'
check good no-manifest 1 $'stock\nreference-run\ncandidate' 'could not read candidate JVM jar manifest'
# A second canonical or case-aliased manifest is ambiguous to Java, even
# when an exact Info-ZIP extraction used to see only the canonical member.
for invalid in duplicate-manifest case-manifest case-directory lowercase-member-only; do
    check "$invalid" good 1 stock 'could not read kotlinc jar manifest'
    check good "$invalid" 1 $'stock\nreference-run\ncandidate' 'could not read candidate JVM jar manifest'
done
check manifest-neighbors manifest-neighbors 0 "$full" 'Summary: total=1 failed=0 passed=1'
# Inherited Info-ZIP options cannot broaden the intended literal extraction.
UNZIP=-C ZIPINFO=-C check case-manifest good 1 stock 'could not read kotlinc jar manifest'
UNZIP=-C ZIPINFO=-C check lowercase-member-only good 1 stock 'could not read kotlinc jar manifest'
UNZIP=-C ZIPINFO=-C check manifest-neighbors manifest-neighbors 0 "$full" 'Summary: total=1 failed=0 passed=1'
if [[ -n "${DIFF_MANIFEST_REAL_JAVA:-}" ]]; then
    for invalid in duplicate-manifest case-manifest case-directory; do
        rc=0
        LC_ALL=C "$DIFF_MANIFEST_REAL_JAVA" -jar "$repo/$invalid.jar" > "$repo/direct.out" 2> "$repo/direct.err" || rc=$?
        [[ "$rc" == 1 ]]
        grep -F 'Could not find or load main class MissingKt' "$repo/direct.err"
    done
    "$DIFF_MANIFEST_REAL_JAVA" -jar "$repo/manifest-neighbors.jar"
fi
check no-main good 1 stock 'kotlinc jar has no Main-Class'
check good no-main 1 $'stock\nreference-run\ncandidate' 'compile kotlinc=0 kswiftc=1'
check good good 0 "$full" 'Summary: total=1 failed=0 passed=1'
check folded folded 0 "$full" 'Summary: total=1 failed=0 passed=1'
# A named-entry attribute (even folded) is not an application Main-Class.
for named in entry-only entry-folded global-empty-entry; do
    check "$named" good 1 stock 'kotlinc jar has no Main-Class'
    check good "$named" 1 $'stock\nreference-run\ncandidate' 'compile kotlinc=0 kswiftc=1'
done
check global-folded-entry global-folded-entry 0 "$full" 'Summary: total=1 failed=0 passed=1'
check large-trailer large-trailer 0 "$full" 'Summary: total=1 failed=0 passed=1'
check bad-trailer good 1 stock 'could not read kotlinc jar manifest'
check good bad-trailer 1 $'stock\nreference-run\ncandidate' 'could not read candidate JVM jar manifest'
# Duplicate global attribute names are ambiguous, including casing and folding.
for duplicate in duplicate-separated duplicate-mixed duplicate-adjacent; do
    check "$duplicate" good 1 stock 'could not read kotlinc jar manifest'
    check good "$duplicate" 1 $'stock\nreference-run\ncandidate' 'could not read candidate JVM jar manifest'
done
# Preserve existing recognition of a single canonical header only; similar
# attributes and continuations do not count as another global Main-Class.
check lowercase-only good 1 stock 'kotlinc jar has no Main-Class'
check good lowercase-only 1 $'stock\nreference-run\ncandidate' 'compile kotlinc=0 kswiftc=1'
check similar-attribute similar-attribute 0 "$full" 'Summary: total=1 failed=0 passed=1'
# Optional real Java proves the difference between a named-entry attribute
# and a launchable global folded one, without requiring a compiler/JRE in CI.
if [[ -n "${DIFF_MANIFEST_REAL_JAVA:-}" ]]; then
    for named in entry-only entry-folded; do
        rc=0
        LC_ALL=C "$DIFF_MANIFEST_REAL_JAVA" -jar "$repo/$named.jar" > "$repo/direct.out" 2> "$repo/direct.err" || rc=$?
        [[ "$rc" == 1 ]]
        grep -F 'no main manifest attribute' "$repo/direct.err"
    done
    for duplicate in duplicate-separated duplicate-mixed; do
        rc=0
        LC_ALL=C "$DIFF_MANIFEST_REAL_JAVA" -jar "$repo/$duplicate.jar" > "$repo/direct.out" 2> "$repo/direct.err" || rc=$?
        [[ "$rc" == 7 ]]
    done
    "$DIFF_MANIFEST_REAL_JAVA" -jar "$repo/global-folded-entry.jar"
    "$DIFF_MANIFEST_REAL_JAVA" -jar "$repo/large-trailer.jar"
fi
echo 'Kotlin differential Main-Class main section and full manifest read status preserved'
