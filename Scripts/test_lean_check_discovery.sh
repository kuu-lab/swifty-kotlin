#!/usr/bin/env bash
# The full Nightly grouped filter must not hide an individual missing row.
set -euo pipefail
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/Scripts"
git -C "$tmp" init -q
git -C "$tmp" -c user.name=CI -c user.email=ci@example.invalid \
    -c commit.gpgsign=false commit -q --allow-empty -m fixture
cat > "$tmp/Scripts/swift_test.sh" <<'TEST'
#!/usr/bin/env bash
set -euo pipefail
case "$*" in
    '--skip-build --list-tests')
        echo list >> "$LEAN_FIXTURE_TRACE"
        if [[ ${LEAN_FIXTURE_LIST_EXIT:-0} != 0 ]]; then
            exit "$LEAN_FIXTURE_LIST_EXIT"
        fi
        printf '%s\n' 'ExampleTests.Smoke/works()' 'ExampleTests.Domain/available()' 'ExampleTests.Other/available()'
        ;;
    '--skip-build --filter '*)
        echo run >> "$LEAN_FIXTURE_TRACE"
        # The combined filter passes if at least one of its rows matches;
        # this fake reproduces the reason per-row discovery is needed.
        [[ "$*" == *Smoke* || "$*" == *available* ]]
        ;;
    *) exit 99 ;;
esac
TEST
printf 'ffi\t^ExampleTests\\.Smoke/\nsema\t^ExampleTests\\.Domain/available\nsema\t^ExampleTests\\.Domain/missing\n' > "$tmp/manifest.tsv"
export LEAN_CHECK_REPO_ROOT="$tmp" LEAN_CHECKS_MANIFEST="$tmp/manifest.tsv"
export LEAN_FIXTURE_TRACE="$tmp/trace" SWIFT_BUILD_SYSTEM=native
unset LEAN_CHECK_VERIFY_DISCOVERY LEAN_CHECK_MODULES LEAN_CHECK_READ_ORACLES LEAN_CHECK_WRITE_ORACLES
unset KSWIFTK_CI_TEST_SOURCES_JSON LEAN_CHECK_SHARD_INDEX LEAN_CHECK_SHARD_COUNT LEAN_FIXTURE_LIST_EXIT LEANCHECK_DRY_RUN
check() { bash "$script_dir/check_lean.sh" --skip-build; }
reset_trace() { : > "$LEAN_FIXTURE_TRACE"; }
expect_failure() {
    rc=0
    check > "$tmp/stdout" 2> "$tmp/stderr" || rc=$?
    [[ "$rc" == "$1" ]]
    grep -F "$2" "$tmp/stderr"
}
# Existing grouped behavior could silently pass despite the missing method.
export LEAN_CHECK_SCOPE=all
reset_trace
check
[[ "$(cat "$LEAN_FIXTURE_TRACE")" == run ]]
# Nightly verification lists once, checks each row and stops before executing.
export LEAN_CHECK_VERIFY_DISCOVERY=1
reset_trace
expect_failure 1 '^ExampleTests\.Domain/missing'
[[ "$(cat "$LEAN_FIXTURE_TRACE")" == list ]]
grep -E '^check_lean: discovery elapsed=[0-9]+\.[0-9]{2}s$' "$tmp/stderr"
# Two groups still share just one listing. Restore the missing row afterwards.
cp "$tmp/manifest.tsv" "$tmp/original.tsv"
grep -v '/missing' "$tmp/original.tsv" > "$tmp/manifest.tsv"
printf 'sema\t^ExampleTests\\.Other/available\tenv=FIXTURE_FLAG=1\n' >> "$tmp/manifest.tsv"
reset_trace
check
[[ "$(cat "$LEAN_FIXTURE_TRACE")" == $'list\nrun\nrun' ]]
mv "$tmp/original.tsv" "$tmp/manifest.tsv"
# Scope filtering still applies; FFI's selected row is present.
export LEAN_CHECK_SCOPE=ffi
reset_trace
check
[[ "$(cat "$LEAN_FIXTURE_TRACE")" == $'list\nrun' ]]
# A failed listing must also stop test execution.
export LEAN_FIXTURE_LIST_EXIT=17
reset_trace
rc=0
check > "$tmp/stdout" 2> "$tmp/stderr" || rc=$?
[[ "$rc" == 1 && "$(cat "$LEAN_FIXTURE_TRACE")" == list ]]
unset LEAN_FIXTURE_LIST_EXIT
# Existing pruned-FFI behavior is retained even without Nightly's opt-in.
unset LEAN_CHECK_VERIFY_DISCOVERY
export KSWIFTK_CI_TEST_SOURCES_JSON='{}'
reset_trace
check
[[ "$(cat "$LEAN_FIXTURE_TRACE")" == $'list\nrun' ]]
unset KSWIFTK_CI_TEST_SOURCES_JSON
# Oracle-only preparation has no Swift consumer and must not list or run.
export LEAN_CHECK_SCOPE=all LEAN_CHECK_VERIFY_DISCOVERY=1
export LEAN_CHECK_WRITE_ORACLES="$tmp/oracles"
reset_trace
check
[[ ! -s "$LEAN_FIXTURE_TRACE" && "$(cat "$tmp/oracles/commit")" == "$(git -C "$tmp" rev-parse HEAD)" ]]
unset LEAN_CHECK_WRITE_ORACLES
# Opt-in discovery with no pre-built-bundle request fails before any build.
rc=0
bash "$script_dir/check_lean.sh" > "$tmp/stdout" 2> "$tmp/stderr" || rc=$?
[[ "$rc" == 2 ]]
grep -F 'LEAN_CHECK_VERIFY_DISCOVERY requires --skip-build' "$tmp/stderr"
# A malformed regex now fails immediately, even in the dry-run path.
printf 'sema\t^ExampleTests\\.Domain/(\n' >> "$tmp/manifest.tsv"
export LEANCHECK_DRY_RUN=1
reset_trace
expect_failure 1 'invalid test filter:'
[[ ! -s "$LEAN_FIXTURE_TRACE" ]]
# Exercise the real discovery verifier directly with an unsorted listing.
# Literal prefixes must not accidentally interpret regex metacharacters or
# assume the listing is sorted, unique, ASCII, or an exact method name.
python3 -B - "$script_dir" <<'PY'
import contextlib
import io
import random
import re
import sys
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch

sys.path.insert(0, sys.argv[1])
import check_lean as checker

literal = [rf"^ExampleTests\.Suite/method{i}" for i in range(20)]
literal += [r"^ExampleTests\.Suite/method99", r"^ExampleTests\.Suite/method99"]
fallback = [
    r"^ExampleTests\.Suite/(method2|missing)", r"^OtherTests\.none|available",
    r"^ExampleTests\.Suite/method3$", r"^ExampleTests\.Suite/method[0-9]",
    r"^ExampleTests\.(?i:suite)/METHOD", r"^ExampleTests\.Suite/method\d+",
    r"^ExampleTests\.Suite/é", r"^ExampleTests\.Suite/method\.extra",
]
tests = ["available", "ExampleTests.Suite/method3", "ExampleTests.Suite/method3",
         "ExampleTests.Suite/method2()", "ExampleTests.Suite/é",
         "ExampleTests.Suite/method.extra", "ExampleTests.Suite/method19β",
         "ExampleTests.Suite/method10\x00suffix", "prefix ExampleTests.Suite/method99"]
# Use splitlines exactly as production does, including Unicode separators.
stdout = "\n".join(tests) + "\u2028ExampleTests.Suite/method15()\r\n"
real_compile = re.compile
def verify(filters, stdout, expected_compile):
    checks = [checker.LeanCheck("sema", f, "ExampleTests") for f in filters]
    missing = [f for f in filters if not any(real_compile(f).search(t) for t in stdout.splitlines())]
    compiled = []
    def observing_compile(pattern, *args, **kwargs):
        compiled.append(pattern)
        return real_compile(pattern, *args, **kwargs)
    stderr = io.StringIO()
    with patch.object(checker.subprocess, "run", return_value=SimpleNamespace(returncode=0, stdout=stdout)), \
         patch.object(checker.re, "compile", observing_compile), contextlib.redirect_stderr(stderr):
        result = checker.verify_discovered_filters(checks, args=[], repo_root=Path("."), env={})
    assert result == (not missing), (result, missing)
    reported = [line[2:] for line in stderr.getvalue().splitlines() if line.startswith("  ")]
    assert reported == missing, (reported, missing)
    assert compiled == expected_compile, ("unexpected per-filter regex compilation", compiled, expected_compile)

verify(literal + fallback, stdout, fallback)
verify(literal[:1] + fallback[:1], stdout, literal[:1] + fallback[:1])
verify(literal, "\n".join("ExampleTests.Suite/method" + str(i) for i in range(100)), [])
verify(literal, "", [])
rng = random.Random(25033)
for _ in range(60):
    selected = rng.sample(tests, rng.randrange(len(tests)+1))
    rng.shuffle(selected)
    verify(literal + fallback, "\n".join(selected), fallback)

# Invalid regex remains an error at the original point even in large groups.
checks = [checker.LeanCheck("sema", f, "ExampleTests") for f in literal + [r"^ExampleTests\.("]]
with patch.object(checker.subprocess, "run", return_value=SimpleNamespace(returncode=0, stdout=stdout)), \
     contextlib.redirect_stderr(io.StringIO()):
    try:
        checker.verify_discovered_filters(checks, args=[], repo_root=Path("."), env={})
    except re.error:
        pass
    else:
        raise AssertionError("invalid regex accepted")
print("PASS exact literal-prefix discovery, ordered fallback and small-group regex path")
PY
echo 'Lean grouped discovery and manifest regex checks passed'
