#!/usr/bin/env bash
set -euo pipefail

scripts="$(cd "$(dirname "$0")" && pwd)"
root="$(mktemp -d)"
root="$(cd "$root" && pwd -P)"
trap 'rm -rf "$root"' EXIT

mkdir -p "$root/Scripts" "$root/bin" "$root/libexec/lib" "$root/work space"
cp "$scripts/diff_kotlinc.sh" "$root/Scripts/"
touch "$root/libexec/lib/kotlin-stdlib.jar" "$root/libexec/lib/kotlin-reflect.jar"
export DIFF_TEST_OWN="$root/repository stdlib.jar"
touch "$DIFF_TEST_OWN"
export DIFF_TEST_OFFICIAL="$root/libexec/lib/kotlin-stdlib.jar:$root/libexec/lib/kotlin-reflect.jar"
export DIFF_TEST_ARGS="$root/calls" DIFF_TEST_SOURCE="$root/source.kt"
export TMPDIR="$root/work space"

cat > "$root/bin/compiler" <<'TOOL'
#!/usr/bin/env bash
set -eu
printf 'candidate\n' >> "$DIFF_TEST_ARGS"
[[ $# == 11 && "$1 $2 $3 $4 $5 $6 $7" == '--emit class -m JVMTest -jvm-target 1.8 --classpath' ]]
[[ "$8" == "$DIFF_TEST_OWN" && "$9" == "$TMPDIR"/kswiftk-diff.*/1/hello.kt &&
   "${10}" == -o && "${11}" == "$(dirname "$9")/candidate" ]]
cmp "$9" "$DIFF_TEST_SOURCE"
case "${DIFF_TEST_FAILURE:-}" in
  candidate-compile) exit 7 ;;
  candidate-compile-timeout) exit 124 ;;
esac
mkdir -p "${11}"
TOOL

cat > "$root/bin/kotlinc" <<'TOOL'
#!/usr/bin/env bash
set -eu
printf 'reference\n' >> "$DIFF_TEST_ARGS"
[[ $# == 5 && "$1" == "$TMPDIR"/kswiftk-diff.*/1/hello.kt && "$2" == -cp &&
   "$3" == "$DIFF_TEST_OFFICIAL" && "$4" == -d && "$5" == "$(dirname "$1")/reference.jar" ]]
cmp "$1" "$DIFF_TEST_SOURCE"
case "${DIFF_TEST_FAILURE:-}" in
  reference-compile) exit 8 ;;
esac
touch "$5"
TOOL

cat > "$root/bin/java" <<'TOOL'
#!/usr/bin/env bash
set -eu
[[ $# == 4 && "$1" == -Xverify:all && "$2" == -cp && "$4" == HelloKt ]]
case "$3" in
    "$TMPDIR"/kswiftk-diff.*/1/reference.jar:"$DIFF_TEST_OFFICIAL") tag=reference ;;
    "$TMPDIR"/kswiftk-diff.*/1/candidate:"$DIFF_TEST_OWN") tag=candidate ;;
    *) printf 'unexpected java classpath: %s\n' "$3" >&2; exit 93 ;;
esac
[[ -e "${3%%:*}" ]]
printf '%s-java\n' "$tag" >> "$DIFF_TEST_ARGS"
case "${DIFF_TEST_FAILURE:-}" in
  "$tag-exit") exit 23 ;;
  "$tag-run-timeout") exit 124 ;;
  "$tag-stderr") printf 'program stderr\n' >&2 ;;
  "$tag-launcher-like-stderr") printf 'Picked up JAVA_TOOL_OPTIONS: fake\n' >&2 ;;
  "$tag-stdout") printf 'ok'; exit 0 ;;
esac
printf 'ok\n'
TOOL

cat > "$root/bin/curl" <<'TOOL'
#!/usr/bin/env bash
printf 'unwanted dependency resolution\n' >> "$DIFF_TEST_ARGS"
exit 94
TOOL

chmod +x "$root/bin/"*
export PATH="$root/bin:$PATH"
export KSWIFTC="$root/bin/compiler" KOTLINC="$root/bin/kotlinc" JAVA_BIN="$root/bin/java"
export DIFF_BACKEND=jvm DIFF_JVM_STDLIB_JAR="$DIFF_TEST_OWN"
unset DIFF_KSWIFTC_FLAGS KOTLINC_CLASSPATH JAVA_OPTS JDK_JAVA_OPTIONS JAVA_TOOL_OPTIONS _JAVA_OPTIONS JDK_AOT_VM_OPTIONS
profile=own-class-with-official-reference

write_case() {
  printf '// DIFF_JVM\n// DIFF_SKIP_NATIVE: JVM runtime profile\n// DIFF_JVM_RUNTIME_PARITY: %s\nfun main() { println("ok") }\n' "$1" > "$DIFF_TEST_SOURCE"
  : > "$DIFF_TEST_ARGS"
}

run() { bash "$root/Scripts/diff_kotlinc.sh" "$DIFF_TEST_SOURCE"; }

expect_fail() {
  local expected="$1" calls="$2" output
  shift 2
  if output="$("$@" 2>&1)"; then echo "expected failure: $expected" >&2; return 1; fi
  if [[ "$output" != *"$expected"* ]]; then printf '%s\n' "$output" >&2; return 1; fi
  [[ "$(cat "$DIFF_TEST_ARGS")" == "$calls" ]]
}

write_case "$profile"
run
[[ "$(cat "$DIFF_TEST_ARGS")" == $'reference\ncandidate\nreference-java\ncandidate-java' ]]

# A fixed profile never tries to download an optional classpath dependency.
# The compilers are mocks and just verify the exact permitted arguments.
write_case "$profile"
printf 'import kotlinx.coroutines.fixture\n' >> "$DIFF_TEST_SOURCE"
run
[[ "$(cat "$DIFF_TEST_ARGS")" == $'reference\ncandidate\nreference-java\ncandidate-java' ]]

for opt in DIFF_KSWIFTC_FLAGS KOTLINC_CLASSPATH JAVA_OPTS JDK_JAVA_OPTIONS JAVA_TOOL_OPTIONS _JAVA_OPTIONS JDK_AOT_VM_OPTIONS; do
  write_case "$profile"
  (export "$opt"=unexpected; expect_fail 'uses fixed compiler and JVM options and classpaths' '' run)
done

write_case "$profile"
DIFF_JVM_STDLIB_JAR="$root/missing.jar" expect_fail 'JVM stdlib jar not found' '' run
write_case "$profile"
DIFF_JVM_STDLIB_JAR="${DIFF_TEST_OFFICIAL%%:*}" expect_fail 'requires distinct, unambiguous runtime classpaths' '' run
write_case "$profile"
touch "$root/with:separator.jar"
DIFF_JVM_STDLIB_JAR="$root/with:separator.jar" expect_fail 'requires distinct, unambiguous runtime classpaths' '' run

write_case "$profile"
printf '// DIFF_JVM_RUNTIME_PARITY: class\n' >> "$DIFF_TEST_SOURCE"
expect_fail 'expected one own-class-with-official-reference marker' '' run
write_case class
printf '// DIFF_JVM_RUNTIME_PARITY: %s\n' "$profile" >> "$DIFF_TEST_SOURCE"
expect_fail 'expected one own-class-with-official-reference marker' '' run
write_case "$profile-invalid"
expect_fail 'invalid JVM runtime parity emit mode' '' run
write_case "$profile"
{ printf '// XFAIL: disallowed\n'; cat "$DIFF_TEST_SOURCE"; } > "$root/xfail.kt"
mv "$root/xfail.kt" "$DIFF_TEST_SOURCE"
expect_fail 'strict JVM runtime parity cannot use XFAIL' '' run

write_case "$profile"
DIFF_TEST_FAILURE=reference-compile expect_fail 'official reference compilation' 'reference' run
for failure in candidate-compile candidate-compile-timeout; do
  write_case "$profile"
  DIFF_TEST_FAILURE="$failure" expect_fail 'kswiftc self-hosted-runtime compilation' $'reference\ncandidate' run
done

for tag in reference candidate; do
  calls=$'reference\ncandidate\nreference-java'
  if [[ "$tag" == candidate ]]; then calls+=$'\ncandidate-java'; fi
  for failure in exit run-timeout stderr launcher-like-stderr; do
    write_case "$profile"
    DIFF_TEST_FAILURE="$tag-$failure" expect_fail "$tag nonzero exit or unexpected stderr" "$calls" run
  done
done
write_case "$profile"
DIFF_TEST_FAILURE=candidate-stdout expect_fail 'stdout differs' $'reference\ncandidate\nreference-java\ncandidate-java' run

echo 'PASS: own and official JVM reference pair; fixed commands and failure contracts'
