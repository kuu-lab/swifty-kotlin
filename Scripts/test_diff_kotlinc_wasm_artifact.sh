#!/usr/bin/env bash
# Readiness is structural only. Fake tools prove that invalid artifact inputs
# never start the stock compiler, Wasm compiler, engine or dependency fetch.
set -euo pipefail
scripts="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/kswiftk-wasm-artifact.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/repo/Scripts" "$tmp/bin" "$tmp/jar/META-INF" "$tmp/artifacts"
cp "$scripts/diff_kotlinc.sh" "$tmp/repo/Scripts/"
source "$scripts/lib/test_diff_mock_jar.sh" "$tmp"
export MOCK_JAR="$tmp/mock.jar" TRACE="$tmp/trace" PATH="$tmp/bin:$PATH"
cat > "$tmp/bin/kotlinc" <<'MOCK'
#!/usr/bin/env bash
echo stock >> "$TRACE"
while [[ $# -gt 0 ]]; do
    if [[ "$1" == -d ]]; then cp "$MOCK_JAR" "$2"; exit 0; fi
    shift
done
exit 2
MOCK
cat > "$tmp/bin/kswiftc" <<'MOCK'
#!/usr/bin/env bash
if [[ " $* " == *" --stdlib-only "* ]]; then
    echo producer >> "$TRACE"
    while [[ $# -gt 0 ]]; do
        if [[ "$1" == -o ]]; then
            mkdir -p "$2"
            if [[ "${MOCK_PRODUCER_VALID:-0}" == 1 ]]; then cp -R "$VALID_ARTIFACT/." "$2/"; fi
            exit 0
        fi
        shift
    done
    exit 2
fi
echo candidate >> "$TRACE"
while [[ $# -gt 0 ]]; do
    if [[ "$1" == -o ]]; then : > "$2"; exit 0; fi
    shift
done
exit 2
MOCK
cat > "$tmp/bin/java" <<'MOCK'
#!/usr/bin/env bash
echo reference-run >> "$TRACE"
printf 'ok\n'
MOCK
cat > "$tmp/bin/node" <<'MOCK'
#!/usr/bin/env bash
echo candidate-run >> "$TRACE"
printf 'ok\n'
MOCK
cat > "$tmp/bin/curl" <<'MOCK'
#!/usr/bin/env bash
echo curl >> "$TRACE"
exit 88
MOCK
chmod +x "$tmp/bin/"*
export KOTLINC="$tmp/bin/kotlinc" KSWIFTC="$tmp/bin/kswiftc" JAVA_BIN="$tmp/bin/java" NODE_BIN="$tmp/bin/node" WASMTIME_BIN="$tmp/bin/node"
export DIFF_BACKEND=wasm DIFF_ENGINE=node
unset KOTLINC_CLASSPATH KOTLINC_COROUTINES_JAR DIFF_KSWIFTC_FLAGS DIFF_WASM_STDLIB
printf '// DIFF_WASM\nfun main() { println("ok") }\n' > "$tmp/case.kt"
printf '// DIFF_WASM\nimport kotlinx.coroutines.*\nfun main() { println("ok") }\n' > "$tmp/coroutines.kt"
printf 'fun main() {}\n' > "$tmp/excluded.kt"

python3 - "$tmp/artifacts" <<'PY'
import json
from pathlib import Path
import struct
import sys
root = Path(sys.argv[1])
manifest = {"formatVersion": 2, "moduleName": "KSwiftKStdlib", "libraryKind": "stdlib",
            "kotlinLanguageVersion": "2.4.20", "compilerVersion": "0.1.0",
            "target": "wasm32-unknown-wasi", "objects": [], "metadata": "metadata.bin",
            "sourceVarargStorageABI": "array-v1",
            "inlineKIRDir": "inline-kir", "stdlibManifestHash": "mock-source-hash",
            "bundledMemberIndex": "bundled-members.bin", "precomputedSyntheticStubs": True}

# The current empty v3 index has one empty string in its string table.
metadata_bytes = b"kklib-metadata-v3\n" + struct.pack("<IIIII", 0, 1, 4, 80, 0)
member_index_bytes = b"KKMI" + struct.pack("<II", 2, 0)

def create(name, data=None, metadata=True, inline=True, index=True):
    path = root / name
    path.mkdir()
    if data is not None:
        (path / "manifest.json").write_text(json.dumps(data))
    if metadata:
        (path / "metadata.bin").write_bytes(metadata_bytes)
    if inline:
        (path / "inline-kir").mkdir()
    if index:
        (path / "bundled-members.bin").write_bytes(member_index_bytes)
    return path

create("valid", manifest)
create("missing-source-abi", {k: v for k, v in manifest.items() if k != "sourceVarargStorageABI"})
for name, marker in (("wrong-source-abi", "old"), ("null-source-abi", None),
                     ("number-source-abi", 1)):
    create(name, dict(manifest, sourceVarargStorageABI=marker))
create("empty", metadata=False, inline=False, index=False)
create("malformed").joinpath("manifest.json").write_text("{")
create("array", [])
create("wrong-target", dict(manifest, target="wasm32-unknown-js"))
# Conflicting decoded names must not silently let the final identity win.
canonical = json.dumps(manifest)
# Explicit NaN/Infinity tokens are a Python JSON extension, not valid JSON.
# Record nested cases, another structural error, duplicate/syntax precedence,
# and valid JSON strings and number tokens which do not use parse_constant.
for name, token in (("nonstandard-nan", "NaN"), ("nonstandard-positive", "Infinity"),
                    ("nonstandard-negative", "-Infinity")):
    create(name).joinpath("manifest.json").write_text(
        '{"extension":{"value":' + token + '},' + canonical[1:])
create("nonstandard-duplicate").joinpath("manifest.json").write_text(
    '{"extension":NaN,"target":"wasm32-unknown-js",' + canonical[1:])
create("nonstandard-malformed").joinpath("manifest.json").write_text(
    '{"extension":NaN,' + canonical[1:-1])
create("nonstandard-wrong-target").joinpath("manifest.json").write_text(
    '{"extension":NaN,' + json.dumps(dict(manifest, target="wasm32-unknown-js"))[1:])
create("standard-numbers").joinpath("manifest.json").write_text(
    '{"extension":{"quoted":"NaN","positive":"Infinity","negative":"-Infinity","finite":1.5,"huge":1e309},'
    + canonical[1:])
for name, prefix in (
    ("duplicate-target", r'{"target":"wasm32-unknown-js",'),
    ("duplicate-target-escaped", r'{"t\u0061rget":"wasm32-unknown-js",'),
    ("duplicate-metadata", r'{"metadata":"../outside/metadata.bin",'),
    ("duplicate-format", r'{"formatVersion":99,'),
    ("duplicate-nested", r'{"extension":{"a":1,"\u0061":2},'),
):
    create(name).joinpath("manifest.json").write_text(prefix + canonical[1:])
create("unique-escaped-target").joinpath("manifest.json").write_text(
    canonical.replace('"target"', r'"t\u0061rget"'))
create("wrong-kind", dict(manifest, libraryKind="library"))
create("bad-format", dict(manifest, formatVersion=3))
create("missing-module", dict(manifest, moduleName=""))
create("missing-hash", dict(manifest, stdlibManifestHash=""))
create("missing-metadata", manifest, metadata=False)
create("missing-inline", manifest, inline=False)
create("missing-index", manifest, index=False)
create("missing-index-field", {k: v for k, v in manifest.items() if k != "bundledMemberIndex"})
create("missing-index-no-flag", {k: v for k, v in manifest.items()
                              if k not in {"bundledMemberIndex", "precomputedSyntheticStubs"}})
create("object-missing", dict(manifest, objects=["legacy.o"]))
outside = root / "outside"
outside.mkdir()
(outside / "metadata.bin").write_text("not in artifact")
p = create("escape", dict(manifest, metadata="../outside/metadata.bin"))
p = create("symlink-escape", manifest, metadata=False)
(p / "metadata.bin").symlink_to(outside / "metadata.bin")
p = create("manifest-escape")
(p / "manifest.json").symlink_to(root / "valid" / "manifest.json")
p = create("contained-symlink", manifest, metadata=False)
(p / "payload.bin").write_bytes(metadata_bytes)
(p / "metadata.bin").symlink_to("payload.bin")
# Legacy stdlib no longer admitted. Keep current default metadata path and
# object omission coverage independently of retired format/index.
legacy = {k: v for k, v in manifest.items()
          if k not in {"metadata", "objects", "bundledMemberIndex", "precomputedSyntheticStubs",
                       "sourceVarargStorageABI"}}
create("legacy", dict(legacy, formatVersion=1, kotlinLanguageVersion="2.3.10"), index=False)
create("current-defaults", {k: v for k, v in manifest.items() if k not in {"metadata", "objects"}})
create("minimal", dict(manifest, stdlibProfile="minimal"))
create("legacy-text-metadata", manifest).joinpath("metadata.bin").write_text("symbols=0")
create("truncated-compact-metadata", manifest).joinpath("metadata.bin").write_bytes(b"kklib-metadata-v3\n")
create("truncated-compact-table", manifest).joinpath("metadata.bin").write_bytes(
    b"kklib-metadata-v3\n" + struct.pack("<IIIII", 1, 1, 4, 80, 0))
create("legacy-member-index", manifest).joinpath("bundled-members.bin").write_bytes(b"KKMI" + struct.pack("<II", 1, 0))
create("truncated-member-index", manifest).joinpath("bundled-members.bin").write_bytes(b"KKMI" + struct.pack("<II", 2, 1))
create("trailing-member-index", manifest).joinpath("bundled-members.bin").write_bytes(member_index_bytes + b"\0")
PY
export VALID_ARTIFACT="$tmp/artifacts/valid"

run_check() {
    local expected="$1" message="$2" fixture="$3" rc=0
    shift 3
    : > "$TRACE"
    env "$@" bash "$tmp/repo/Scripts/diff_kotlinc.sh" "$fixture" > "$tmp/out" 2>&1 || rc=$?
    if [[ "$rc" != "$expected" ]] || ! grep -Fq "$message" "$tmp/out"; then
        printf 'FAIL %s (exit %s, expected %s)\n' "$message" "$rc" "$expected" >&2
        cat "$tmp/out" >&2
        exit 1
    fi
}
for name in empty malformed array wrong-target wrong-kind bad-format missing-module missing-hash missing-metadata missing-inline missing-index missing-index-field missing-index-no-flag legacy object-missing escape symlink-escape manifest-escape; do
    run_check 1 'Invalid WASM stdlib artifact' "$tmp/case.kt" DIFF_WASM_STDLIB="$tmp/artifacts/$name"
    [[ ! -s "$TRACE" ]]
    printf 'PASS rejected %s before provisioning or compile\n' "$name"
done
for name in duplicate-target duplicate-target-escaped duplicate-metadata duplicate-format duplicate-nested; do
    run_check 1 'duplicate JSON object name in WASM manifest' "$tmp/case.kt" DIFF_WASM_STDLIB="$tmp/artifacts/$name"
    [[ ! -s "$TRACE" ]]
    printf 'PASS rejected %s before provisioning or compile\n' "$name"
done
for name in nonstandard-nan nonstandard-positive nonstandard-negative; do
    run_check 1 'non-standard JSON constant in WASM manifest' "$tmp/case.kt" DIFF_WASM_STDLIB="$tmp/artifacts/$name"
    [[ ! -s "$TRACE" ]]
    printf 'PASS rejected %s before provisioning or compile\n' "$name"
done
run_check 1 'duplicate JSON object name in WASM manifest' "$tmp/case.kt" DIFF_WASM_STDLIB="$tmp/artifacts/nonstandard-duplicate"
[[ ! -s "$TRACE" ]]
run_check 1 'Invalid WASM stdlib artifact' "$tmp/case.kt" DIFF_WASM_STDLIB="$tmp/artifacts/nonstandard-malformed"
[[ ! -s "$TRACE" ]]
if grep -Fq 'non-standard JSON constant in WASM manifest' "$tmp/out"; then
    echo "Unexpected precedence over malformed JSON syntax" >&2; exit 1
fi
run_check 1 'expected target wasm32-unknown-wasi' "$tmp/case.kt" DIFF_WASM_STDLIB="$tmp/artifacts/nonstandard-wrong-target"
[[ ! -s "$TRACE" ]]
run_check 1 'non-standard JSON constant in WASM manifest' "$tmp/coroutines.kt" DIFF_WASM_STDLIB="$tmp/artifacts/nonstandard-nan"
[[ ! -s "$TRACE" ]]
printf 'PASS invalid JSON tokens rejected with previous diagnostic precedence\n'
run_check 1 'duplicate JSON object name in WASM manifest' "$tmp/coroutines.kt" DIFF_WASM_STDLIB="$tmp/artifacts/duplicate-target-escaped"
[[ ! -s "$TRACE" ]]
run_check 1 'Invalid WASM stdlib artifact' "$tmp/coroutines.kt" DIFF_WASM_STDLIB="$tmp/artifacts/empty"
[[ ! -s "$TRACE" ]]
printf 'PASS invalid explicit artifact prevents coroutine dependency fetch\n'
for name in legacy-text-metadata truncated-compact-metadata truncated-compact-table; do
    run_check 1 'malformed or obsolete compact metadata' "$tmp/case.kt" DIFF_WASM_STDLIB="$tmp/artifacts/$name"
    [[ ! -s "$TRACE" ]]
    printf 'PASS rejected %s before provisioning or compile\n' "$name"
done
for name in legacy-member-index truncated-member-index trailing-member-index; do
    run_check 1 'malformed or obsolete bundled member index' "$tmp/case.kt" DIFF_WASM_STDLIB="$tmp/artifacts/$name"
    [[ ! -s "$TRACE" ]]
    printf 'PASS rejected %s before provisioning or compile\n' "$name"
done
for name in missing-source-abi wrong-source-abi null-source-abi number-source-abi; do
    run_check 1 'unsupported sourceVarargStorageABI; rebuild stdlib artifact' "$tmp/case.kt" DIFF_WASM_STDLIB="$tmp/artifacts/$name"
    [[ ! -s "$TRACE" ]]
    printf 'PASS rejected %s before provisioning or compile\n' "$name"
done
for name in valid current-defaults minimal contained-symlink unique-escaped-target standard-numbers; do
    run_check 0 'Summary: total=1 failed=0 passed=1' "$tmp/case.kt" DIFF_WASM_STDLIB="$tmp/artifacts/$name"
    [[ "$(cat "$TRACE")" == $'stock\nreference-run\ncandidate\ncandidate-run' ]]
    printf 'PASS accepted %s\n' "$name"
done
run_check 0 'Summary: total=1 failed=0 passed=1' "$tmp/case.kt" DIFF_WASM_STDLIB="$VALID_ARTIFACT" DIFF_ENGINE=wasmtime
run_check 1 'No cases selected for DIFF_BACKEND=wasm' "$tmp/excluded.kt" DIFF_WASM_STDLIB="$tmp/artifacts/empty"
[[ ! -s "$TRACE" ]]
printf 'PASS excluded case does not validate artifact or provision anything\n'
run_check 1 'Invalid WASM stdlib artifact' "$tmp/case.kt" DIFF_WASM_STDLIB= MOCK_PRODUCER_VALID=0
[[ "$(cat "$TRACE")" == producer ]]
printf 'PASS invalid generated artifact stops before candidate and stock compile\n'
run_check 1 'duplicate JSON object name in WASM manifest' "$tmp/case.kt" DIFF_WASM_STDLIB= MOCK_PRODUCER_VALID=1 VALID_ARTIFACT="$tmp/artifacts/duplicate-target-escaped"
[[ "$(cat "$TRACE")" == producer ]]
printf 'PASS duplicate generated manifest stops before candidate and stock compile\n'
run_check 1 'non-standard JSON constant in WASM manifest' "$tmp/case.kt" DIFF_WASM_STDLIB= MOCK_PRODUCER_VALID=1 VALID_ARTIFACT="$tmp/artifacts/nonstandard-positive"
[[ "$(cat "$TRACE")" == producer ]]
printf 'PASS non-standard generated manifest stops before candidate and stock compile\n'
run_check 1 'unsupported sourceVarargStorageABI; rebuild stdlib artifact' "$tmp/case.kt" DIFF_WASM_STDLIB= MOCK_PRODUCER_VALID=1 VALID_ARTIFACT="$tmp/artifacts/missing-source-abi"
[[ "$(cat "$TRACE")" == producer ]]
printf 'PASS obsolete generated artifact stops before candidate and stock compile\n'
run_check 0 'Summary: total=1 failed=0 passed=1' "$tmp/case.kt" DIFF_WASM_STDLIB= MOCK_PRODUCER_VALID=1
[[ "$(cat "$TRACE")" == $'producer\nstock\nreference-run\ncandidate\ncandidate-run' ]]
printf 'PASS validated generated artifact runs ordinary parity\n'
