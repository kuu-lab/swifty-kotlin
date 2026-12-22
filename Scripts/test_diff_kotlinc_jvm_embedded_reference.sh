#!/usr/bin/env bash
set -euo pipefail
scripts="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo="$(mktemp -d)"
trap 'rm -rf "$repo"' EXIT
python3 - "$repo" <<'PYZIP'
import pathlib
import sys
import zipfile

root = pathlib.Path(sys.argv[1])
with zipfile.ZipFile(root / "stock.jar", "w") as jar:
    for entry in ("kotlin/Unit.class", "kotlin/nested/Apply.class",
                  "kotlin/metadata.kotlin_module", "HelloKt.class", "not-kotlin/Companion.class"):
        jar.writestr(entry, b"")
with zipfile.ZipFile(root / "no-runtime.jar", "w") as jar:
    jar.writestr("HelloKt.class", b"")
PYZIP
export TEST_ARCHIVES="$repo" TEST_TRACE="$repo/trace"
cat > "$repo/compiler" <<'TOOL'
#!/usr/bin/env bash
set -euo pipefail
test "$#" -eq 9
test "$1 $2 $3 $4 $5 $6" = '--emit class -m JVMTest -jvm-target 1.8'
test "$7" = "$(pwd -P)/hello.kt"
test "$8 $9" = "-o $(pwd -P)/classes"
printf 'compile-candidate\n' >> "$TEST_TRACE"
[[ "${TEST_FAIL:-}" != compile-candidate ]] || exit 2
mkdir classes
TOOL
cat > "$repo/kotlinc" <<'TOOL'
#!/usr/bin/env bash
set -euo pipefail
test "$#" -eq 4
test "$*" = 'hello.kt -include-runtime -d reference.jar'
test -f hello.kt
printf 'compile-stock\n' >> "$TEST_TRACE"
[[ "${TEST_FAIL:-}" != compile-stock ]] || exit 2
if [[ "${TEST_FAIL:-}" == no-runtime ]]; then
  cp "$TEST_ARCHIVES/no-runtime.jar" reference.jar
else
  cp "$TEST_ARCHIVES/stock.jar" reference.jar
fi
TOOL
cat > "$repo/java" <<'TOOL'
#!/usr/bin/env bash
set -euo pipefail
test "$1 $2" = '-Xverify:all -Dfile.encoding=UTF-8'
shift 2
case "$1" in
  -cp)
    test "$#" -eq 3
    test "$2" = "$(pwd -P)/classes:$(pwd -P)/official-runtime"
    test "$3" = HelloKt
    test -d classes
    diff -u <(printf 'kotlin/Unit.class\nkotlin/nested/Apply.class\n') \
      <(cd official-runtime && find kotlin -type f | LC_ALL=C sort)
    test ! -e official-runtime/HelloKt.class
    test ! -e official-runtime/not-kotlin
    name=candidate
    ;;
  -jar)
    test "$#" -eq 2
    test "$2" = "$(pwd -P)/reference.jar"
    cmp -s "$2" "$TEST_ARCHIVES/stock.jar"
    name=stock
    ;;
  *) exit 2 ;;
esac
printf 'launch-%s\n' "$name" >> "$TEST_TRACE"
printf 'ok\n'
case "${TEST_FAIL:-}" in
  "$name-exit") exit 2 ;;
  "$name-stderr") echo 'unexpected program stderr' >&2 ;;
  "$name-output") printf 'extra' ;;
esac
TOOL
chmod +x "$repo/compiler" "$repo/kotlinc" "$repo/java"
export KSWIFTC="$repo/compiler" KOTLINC="$repo/kotlinc" JAVA_BIN="$repo/java"
export DIFF_BACKEND=jvm DIFF_JVM_STDLIB_JAR="$repo/missing-own-stdlib.jar"
export DIFF_KSWIFTC_FLAGS= KOTLINC_CLASSPATH=
cat > "$repo/probe.kt" <<'KOTLIN'
// DIFF_JVM
// DIFF_SKIP_NATIVE
// DIFF_JVM_RUNTIME_PARITY: official-class-with-embedded-reference
fun main() {}
KOTLIN
run() { bash "$scripts/diff_kotlinc.sh" "$repo/probe.kt"; }
fails_with() (
  local expected="$1" output
  export TEST_FAIL DIFF_KSWIFTC_FLAGS KOTLINC_CLASSPATH
  if output="$(run 2>&1)"; then
    echo "expected embedded-reference rejection: $expected" >&2
    exit 1
  fi
  grep -Fq "$expected" <<< "$output"
)
run
diff -u <(printf 'compile-candidate\ncompile-stock\nlaunch-candidate\nlaunch-stock\n') "$TEST_TRACE"
(cd "$repo" && KSWIFTC=./compiler KOTLINC=./kotlinc JAVA_BIN=./java run)
TEST_FAIL=compile-candidate fails_with 'kswiftc embedded-reference parity compilation'
TEST_FAIL=compile-stock fails_with 'embedded reference producer compilation'
TEST_FAIL=no-runtime fails_with 'extracting Kotlin classes from embedded reference'
for variant in candidate stock; do
  TEST_FAIL="$variant-exit" fails_with 'nonzero exit or unexpected stderr'
  TEST_FAIL="$variant-stderr" fails_with 'nonzero exit or unexpected stderr'
  TEST_FAIL="$variant-output" fails_with 'stdout differs'
done
DIFF_KSWIFTC_FLAGS='--classpath custom.jar' fails_with 'uses fixed compiler options and classpaths'
KOTLINC_CLASSPATH=custom.jar fails_with 'uses fixed compiler options and classpaths'
printf '// XFAIL: disallowed\n' >> "$repo/probe.kt"
fails_with 'strict JVM runtime parity cannot use XFAIL'
echo 'PASS: exact embedded-reference JVM differential parity'
