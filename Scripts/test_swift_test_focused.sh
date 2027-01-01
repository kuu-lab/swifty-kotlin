#!/usr/bin/env bash
# Mock SwiftPM to exercise the actual local source resolver and wrapper.
set -euo pipefail
scripts="$(cd "$(dirname "$0")" && pwd)"
python3 -B - "$scripts" <<'PY'
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

scripts = Path(sys.argv[1])
sys.path.insert(0, str(scripts))
import resolve_ci_test_sources as resolver
from resolve_ci_test_sources import resolve, focused_check

with tempfile.TemporaryDirectory() as tmp:
    root = Path(tmp)
    local = root / "Scripts"
    for name in ("lib/common.sh", "swift_test.sh", "resolve_ci_test_sources.py", "check_lean.py", "lean_bindings/RuntimeModules.py"):
        destination = local / name
        destination.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(scripts / name, destination)
    target = root / "Tests/ExampleTests"
    target.mkdir(parents=True)
    fixtures = {
        "Chosen.swift": "@Suite(.isolated) struct Chosen { @Test func root() { Unmatched.helper() } }",
        "TraitSupport.swift": "extension SuiteTrait where Self == Isolation { static var isolated: Self { makeIsolation() } } struct TraitTests { @Test func gate() {} }",
        "TraitDependency.swift": "func makeIsolation() -> Isolation { Isolation() } struct Isolation {} struct DependencyTests { @Test func other() {} }",
        "UnrelatedTrait.swift": "extension OtherTrait where Self == Isolation { static var unusedTrait: Self { Isolation() } } struct UnrelatedTraitTests { @Test func other() {} }",
        "Unmatched.swift": "struct Unmatched { @Test func slow() {} }",
        "UnmatchedTests.swift": "extension Unmatched { @Test func slowExtension() {} }",
        "UnmatchedHelper.swift": "extension Unmatched { @Test func anotherSlow() {} static func helper() { nestedHelper() } }",
        "TransitiveHelper.swift": "extension Unmatched { @Test func otherSlow() {} static func nestedHelper() {} }",
        "Support.swift": "extension Unmatched { func support() {} }",
        "Conformance.swift": "extension Unmatched: Protocol { @Test func conformanceTest() {} }",
        "ChosenPicked.swift": "extension Chosen { @Test func picked() {} }",
        "ChosenOther.swift": "extension Chosen { @Test func other() {} }",
        "Global.swift": "@Test func unrelatedGlobal() {}",
        "Multiple.swift": "struct AnotherSuite { @Test func root() {} } struct YetAnother { @Test func picked() {} }",
    }
    for name, content in fixtures.items():
        (target / name).write_text(content + "\n")
    targets = [{"name": "ExampleTests", "type": "test", "path": "Tests/ExampleTests", "exclude": [], "resources": []}]
    package = root / "package.json"
    package.write_text(json.dumps({"targets": targets}))
    trace = root / "trace.json"
    mock = root / "bin/swift"
    mock.parent.mkdir()
    mock.write_text('''#!/usr/bin/env python3
import json, os, sys
from pathlib import Path
args = sys.argv[1:]
if args == ['package', 'dump-package']:
    assert 'KSWIFTK_CI_TEST_SOURCES_JSON' not in os.environ
    assert 'SWIFT_TEST_FOCUSED_SOURCES_JSON' not in os.environ
    print(Path(os.environ['PACKAGE']).read_text())
    sys.exit(0)
if '--help-hidden' in args:
    print('--build-system <build-system>\\n  (default: swiftbuild)')
    sys.exit(0)
assert args[0] == 'test'
Path(os.environ['TRACE']).write_text(json.dumps({'args': args, 'focused': os.environ.get('SWIFT_TEST_FOCUSED_SOURCES_JSON'),
                                                'ci': os.environ.get('KSWIFTK_CI_TEST_SOURCES_JSON')}))
print(os.environ.get('RESULT', 'Test run with 2 tests in 1 suite passed'))
''')
    mock.chmod(0o700)
    env = {**os.environ, "PATH": str(mock.parent) + os.pathsep + os.environ["PATH"],
           "PACKAGE": str(package), "TRACE": str(trace), "SWIFT_BUILD_SYSTEM": "swiftbuild",
           "SWIFT_TEST_BUILD_JOBS": "1", "KSWIFTK_CI_FAST_BUILD": "0", "KSWIFTK_USE_LLD": "0", "SWIFT_ENABLE_COMPILE_CACHE": "0"}
    for name in ("SWIFT_TEST_PRODUCT", "SWIFT_TEST_FOCUSED_SOURCES_JSON", "KSWIFTK_CI_TEST_SOURCES_JSON", "SWIFT_FRONTEND_THREADS",
                 "SWIFT_TEST_WORKERS", "GITHUB_ACTIONS", "KSWIFTK_VERIFY_MEMORY_BUDGET_MIB", "KSWIFTK_VERIFY_MEMORY_PER_WORKER_MIB"):
        env.pop(name, None)

    filter_ = r"^ExampleTests\.Chosen/(root|picked)"
    check, _, _ = focused_check(filter_)
    expected = {"ExampleTests": sorted("Chosen.swift ChosenPicked.swift Unmatched.swift UnmatchedHelper.swift TransitiveHelper.swift Support.swift Conformance.swift TraitSupport.swift TraitDependency.swift".split())}
    normal = resolve(root, targets, [check])
    # Normal CI also requires the constrained-extension provider and its dependencies (#28402).
    # It retains the additional unmatched member test, but not the unrelated trait.
    assert normal == {"ExampleTests": sorted(expected["ExampleTests"] + ["UnmatchedTests.swift"])}, normal
    original_lexer = resolver.swift_tokens
    tokenized = []
    def count_tokens(source):
        tokenized.append(source)
        return original_lexer(source)
    resolver.swift_tokens = count_tokens
    try:
        selected = resolve(root, targets, [check], focused=True)
        assert selected == expected, selected
        assert len(tokenized) == len(fixtures), tokenized
    finally:
        resolver.swift_tokens = original_lexer
    # A default resolver invocation after the local mode must still be unchanged.
    assert resolve(root, targets, [check]) == normal

    def run(args, status=0, override=None, launched=True, cwd=root):
        trace.unlink(missing_ok=True)
        proc = subprocess.run(["bash", str(local / "swift_test.sh"), *args], cwd=cwd,
                              env={**env, **(override or {})}, capture_output=True, text=True, timeout=15)
        assert proc.returncode == status, (args, proc.returncode, proc.stdout, proc.stderr)
        assert trace.exists() == launched, (args, proc.stdout, proc.stderr)
        return json.loads(trace.read_text()) if launched else proc.stderr

    ordinary = run(["--filter", filter_])
    assert ordinary["focused"] is None and ordinary["ci"] is None
    result = run(["--focused", "--filter", filter_])
    assert json.loads(result["focused"]) == expected and result["ci"] is None
    assert result["args"][-2:] == ["--filter", filter_] and "--focused" not in result["args"]
    assert result["args"][result["args"].index("--test-product") + 1] == "ExampleTests"
    native = run(["--focused", "--filter=" + filter_], override={"SWIFT_BUILD_SYSTEM": "native"})
    assert "--test-product" not in native["args"] and json.loads(native["focused"]) == expected
    default = run(["--focused", "--filter", filter_], override={"SWIFT_BUILD_SYSTEM": ""})
    assert default["args"][default["args"].index("--test-product") + 1] == "ExampleTests"
    assert run(["--filter", filter_])["focused"] is None
    forwarded = run(["--focused", "-Xswiftc", "-swift-version", "-Xswiftc", "6", "--filter", filter_])
    assert forwarded["args"][-6:] == ["-Xswiftc", "-swift-version", "-Xswiftc", "6", "--filter", filter_]
    # A zero result or even a successful silent process is not focused coverage.
    for result in ("Test run with 0 tests passed", "no test result"):
        run(["--focused", "--filter", filter_], status=1, override={"RESULT": result})
    for args in (["--focused"], ["--focused", "--filter", filter_, "--skip-build"],
                 ["--focused", "--filter", filter_, "--list-tests"],
                 ["--focused", "--filter", filter_, "--filter", filter_],
                 ["--focused", "--filter", filter_, "--test-product", "ExampleTests"],
                 ["--focused", "--filter", filter_, "--package-path", str(root)],
                 ["--focused", "--", "--filter", filter_], ["--focused", "-Xswiftc", "--filter", filter_]):
        run(args, status=2, launched=False)
    for key in ("SWIFT_TEST_PRODUCT", "KSWIFTK_CI_TEST_SOURCES_JSON", "SWIFT_TEST_FOCUSED_SOURCES_JSON"):
        run(["--focused", "--filter", filter_], status=2, launched=False, override={key: "value"})
    run(["--focused", "--filter", filter_], status=2, launched=False, cwd=target)
    for invalid in (r"^ExampleTests\.Chosen", filter_ + "|OtherTests", r"^ExampleTests\.Chosen/missing", r"^MissingTests\.Chosen/"):
        run(["--focused", "--filter", invalid], status=1, launched=False)
    for body in ("typealias Alias = Chosen; extension Alias { @Test func aliasTest() {} }",
                 "extension Outer.Chosen { @Test func qualified() {} }",
                 "struct Outer { struct Nested { @Test func nested() {} } }"):
        ambiguous = target / "Ambiguous.swift"
        ambiguous.write_text(body + "\n")
        run(["--focused", "--filter", filter_], status=1, launched=False)
        ambiguous.unlink()
    print("PASS focused source closure, opt-in manifest environment, exact-suite filters and fail-closed selection")
PY
