#!/usr/bin/env bash
set -euo pipefail
scripts="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo="$(mktemp -d)"
repo="$(cd "$repo" && pwd -P)"
trap 'rm -rf "$repo"' EXIT
mkdir -p "$repo/bin" "$repo/lib"
export DIFF_KSWIFTC_FLAGS= KOTLINC_CLASSPATH= DIFF_BACKEND=jvm
export DIFF_JVM_STDLIB_JAR="$repo/own.jar"
export TEST_RUNTIME="$repo/lib/kotlin-stdlib.jar:$repo/lib/kotlin-reflect.jar" TEST_CALLS="$repo/calls"
touch "$DIFF_JVM_STDLIB_JAR" "$repo/lib/kotlin-stdlib.jar" "$repo/lib/kotlin-reflect.jar"
cat > "$repo/bin/compiler" <<'TOOL'
#!/usr/bin/env bash
set -euo pipefail
test "$#" = 9
test "$1 $2 $3 $4 $5 $6" = '--emit class -m M22 -jvm-target 1.8'
test "$7" = "$(dirname "$9")/main.kt"
test "$8" = -o
[[ "$9" == */classes ]]
echo candidate-compile >> "$TEST_CALLS"
mkdir "$9"
TOOL
cat > "$repo/bin/kotlinc" <<'TOOL'
#!/usr/bin/env bash
set -euo pipefail
test "$#" = 3
test "$1" = "$(dirname "$3")/main.kt"
test "$2" = -d
[[ "$3" == */reference.jar ]]
echo stock-compile >> "$TEST_CALLS"
touch "$3"
TOOL
cat > "$repo/bin/java" <<'TOOL'
#!/usr/bin/env bash
set -euo pipefail
test "$#" = 5
test "$1 $2 $3 $5" = '-Xverify:all -Dfile.encoding=UTF-8 -cp MainKt'
artifact="${4%%:*}"
runtime="${4#*:}"
case "${artifact##*/}:$runtime" in
  "classes:$DIFF_JVM_STDLIB_JAR") name=candidate-own; test -d "$artifact" ;;
  "classes:$TEST_RUNTIME") name=candidate-official; test -d "$artifact" ;;
  "reference.jar:$TEST_RUNTIME") name=reference; test -f "$artifact" ;;
  *) exit 2 ;;
esac
echo "$name" >> "$TEST_CALLS"
printf 'ok\n'
case "${TEST_FAIL:-}" in
  "$name-status") exit 2 ;;
  "$name-stderr") echo unexpected >&2 ;;
  "$name-stdout") printf 'different\n' ;;
esac
TOOL
chmod +x "$repo/bin/"*
export KSWIFTC="$repo/bin/compiler" KOTLINC="$repo/bin/kotlinc" JAVA_BIN="$repo/bin/java"
cat > "$repo/probe.kt" <<'KOTLIN'
// DIFF_JVM
// DIFF_SKIP_NATIVE
// DIFF_JVM_RUNTIME_PARITY: m22-blank-class-dual-runtime
fun main() {}
KOTLIN
run() { bash "$scripts/diff_kotlinc.sh" "$repo/probe.kt"; }
fails_with() (
  local expected="$1" output
  export TEST_FAIL DIFF_KSWIFTC_FLAGS KOTLINC_CLASSPATH DIFF_JVM_STDLIB_JAR
  if output="$(run 2>&1)"; then
    echo "expected M22 dual-runtime rejection: $expected" >&2
    exit 1
  fi
  grep -Fq "$expected" <<< "$output"
)
run
diff -u <(printf 'candidate-compile\nstock-compile\nreference\ncandidate-own\ncandidate-official\n') "$TEST_CALLS"
for name in reference candidate-own candidate-official; do
  TEST_FAIL="$name-status" fails_with "$name nonzero exit or unexpected stderr"
  TEST_FAIL="$name-stderr" fails_with "$name nonzero exit or unexpected stderr"
  if [[ "$name" != reference ]]; then
    TEST_FAIL="$name-stdout" fails_with "$name stdout differs"
  fi
done
DIFF_KSWIFTC_FLAGS='--classpath external.jar' fails_with 'uses fixed compiler options and classpaths'
DIFF_JVM_STDLIB_JAR="$repo/lib/kotlin-stdlib.jar" fails_with 'requires distinct own and official runtimes'
KOTLINC_CLASSPATH=external.jar fails_with 'uses fixed compiler options and classpaths'
printf '// XFAIL: disallowed\n' >> "$repo/probe.kt"
fails_with 'strict JVM runtime parity cannot use XFAIL'
echo 'PASS: M22 differential parity with one class artifact and two runtimes'
