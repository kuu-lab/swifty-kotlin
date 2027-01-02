#!/usr/bin/env bash
set -euo pipefail
scripts="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo="$(mktemp -d)"
repo="$(cd "$repo" && pwd -P)"
trap 'rm -rf "$repo"' EXIT
mkdir -p "$repo/bin" "$repo/lib" "$repo/cases" "$repo/Scripts"
cp "$scripts/diff_kotlinc.sh" "$repo/Scripts/"
runner="$repo/Scripts/diff_kotlinc.sh"
unset DIFF_JVM_OPTIMIZATION DIFF_KSWIFTC_FLAGS KOTLINC_CLASSPATH TEST_OPT TEST_FAIL
unset JAVA_OPTS JDK_JAVA_OPTIONS JAVA_TOOL_OPTIONS _JAVA_OPTIONS JDK_AOT_VM_OPTIONS
export DIFF_BACKEND=jvm DIFF_JVM_STDLIB_JAR="$repo/own.jar"
export TEST_OFFICIAL="$repo/lib/kotlin-stdlib.jar:$repo/lib/kotlin-reflect.jar" TEST_CALLS="$repo/calls"
touch "$DIFF_JVM_STDLIB_JAR" "$repo/lib/kotlin-stdlib.jar" "$repo/lib/kotlin-reflect.jar"
cat > "$repo/bin/compiler" <<'TOOL'
#!/usr/bin/env bash
set -euo pipefail
if [[ $1 == --stdlib-only ]]; then
  test "$#" = 5
  test "$1 $2 $3 $4" = '--stdlib-only --emit jar -o'
  echo stdlib >> "$TEST_CALLS"
  touch "$5"
  exit
fi
test "$1 $3" = '--emit --classpath'
case "$4" in
  "$TEST_OFFICIAL") runtime=official ;;
  "$TEST_OWN") runtime=own ;;
  *) exit 2 ;;
esac
mode="$2"
shift 4
if [[ -n "${TEST_OPT:-}" ]]; then test "$1" = "$TEST_OPT"; shift; fi
test "$#" = 3
test "$1" = "$(dirname "$3")/hello.kt"
test "$2" = -o
case "$mode" in
  jar) test "${3##*/}" = "candidate-$runtime.jar"; touch "$3" ;;
  class) test "${3##*/}" = "candidate-$runtime"; mkdir "$3" ;;
  *) exit 2 ;;
esac
echo "compile $mode $runtime" >> "$TEST_CALLS"
TOOL
cat > "$repo/bin/kotlinc" <<'TOOL'
#!/usr/bin/env bash
set -euo pipefail
test "$#" = 5
test "$1" = "$(dirname "$5")/hello.kt"
test "$2 $3 $4" = "-cp $TEST_OFFICIAL -d"
test "${5##*/}" = reference.jar
echo stock >> "$TEST_CALLS"
touch "$5"
TOOL
cat > "$repo/bin/java" <<'TOOL'
#!/usr/bin/env bash
set -euo pipefail
test "$#" = 4
test "$1 $2 $4" = '-Xverify:all -cp HelloKt'
artifact="${3%%:*}"
test -e "$artifact"
case "${3#*:}" in
  "$TEST_OFFICIAL") runtime=official ;;
  "$TEST_OWN") runtime=own ;;
  *) exit 2 ;;
esac
echo "run ${artifact##*/} $runtime" >> "$TEST_CALLS"
echo ok
if [[ "$artifact" == */candidate-own* ]]; then
  case "${TEST_FAIL:-}" in
    stderr) echo warning >&2 ;;
    stdout) echo wrong ;;
    status) exit 3 ;;
  esac
fi
TOOL
chmod +x "$repo/bin/"*
export KSWIFTC="$repo/bin/compiler" KOTLINC="$repo/bin/kotlinc" JAVA_BIN="$repo/bin/java"
export TEST_OWN="$DIFF_JVM_STDLIB_JAR"
write_case() {
  printf '// DIFF_JVM\n// DIFF_JVM_RUNTIME_PARITY: %s\nfun main() {}\n' "$1" > "$repo/cases/$1.kt"
}
expect_calls() {
  local mode="$1" suffix=""
  if [[ "$mode" == jar ]]; then suffix=.jar; fi
  echo stock
  for runtime in official own; do
    echo "compile $mode $runtime"
    echo "run reference.jar $runtime"
    echo "run candidate-$runtime$suffix $runtime"
  done
}
rejects() {
  local diagnostic="$1" file="$2" out
  shift 2
  : > "$TEST_CALLS"
  if out="$(env "$@" bash "$runner" "$file" 2>&1)"; then
    echo "unexpected success for $diagnostic" >&2; exit 1
  fi
  grep -Fq "$diagnostic" <<< "$out" || { echo "$out" >&2; exit 1; }
  test ! -s "$TEST_CALLS"
}
write_case class
write_case jar
probe="$repo/cases/class.kt"
bash "$runner" "$probe"
diff -u <(expect_calls class) "$TEST_CALLS"

printf '// DIFF_JVM\nfun main() {}\n' > "$repo/cases/ordinary.kt"
for profile in official-class standalone-class own-class-with-official-reference m22-own-class; do
  write_case "$profile"
done
for level in O0 O2; do
  : > "$TEST_CALLS"
  DIFF_JVM_OPTIMIZATION="$level" TEST_OPT="-$level" bash "$runner" "$repo/cases"
  diff -u <(expect_calls class; expect_calls jar) "$TEST_CALLS"
done
: > "$TEST_CALLS"
DIFF_JVM_STDLIB_JAR= TEST_OWN="$repo/.build/diff-kotlinc/kswiftk-stdlib.jar" \
  DIFF_JVM_OPTIMIZATION=O2 TEST_OPT=-O2 bash "$runner" "$probe"
diff -u <(echo stdlib; expect_calls class) "$TEST_CALLS"

for level in '' 0 2 -O2 o2 O1 O3 'O2 --classpath extra.jar' 'O0 O2' $'O2\n'; do
  rejects 'Invalid DIFF_JVM_OPTIMIZATION' "$probe" "DIFF_JVM_OPTIMIZATION=$level"
done
rejects 'Use DIFF_JVM_OPTIMIZATION' "$probe" DIFF_KSWIFTC_FLAGS='--no-incremental -O2'
export DIFF_JVM_OPTIMIZATION=O2 TEST_OPT=-O2
for backend in native wasm wasm-js; do
  rejects 'requires DIFF_BACKEND=jvm' "$probe" "DIFF_BACKEND=$backend"
done
for name in DIFF_KSWIFTC_FLAGS KOTLINC_CLASSPATH JAVA_OPTS JDK_JAVA_OPTIONS JAVA_TOOL_OPTIONS _JAVA_OPTIONS JDK_AOT_VM_OPTIONS; do
  rejects 'fixed compiler options and classpaths' "$probe" "$name=--classpath extra.jar"
done
for profile in ordinary official-class standalone-class own-class-with-official-reference m22-own-class; do
  rejects 'requires four-way class or jar parity' "$repo/cases/$profile.kt"
done
rejects 'requires distinct own and official runtimes' "$probe" DIFF_JVM_STDLIB_JAR="$repo/lib/kotlin-stdlib.jar"
mkdir "$repo/output:other"
rejects 'ambiguous JVM optimization output classpath' "$probe" TMPDIR="$repo/output:other"
echo '// XFAIL: unsupported' >> "$repo/cases/official-class.kt"
rejects 'strict JVM runtime parity cannot use XFAIL' "$repo/cases"
write_case official-class
echo '// DIFF_JVM_RUNTIME_PARITY: class' >> "$repo/cases/official-class.kt"
rejects 'expected one nonempty DIFF_JVM_RUNTIME_PARITY marker' "$repo/cases"
for failure in stderr stdout status; do
  if out="$(TEST_FAIL="$failure" bash "$runner" "$probe" 2>&1)"; then exit 1; fi
  grep -Fq 'candidate-own-own' <<< "$out"
done
echo 'PASS: JVM optimization eligibility, compiler arguments and runtime contracts'
