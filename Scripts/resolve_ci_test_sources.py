#!/usr/bin/env python3
"""Select whole Swift files for PR Lean FFI and optional Runtime ABI checks."""

from __future__ import annotations

import argparse
from collections import defaultdict, deque
from dataclasses import dataclass, field
from functools import lru_cache
import json
import os
from pathlib import Path
import re
import subprocess
import sys

from check_lean import DEFAULT_MANIFEST, MODULE_RE, REPO_ROOT, LeanCheck, parse_manifest, select_checks

ENV_KEY = "KSWIFTK_CI_TEST_SOURCES_JSON"
FOCUSED_ENV_KEY = "SWIFT_TEST_FOCUSED_SOURCES_JSON"
# Keep Runtime ABI parity separate from the Lean FFI manifest. Both checks
# share the same selected SwiftPM bundle and production objects.
RUNTIME_ABI_CHECKS = [
    LeanCheck("runtime-abi", r"^RuntimeTests\.ABIMismatchRuntimeExportParityTests/", "RuntimeTests"),
    LeanCheck("runtime-abi", r"^RuntimeTests\.ABIMismatchTests/", "RuntimeTests"),
]
RUNTIME_ABI_CI_PATHS = {
    "Package.swift", "Package.resolved", ".github/workflows/ci.yml",
    "Scripts/resolve_ci_test_sources.py", "Scripts/test_resolve_ci_test_sources.sh",
    "Scripts/build_swift_tests.sh", "Scripts/swift_test.sh", "Scripts/lib/common.sh",
    "Tests/RuntimeTests/RuntimeTestValueHelpers.swift",
    "Tests/RuntimeTests/RuntimeThrowableBoxTestHelpers.swift",
    "Tests/RuntimeTests/RuntimeIoFileSystemTests.swift",
    "Tests/RuntimeTests/RuntimeTestIsolationSupport.swift",
    # Additional source files now pulled into the same ABI test bundle.
    "Tests/RuntimeTests/RuntimeConstrainOnceSourceTests.swift",
    "Tests/RuntimeTests/RuntimeDispatcherTests.swift",
    "Tests/RuntimeTests/RuntimeFunctionDispatchAndAritySuites.swift",
    "Tests/RuntimeTests/RuntimeSequenceTests+BuilderAndAdvanced.swift",
    "Tests/RuntimeTests/RuntimeSequenceTests+DelegateRetry.swift",
    "Tests/RuntimeTests/RuntimeSequenceTests+GeneratorsAndBuilders.swift",
    "Tests/RuntimeTests/RuntimeSequenceTests.swift",
    "Tests/RuntimeTests/RuntimeSortedCollectionTests.swift",
}


def requires_runtime_abi_parity(paths: list[str]) -> bool:
    return any(
        path in RUNTIME_ABI_CI_PATHS
        or path.startswith(("Sources/RuntimeABI/", "Sources/Runtime/",
                            "Sources/RuntimeCAtomics/", "Sources/CSQLite/",
                            "Tests/RuntimeTests/ABIMismatch"))
        for path in paths
    )


BUNDLED_STDLIB_UNAFFECTED_PREFIXES = (
    "Tests/", "docs/", "Scripts/diff_cases/",
    "Sources/Runtime/", "Sources/LSPServer/", "Sources/KSwiftLSPCLI/",
)


def requires_bundled_stdlib_check(paths: list[str]) -> bool:
    return any(
        not (path.startswith(BUNDLED_STDLIB_UNAFFECTED_PREFIXES)
             or ("/" not in path and path.endswith(".md")))
        for path in paths
    )


def changed_paths(root: Path, base: str, fallback: str) -> list[str] | None:
    if not re.fullmatch(r"[0-9a-f]{40}", base) or base == "0" * 40:
        print(f"PR CI: comparison base unavailable; include {fallback}", file=sys.stderr)
        return None
    try:
        changed = subprocess.check_output(
            ["git", "diff", "--name-only", "-z", "--no-renames", base + "^{commit}", "HEAD", "--"],
            cwd=root,
        )
    except (OSError, subprocess.CalledProcessError):
        print(f"PR CI: comparison failed; include {fallback}", file=sys.stderr)
        return None
    return [os.fsdecode(path) for path in changed.split(b"\0") if path]


def runtime_abi_parity_for_comparison(root: Path, base: str) -> bool:
    """Fail closed on missing/invalid comparison; do not silently omit parity."""
    paths = changed_paths(root, base, "Runtime ABI parity")
    return paths is None or requires_runtime_abi_parity(paths)


def bundled_stdlib_check_for_comparison(root: Path, base: str) -> bool:
    paths = changed_paths(root, base, "the bundled stdlib check")
    return paths is None or requires_bundled_stdlib_check(paths)


TOKEN = re.compile(r'//[^\n]*|/\*|#*"""|#*"|#+/|@Test\b|\x60?[A-Za-z_]\w*\x60?|[{}:,\S]')
COMMENT_TOKEN = re.compile(r"/\*|\*/")
IDENTIFIER = re.compile(r"\b[A-Za-z_]\w*")
SUITE_PREFIX = re.compile(r"(?:\\.|\[(?:\\.|[^\]\\])*\]|[^/\[\\])*")
# Only these regexes are provably equivalent when evaluated against a bare
# method name instead of the complete Swift test ID (which includes a signature).
METHOD_NAME_PREFIX = r"[A-Za-z_][A-Za-z0-9_]*(?:\.\*)?"
SAFE_METHOD_PREFIX = re.compile(
    rf"(?:{METHOD_NAME_PREFIX}|\((?:\?:)?{METHOD_NAME_PREFIX}(?:\|{METHOD_NAME_PREFIX})*\))"
)
TYPE_DECLARATIONS = {"actor", "class", "enum", "extension", "protocol", "struct"}
HELPER_DECLARATIONS = {"func", "let", "typealias", "var"}


@dataclass
class SuiteExtension:
    methods: set[str] = field(default_factory=set)
    helpers: set[str] = field(default_factory=set)
    # Test-free, ambiguous, nested, or conformance extensions must remain in
    # the bundle even when no directly declared test matches the filter.
    required: bool = False


@dataclass
class SwiftSource:
    identifiers: set[str]
    declarations: set[str]
    suites: set[str]
    has_test: bool
    primary_suites: set[str]
    extensions: dict[str, SuiteExtension]
    methods: set[str]
    methods_complete: bool


def swift_tokens(source: str):
    """Skip comments and literals; scan only token shapes needed for selection."""
    pos = 0
    # Continue the regex iterator through ordinary tokens and line comments.
    # Restart only when a manually skipped block comment or literal moves pos.
    while True:
        for match in TOKEN.finditer(source, pos):
            token = match.group()
            pos = match.end()
            if token[0] not in ('/', '#', '"', '`') and token[-1] != '`':
                yield token
                continue
            if token.startswith("//"):
                continue
            if token == "/*":
                depth = 1
                while depth and (end := COMMENT_TOKEN.search(source, pos)):
                    depth += 1 if end.group() == "/*" else -1
                    pos = end.end()
                if depth:
                    return
                break
            delimiter = token.lstrip("#")
            if delimiter in ('"', '"""', "/") and (delimiter != "/" or token.startswith("#")):
                hashes = "#" * (len(token) - len(delimiter))
                close = delimiter + hashes
                escape = "\\" + hashes
                # Escapes using the matching raw-string delimiter cannot terminate
                # the literal. Ignore string contents for declaration detection.
                while (end := source.find(close, pos)) >= 0:
                    if source.endswith(escape, pos, end):
                        backslashes = 0
                        if not hashes:
                            cursor = end - len(escape) - 1
                            while cursor >= pos and source[cursor] == "\\":
                                backslashes += 1
                                cursor -= 1
                        if hashes or backslashes % 2 == 0:
                            pos = end + 1
                            continue
                    pos = end + len(close)
                    break
                else:
                    return
                break
            yield token.strip("`")
        else:
            return


def test_method_declarations(tokens: list[str]) -> tuple[set[int], bool]:
    """Find function declaration tokens following @Test, ignoring attributes.

    The scanner is deliberately not a Swift parser. If a test annotation has
    an unfamiliar shape (or the source uses XCTest), callers retain the whole
    matching suite rather than guessing and dropping coverage.
    """
    methods: set[int] = set()
    complete = "XCTestCase" not in tokens
    index = -1
    while True:
        try:
            index = tokens.index("@Test", index + 1)
        except ValueError:
            break
        nesting: list[str] = []
        found = False
        for i in range(index + 1, len(tokens) - 1):
            token = tokens[i]
            if token in ("(", "[", "{"):
                nesting.append(token)
                continue
            if token in (")", "]", "}"):
                if not nesting:
                    break
                if {"(": ")", "[": "]", "{": "}"}[nesting[-1]] != token:
                    break
                nesting.pop()
                continue
            if nesting:
                continue
            if token == "func" and tokens[i + 1].isidentifier():
                methods.add(i)
                found = True
                break
            if token == "@Test" or token in {"let", "var", "struct", "enum", "actor", "extension", "protocol", "typealias"}:
                # Unknown declaration between @Test and the function.
                break
        if not found:
            complete = False
    return methods, complete


def scan(source: str) -> SwiftSource:
    return scan_tokens(source, list(swift_tokens(source)))


def scan_tokens(source: str, tokens: list[str]) -> SwiftSource:
    # Include text identifiers for dependency resolution too. This is
    # conservative for comments, but catches helpers in interpolated strings.
    identifiers = {match[0] for match in IDENTIFIER.finditer(source)}
    declarations: set[str] = set()
    suites: set[str] = set()
    primary_suites: set[str] = set()
    extensions: dict[str, SuiteExtension] = defaultdict(SuiteExtension)
    test_declarations, methods_complete = test_method_declarations(tokens)
    has_test = "@Test" in tokens or "XCTestCase" in tokens
    depth = 0
    for i, token in enumerate(tokens):
        if token == "{":
            depth += 1
        elif token == "}":
            depth = max(0, depth - 1)
        elif token in TYPE_DECLARATIONS or (depth == 0 and token in HELPER_DECLARATIONS):
            if i + 1 == len(tokens):
                continue
            name = tokens[i + 1]
            if not name.isidentifier():
                continue
            if token in TYPE_DECLARATIONS and (token != "class" or name not in ("func", "var", "let")):
                # A plain, top-level, empty extension has no members or
                # conformance. Do not make a sibling test extension required
                # just because a removed test left an empty block behind.
                # Qualified/conformance/where clauses and conditional or helper
                # declarations have additional tokens and remain conservative.
                if token == "extension" and depth == 0 and tokens[i + 2:i + 4] == ["{", "}"]:
                    continue
                # Include qualified/namespace-nested suite names conservatively.
                suites.add(name)
                if token != "extension":
                    primary_suites.add(name)
                if depth == 0:
                    declarations.add(name)
                if token != "extension" or depth != 0:
                    continue
                info = extensions[name]
                # Qualified/generic/conformance extensions can supply implicit
                # dependencies. Only prune plain same-target extensions.
                opening = next((j for j in range(i + 2, len(tokens)) if tokens[j] in ("{", "}")), None)
                if opening is None or tokens[opening] != "{":
                    info.required = True
                    continue
                if tokens[i + 2:opening]:
                    info.required = True
                body_depth = 0
                local_methods: set[str] = set()
                direct_test_declarations = 0
                annotations = 0
                for j in range(opening + 1, len(tokens)):
                    member = tokens[j]
                    if member == "@Test":
                        annotations += 1
                    if member == "{":
                        body_depth += 1
                        continue
                    if member == "}":
                        if body_depth == 0:
                            break
                        body_depth -= 1
                        continue
                    if body_depth:
                        continue
                    if j in test_declarations:
                        local_methods.add(tokens[j + 1])
                        direct_test_declarations += 1
                        continue
                    if member in TYPE_DECLARATIONS | HELPER_DECLARATIONS:
                        helper = tokens[j + 1] if j + 1 < len(tokens) else ""
                        if member == "class" and helper in ("func", "var", "let"):
                            continue
                        if helper.isidentifier():
                            info.helpers.add(helper)
                        else:
                            info.required = True
                    elif member in ("init", "deinit", "subscript"):
                        # These may be used without a named member reference.
                        info.required = True
                else:
                    info.required = True
                info.methods.update(local_methods)
                if not local_methods or direct_test_declarations != annotations:
                    info.required = True
            elif depth == 0 and token in HELPER_DECLARATIONS:
                declarations.add(name)
    return SwiftSource(
        identifiers, declarations, suites, has_test, primary_suites, dict(extensions),
        {tokens[i + 1] for i in test_declarations}, methods_complete,
    )


def split_filter(test_filter: str) -> tuple[str, str]:
    prefix = MODULE_RE.match(test_filter)
    if prefix is None:
        raise ValueError(f"Cannot extract module from {test_filter!r}")
    # A slash inside a character class (e.g. [^/]+) is not a separator.
    suffix = test_filter[prefix.end():]
    parts = SUITE_PREFIX.match(suffix)
    return parts.group(), suffix[parts.end():]


def suite_matcher(test_filter: str):
    """Compile the suite predicate once for all candidates of one filter."""
    suite, remainder = split_filter(test_filter)
    pattern = re.compile(suite)
    return pattern.fullmatch if remainder.startswith("/") else pattern.match


class SourceScanCache:
    """Bounded, opt-in cache for an in-process series of snapshot checks.

    Keys are the complete decoded source, not paths or timestamps. Every
    resolve still reads each current file and reruns selection/dependency
    closure; only the pure source scan is reused. Instances are independent
    and never persisted across invocations.
    """

    def __init__(self, maxsize: int = 1024):
        self._scan = lru_cache(maxsize=maxsize)(scan)

    def scan(self, source: str) -> SwiftSource:
        return self._scan(source)

    def cache_info(self):
        return self._scan.cache_info()


def method_pattern(test_filter: str) -> re.Pattern[str] | None:
    """Return a method-name prefix regex only for safe method filters.

    Swift discovery names may include argument labels and parentheses. If the
    filter depends on a signature rather than a name prefix, use whole-suite
    selection. The manifest uses name prefixes, alternatives, and wildcards.
    """
    _, remainder = split_filter(test_filter)
    if not remainder.startswith("/") or len(remainder) == 1:
        return None
    pattern = remainder[1:]
    if any(fragment in pattern for fragment in ("/", r"\(", r"\)", "$")) or re.search(r"\(\?(?!:)", pattern):
        return None
    compiled = re.compile(pattern)
    return compiled if SAFE_METHOD_PREFIX.fullmatch(pattern) else None


FOCUSED_FILTER = re.compile(r"\^([A-Za-z_][A-Za-z0-9_]*)\\\.([A-Za-z_][A-Za-z0-9_]*)/(.*)")


def focused_check(filter_: str) -> tuple[LeanCheck, str, re.Pattern[str] | None]:
    match = FOCUSED_FILTER.fullmatch(filter_)
    if match is None:
        raise ValueError("Focused tests require ^Module\\.Suite/ followed by optional literal method prefixes")
    module, suite, suffix = match.groups()
    pattern = method_pattern(filter_)
    if suffix and pattern is None:
        raise ValueError("Focused tests require a literal method prefix or simple grouped prefixes")
    return LeanCheck("ffi", filter_, module), suite, pattern


def focused_test_owners(tokens: list[str]) -> tuple[set[str], set[tuple[str, str, bool]]]:
    """Independently map direct test declarations to their lexical owner.

    Do not use SwiftSource.suites/methods to validate a narrowed source set:
    a file can contain multiple suites. Qualified/nested tests and extensions
    of aliases are rejected rather than guessing their Swift Testing IDs.
    """
    methods, complete = test_method_declarations(tokens)
    if not complete or tokens.count("@Test") != len(methods):
        raise ValueError("Focused tests cannot identify all @Test declarations")
    owners = {}
    primary = set()
    tests = set()
    scope = []
    for i, token in enumerate(tokens):
        if (not scope and token in TYPE_DECLARATIONS and i + 1 < len(tokens)
                and tokens[i + 1].isidentifier() and tokens[i + 1] not in ("func", "var", "let")):
            name = tokens[i + 1]
            opening = next((j for j in range(i + 2, len(tokens)) if tokens[j] in ("{", "}")), None)
            if opening is not None and tokens[opening] == "{":
                extension = token == "extension"
                owners[opening] = None if extension and tokens[i + 2] == "." else (name, extension)
                if not extension:
                    primary.add(name)
        if token == "{":
            scope.append(owners.get(i))
        elif token == "}":
            if not scope:
                raise ValueError("Focused tests cannot identify balanced declaration scopes")
            scope.pop()
        if i in methods:
            # A module-level test has no Suite/ prefix and cannot match this
            # exact-suite filter. It is not an ambiguous nested method.
            if not scope:
                continue
            if len(scope) != 1 or scope[0] is None:
                raise ValueError(f"Focused tests cannot identify simple suite of {tokens[i + 1]}")
            name, extension = scope[0]
            row = (name, tokens[i + 1], extension)
            if row in tests:
                raise ValueError(f"Focused tests cannot distinguish duplicate method {name}/{tokens[i + 1]}")
            tests.add(row)
    return primary, tests


def resolve(
    root: Path, targets: list[dict], checks: list[LeanCheck], *,
    source_cache: SourceScanCache | None = None,
    focused: bool = False,
) -> dict[str, list[str]]:
    if focused:
        if len(checks) != 1:
            raise ValueError("Focused tests require exactly one filter")
        focused_check_, focused_suite, focused_pattern = focused_check(checks[0].test_filter)
        if focused_check_.module != checks[0].module:
            raise ValueError("Focused test filter does not match its module")
    filters_by_target = defaultdict(list)
    for check in checks:
        filters_by_target[check.module].append(check.test_filter)

    target_by_name = {target["name"]: target for target in targets if target["type"] == "test"}
    missing = filters_by_target.keys() - target_by_name.keys()
    if missing:
        kind = "focused" if focused else "FFI"
        raise ValueError(f"Unknown {kind} test targets: {', '.join(sorted(missing))}")
    result = {}
    for module, filters in sorted(filters_by_target.items()):
        target = target_by_name[module]
        target_path = root / (target.get("path") or f"Tests/{module}")
        excluded = [target_path / p for p in target["exclude"]]
        excluded += [target_path / resource["path"] for resource in target.get("resources", [])]
        declared_sources = target.get("sources")
        locations = [target_path] if declared_sources is None else [
            target_path / p for p in declared_sources
        ]
        def excluded_path(path):
            return any(p == path or p in path.parents for p in excluded)

        def fail_discovery(error):
            raise error

        files = set()
        for location in locations:
            if excluded_path(location):
                continue
            if not location.is_dir():
                files.add(location)
                continue
            # Path.rglob can silently omit unreadable subdirectories.
            # Only eligible source directories need to be enumerated.
            for directory, dirnames, filenames in os.walk(location, onerror=fail_discovery):
                directory = Path(directory)
                dirnames[:] = [name for name in dirnames if not excluded_path(directory / name)]
                files.update(directory / name for name in filenames if name.endswith(".swift"))
        sources = {}
        primary_owners = set()
        focused_inventory = {}
        scan_source = source_cache.scan if source_cache is not None else scan
        for path in sorted(files):
            if (path.suffix == ".swift" and path.is_file()
                    and not excluded_path(path)):
                source = path.read_text(encoding="utf-8")
                # Both focused scanners already use the same pure lexer. Share
                # only its tokens, not the independently computed suite/owner
                # inventory, so the coverage check remains independent.
                if focused:
                    tokens = list(swift_tokens(source))
                    sources[path] = (scan_tokens(source, tokens) if source_cache is None
                                     else scan_source(source))
                    try:
                        primary, tests = focused_test_owners(tokens)
                    except ValueError as error:
                        raise ValueError(f"{path}: {error}") from error
                    primary_owners.update(primary)
                    for suite, method, extension in sorted(tests):
                        if (suite, method) in focused_inventory:
                            raise ValueError(f"Focused tests cannot distinguish duplicate method {suite}/{method}")
                        focused_inventory[suite, method] = (path, extension)
                else:
                    sources[path] = scan_source(source)
        if focused:
            for (suite, _), (path, extension) in focused_inventory.items():
                if extension and suite not in primary_owners:
                    raise ValueError(f"{path}: Focused tests cannot identify declaration owner of extension {suite}")
            expected = {path for (suite, method), (path, _) in focused_inventory.items()
                        if suite == focused_suite and (focused_pattern is None or focused_pattern.match(method))}
            if not expected:
                raise ValueError(f"No Swift tests match focused filter {filters[0]!r}")
        selected = {path for path, src in sources.items() if not src.has_test}
        suites = defaultdict(set)
        for path, src in sources.items():
            for name in src.suites:
                suites[name].add(path)
        pruned_extensions: set[tuple[str, Path]] = set()
        for test_filter in filters:
            # No suite candidates means the same "no suite matches" error
            # as before; otherwise parse/compile the fixed filter just once.
            match_suite = suite_matcher(test_filter) if suites else None
            matches = [name for name in suites if match_suite(name) is not None]
            if not matches:
                raise ValueError(f"No Swift suite matches FFI filter {test_filter!r} in {target_path}")
            pattern = method_pattern(test_filter)
            for name in matches:
                providers = suites[name]
                if pattern is None or not any(
                    pattern.match(method) for path in providers for method in sources[path].methods
                ):
                    # No confidently discovered method, or a whole-suite filter:
                    # preserve the old conservative behavior. Actual test-list
                    # validation will still reject an invalid manifest filter.
                    selected.update(providers)
                    continue
                for path in providers:
                    src = sources[path]
                    info = src.extensions.get(name)
                    if (name in src.primary_suites or info is None or info.required
                        or not src.methods_complete or any(pattern.match(method) for method in info.methods)):
                        selected.add(path)
                    else:
                        pruned_extensions.add((name, path))

        if focused:
            # A reference to a suite type should not select every unrelated test
            # extension of that type. Retain unknown/conformance/test-free
            # extensions, and expose named helper declarations to the closure.
            pruned_extensions.update(
                (name, path) for path, src in sources.items() for name, info in src.extensions.items()
                if name != focused_suite and name not in src.primary_suites
                and src.methods_complete and not info.required
            )

        definitions = defaultdict(set)
        for path, src in sources.items():
            for name in src.declarations:
                if (name, path) not in pruned_extensions or path in selected:
                    definitions[name].add(path)
                else:
                    # Referencing the suite type itself must not re-select every
                    # extension holding tests. A named helper in such an
                    # extension is still a provider, so a real reference will
                    # pull that file and its dependency closure back in.
                    for helper in src.extensions[name].helpers:
                        definitions[helper].add(path)
            # Required extensions in mixed test files can also provide
            # implicitly resolved members (e.g. a constrained SuiteTrait
            # factory). CI and focused use sites may never name the owner.
            for info in src.extensions.values():
                if info.required:
                    for helper in info.helpers:
                        definitions[helper].add(path)

        # Pull in the same-target dependency closure of package-scope types,
        # extensions, functions, and constants in otherwise unrelated test files.
        # Ambiguous symbol names select all providers, not an arbitrary first.
        queue = deque(selected)
        seen = set()
        while queue:
            path = queue.popleft()
            pending = sources[path].identifiers - seen
            seen.update(pending)
            for name in pending:
                for dependency in definitions.get(name, ()):
                    if dependency not in selected:
                        selected.add(dependency)
                        queue.append(dependency)
        if focused and not expected <= selected:
            raise ValueError(f"Focused selection omitted matching test sources: {', '.join(str(p) for p in sorted(expected - selected))}")
        if not selected:
            raise ValueError(f"No test sources selected for {module}")
        result[module] = sorted(path.relative_to(target_path).as_posix() for path in selected)
        label = "Focused tests" if focused else "PR CI"
        print(f"{label} {module}: {len(selected)}/{len(sources)} Swift files", file=sys.stderr)
    return result


def package_targets(root: Path) -> list[dict]:
    # SwiftPM is the source of truth for target locations and exclusions.
    env = os.environ.copy()
    env.pop(ENV_KEY, None)
    env.pop(FOCUSED_ENV_KEY, None)
    package = subprocess.check_output(["swift", "package", "dump-package"], cwd=root, env=env)
    return json.loads(package)["targets"]


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--focused-filter", help="select one literal test suite with optional method prefixes for local builds")
    parser.add_argument("--comparison-base", help="git base SHA for path-triggered Runtime ABI parity")
    parser.add_argument("--runtime-abi-parity", action="store_true", help="include Runtime ABI parity unconditionally")
    parser.add_argument("--needs-bundled-stdlib-check", metavar="BASE",
                        help="print whether changes since BASE can break the bundled stdlib, then exit")
    args = parser.parse_args()
    if args.needs_bundled_stdlib_check is not None:
        print(str(bundled_stdlib_check_for_comparison(REPO_ROOT, args.needs_bundled_stdlib_check)).lower())
        return 0
    try:
        if args.focused_filter is not None:
            if args.runtime_abi_parity or args.comparison_base is not None:
                raise ValueError("Focused tests cannot be combined with PR CI selection")
            check, _, _ = focused_check(args.focused_filter)
            result = resolve(REPO_ROOT, package_targets(REPO_ROOT), [check], focused=True)
            print(json.dumps(result, sort_keys=True, separators=(",", ":")))
            return 0
        checks = select_checks(parse_manifest(DEFAULT_MANIFEST), scope="ffi")
        if not checks:
            raise ValueError("No Lean FFI filters in Scripts/lean_checks.tsv")
        if args.runtime_abi_parity or (
            args.comparison_base is not None and runtime_abi_parity_for_comparison(REPO_ROOT, args.comparison_base)
        ):
            checks = [*checks, *RUNTIME_ABI_CHECKS]
        result = resolve(REPO_ROOT, package_targets(REPO_ROOT), checks)
    except (OSError, ValueError, re.error, subprocess.CalledProcessError) as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 1
    print(json.dumps(result, sort_keys=True, separators=(",", ":")))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
