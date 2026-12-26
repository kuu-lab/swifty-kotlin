#!/usr/bin/env bash
# SwiftPM target layout defines eligible Swift sources before lexical selection.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
python3 -B - <<'PY'
from pathlib import Path
import sys
from tempfile import TemporaryDirectory
sys.path.insert(0, "Scripts")
from check_lean import LeanCheck
from resolve_ci_test_sources import resolve

with TemporaryDirectory() as directory:
    root = Path(directory)
    target = root / "Tests/ExampleTests"
    for name, text in {
        "Included.swift": "struct Suite { @Test func test() {} }",
        "Helpers/Support.swift": "func helper() {}",
        "Helpers/Nested/Other.swift": "func other() {}",
        "Excluded/Helper.swift": "func excluded() {}",
        "Unlisted.swift": "struct Suite { @Test func unlisted() {} }",
        "Fixture.swift": "func fixtureOnly() {}",
        "Resources/Fixture.swift": "func anotherFixture() {}",
    }.items():
        path = target / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text)
    layout = {"type": "test", "name": "ExampleTests", "exclude": ["Excluded"],
              "resources": [{"path": "Resources"}, {"path": "Fixture.swift"}]}
    check = LeanCheck("ffi", r"^ExampleTests\.Suite/", "ExampleTests")
    assert resolve(root, [layout], [check]) == {
        "ExampleTests": ["Helpers/Nested/Other.swift", "Helpers/Support.swift",
                         "Included.swift", "Unlisted.swift"]}
    explicit = {**layout, "sources": ["Included.swift", "Helpers", "Excluded",
                                     "Fixture.swift", "Resources", "Helpers/Support.swift"]}
    assert resolve(root, [explicit], [check]) == {
        "ExampleTests": ["Helpers/Nested/Other.swift", "Helpers/Support.swift", "Included.swift"]}
    # A source outside the declared target cannot rescue the manifest.
    try:
        resolve(root, [{**explicit, "sources": ["Helpers"]}], [check])
    except ValueError as exc:
        assert "No Swift suite matches" in str(exc)
    else:
        raise AssertionError("unlisted test suite incorrectly selected")
print("SwiftPM explicit source paths and resources respected")
PY
