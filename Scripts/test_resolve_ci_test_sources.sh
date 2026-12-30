#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
python3 - <<'PY'
from pathlib import Path
from tempfile import TemporaryDirectory
import json
import os
import subprocess
import sys

sys.path.insert(0, "Scripts")
from check_lean import LeanCheck, parse_manifest, select_checks, verify_discovered_filters
from resolve_ci_test_sources import (
    ENV_KEY, REPO_ROOT, RUNTIME_ABI_CHECKS, SourceScanCache, suite_matcher,
    method_pattern, package_targets, requires_runtime_abi_parity, resolve,
    runtime_abi_parity_for_comparison, scan, swift_tokens,
)

registered = [check for check in parse_manifest() if check.scope == "ffi"]
checks = select_checks(registered, scope="ffi")
assert checks, "no FFI filters registered"
targets = package_targets(REPO_ROOT)
selection = json.loads(subprocess.check_output(["python3", "Scripts/resolve_ci_test_sources.py"]))
assert set(selection) == {check.module for check in checks}
# The Lean FFI scope stays unchanged. Runtime ABI parity is an additional
# selected target in the same package build, only on relevant comparisons.
abi_selection = json.loads(subprocess.check_output([
    "python3", "Scripts/resolve_ci_test_sources.py", "--runtime-abi-parity",
]))
abi_sources = abi_selection.pop("RuntimeTests")
assert abi_selection == selection
assert {"ABIMismatchRuntimeExportParityTests.swift", "ABIMismatchTests.swift"} <= set(abi_sources)
assert abi_sources == resolve(REPO_ROOT, targets, RUNTIME_ABI_CHECKS)["RuntimeTests"]
assert len(abi_sources) < len(list((REPO_ROOT / "Tests/RuntimeTests").rglob("*.swift")))
# Every source in the extra bundle is itself a comparison trigger.
assert all(requires_runtime_abi_parity([f"Tests/RuntimeTests/{source}"]) for source in abi_sources)
for path in (
    "Sources/RuntimeABI/RuntimeABISpec.swift", "Sources/Runtime/RuntimeBoxing.swift",
    "Sources/RuntimeCAtomics/RuntimeCAtomics.c", "Sources/CSQLite/module.modulemap",
    "Tests/RuntimeTests/ABIMismatchRuntimeExportParityTests.swift",
    "Package.swift", ".github/workflows/ci.yml", "Scripts/resolve_ci_test_sources.py",
):
    assert requires_runtime_abi_parity([path]), path
assert not requires_runtime_abi_parity([])
assert not requires_runtime_abi_parity(["Sources/CompilerCore/Sema/Phase.swift", "Tests/RuntimeTests/RuntimeArrayTests.swift"])
with TemporaryDirectory() as temp:
    root = Path(temp)
    def git(*args):
        return subprocess.check_output(["git", *args], cwd=root, text=True).strip()
    git("init", "-q")
    git("config", "user.email", "test@example.invalid")
    git("config", "user.name", "CI fixture")
    git("config", "commit.gpgsign", "false")
    (root / "README.md").write_text("base")
    git("add", "."); git("commit", "-qm", "base")
    base = git("rev-parse", "HEAD")
    assert not runtime_abi_parity_for_comparison(root, base)
    (root / "README.md").write_text("unrelated")
    git("add", "."); git("commit", "-qm", "unrelated")
    unrelated = git("rev-parse", "HEAD")
    assert not runtime_abi_parity_for_comparison(root, base)
    abi_file = root / "Sources/RuntimeABI/Fixture.swift"
    abi_file.parent.mkdir(parents=True)
    abi_file.write_text("let value = 1")
    git("add", "."); git("commit", "-qm", "ABI change")
    assert runtime_abi_parity_for_comparison(root, unrelated)
    # Deletions and renames out of the ABI directory must also trigger.
    abi_base = git("rev-parse", "HEAD")
    git("mv", str(abi_file.relative_to(root)), "Fixture.swift")
    git("commit", "-qm", "rename ABI file")
    assert runtime_abi_parity_for_comparison(root, abi_base)
    assert runtime_abi_parity_for_comparison(root, "")
    assert runtime_abi_parity_for_comparison(root, "0" * 40)
    assert runtime_abi_parity_for_comparison(root, "1" * 40)
for target in targets:
    if target["type"] != "test" or target["name"] not in selection:
        continue
    directory = REPO_ROOT / (target.get("path") or f'Tests/{target["name"]}')
    sources = selection[target["name"]]
    assert sources and len(sources) == len(set(sources))
    for source in sources:
        path = directory / source
        assert path.is_file(), path
        assert not any(path == directory / exclude or directory / exclude in path.parents
                       for exclude in target["exclude"]), path

    # Validate every lexical suite/method association, not merely that each
    # whole filter matches at least one discovered name. A method-alternation
    # filter could otherwise hide one missing extension.
    module_checks = [(check.test_filter, suite_matcher(check.test_filter), method_pattern(check.test_filter))
                     for check in checks if check.module == target["name"]]
    selected_paths = set(sources)
    for path in directory.rglob("*.swift"):
        if (not path.is_file() or any(path == directory / exclude or directory / exclude in path.parents
                                      for exclude in target["exclude"])):
            continue
        source = scan(path.read_text(encoding="utf-8"))
        relative = path.relative_to(directory).as_posix()
        for test_filter, match_suite, pattern in module_checks:
            for suite in source.suites:
                if match_suite(suite) is None:
                    continue
                info = source.extensions.get(suite)
                if (pattern is None or suite in source.primary_suites or info is None or info.required
                    or not source.methods_complete or any(pattern.match(method) for method in info.methods)):
                    assert relative in selected_paths, (test_filter, relative)

env = os.environ.copy()
env[ENV_KEY] = json.dumps({**selection, "RuntimeTests": []})
filtered = json.loads(subprocess.check_output(["swift", "package", "dump-package"], env=env))
assert {target["name"]: target["sources"] for target in filtered["targets"]
        if target["type"] == "test"} == selection
assert all(any(target["name"] == name for target in filtered["targets"])
           for name in ("Runtime", "CompilerCore", "CompilerBackend", "KSwiftKCLI", "KSwiftLSPCLI", "LSPServer"))
assert any(product["name"] == "KotlinRuntime" for product in filtered["products"])
# Confirm Package.swift consumes the expanded selection without dropping the
# FFI target or widening RuntimeTests to the full nightly suite.
expanded_env = {**env, ENV_KEY: json.dumps({**selection, "RuntimeTests": abi_sources})}
expanded = json.loads(subprocess.check_output(["swift", "package", "dump-package"], env=expanded_env))
assert {target["name"]: target["sources"] for target in expanded["targets"]
        if target["type"] == "test"} == {**selection, "RuntimeTests": abi_sources}

# Restart scanning at the exact post-literal/comment boundary. Apparent tests
# inside ignored text must never change the selected suite inventory.
for source, expected in (
    ('let `class` = "ignored\\"@Test"; @Test func test() {}',
     ['let', 'class', '=', ';', '@Test', 'func', 'test', '(', ')', '{', '}']),
    ('struct A { /* nested /* @Test */ */ @Test func real() {} }',
     ['struct', 'A', '{', '@Test', 'func', 'real', '(', ')', '{', '}', '}']),
    ('let text = #"fake \\#"# @Test"#; @Test func real() {}',
     ['let', 'text', '=', ';', '@Test', 'func', 'real', '(', ')', '{', '}']),
    ('let r = ##/foo @Test/##; @Test func real() {}',
     ['let', 'r', '=', ';', '@Test', 'func', 'real', '(', ')', '{', '}']),
    ('let x = """\n@Test\n"""; @Test func real() {}',
     ['let', 'x', '=', ';', '@Test', 'func', 'real', '(', ')', '{', '}']),
    ('let x = "unterminated @Test',
     ['let', 'x', '=']),
    ('let x = /* unclosed nested /* @Test */',
     ['let', 'x', '=']),
    ('let x = #"unterminated @Test',
     ['let', 'x', '=']),
    ('let x = 1 // @Test\n@Test func real() {}',
     ['let', 'x', '=', '1', '@Test', 'func', 'real', '(', ')', '{', '}']),
):
    assert list(swift_tokens(source)) == expected, source

# Literal escape detection needs only the suffix and adjacent slash parity,
# never a copy of the preceding literal body.
class ObservedLiteral(str):
    copied = 0

    def __getitem__(self, key):
        if isinstance(key, slice):
            size = len(range(*key.indices(len(self))))
            if size > 1024:
                self.copied += size
        return super().__getitem__(key)


expected = ['let', 'x', '=', ';', '@Test', 'func', 'real', '(', ')', '{', '}']
payload = "ordinary π🚋 " * 10000
for hashes, quote in (("", '"'), ("", '"""'), ("#", '"'), ("##", '"""'), ("##", "/")):
    closer = quote + hashes
    opener = hashes + quote
    for slash_count in range(1, 7):
        # Matching raw escape always escapes; ordinary slash parity matters.
        escaped = bool(hashes) or slash_count % 2 == 1
        suffix = "@Test fake" + closer if escaped else ""
        source = ObservedLiteral("let x = " + opener + payload + chr(92) * slash_count
                                 + hashes + closer + suffix + "; @Test func real() {}")
        assert list(swift_tokens(source)) == expected, (hashes, quote, slash_count)
        assert source.copied == 0, (hashes, quote, slash_count, source.copied)

assert suite_matcher(r"^ExampleTests\.V[^/]+Tests/")("VersionTests") is not None
assert suite_matcher(r"^ExampleTests\.V[^/]+Tests/")("OtherTests") is None
assert suite_matcher(r"^ExampleTests\.(VersionTests|OtherTests)/")("OtherTests") is not None
with TemporaryDirectory() as temp:
    root = Path(temp)
    files = {
        "Primary.swift": "struct FooTests { @Test func works() { checkShared() } }",
        "Extension.swift": "extension FooTests { @Test func more() {} }",
        "Support.swift": "extension FooTests { func helper() {} }",
        "Shared.swift": "func checkShared() { _ = constants }\nstruct OtherTests { @Test func other() {} }",
        "Constants.swift": "let constants = 1\nstruct Unrelated { @Test func other() {} }",
        "Unrelated.swift": "struct Ignore { @Test func ignore() {} }",
        "Excluded/Phantom.swift": "struct FooTests { @Test func phantom() {} }",
        "LooksLikeSwift.swift": 'struct Extra { @Test func ignore() { _ = #"extension FooTests {}"# } }',
    }
    path = root / "CustomTests"
    for name, source in files.items():
        destination = path / name
        destination.parent.mkdir(parents=True, exist_ok=True)
        destination.write_text(source, encoding="utf-8")
    targets = [
        {"type": "test", "name": "ExampleTests", "path": "CustomTests", "exclude": ["Excluded"]},
        {"type": "test", "name": "NoChecks", "exclude": []},
    ]
    valid = LeanCheck("ffi", r"^ExampleTests\.FooTests/", "ExampleTests")
    assert resolve(root, targets, [valid]) == {
        "ExampleTests": ["Constants.swift", "Extension.swift", "Primary.swift", "Shared.swift", "Support.swift"],
    }
    absent = LeanCheck("ffi", r"^ExampleTests\.Missing/", "ExampleTests")
    try:
        resolve(root, targets, [absent])
    except ValueError as exc:
        assert "No Swift suite matches" in str(exc)
    else:
        raise AssertionError("Missing suite was accepted")
    (root / "Scripts").mkdir()
    (root / "Scripts/swift_test.sh").write_text(
        "printf '%s\\n' 'ExampleTests.FooTests/works()'\n", encoding="utf-8")
    assert verify_discovered_filters([valid], args=["--skip-build"], repo_root=root, env=env)
    assert not verify_discovered_filters([valid, absent], args=["--skip-build"], repo_root=root, env=env)
# A truly empty plain extension neither supplies a declaration nor makes a
# sibling extension's unmatched tests required. Empty conformance/where
# clauses and non-empty conditional helpers remain conservative.
for empty in ("extension FooTests {}", "extension FooTests { /* no members */ }"):
    source = scan(empty)
    assert "FooTests" not in source.suites
    assert "FooTests" not in source.declarations
    assert "FooTests" not in source.extensions
for nonempty in (
    "extension FooTests: Marker {}",
    "extension FooTests where T == Int {}",
    "extension FooTests { #if ENABLED\nfunc helper() {}\n#endif }",
    "extension FooTests { func helper() {} }",
):
    assert scan(nonempty).extensions["FooTests"].required

with TemporaryDirectory() as temp:
    root = Path(temp)
    path = root / "Tests/ExampleTests"
    path.mkdir(parents=True)
    files = {
        "Primary.swift": "struct FooTests { @Test func works() {} }",
        "Unmatched.swift": "extension FooTests {}\nextension FooTests { @Test func other() {} }",
        "Unrelated.swift": "extension FooTests {}\nstruct BarTests { @Test func bar() {} }",
        "Conformance.swift": "extension FooTests: Marker {}\nstruct Other { @Test func test() {} }",
        "Conditional.swift": "extension FooTests { #if ENABLED\nfunc helper() {}\n#endif }",
    }
    for name, source in files.items():
        (path / name).write_text(source, encoding="utf-8")
    targets = [{"type": "test", "name": "ExampleTests", "exclude": []}]
    narrow = LeanCheck("ffi", r"^ExampleTests\.FooTests/works", "ExampleTests")
    whole = LeanCheck("ffi", r"^ExampleTests\.FooTests/", "ExampleTests")
    expected = {"Primary.swift", "Conformance.swift", "Conditional.swift"}
    assert set(resolve(root, targets, [narrow])["ExampleTests"]) == expected
    assert set(resolve(root, targets, [whole])["ExampleTests"]) == expected | {"Unmatched.swift"}

# Keep conservative dependencies from all text, but stream unique identifiers
# without first materializing every repeated regex match.
import resolve_ci_test_sources as selector_module
from unittest.mock import patch


class ObservedIdentifierPattern:
    def __init__(self, pattern):
        self.pattern = pattern
        self.finditer_calls = 0
        self.findall_calls = 0

    def finditer(self, source):
        self.finditer_calls += 1
        return self.pattern.finditer(source)

    def findall(self, source):
        self.findall_calls += 1
        return self.pattern.findall(source)


source = 'struct FooTests { @Test func works() { let x = "literalHelper repeated repeated" } } // commentHelper repeated'
expected = set(selector_module.IDENTIFIER.findall(source))
observed = ObservedIdentifierPattern(selector_module.IDENTIFIER)
with patch.object(selector_module, "IDENTIFIER", observed):
    info = scan(source)
assert info.identifiers == expected
assert {"literalHelper", "commentHelper", "repeated"} <= info.identifiers
assert observed.findall_calls == 0 and observed.finditer_calls == 1

# The scan's top-level declaration walk should not copy the entire token
# list just to look ahead by one. Trailing declarations have no name; final
# braces only affect the finished local depth counter.
class ObservedTokens(list):
    full_prefix_copies = 0

    def __getitem__(self, index):
        if isinstance(index, slice) and index.start is None and index.stop == -1:
            ObservedTokens.full_prefix_copies += 1
        return super().__getitem__(index)

with patch.object(selector_module, "list", ObservedTokens, create=True):
    for source in ("", "struct", "func", "extension", "{", "}", "}{"):
        info = scan(source)
        assert not info.declarations and not info.suites and not info.methods, source
    for source in ("struct A", "struct A {", "struct A {}", "struct A {} struct",
                   "struct A { class", "struct A } extension", "struct A {} { } } func"):
        info = scan(source)
        assert info.declarations == info.suites == info.primary_suites == {"A"}, source
    info = scan("struct A {} { } } func b")
    assert info.declarations == {"A", "b"} and info.suites == {"A"}
    for tail, required in (("}", False), ("", True), ("} extension", False), ("} class", False)):
        info = scan("extension A { @Test func a() {} " + tail)
        assert info.methods == {"a"} and info.extensions["A"].methods == {"a"}
        assert info.extensions["A"].required is required, tail
    assert ObservedTokens.full_prefix_copies == 0, ObservedTokens.full_prefix_copies

# Locate annotation positions with strictly advancing list searches; retain
# exact lookahead results for trailing, malformed, nested and XCTest tokens.
class ObservedAnnotations(list):
    def __init__(self, values):
        super().__init__(values)
        self.starts = []

    def index(self, value, start=0):
        assert value == "@Test"
        self.starts.append(start)
        return super().index(value, start)

for tokens, expected in (
    ([], (set(), True)),
    (["@Test"], (set(), False)),
    (["@Test", "func", "real", "(", ")"], ({1}, True)),
    (["x", "@Test", "(", "name", ")", "func", "first", "(", ")",
      "@Test", "func", "second", "(", ")"], ({5, 10}, True)),
    (["@Test", "(", "[", "x", "]", ")", "func", "ok", "(", ")", "@Test"], ({6}, False)),
    (["@Test", "(", "[", ")", "]", "func", "bad", "(", ")"], (set(), False)),
    (["@Test", "(", "@Test", ")", "func", "nested", "(", ")"], ({4}, False)),
    (["@Test", "var", "bad", "@Test", "func", "ok", "(", ")"], ({4}, False)),
    (["XCTestCase", "@Test", "func", "test", "(", ")"], ({2}, False)),
):
    observed_tokens = ObservedAnnotations(tokens)
    assert selector_module.test_method_declarations(observed_tokens) == expected, tokens
    assert observed_tokens.starts == [0] + [i + 1 for i, token in enumerate(tokens) if token == "@Test"], observed_tokens.starts

# A method filter keeps the primary suite and only matching extensions, while
# retaining test-free or referenced helper extensions and conservative fallbacks.
with TemporaryDirectory() as temp:
    root = Path(temp)
    path = root / "Tests/ExampleTests"
    path.mkdir(parents=True)
    files = {
        "Primary.swift": "@Suite(.runtimeIsolation(.gcOnly)) struct FooTests { @Test func works() { helperInMixedExtension() } }",
        # A constrained extension in a mixed test file is referenced through
        # its factory, not through the owner named in the extension.
        "TraitSupport.swift": """enum ResetScope { case gcOnly }
            struct Isolation: SuiteTrait {}
            extension SuiteTrait where Self == Isolation {
                static func runtimeIsolation(_ scope: ResetScope) -> Isolation { Isolation() }
            }
            struct TraitTests { @Test func unrelated() {} }""",
        "More.swift": "extension FooTests { @Test(arguments: [1, 2]) func moreCases(_ n: Int) {} }",
        "Other.swift": 'extension FooTests { @Test("moreCases") func other() {} }',
        "Wildcard.swift": "extension FooTests { @Test func testExample() {} }",
        "Helpers.swift": "extension FooTests { func support() {} }",
        "Mixed.swift": "extension FooTests { @Test func ignored() {} func helperInMixedExtension() { _ = sharedValue } }",
        "Dependency.swift": "let sharedValue = 1\nstruct Unrelated { @Test func other() {} }",
        "MixedTestFree.swift": "extension FooTests { func supporting() {} }\nstruct BarTests { @Test func bar() {} }",
        "Conformance.swift": "extension FooTests: Marker { @Test func implementsProtocol() {} }",
        "Unfamiliar.swift": "extension FooTests { @Test var unsupported: Int { 1 } }",
        "Unrelated.swift": 'struct Ignore { @Test func ignore() { _ = #"@Test func works()"# } }',
    }
    for name, source in files.items():
        (path / name).write_text(source, encoding="utf-8")
    targets = [{"type": "test", "name": "ExampleTests", "exclude": []}]
    def selection_for(*filters):
        return set(resolve(root, targets, [LeanCheck("ffi", f, "ExampleTests") for f in filters])["ExampleTests"])
    # Because works() invokes the named helper in a mixed extension, that file
    # and its unrelated sharedValue provider are pulled in by the closure.
    expected = {"Primary.swift", "Helpers.swift", "Mixed.swift", "Dependency.swift",
                "MixedTestFree.swift", "Conformance.swift", "Unfamiliar.swift", "TraitSupport.swift"}
    assert selection_for(r"^ExampleTests\.FooTests/works") == expected
    assert selection_for(r"^ExampleTests\.FooTests/(works|more)") == expected | {"More.swift"}
    assert selection_for(r"^ExampleTests\.FooTests/test.*") == expected | {"Wildcard.swift"}
    assert selection_for(r"^ExampleTests\.FooTests/works", r"^ExampleTests\.FooTests/more.*") == expected | {"More.swift"}
    # Signature-dependent regexes and unknown methods remain conservative.
    whole_suite = expected | {"More.swift", "Other.swift", "Wildcard.swift"}
    assert selection_for(r"^ExampleTests\.FooTests/works\(\)$") == whole_suite
    assert selection_for(r"^ExampleTests\.FooTests/missing") == whole_suite
    assert selection_for(r"^ExampleTests\.(FooTests|BarTests)/") == whole_suite
    assert selection_for(r"^ExampleTests\.FooTests/works", r"^ExampleTests\.FooTests/") == whole_suite

# Reusing scans never reuses path selection or relies on mtime/size.
with TemporaryDirectory() as temp:
    root = Path(temp)
    path = root / "Tests/ExampleTests"
    path.mkdir(parents=True)
    targets = [{"type": "test", "name": "ExampleTests", "exclude": []}]
    first = LeanCheck("ffi", r"^ExampleTests\.FooTests/work", "ExampleTests")
    second = LeanCheck("ffi", r"^ExampleTests\.FooTests/more", "ExampleTests")
    primary = path / "Primary.swift"
    primary.write_text("struct FooTests { @Test func works() {} }", encoding="utf-8")
    extension = path / "Extension.swift"
    extension.write_text("extension FooTests { @Test func more() {} }", encoding="utf-8")
    cache = SourceScanCache(maxsize=8)
    assert resolve(root, targets, [first], source_cache=cache) == resolve(root, targets, [first])
    assert cache.cache_info().misses == 2
    assert resolve(root, targets, [second], source_cache=cache) == resolve(root, targets, [second])
    assert cache.cache_info().hits == 2
    # Change a method while keeping the same byte length and mtime.
    old = extension.stat()
    extension.write_text("extension FooTests { @Test func work() {} }", encoding="utf-8")
    os.utime(extension, ns=(old.st_atime_ns, old.st_mtime_ns))
    assert extension.stat().st_size == old.st_size
    assert resolve(root, targets, [first], source_cache=cache) == resolve(root, targets, [first]) == {
        "ExampleTests": ["Extension.swift", "Primary.swift"],
    }
    assert cache.cache_info().misses == 3
    extension.rename(path / "Renamed.swift")
    assert resolve(root, targets, [second], source_cache=cache) == resolve(root, targets, [second])
    (path / "Renamed.swift").unlink()
    assert resolve(root, targets, [first], source_cache=cache) == resolve(root, targets, [first])
    assert cache.cache_info().misses == 3
    # Cache entries cannot freeze discovery of a new helper or its dependents.
    primary.write_text("struct FooTests { @Test func works() { helper() } }", encoding="utf-8")
    (path / "Helper.swift").write_text("struct SharedTests { @Test func other() {} }\nfunc helper() {}", encoding="utf-8")
    assert resolve(root, targets, [first], source_cache=cache) == {
        "ExampleTests": ["Helper.swift", "Primary.swift"],
    }
    assert cache.cache_info().misses == 5

print(f"Selected paths and targets verified for {len(registered)} FFI entries ({len(checks)} unique filters)")
PY
