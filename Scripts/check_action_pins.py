#!/usr/bin/env python3
"""Check repository layout and full-SHA pins for remote GitHub Actions."""

from pathlib import Path
import os
import re
import sys


ROOT = Path(__file__).resolve().parent.parent
GITHUB_DIR = ROOT / ".github"
# YAML plain and literally single-/double-quoted mapping keys are equivalent;
# literal ASCII separation spaces before the mapping colon are also valid.
USES_LINE = re.compile(r"""^\s*(?:-\s*)?(?:uses|'uses'|"uses")[ ]*:\s*(.*?)\s*(?:#.*)?$""")
FULL_SHA = re.compile(r"^[0-9a-fA-F]{40}$")


def check_lean_layout() -> list[str]:
    violations: list[str] = []
    old_checks = ROOT / "Scripts/lean_checks"
    if old_checks.exists() or old_checks.is_symlink():
        violations.append(
            f"{old_checks.relative_to(ROOT)} must not be recreated. "
            "Register Lean checks in Scripts/lean_checks.tsv instead."
        )

    old_tests = ROOT / "Sources/LeanParser/ParserProofs/Tests"
    if old_tests.exists() or old_tests.is_symlink():
        violations.append(
            f"{old_tests.relative_to(ROOT)} must not be recreated. "
            "Put Lean tests in Sources/LeanParser/TestSources/ParserProofs/Tests/ instead."
        )

    features = ROOT / "Sources/CompilerCore/Parser/LeanFeatures"
    for path in sorted(features.glob("LeanParser+*.swift")):
        violations.append(
            f"{path.relative_to(ROOT)} uses a retired filename. "
            "Add the implementation to the appropriate LeanFeatures*.swift domain file instead."
        )
    return violations


def check_swift_test_names() -> list[str]:
    violations = []
    tests = ROOT / "Tests"
    if not tests.is_dir():
        return violations

    excluded = {"Fixtures", "GoldenCases", "SharedFixtures"}
    discovery_errors = []

    def record_error(error):
        discovery_errors.append(f"Cannot enumerate Swift test names: {error}")

    def candidates():
        for directory, dirs, files in os.walk(tests, onerror=record_error, followlinks=False):
            # Every descendant of these lexical fixture directories was
            # already excluded by the filename policy.
            dirs[:] = [name for name in dirs if name not in excluded]
            for name in dirs + files:
                if os.path.normcase(name).endswith(".swift") and (
                    "LeanMigration" in name or "LeanParity" in name
                    or re.search(r"KUU-[0-9]+", name)
                ):
                    yield Path(directory) / name

    for path in sorted(candidates()):
        violations.append(
            f"{path.relative_to(ROOT)} uses a retired migration/ticket filename. "
            "Use a feature or domain name for Swift tests."
        )
    if discovery_errors:
        violations.extend(sorted(discovery_errors))
    return violations


def yaml_paths(extension: str) -> list[Path]:
    # Preserve the absent-directory fixture behavior but never silently
    # omit a subtree of an existing action directory on discovery failure.
    if not GITHUB_DIR.is_dir():
        return []

    def fail(error):
        raise error

    suffix = os.path.normcase(extension)
    return sorted(
        Path(directory) / name
        for directory, directories, files in os.walk(GITHUB_DIR, onerror=fail, followlinks=False)
        for name in directories + files if os.path.normcase(name).endswith(suffix)
    )


def main() -> int:
    layout_violations = check_lean_layout() + check_swift_test_names()
    if layout_violations:
        print("\n".join(layout_violations), file=sys.stderr)
        return 1

    violations: list[str] = []

    try:
        paths = yaml_paths(".yml") + yaml_paths(".yaml")
    except OSError as error:
        print(f"Cannot enumerate GitHub Actions files: {error}", file=sys.stderr)
        return 1

    for path in paths:
        for line_number, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
            match = USES_LINE.match(line)
            if match is None:
                continue

            reference = match.group(1).strip().strip("'\"")
            if reference.startswith("./"):
                continue

            action, separator, revision = reference.rpartition("@")
            if not separator or not action or not FULL_SHA.fullmatch(revision):
                relative_path = path.relative_to(ROOT)
                violations.append(
                    f"{relative_path}:{line_number}: remote uses must end in a full 40-character commit SHA: {reference}"
                )

    if violations:
        print("Unpinned remote GitHub Actions found:", file=sys.stderr)
        print("\n".join(violations), file=sys.stderr)
        return 1

    print("All remote GitHub Actions are pinned to full commit SHAs.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
