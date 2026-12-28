#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
# The installer itself requires sha256sum; stock macOS may provide only
# shasum. Emulate the command in this isolated test when absent.
if ! command -v sha256sum >/dev/null 2>&1; then
    mkdir "$tmp/bin"
    cat > "$tmp/bin/sha256sum" <<'SHA'
#!/usr/bin/env bash
exec shasum -a 256 "$@"
SHA
    chmod +x "$tmp/bin/sha256sum"
    export PATH="$tmp/bin:$PATH"
fi
# Generate tiny executable stand-ins, not a real Kotlin distribution.
python3 - "$tmp" <<'PY'
import pathlib
import shlex
import sys
import zipfile

root = pathlib.Path(sys.argv[1])
cases = {
    "pinned": ("info: kotlinc-jvm 2.4.20 (JRE 21.0.1+12)", 0, True),
    "plain": ("kotlinc-jvm 2.4.20 (JRE 25)", 0, True),
    "warning": ("warning: test warning\ninfo: kotlinc-jvm 2.4.20 (JRE 17)", 0, True),
    "rc": ("info: kotlinc-jvm 2.4.20-RC (JRE 21)", 0, True),
    "prefix": ("info: kotlinc-jvm 2.4.200 (JRE 21)", 0, True),
    "suffix": ("info: kotlinc-jvm 2.4.20-release-1 (JRE 21)", 0, True),
    "conflict": ("info: kotlinc-jvm 2.4.20 (JRE 21)\ninfo: kotlinc-jvm 2.4.21 (JRE 21)", 0, True),
    "conflict-reverse": ("info: kotlinc-jvm 2.4.21 (JRE 21)\ninfo: kotlinc-jvm 2.4.20 (JRE 21)", 0, True),
    "unrelated": ("warning: expected kotlinc-jvm 2.4.20 (JRE 21)", 0, True),
    "failed": ("info: kotlinc-jvm 2.4.20 (JRE 21)", 1, True),
    "missing": ("", 0, False),
}
for name, (output, status, executable) in cases.items():
    with zipfile.ZipFile(root / (name + ".zip"), "w") as archive:
        entry = zipfile.ZipInfo("kotlinc/bin/kotlinc")
        entry.create_system = 3
        entry.external_attr = (0o100755 if executable else 0o100644) << 16
        archive.writestr(entry, "#!/bin/sh\nprintf '%s\\n' " + shlex.quote(output) + " >&2\nexit " + str(status) + "\n")
# First ZIP entry is a valid executable; the second stored entry has a
# corrupted payload with its original CRC. Hash verification is deliberately
# valid for the fixture bytes, so only real extraction fails.
broken = root / "corrupt.zip"
with zipfile.ZipFile(broken, "w") as archive:
    entry = zipfile.ZipInfo("kotlinc/bin/kotlinc")
    entry.create_system = 3
    entry.external_attr = 0o100755 << 16
    archive.writestr(entry, '#!/bin/sh\ntouch "$VERSION_TRACE"\nprintf "info: kotlinc-jvm 2.4.20 (JRE 21)\\n"\n')
    archive.writestr("kotlinc/lib/broken.jar", b"CORRUPT-ME-UNIQUE")
raw = broken.read_bytes()
assert raw.count(b"CORRUPT-ME-UNIQUE") == 1
broken.write_bytes(raw.replace(b"CORRUPT-ME-UNIQUE", b"CORRUPT-ME-BROKEN"))
PY
verify() {
    local name="$1" expected="$2" checksum
    checksum="$(python3 - "$tmp/$name.zip" <<'PYHASH'
import hashlib
import pathlib
import sys
print(hashlib.sha256(pathlib.Path(sys.argv[1]).read_bytes()).hexdigest())
PYHASH
)"
    bash "$SCRIPT_DIR/verify_kotlin_compiler_archive.sh" "$tmp/$name.zip" "$checksum" "$tmp/install" "$expected"
}
for name in pinned plain warning; do
    verify "$name" 2.4.20
    [[ -x "$tmp/install/kotlinc/bin/kotlinc" ]]
done
verify rc 2.4.20-RC
echo 'PASS exact release and explicitly requested prerelease tokens'

# GNU sha256sum escapes filenames containing a backslash or LF, even when
# only its first output field is consumed. The pinned digest is for bytes.
for name in 'back\slash' $'line\nbreak'; do
    cp "$tmp/pinned.zip" "$tmp/$name.zip"
    verify "$name" 2.4.20
    [[ -x "$tmp/install/kotlinc/bin/kotlinc" ]]
done
echo 'PASS pinned archive bytes independent of filename escaping'

# A genuine digest command failure must still stop before replacing the
# existing installation; partial digest output is not a checksum mismatch.
mkdir "$tmp/hash-error-bin"
cat > "$tmp/hash-error-bin/sha256sum" <<'HASHFAIL'
#!/usr/bin/env bash
printf '%064d  -\n' 0
exit 19
HASHFAIL
chmod +x "$tmp/hash-error-bin/sha256sum"
verify pinned 2.4.20
printf prior > "$tmp/install/prior-marker"
status=0
PATH="$tmp/hash-error-bin:$PATH" verify pinned 2.4.20 > "$tmp/hash-error.log" 2>&1 || status=$?
[[ "$status" == 19 && -x "$tmp/install/kotlinc/bin/kotlinc" && -f "$tmp/install/prior-marker" ]]
if grep -Fq 'checksum mismatch' "$tmp/hash-error.log"; then
    echo 'FAIL hash execution error was treated as a mismatch' >&2; exit 1
fi
echo 'PASS checksum read failure preserves prior installation'
reject() {
    local name="$1" message="$2"
    if verify "$name" 2.4.20 > "$tmp/rejected.log" 2>&1; then
        echo "FAIL accepted $name" >&2; exit 1
    fi
    grep -Fq "$message" "$tmp/rejected.log"
    [[ ! -e "$tmp/install" ]]
}
for name in prefix rc suffix conflict conflict-reverse unrelated; do
    reject "$name" 'Unexpected Kotlin compiler version; expected 2.4.20'
done
echo 'PASS reject version prefixes, suffixes and conflicting reports'
reject failed 'Verified Kotlin compiler failed to report its version'
reject missing 'Verified Kotlin compiler archive does not contain executable kotlinc'
verify pinned 2.4.20
if bash "$SCRIPT_DIR/verify_kotlin_compiler_archive.sh" "$tmp/pinned.zip" "$(printf '%064d' 0)" "$tmp/install" 2.4.20 > "$tmp/rejected.log" 2>&1; then
    echo 'FAIL accepted wrong checksum' >&2; exit 1
fi
grep -Fq 'Kotlin compiler archive checksum mismatch' "$tmp/rejected.log"
[[ ! -e "$tmp/install" ]]
echo 'PASS checksum and compiler failure precedence and cleanup'
# The installed path is exclusively recreated by the verifier. Compare
# actual unzip status with the wrapper and keep its diagnostic unmodified.
raw_status=0
unzip -q "$tmp/corrupt.zip" -d "$tmp/raw-install" > "$tmp/raw.log" 2>&1 || raw_status=$?
[[ "$raw_status" != 0 && -x "$tmp/raw-install/kotlinc/bin/kotlinc" ]]
export VERSION_TRACE="$tmp/version-trace"
verify pinned 2.4.20
status=0
verify corrupt 2.4.20 > "$tmp/rejected.log" 2>&1 || status=$?
[[ "$status" == "$raw_status" ]]
grep -Fq 'CRC' "$tmp/raw.log"
grep -Fq 'CRC' "$tmp/rejected.log"
[[ ! -e "$tmp/install" && ! -e "$VERSION_TRACE" ]]
verify pinned 2.4.20
[[ -x "$tmp/install/kotlinc/bin/kotlinc" ]]
echo 'PASS actual partial ZIP extraction failure preserves status and cleanup'
