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
from resolve_ci_test_sources import ENV_KEY, REPO_ROOT, matches_suite, package_targets, resolve

registered = [check for check in parse_manifest() if check.scope == "ffi"]
checks = select_checks(registered, scope="ffi")
assert checks, "no FFI filters registered"
targets = package_targets(REPO_ROOT)
selection = json.loads(subprocess.check_output(["python3", "Scripts/resolve_ci_test_sources.py"]))
assert set(selection) == {check.module for check in checks}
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

env = os.environ.copy()
env[ENV_KEY] = json.dumps({**selection, "RuntimeTests": []})
filtered = json.loads(subprocess.check_output(["swift", "package", "dump-package"], env=env))
assert {target["name"]: target["sources"] for target in filtered["targets"]
        if target["type"] == "test"} == selection
assert all(any(target["name"] == name for target in filtered["targets"])
           for name in ("Runtime", "CompilerCore", "CompilerBackend", "KSwiftKCLI", "KSwiftLSPCLI", "LSPServer"))
assert any(product["name"] == "KotlinRuntime" for product in filtered["products"])

assert matches_suite(r"^ExampleTests\.V[^/]+Tests/", "VersionTests")
assert not matches_suite(r"^ExampleTests\.V[^/]+Tests/", "OtherTests")
assert matches_suite(r"^ExampleTests\.(VersionTests|OtherTests)/", "OtherTests")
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
print(f"Selected paths and targets verified for {len(registered)} FFI entries ({len(checks)} unique filters)")
PY
