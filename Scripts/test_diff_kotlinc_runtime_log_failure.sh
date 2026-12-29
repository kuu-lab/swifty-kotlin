#!/usr/bin/env bash
# Runtime log setup errors do not constitute the expected program exit.
set -euo pipefail
scripts="$(cd "$(dirname "$0")" && pwd)"
repo="$(mktemp -d)"
repo="$(cd "$repo" && pwd -P)"
trap 'rm -rf "$repo"' EXIT
mkdir -p "$repo/Scripts" "$repo/bin" "$repo/jar/META-INF" "$repo/stdlib.kklib" "$repo/wasm.kklib/inline-kir"
cp "$scripts/diff_kotlinc.sh" "$repo/Scripts/"
printf '{}\n' > "$repo/stdlib.kklib/manifest.json"
printf 'Manifest-Version: 1.0\nMain-Class: HelloKt\n\n' > "$repo/jar/META-INF/MANIFEST.MF"
printf mock > "$repo/jar/HelloKt.class" # mocked Java only; entry must exist
(cd "$repo/jar" && zip -q "$repo/mock.jar" META-INF/MANIFEST.MF HelloKt.class)
cp "$repo/mock.jar" "$repo/stdlib.jar"
cat > "$repo/wasm.kklib/manifest.json" <<'JSON'
{"formatVersion":2,"moduleName":"KSwiftKStdlib","libraryKind":"stdlib","kotlinLanguageVersion":"2.4.20","compilerVersion":"0.1.0","target":"wasm32-unknown-wasi","objects":[],"metadata":"metadata.bin","inlineKIRDir":"inline-kir","stdlibManifestHash":"mock-source-hash","bundledMemberIndex":"bundled-members.bin","precomputedSyntheticStubs":true}
JSON
# Current empty compact metadata index and declaration-owned KKMI fixture.
printf 'kklib-metadata-v3\n\000\000\000\000\001\000\000\000\004\000\000\000\120\000\000\000\000\000\000\000' > "$repo/wasm.kklib/metadata.bin"
printf 'KKMI\002\000\000\000\000\000\000\000' > "$repo/wasm.kklib/bundled-members.bin"
export MOCK_JAR="$repo/mock.jar" TRACE="$repo/trace"
cat > "$repo/bin/kotlinc" <<'TOOL'
#!/usr/bin/env bash
set -euo pipefail
echo stock >> "$TRACE"
while [[ $# -gt 0 ]]; do
    if [[ "$1" == -d ]]; then
        cp "$MOCK_JAR" "$2"
        if [[ "$FAIL_SETUP" == reference || "$FAIL_SETUP" == both ]]; then
            mkdir "$(dirname "$2")/reference.err"
        fi
        exit 0
    fi
    shift
done
exit 2
TOOL
cat > "$repo/bin/compiler" <<'TOOL'
#!/usr/bin/env bash
set -euo pipefail
echo candidate >> "$TRACE"
while [[ $# -gt 0 ]]; do
    if [[ "$1" == -o ]]; then
        case "$DIFF_BACKEND" in
            native)
                cat > "$2" <<'PROGRAM'
#!/usr/bin/env bash
echo candidate-run >> "$TRACE"
exit 1
PROGRAM
                chmod +x "$2" ;;
            jvm) cp "$MOCK_JAR" "$2" ;;
            wasm) : > "$2" ;;
        esac
        if [[ "$FAIL_SETUP" == candidate || "$FAIL_SETUP" == both ]]; then
            mkdir "$(dirname "$2")/candidate.err"
        fi
        exit 0
    fi
    shift
done
exit 2
TOOL
cat > "$repo/bin/java" <<'TOOL'
#!/usr/bin/env bash
if [[ "$*" == *candidate.jar* ]]; then
    echo candidate-run >> "$TRACE"
else
    echo reference-run >> "$TRACE"
fi
exit 1
TOOL
cat > "$repo/bin/engine" <<'TOOL'
#!/usr/bin/env bash
echo candidate-run >> "$TRACE"
exit 1
TOOL
chmod +x "$repo/bin/"*
export KSWIFTC="$repo/bin/compiler" KOTLINC="$repo/bin/kotlinc" JAVA_BIN="$repo/bin/java"
export NODE_BIN="$repo/bin/engine" WASMTIME_BIN="$repo/bin/engine"
export DIFF_STDLIB_LIBRARY="$repo/stdlib.kklib" DIFF_JVM_STDLIB_JAR="$repo/stdlib.jar" DIFF_WASM_STDLIB="$repo/wasm.kklib"
unset DIFF_KSWIFTC_FLAGS KOTLINC_CLASSPATH KOTLINC_COROUTINES_JAR DIFF_ORACLE_CACHE_DIR
run() { bash "$repo/Scripts/diff_kotlinc.sh" "$repo/probe.kt"; }
for lane in native jvm node wasmtime; do
    export DIFF_BACKEND="$lane" DIFF_ENGINE=node
    case "$lane" in
        native) marker='' ;;
        jvm) marker='// DIFF_JVM' ;;
        *) export DIFF_BACKEND=wasm DIFF_ENGINE="$lane"; marker='// DIFF_WASM' ;;
    esac
    printf '%s\n// DIFF_EXPECT_EXIT: 1\nfun main() {}\n' "$marker" > "$repo/probe.kt"
    for stage in both reference candidate none; do
        if [[ ${1:-} == old-witness && "$stage" != both ]]; then continue; fi
        export FAIL_SETUP="$stage"
        : > "$TRACE"
        rc=0
        run > "$repo/out" 2> "$repo/err" || rc=$?
        if [[ ${1:-} == old-witness ]]; then
            [[ "$rc" == 0 ]]
            grep -F 'Summary: total=1 failed=0 passed=1' "$repo/out"
            [[ "$(cat "$TRACE")" == $'stock\ncandidate' ]]
            echo "Old false PASS: $lane; neither runtime executed"
        elif [[ "$stage" == none ]]; then
            [[ "$rc" == 0 ]]
            grep -F 'Summary: total=1 failed=0 passed=1' "$repo/out"
            [[ "$(cat "$TRACE")" == $'stock\nreference-run\ncandidate\ncandidate-run' ]]
        else
            [[ "$rc" == 1 ]]
            grep -F 'Summary: total=1 failed=1 passed=0' "$repo/out"
            case "$stage" in
                both|reference)
                    grep -F 'could not open reference runtime logs' "$repo/out"
                    [[ "$(cat "$TRACE")" == stock ]] ;;
                candidate)
                    grep -F 'could not open candidate runtime logs' "$repo/out"
                    [[ "$(cat "$TRACE")" == $'stock\nreference-run\ncandidate' ]] ;;
            esac
        fi
    done
done
echo 'Kotlin differential runtime log setup distinguished from expected program exits'
