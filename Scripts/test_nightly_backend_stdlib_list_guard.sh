#!/usr/bin/env bash
# Actual source/list consistency and the shell runner's disjoint lane selection.
set -euo pipefail
scripts="$(cd "$(dirname "$0")" && pwd)"
python3 -B - "$scripts" <<'PY'
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile

scripts = Path(sys.argv[1])
sys.path.insert(0, str(scripts))
from check_nightly_backend_stdlib_tests import inventory, validate, test_bodies, producer_reason

with tempfile.TemporaryDirectory() as tmp:
    root = Path(tmp)
    target = root / "Tests/CompilerBackendTests"
    target.mkdir(parents=True)
    (target / "Producers.swift").write_text('''
        @Suite struct ArtifactTests {
            @Test func direct() throws { try StdlibArtifactBuilder.build(outputBase: "artifact", target: .hostDefault()) }
            @Test func shared() throws { try StdlibArtifactRegressionTests.buildStdlibArtifact() }
            @Test func options() { let x = CompilerOptions(stdlibOnly: true) }
            @Test func sourceOptions() { let x = makeCompilationContext(includeStdlib: true, stdlibOnly: true) }
            @Test func consumer() { TestStdlibCache.shared.prepare() }
            @Test func partial() { let x = makeCompilationContext(includeStdlib: false, stdlibOnly: true) }
            @Test func fixtureDefault() { let x = makeCompilationContext(stdlibOnly: true) }
            @Test func literals() { print("StdlibArtifactBuilder.build("); /* ownStdlibLibrary() */ }
        }
        @Suite struct JVMBackendTests {
            @Test func official() throws { try m11Runtime() }
        }
        extension JVMBackendTests {
            @Test(arguments: [false, true]) func newOwn(_ input: Bool) throws { try ownStdlibLibrary() }
            @Test func cache() throws { try JVMOwnStdlibCache.shared.library() }
            @Test func sharedParity() throws { try runRuntimeParity("fixture", expected: "output") }
        }
    ''')
    # The actual Package.swift excludes only the root Fixtures subtree.
    (target / "Fixtures").mkdir()
    (target / "Fixtures/Uncompiled.swift").write_text('@Suite struct NotATestTarget { @Test func heavy() { buildStdlibArtifact() } }')
    tests = inventory(root)
    expected = {f"ArtifactTests/{name}" for name in ("direct", "shared", "options", "sourceOptions")}
    expected |= {f"JVMBackendTests/{name}" for name in ("newOwn", "cache", "sharedParity")}
    assert {name for name, (_, reason) in tests.items() if reason} == expected
    complete = "\n".join(sorted(expected)) + "\n"
    selected, errors = validate(tests, complete)
    assert selected == expected and not errors, (selected, errors)
    for missing in ("ArtifactTests/direct", "ArtifactTests/shared", "JVMBackendTests/newOwn"):
        _, errors = validate(tests, complete.replace(missing + "\n", ""))
        assert len(errors) == 1 and missing in errors[0], errors
    for entry, diagnostic in (("ArtifactTests/absent", "matches no test"), ("MissingSuite", "matches no test"),
                              ("ArtifactTests/direct", "duplicate isolation selection"),
                              ("ArtifactTests", "duplicate isolation selection"),
                              ("ArtifactTests/direct.*", "invalid isolation entry")):
        _, errors = validate(tests, complete + entry + "\n")
        assert len(errors) == 1 and diagnostic in errors[0], errors
    try:
        list(test_bodies('extension Outer.Inner { @Test func misplaced() { buildStdlibArtifact() } }'))
    except ValueError as error:
        assert "Cannot identify simple suite" in str(error), error
    else:
        raise AssertionError("qualified suite with unknown selector accepted")

    # Real source inventory, real list, and actual shell-generated filters.
    tests = inventory(scripts.parent)
    dedicated, errors = validate(tests, (scripts / "nightly_backend_stdlib_tests.txt").read_text())
    assert dedicated and not errors, errors
    names = {name: f"CompilerBackendTests.{name}()" for name in tests}
    runner = scripts / "nightly_backend_stdlib_tests.sh"
    patterns = root / "patterns"
    patterns.write_bytes(subprocess.check_output(["bash", str(runner), "exclude-patterns"]))
    excluded = subprocess.check_output(["grep", "-E", "-f", str(patterns)],
        input="\n".join(names.values()) + "\n", text=True).splitlines()
    assert set(excluded) == {names[name] for name in dedicated}

    fake = root / "swift_test.sh"
    fake.write_text('''#!/usr/bin/env bash
        while [[ $# -gt 0 ]]; do
            if [[ "$1" == --filter ]]; then printf '%s\\n' "$2" >> "$TRACE"; shift; fi
            shift
        done
        echo 'Test run with 1 test in 1 suite passed'
    ''')
    observed = set()
    for group in ("others", "jvm", "artifact"):
        trace = root / group
        env = {**os.environ, "SWIFT_TEST_SCRIPT": str(fake), "TRACE": str(trace),
               "GITHUB_STEP_SUMMARY": str(root / "summary"), "TMPDIR": tmp}
        subprocess.run(["bash", str(runner), "run", group], env=env, check=True,
                       stdout=subprocess.DEVNULL, timeout=30)
        for filter_ in trace.read_text().splitlines():
            members = {name for name, identifier in names.items() if re.search(filter_, identifier)}
            assert members and not observed & members, (group, filter_, members & observed)
            observed.update(members)
    assert observed == dedicated
    assert observed.isdisjoint(tests.keys() - dedicated) and observed | (tests.keys() - dedicated) == tests.keys()
    print(f"PASS isolation guard fixtures and real lane partition: dedicated={len(dedicated)} ordinary={len(tests) - len(dedicated)}")
PY
