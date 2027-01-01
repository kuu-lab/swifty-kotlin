#!/usr/bin/env bash
# JVM runtime profile metadata must be unambiguous before any tool runs.
set -euo pipefail
scripts="$(cd "$(dirname "$0")" && pwd)"
repo="$(mktemp -d)"
repo="$(cd "$repo" && pwd -P)"
trap 'rm -rf "$repo"' EXIT
mkdir -p "$repo/Scripts" "$repo/bin" "$repo/lib"
cp "$scripts/diff_kotlinc.sh" "$repo/Scripts/"
touch "$repo/lib/kotlin-stdlib.jar" "$repo/lib/kotlin-reflect.jar"
cat > "$repo/bin/compiler" <<'TOOL'
#!/usr/bin/env bash
echo candidate >> "$DIFF_TEST_CALLS"
for arg in "$@"; do [[ "$arg" != --stdlib-only ]] || exit 91; done
exit 0
TOOL
cat > "$repo/bin/kotlinc" <<'TOOL'
#!/usr/bin/env bash
echo reference >> "$DIFF_TEST_CALLS"
TOOL
cat > "$repo/bin/java" <<'TOOL'
#!/usr/bin/env bash
echo java >> "$DIFF_TEST_CALLS"
echo ok
TOOL
cat > "$repo/bin/curl" <<'TOOL'
#!/usr/bin/env bash
echo download >> "$DIFF_TEST_CALLS"
exit 92
TOOL
chmod +x "$repo/bin/"*
export PATH="$repo/bin:$PATH"
export KSWIFTC="$repo/bin/compiler" KOTLINC="$repo/bin/kotlinc" JAVA_BIN="$repo/bin/java"
export DIFF_BACKEND=jvm DIFF_TEST_CALLS="$repo/calls"
unset DIFF_KSWIFTC_FLAGS KOTLINC_CLASSPATH DIFF_JVM_STDLIB_JAR JAVA_OPTS JDK_JAVA_OPTIONS JAVA_TOOL_OPTIONS _JAVA_OPTIONS JDK_AOT_VM_OPTIONS
probe="$repo/probe.kt"
run() { bash "$repo/Scripts/diff_kotlinc.sh" "${1:-$probe}"; }
reset_calls() { : > "$DIFF_TEST_CALLS"; }
write_case() {
    printf '// DIFF_JVM\n// DIFF_JVM_RUNTIME_PARITY: %s\nfun main() {}\n' "$1" > "$probe"
}
reject() {
    local expected="$1" output
    reset_calls
    if output="$(run "${2:-$probe}" 2>&1)"; then
        printf 'unexpected success: %s\n%s\n' "$expected" "$output" >&2
        return 1
    fi
    if [[ "$output" != *"$expected"* ]]; then
        printf 'unexpected error: %s\n%s\n' "$expected" "$output" >&2
        return 1
    fi
    [[ ! -s "$DIFF_TEST_CALLS" ]] || { cat "$DIFF_TEST_CALLS" >&2; return 1; }
}

# Positive control: normal official-only compiler and launch oracle remains
# one reference, one candidate and two verified Java invocations.
write_case official-class
reset_calls
run >/dev/null
[[ "$(sort "$DIFF_TEST_CALLS")" == $'candidate\njava\njava\nreference' ]]

# The old general path silently chose this first official-only marker,
# discarding the conflicting class/own-runtime profile and reporting PASS.
write_case official-class
printf '// DIFF_JVM_RUNTIME_PARITY: class\n' >> "$probe"
reject 'expected one nonempty DIFF_JVM_RUNTIME_PARITY marker'

# Existing mode dispatch is unchanged, but all profiles reject duplicates,
# misplaced markers, and forbidden XFAIL even when the reason is blank/late.
for mode in class jar own-class-with-official-reference m22-own-class \
    m22-blank-class-dual-runtime standalone-class official-class official-jar \
    official-class-with-classpath official-jar-with-classpath official-class-with-stdlib \
    official-class-stdlib-runtime official-class-with-embedded-reference; do
    write_case "$mode"
    printf '// DIFF_JVM_RUNTIME_PARITY: %s\n' "$mode" >> "$probe"
    reject 'expected one nonempty DIFF_JVM_RUNTIME_PARITY marker'

    printf '// DIFF_JVM\n\n\n\n\n\n\n\n// DIFF_JVM_RUNTIME_PARITY: %s\nfun main() {}\n' "$mode" > "$probe"
    reject 'expected one nonempty DIFF_JVM_RUNTIME_PARITY marker'

    write_case "$mode"
    printf '\n\n\n\n\n\n// XFAIL:\n' >> "$probe"
    reject 'strict JVM runtime parity cannot use XFAIL'

    write_case "$mode"
    printf '// XFAIL: disallowed\n' >> "$probe"
    reject 'strict JVM runtime parity cannot use XFAIL'
done

write_case ''
reject 'expected one nonempty DIFF_JVM_RUNTIME_PARITY marker'
write_case m22-own-stock-only
reject 'invalid JVM runtime parity emit mode'
write_case invalid-profile
reject 'invalid JVM runtime parity emit mode'
write_case official-class
printf '// DIFF_JVM_RUNTIME_PARITY: class\nimport kotlinx.coroutines.fixture\n' >> "$probe"
reject 'expected one nonempty DIFF_JVM_RUNTIME_PARITY marker'

# Directory selection preflights the whole selected set; no earlier valid
# case may compile, and there is no attempt to build the repository runtime.
mkdir "$repo/cases"
write_case official-class
cp "$probe" "$repo/cases/a-valid.kt"
write_case jar
printf '// DIFF_JVM_RUNTIME_PARITY: class\n' >> "$probe"
cp "$probe" "$repo/cases/z-invalid.kt"
reject 'expected one nonempty DIFF_JVM_RUNTIME_PARITY marker' "$repo/cases"

# A JVM-ineligible source's metadata is not considered by the JVM lane.
printf '// DIFF_JVM_RUNTIME_PARITY: invalid-profile\nfun main() {}\n' > "$probe"
reject 'No cases selected for DIFF_BACKEND=jvm'

echo 'PASS: all JVM parity profiles preflight exactly one valid header before any tools'
