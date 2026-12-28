#!/usr/bin/env bash
# Check official-only JVM parity routing without rebuilding a compiler or runtime.
set -euo pipefail
scripts="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo="$(mktemp -d)"
repo="$(cd "$repo" && pwd -P)"

trap 'rm -rf "$repo"' EXIT
mkdir -p "$repo/Scripts" "$repo/bin" "$repo/lib"
cp "$scripts/diff_kotlinc.sh" "$repo/Scripts/"
touch "$repo/lib/kotlin-stdlib.jar" "$repo/lib/kotlin-reflect.jar"
cat > "$repo/bin/compiler" <<'TOOL'
#!/usr/bin/env bash
set -eu
printf 'candidate %s\n' "$*" >> "$DIFF_TEST_ARGS"
for arg in "$@"; do
  if [[ "$arg" == --stdlib-only ]]; then exit 91; fi
  if [[ -n "${DIFF_TEST_OWN_EXIT:-}" && "$arg" == "$DIFF_JVM_STDLIB_JAR" ]]; then
    exit "$DIFF_TEST_OWN_EXIT"
  fi
done
if [[ "${DIFF_TEST_COMPILER_SLEEP:-0}" != 0 ]]; then sleep "$DIFF_TEST_COMPILER_SLEEP"; fi
exit "${DIFF_TEST_COMPILER_EXIT:-0}"
TOOL
cat > "$repo/bin/kotlinc" <<'TOOL'
#!/usr/bin/env bash
printf 'reference %s\n' "$*" >> "$DIFF_TEST_ARGS"
exit "${DIFF_TEST_REFERENCE_EXIT:-0}"
TOOL
cat > "$repo/bin/java" <<'TOOL'
#!/usr/bin/env bash
printf 'java %s\n' "$*" >> "$DIFF_TEST_ARGS"
printf 'ok\n'
if [[ ${JAVA_TOOL_OPTIONS+x} ]]; then
  printf 'Picked up JAVA_TOOL_OPTIONS: %s\n' "$JAVA_TOOL_OPTIONS" >&2
fi
if [[ "${DIFF_TEST_STDERR:-}" == duplicate ]]; then
  printf 'Picked up JAVA_TOOL_OPTIONS: %s\n' "$JAVA_TOOL_OPTIONS" >&2
elif [[ "${DIFF_TEST_STDERR:-}" == program ]]; then
  printf 'actual program stderr\n' >&2
elif [[ "${DIFF_TEST_STDERR:-}" == missing-class && "$*" == *"/candidate HelloKt" ]]; then
  printf 'Exception in thread "main" java.lang.NoClassDefFoundError: kotlin/Unit\n' >&2
  exit 1
fi
TOOL
chmod +x "$repo/bin/"*
export KSWIFTC="$repo/bin/compiler" KOTLINC="$repo/bin/kotlinc" JAVA_BIN="$repo/bin/java"
export DIFF_BACKEND=jvm DIFF_JVM_STDLIB_JAR="" DIFF_KSWIFTC_FLAGS="" KOTLINC_CLASSPATH=""
export DIFF_TEST_ARGS="$repo/args" JAVA_TOOL_OPTIONS="-Ddiff.test=on"
runtime="$repo/lib/kotlin-stdlib.jar:$repo/lib/kotlin-reflect.jar"
run() { bash "$repo/Scripts/diff_kotlinc.sh" "$repo/probe.kt"; }
rejects() {
  local expected="$1"; shift
  # Keep output global: the strict compile-failure checks examine it again.
  if output="$(env "$@" bash "$repo/Scripts/diff_kotlinc.sh" "$repo/probe.kt" 2>&1)"; then
    echo "expected rejection: $expected" >&2
    exit 1
  fi
  grep -Fq -- "$expected" <<< "$output"
}
add_xfail() {
  { printf '// XFAIL: disallowed\n'; cat "$repo/probe.kt"; } > "$repo/xfail.kt"
  mv "$repo/xfail.kt" "$repo/probe.kt"
}
write_case() {
  printf '// DIFF_JVM\n// DIFF_JVM_RUNTIME_PARITY: %s\nfun main() {}\n' "$1" > "$repo/probe.kt"
  : > "$DIFF_TEST_ARGS"
}
# A standalone-class candidate must run with its emitted classes only.
write_case standalone-class
run
grep -Fq -- 'candidate --emit class -m JVMTest -jvm-target 1.8' "$DIFF_TEST_ARGS"
if grep '^candidate ' "$DIFF_TEST_ARGS" | grep -Fq -- '--classpath'; then exit 1; fi
grep '^reference -Xcontext-parameters ' "$DIFF_TEST_ARGS" | grep -Fq -- "-cp $runtime"
test "$(grep '^java ' "$DIFF_TEST_ARGS" | grep -Fc -- ":$runtime HelloKt")" -eq 1
grep '^java -Xverify:all -Dfile.encoding=UTF-8 ' "$DIFF_TEST_ARGS" | grep -Eq ' -cp [^ :]+/candidate HelloKt$'
test "$(wc -l < "$DIFF_TEST_ARGS" | tr -d ' ')" -eq 4
for stderr in duplicate program missing-class; do
  write_case standalone-class
  rejects 'unexpected stderr' DIFF_TEST_STDERR="$stderr"
done
write_case standalone-class
rejects 'standalone-class uses fixed compiler options and classpaths' DIFF_KSWIFTC_FLAGS='--classpath fake.jar'
write_case standalone-class
rejects 'standalone-class uses fixed compiler options and classpaths' KOTLINC_CLASSPATH=fake.jar
write_case standalone-class
add_xfail
rejects 'strict JVM runtime parity cannot use XFAIL'
# The original stdlib-only aggregate test explicitly omits reflect from
# both compilers and both Java launches, and uses no context-parameter flag.
write_case official-class-with-stdlib
run
stdlib="$repo/lib/kotlin-stdlib.jar"
grep -Fq -- "candidate --emit class -m JVMTest -jvm-target 1.8 --classpath $stdlib " "$DIFF_TEST_ARGS"
grep '^reference ' "$DIFF_TEST_ARGS" | grep -Fq -- "-cp $stdlib -d "
test "$(grep '^java -Xverify:all -Dfile.encoding=UTF-8 ' "$DIFF_TEST_ARGS" | grep -Fc -- ":$stdlib HelloKt")" -eq 2
test "$(wc -l < "$DIFF_TEST_ARGS" | tr -d ' ')" -eq 4
if grep -Eq -- 'kotlin-reflect\.jar|-Xcontext-parameters' "$DIFF_TEST_ARGS"; then exit 1; fi
for stderr in duplicate program; do
  write_case official-class-with-stdlib
  rejects 'unexpected stderr' DIFF_TEST_STDERR="$stderr"
done
write_case official-class-with-stdlib
add_xfail
rejects 'strict JVM runtime parity cannot use XFAIL'
# The text reference test compiles the candidate without an explicit
# classpath, then launches both producers with stdlib only.
write_case official-class-stdlib-runtime
run
grep -Fq -- "candidate --emit class -m JVMTest -jvm-target 1.8" "$DIFF_TEST_ARGS"
if grep '^candidate ' "$DIFF_TEST_ARGS" | grep -Fq -- '--classpath'; then exit 1; fi
grep '^reference ' "$DIFF_TEST_ARGS" | grep -Fq -- "-cp $stdlib -d "
test "$(grep '^java -Xverify:all -Dfile.encoding=UTF-8 ' "$DIFF_TEST_ARGS" | grep -Fc -- ":$stdlib HelloKt")" -eq 2
test "$(wc -l < "$DIFF_TEST_ARGS" | tr -d ' ')" -eq 4
if grep -Eq -- 'kotlin-reflect\.jar|-Xcontext-parameters' "$DIFF_TEST_ARGS"; then exit 1; fi
for stderr in duplicate program; do
  write_case official-class-stdlib-runtime
  rejects 'unexpected stderr' DIFF_TEST_STDERR="$stderr"
done
write_case official-class-stdlib-runtime
add_xfail
rejects 'strict JVM runtime parity cannot use XFAIL'
for mode in class jar; do
  for profile in "official-$mode" "official-$mode-with-classpath"; do
    write_case "$profile"
    run
    grep -Fq -- "candidate --emit $mode -m JVMTest -jvm-target 1.8" "$DIFF_TEST_ARGS"
    case "$profile" in
      *-with-classpath) grep -Fq -- "--classpath $runtime" "$DIFF_TEST_ARGS" ;;
      *) if grep '^candidate ' "$DIFF_TEST_ARGS" | grep -Fq -- '--classpath'; then exit 1; fi ;;
    esac
    grep '^reference -Xcontext-parameters ' "$DIFF_TEST_ARGS" | grep -Fq -- "-cp $runtime"
    test "$(grep '^java -Xverify:all -Dfile.encoding=UTF-8 ' "$DIFF_TEST_ARGS" | grep -Fc -- ":$runtime HelloKt")" -eq 2
    test "$(wc -l < "$DIFF_TEST_ARGS" | tr -d ' ')" -eq 4
  done
done
for stderr in duplicate program; do
  write_case official-class
  rejects 'unexpected stderr' DIFF_TEST_STDERR="$stderr"
done
write_case official-class
add_xfail
rejects 'strict JVM runtime parity cannot use XFAIL'
echo 'PASS: official-only JVM differential parity'
# A strict four-way run must preserve all producer/runtime lanes and report the
# exact failed compile status, not the status of the inverted shell condition.
touch "$repo/own.jar"
unset JAVA_TOOL_OPTIONS
export DIFF_JVM_STDLIB_JAR="$repo/own.jar"
for mode in class jar; do
  write_case "$mode"
  run
  test "$(grep -c '^candidate ' "$DIFF_TEST_ARGS")" -eq 2
  test "$(grep -c '^java ' "$DIFF_TEST_ARGS")" -eq 4
  grep '^candidate ' "$DIFF_TEST_ARGS" | grep -Fq -- "--classpath $runtime"
  grep '^candidate ' "$DIFF_TEST_ARGS" | grep -Fq -- "--classpath $repo/own.jar"
  # Both own-runtime legs must consume an independent file, including when
  # the caller uses an alternate name for the exact official inode.
  for official_jar in "$repo/lib/kotlin-stdlib.jar" "$repo/lib/kotlin-reflect.jar"; do
    ln -sf "$official_jar" "$repo/four-way-symlink.jar"
    rm -f "$repo/four-way-hardlink.jar"
    ln "$official_jar" "$repo/four-way-hardlink.jar"
    for alias in "$official_jar" "$repo/four-way-symlink.jar" "$repo/four-way-hardlink.jar"; do
      write_case "$mode"
      rejects 'JVM four-way parity requires distinct own and official runtimes' DIFF_JVM_STDLIB_JAR="$alias"
      test ! -s "$DIFF_TEST_ARGS"
    done
  done
  # Byte equality alone is not an inode alias. A physically separate copy
  # and a symlink to that copy are both valid distinct runtime choices.
  cp "$repo/lib/kotlin-stdlib.jar" "$repo/four-way-copy.jar"
  ln -sf "$repo/four-way-copy.jar" "$repo/four-way-copy-symlink.jar"
  for own_runtime in "$repo/four-way-copy.jar" "$repo/four-way-copy-symlink.jar"; do
    write_case "$mode"
    DIFF_JVM_STDLIB_JAR="$own_runtime" run
    test "$(grep -c '^candidate ' "$DIFF_TEST_ARGS")" -eq 2
    test "$(grep -c '^java ' "$DIFF_TEST_ARGS")" -eq 4
    grep '^candidate ' "$DIFF_TEST_ARGS" | grep -Fq -- "--classpath $own_runtime"
    test "$(grep '^java ' "$DIFF_TEST_ARGS" | grep -Fc -- ":$own_runtime HelloKt")" -eq 2
  done
  for status in 1 42 137; do
    write_case "$mode"
    rejects "kswiftc producer, official runtime compilation; exit=$status" DIFF_TEST_COMPILER_EXIT="$status"
    if [[ "$status" -eq 137 ]]; then grep -Fq 'possible SIGKILL (137 status)' <<< "$output"; fi
    if grep -Fq 'timeout status' <<< "$output"; then exit 1; fi
    test "$(grep -c '^candidate ' "$DIFF_TEST_ARGS")" -eq 1
  done
  write_case "$mode"
  rejects 'kswiftc producer, own runtime compilation; exit=43' DIFF_TEST_OWN_EXIT=43
  test "$(grep -c '^candidate ' "$DIFF_TEST_ARGS")" -eq 2
  test "$(grep -c '^java ' "$DIFF_TEST_ARGS")" -eq 2
  write_case "$mode"
  rejects 'official producer compilation; exit=19' DIFF_TEST_REFERENCE_EXIT=19
  if grep -q '^candidate ' "$DIFF_TEST_ARGS"; then exit 1; fi
done
# A literal colon in the separate own-runtime filename would be a Java
# classpath delimiter. A colon-free symlink to the real file remains valid.
colon_own="$repo/own:runtime.jar"
cp "$repo/own.jar" "$colon_own"
ln -sf "$colon_own" "$repo/own-colon-free-link.jar"
for mode in class jar; do
  write_case "$mode"
  rejects 'ambiguous JVM four-way own runtime classpath' DIFF_JVM_STDLIB_JAR="$colon_own"
  test ! -s "$DIFF_TEST_ARGS"
  write_case "$mode"
  rejects 'JVM stdlib jar not found' DIFF_JVM_STDLIB_JAR="$repo/missing:runtime.jar"
  test ! -s "$DIFF_TEST_ARGS"
  write_case "$mode"
  DIFF_JVM_STDLIB_JAR="$repo/own-colon-free-link.jar" run
  test "$(grep -c '^candidate ' "$DIFF_TEST_ARGS")" -eq 2
  test "$(grep -c '^java ' "$DIFF_TEST_ARGS")" -eq 4
  grep '^candidate ' "$DIFF_TEST_ARGS" | grep -Fq -- "--classpath $repo/own-colon-free-link.jar"
  test "$(grep '^java ' "$DIFF_TEST_ARGS" | grep -Fc -- ":$repo/own-colon-free-link.jar HelloKt")" -eq 2
done
if command -v timeout >/dev/null 2>&1 || command -v gtimeout >/dev/null 2>&1; then
  write_case class
  rejects 'kswiftc producer, official runtime compilation; exit=124; timeout status (limit=1s)' DIFF_COMPILE_TIMEOUT=1 DIFF_TEST_COMPILER_SLEEP=2
fi
write_case official-class
rejects 'kswiftc official-runtime parity compilation; exit=33' DIFF_TEST_COMPILER_EXIT=33
write_case official-class
rejects 'official producer compilation; exit=21' DIFF_TEST_REFERENCE_EXIT=21
# Preserve exit diagnostics for the newer standalone and stdlib-only profiles.
# In particular, the stdlib-only reference compiler must still omit reflect
# and context-parameter flags even when it fails before launching anything.
for profile in standalone-class official-class-with-stdlib official-class-stdlib-runtime; do
  write_case "$profile"
  rejects 'kswiftc official-runtime parity compilation; exit=33' DIFF_TEST_COMPILER_EXIT=33
  test "$(grep -c '^candidate ' "$DIFF_TEST_ARGS")" -eq 1
  if grep -q '^java ' "$DIFF_TEST_ARGS"; then exit 1; fi
  write_case "$profile"
  rejects 'official producer compilation; exit=21' DIFF_TEST_REFERENCE_EXIT=21
  if grep -Eq '^(candidate|java) ' "$DIFF_TEST_ARGS"; then exit 1; fi
  if [[ "$profile" == standalone-class ]]; then
    grep '^reference -Xcontext-parameters ' "$DIFF_TEST_ARGS" | grep -Fq -- "-cp $runtime"
  else
    grep '^reference ' "$DIFF_TEST_ARGS" | grep -Fq -- "-cp $stdlib -d "
    if grep -Eq -- 'kotlin-reflect\.jar|-Xcontext-parameters' "$DIFF_TEST_ARGS"; then exit 1; fi
  fi
done
echo 'PASS: strict JVM compile failure diagnostics'
# Historical repository-runtime fixtures require a separate M22 lane. A mock
# runtime can test every argv boundary, fixed-oracle guard and external-only
# producer selection without compiling a compiler or runtime.
export DIFF_JVM_STDLIB_JAR="$repo/self-hosted-stdlib.jar"
touch "$DIFF_JVM_STDLIB_JAR"
for profile in m22-own-class m22-own-stock-only; do
  write_case "$profile"
  sed 's/^fun main/package demo\nfun main/' "$repo/probe.kt" > "$repo/package.kt"
  mv "$repo/package.kt" "$repo/probe.kt"
  printf 'ok\n' > "$repo/probe.out"
  run
  grep '^reference ' "$DIFF_TEST_ARGS" | grep -Fq -- "-cp $runtime"
  if grep '^reference ' "$DIFF_TEST_ARGS" | grep -Fq -- '-Xcontext-parameters'; then exit 1; fi
  grep '^reference ' "$DIFF_TEST_ARGS" | grep -Eq '/hello\.kt .* -d .*/consumer\.jar$'
  if [[ "$profile" == m22-own-class ]]; then
    grep -Fq -- "candidate --emit class -m M22 -jvm-target 1.8 --classpath $DIFF_JVM_STDLIB_JAR" "$DIFF_TEST_ARGS"
    grep '^candidate ' "$DIFF_TEST_ARGS" | grep -Eq '/hello\.kt -o .*/classes$'
    test "$(grep '^java ' "$DIFF_TEST_ARGS" | wc -l | tr -d ' ')" -eq 2
    test "$(wc -l < "$DIFF_TEST_ARGS" | tr -d ' ')" -eq 4
  else
    if grep -q '^candidate ' "$DIFF_TEST_ARGS"; then exit 1; fi
    test "$(grep '^java ' "$DIFF_TEST_ARGS" | wc -l | tr -d ' ')" -eq 1
    test "$(wc -l < "$DIFF_TEST_ARGS" | tr -d ' ')" -eq 2
  fi
  if grep '^java ' "$DIFF_TEST_ARGS" | grep -vF -- ":$DIFF_JVM_STDLIB_JAR demo.HelloKt"; then exit 1; fi
  # Self-hosted runtime receipt must not launch the official runtime under
  # an alias. Reject before either compiler or Java is called.
  for official in "$repo/lib/kotlin-stdlib.jar" "$repo/lib/kotlin-reflect.jar"; do
    ln -sf "$official" "$repo/aliased-runtime-symlink.jar"
    rm -f "$repo/aliased-runtime-hardlink.jar"
    ln "$official" "$repo/aliased-runtime-hardlink.jar"
    for alias in "$official" "$repo/aliased-runtime-symlink.jar" "$repo/aliased-runtime-hardlink.jar"; do
      : > "$DIFF_TEST_ARGS"
      rejects 'M22 parity requires distinct own and official runtimes' DIFF_JVM_STDLIB_JAR="$alias"
      test ! -s "$DIFF_TEST_ARGS"
    done
  done
  # A separate runtime reached by a symlink remains valid.
  ln -sf "$DIFF_JVM_STDLIB_JAR" "$repo/separate-runtime-link.jar"
  : > "$DIFF_TEST_ARGS"
  DIFF_JVM_STDLIB_JAR="$repo/separate-runtime-link.jar" run
  grep '^java ' "$DIFF_TEST_ARGS" | grep -Fq -- ":$repo/separate-runtime-link.jar demo.HelloKt"
  printf 'wrong\n' > "$repo/probe.out"
  rejects 'differs from fixed stdout'
  rm "$repo/probe.out"
  rejects 'missing fixed M22 oracle'
  printf 'ok\n' > "$repo/probe.out"
  for opt in DIFF_KSWIFTC_FLAGS KOTLINC_CLASSPATH; do
    rejects 'original fixed compiler options and classpaths' "$opt=unexpected"
  done
  rejects 'unexpected stderr' DIFF_TEST_STDERR=program
  rejects 'JVM stdlib jar not found' DIFF_JVM_STDLIB_JAR="$repo/missing.jar"
  add_xfail
  rejects 'strict JVM runtime parity cannot use XFAIL'
done
echo 'PASS: official-only and M22 repository-runtime JVM differential parity'

# The official helper resolves the actual compiler home, so a colon in that
# home cannot be represented in the two-entry Java classpath. Reject before
# either producer, including stdlib-only profiles that otherwise truncate it.
colon_home="$repo/distribution:colon"
mkdir -p "$colon_home/bin" "$colon_home/lib" "$colon_home/libexec/lib"
cp "$repo/bin/kotlinc" "$colon_home/bin/kotlinc"
for dir in "$colon_home/lib" "$colon_home/libexec/lib"; do
  touch "$dir/kotlin-stdlib.jar" "$dir/kotlin-reflect.jar"
done
for profile in standalone-class official-class-with-stdlib official-class-stdlib-runtime \
    official-class official-class-with-classpath official-jar official-jar-with-classpath class jar; do
  write_case "$profile"
  rejects 'ambiguous official JVM runtime classpath' KOTLINC="$colon_home/bin/kotlinc"
  test ! -s "$DIFF_TEST_ARGS"
done
# Preserve the earlier missing-artifact diagnostic on an incomplete home.
rm "$colon_home/lib/kotlin-reflect.jar" "$colon_home/libexec/lib/kotlin-reflect.jar"
write_case official-class
rejects 'official kotlin-stdlib.jar or kotlin-reflect.jar missing' KOTLINC="$colon_home/bin/kotlinc"
test ! -s "$DIFF_TEST_ARGS"
# A colon in the tool alias itself is fine when the resolved home is ordinary.
ln -sf "$repo/bin/kotlinc" "$repo/kotlinc:alias"
write_case official-class
KOTLINC="$repo/kotlinc:alias" run
grep '^reference ' "$DIFF_TEST_ARGS" | grep -Fq -- "-cp $runtime"
test "$(grep '^java ' "$DIFF_TEST_ARGS" | grep -Fc -- ":$runtime HelloKt")" -eq 2
echo 'PASS: literal official JVM runtime path identity'
