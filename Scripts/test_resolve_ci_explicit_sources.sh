#!/usr/bin/env bash
# SwiftPM target layout defines eligible Swift sources before lexical selection.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
python3 -B - <<'PY'
from pathlib import Path
import errno
import os
import sys
from tempfile import TemporaryDirectory
from unittest.mock import patch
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
    # Eligible nested directory read errors must not silently drop source
    # files. Inject scandir itself so privileged CI gets the same coverage.
    real_scandir = os.scandir
    def deny(directory):
        def scan(path):
            if Path(path) == directory:
                raise PermissionError(errno.EACCES, "injected source discovery denial", str(directory))
            return real_scandir(path)
        return scan
    failures = []
    for target_layout in (layout, explicit):
        with patch("os.scandir", side_effect=deny(target / "Helpers/Nested")):
            try:
                resolve(root, [target_layout], [check])
            except PermissionError as error:
                assert str(target / "Helpers/Nested") in str(error)
            else:
                failures.append(target_layout.get("sources", "implicit"))
    assert not failures, failures

    # Excluded resources are not eligible sources, so a read failure there
    # must not invalidate the otherwise complete selection.
    for path in ("Excluded", "Resources"):
        with patch("os.scandir", side_effect=deny(target / path)):
            assert resolve(root, [explicit], [check]) == {
                "ExampleTests": ["Helpers/Nested/Other.swift", "Helpers/Support.swift", "Included.swift"]}
        with patch("os.scandir", side_effect=deny(target / path)):
            assert resolve(root, [layout], [check]) == {
                "ExampleTests": ["Helpers/Nested/Other.swift", "Helpers/Support.swift",
                                 "Included.swift", "Unlisted.swift"]}

    # Preserve the original lexical path policy: hidden and regular file
    # symlink sources are found; nested directory symlinks are not followed.
    external = root / "External"
    external.mkdir()
    (external / "Outside.swift").write_text("func outside() {}")
    (target / "Alias.swift").symlink_to(external / "Outside.swift")
    (target / "Linked").symlink_to(external, target_is_directory=True)
    (target / ".Hidden.swift").write_text("func hidden() {}")
    assert resolve(root, [layout], [check]) == {
        "ExampleTests": [".Hidden.swift", "Alias.swift", "Helpers/Nested/Other.swift",
                         "Helpers/Support.swift", "Included.swift", "Unlisted.swift"]}
    assert resolve(root, [{**explicit, "sources": ["Included.swift", "Linked", "Alias.swift"]}], [check]) == {
        "ExampleTests": ["Alias.swift", "Included.swift", "Linked/Outside.swift"]}
print("SwiftPM explicit source paths and resources respected")
PY
