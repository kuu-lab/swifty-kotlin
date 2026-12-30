#!/usr/bin/env python3
"""Check the nightly backend stdlib isolation list against known producer routes.

This is a source consistency guard, not a Swift call-graph analysis. The
nightly debug bundle already warms TestStdlibCache; its consumers and scoped
partial stdlib fixtures (includeStdlib: false) are not fresh full producers.
"""
from __future__ import annotations

from collections import defaultdict
import os
from pathlib import Path
import re
import sys

from resolve_ci_test_sources import swift_tokens, test_method_declarations

ROOT = Path(__file__).resolve().parent.parent
ENTRY = re.compile(r"[A-Za-z_][A-Za-z_0-9]*(?:/[A-Za-z_][A-Za-z_0-9]*)?")
DIRECT_BUILDERS = (
    ("StdlibArtifactBuilder", ".", "build", "("),
    ("JVMOwnStdlibCache", ".", "shared", ".", "library", "("),
    ("JVMSequenceAuditStdlibCache", ".", "shared", ".", "library", "("),
)
# Reviewed direct helpers, not recursively propagated arbitrary call names.
# buildStdlibArtifact is the fresh Native producer in StdlibArtifactRegressionTests
# and ImportedInlineKIRRegressionTests. The JVM helpers call the above caches.
SHARED_HELPERS = {"buildStdlibArtifact"}
SUITE_HELPERS = {
    "JVMBackendTests": {
        "ownStdlibLibrary", "ownStdlibRuntime", "runRuntimeParity", "assertOwnStdlibOutput",
        "runSequenceAuditFixture", "repositoryStdlibRuntimeRegression",
    },
    "ParserStarConsumeCodegenTests": {"freshArtifact"},
    "SiblingLocalFunctionCaptureTests": {"compileAndRun"},
    "StdlibArtifactRegressionTests": {"bigDecimalZeroContext", "bigIntegerZeroContext"},
}


def closing(tokens: list[str], opening: int, end: str) -> int:
    """Find the balanced closing delimiter of a known source token."""
    depth = 1
    for i in range(opening + 1, len(tokens)):
        if tokens[i] == tokens[opening]:
            depth += 1
        elif tokens[i] == end:
            depth -= 1
            if not depth:
                return i
    raise ValueError(f"Unclosed {tokens[opening]} token")


def body_opening(tokens: list[str], start: int) -> int:
    i = start
    while i < len(tokens):
        token = tokens[i]
        if token in ("(", "["):
            i = closing(tokens, i, ")" if token == "(" else "]")
        elif token == "{":
            return i
        elif token in ("}", "@Test", "func"):
            break
        i += 1
    raise ValueError("Cannot find declaration body")


def test_bodies(source: str):
    """Map @Test declarations to their simple suite and body using shared tokens."""
    tokens = list(swift_tokens(source))
    methods, complete = test_method_declarations(tokens)
    if not complete or tokens.count("@Test") != len(methods):
        raise ValueError("Cannot identify all @Test declarations")
    if not methods:
        return
    owners = {}
    scope = []
    for i, token in enumerate(tokens):
        if (not scope and token in {"actor", "class", "enum", "extension", "struct"}
                and i + 1 < len(tokens) and tokens[i + 1].isidentifier()
                and tokens[i + 1] not in {"func", "var", "let"}):
            opening = body_opening(tokens, i + 2)
            # Qualified extensions and nested suites are not part of today's
            # simple Suite/method manifest contract; fail rather than guess.
            owners[opening] = None if tokens[i + 2] == "." else tokens[i + 1]
        if token == "{":
            scope.append(owners.get(i))
        elif token == "}":
            if not scope:
                raise ValueError("Unbalanced Swift declaration braces")
            scope.pop()
        if i in methods:
            if len(scope) != 1 or not scope[0]:
                raise ValueError(f"Cannot identify simple suite for {tokens[i + 1]}")
            opening = body_opening(tokens, i + 2)
            end = closing(tokens, opening, "}")
            yield scope[0], tokens[i + 1], tokens[opening + 1:end]


def has_tokens(tokens: list[str], pattern: tuple[str, ...]) -> bool:
    return any(tuple(tokens[i:i + len(pattern)]) == pattern for i, token in enumerate(tokens) if token == pattern[0])


def producer_reason(suite: str, tokens: list[str]) -> str | None:
    for pattern in DIRECT_BUILDERS:
        if has_tokens(tokens, pattern):
            return "".join(pattern[:-1])
    helpers = SHARED_HELPERS | SUITE_HELPERS.get(suite, set())
    for i, token in enumerate(tokens[:-1]):
        if token in helpers and tokens[i + 1] == "(":
            return token
        if token in {"CompilerOptions", "makeCompilationContext"} and tokens[i + 1] == "(":
            args = tokens[i + 2:closing(tokens, i + 1, ")")]
            # CompilerOptions defaults to the full stdlib, whereas the test
            # fixture helper defaults to no stdlib. A non-literal explicit
            # includeStdlib is conservative: it can select the full path.
            includes_stdlib = (token == "CompilerOptions" or has_tokens(args, ("includeStdlib", ":")))
            if (includes_stdlib and has_tokens(args, ("stdlibOnly", ":", "true"))
                    and not has_tokens(args, ("includeStdlib", ":", "false"))):
                return f"{token}(stdlibOnly: true)"
    return None


def inventory(root: Path) -> dict[str, tuple[Path, str | None]]:
    tests = {}
    target = root / "Tests/CompilerBackendTests"

    def fail_discovery(error):
        raise error

    for directory, subdirs, names in os.walk(target, onerror=fail_discovery):
        if Path(directory) == target:
            subdirs[:] = sorted(name for name in subdirs if name != "Fixtures")
        for name in sorted(names):
            if not name.endswith(".swift"):
                continue
            file = Path(directory) / name
            try:
                for suite, method, body in test_bodies(file.read_text(encoding="utf-8")):
                    test_name = f"{suite}/{method}"
                    if test_name in tests:
                        raise ValueError(f"Duplicate source test {test_name}")
                    tests[test_name] = (file.relative_to(root), producer_reason(suite, body))
            except ValueError as error:
                raise ValueError(f"{file.relative_to(root)}: {error}") from error
    if not tests:
        raise ValueError("No CompilerBackendTests source tests found")
    return tests


def validate(tests: dict[str, tuple[Path, str | None]], manifest: str):
    suites = defaultdict(set)
    for name in tests:
        suites[name.split("/")[0]].add(name)
    dedicated = set()
    errors = []
    for line, entry in enumerate(manifest.split("\n"), 1):
        if not entry or entry.startswith("#"):
            continue
        if not ENTRY.fullmatch(entry):
            errors.append(f"Line {line}: invalid isolation entry {entry!r}")
            continue
        matches = {entry} if entry in tests else suites.get(entry, set())
        if not matches:
            errors.append(f"Line {line}: isolation entry matches no test: {entry}")
        if dedicated & matches:
            errors.append(f"Line {line}: duplicate isolation selection: {entry}")
        dedicated.update(matches)
    for name, (path, reason) in sorted(tests.items()):
        if reason and name not in dedicated:
            errors.append(f"{path}: {name} uses {reason}; add it to nightly_backend_stdlib_tests.txt")
    return dedicated, errors


def main() -> int:
    try:
        tests = inventory(ROOT)
        manifest = (ROOT / "Scripts/nightly_backend_stdlib_tests.txt").read_bytes().decode("utf-8")
        dedicated, errors = validate(tests, manifest)
    except (OSError, ValueError) as error:
        print(f"error: {error}", file=sys.stderr)
        return 1
    if errors:
        print("\n".join(errors), file=sys.stderr)
        return 1
    print(f"Nightly backend stdlib isolation: {len(dedicated)} dedicated, {len(tests) - len(dedicated)} ordinary source tests")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
