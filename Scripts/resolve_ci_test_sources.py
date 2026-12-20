#!/usr/bin/env python3
"""Select whole Swift files for the PR Lean FFI test bundle."""

from __future__ import annotations

from collections import defaultdict, deque
from dataclasses import dataclass
import json
import os
from pathlib import Path
import re
import subprocess
import sys

from check_lean import DEFAULT_MANIFEST, MODULE_RE, REPO_ROOT, LeanCheck, parse_manifest, select_checks

ENV_KEY = "KSWIFTK_CI_TEST_SOURCES_JSON"
TOKEN = re.compile(r'//[^\n]*|/\*|#*"""|#*"|#+/|@Test\b|\x60?[A-Za-z_]\w*\x60?|[{}:,\S]')
COMMENT_TOKEN = re.compile(r"/\*|\*/")
IDENTIFIER = re.compile(r"\b[A-Za-z_]\w*")
SUITE_PREFIX = re.compile(r"(?:\\.|\[(?:\\.|[^\]\\])*\]|[^/\[\\])*")
TYPE_DECLARATIONS = {"actor", "class", "enum", "extension", "protocol", "struct"}
HELPER_DECLARATIONS = {"func", "let", "typealias", "var"}


@dataclass
class SwiftSource:
    identifiers: set[str]
    declarations: set[str]
    suites: set[str]
    has_test: bool


def swift_tokens(source: str):
    """Skip comments and literals; scan only token shapes needed for selection."""
    pos = 0
    while match := TOKEN.search(source, pos):
        token = match.group()
        pos = match.end()
        if token.startswith("//"):
            continue
        if token == "/*":
            depth = 1
            while depth and (end := COMMENT_TOKEN.search(source, pos)):
                depth += 1 if end.group() == "/*" else -1
                pos = end.end()
            if depth:
                return
            continue
        delimiter = token.lstrip("#")
        if delimiter in ('"', '"""', "/") and (delimiter != "/" or token.startswith("#")):
            hashes = "#" * (len(token) - len(delimiter))
            close = delimiter + hashes
            escape = "\\" + hashes
            # Escapes using the matching raw-string delimiter cannot terminate
            # the literal. Ignore string contents for declaration detection.
            while (end := source.find(close, pos)) >= 0:
                preceding = source[pos:end]
                if preceding.endswith(escape):
                    escaped = preceding[: -len(escape)]
                    backslashes = len(escaped) - len(escaped.rstrip("\\"))
                    if hashes or backslashes % 2 == 0:
                        pos = end + 1
                        continue
                pos = end + len(close)
                break
            else:
                return
            continue
        yield token.strip("`")


def scan(source: str) -> SwiftSource:
    tokens = list(swift_tokens(source))
    # Include text identifiers for dependency resolution too. This is
    # conservative for comments, but catches helpers in interpolated strings.
    identifiers = set(IDENTIFIER.findall(source))
    declarations: set[str] = set()
    suites: set[str] = set()
    has_test = "@Test" in tokens or "XCTestCase" in tokens
    depth = 0
    for i, token in enumerate(tokens[:-1]):
        if token == "{":
            depth += 1
        elif token == "}":
            depth = max(0, depth - 1)
        elif (name := tokens[i + 1]).isidentifier():
            if token in TYPE_DECLARATIONS and (token != "class" or name not in ("func", "var", "let")):
                # Include qualified/namespace-nested suite names conservatively.
                suites.add(name)
                if depth == 0:
                    declarations.add(name)
            elif depth == 0 and token in HELPER_DECLARATIONS:
                declarations.add(name)
    return SwiftSource(identifiers, declarations, suites, has_test)


def matches_suite(test_filter: str, suite: str) -> bool:
    prefix = MODULE_RE.match(test_filter)
    if prefix is None:
        raise ValueError(f"Cannot extract module from {test_filter!r}")
    # A slash inside a character class (e.g. [^/]+) is not a separator.
    suffix = test_filter[prefix.end():]
    parts = SUITE_PREFIX.match(suffix)
    pattern = re.compile(parts.group())
    if suffix[parts.end():].startswith("/"):
        return pattern.fullmatch(suite) is not None
    return pattern.match(suite) is not None


def resolve(root: Path, targets: list[dict], checks: list[LeanCheck]) -> dict[str, list[str]]:
    filters_by_target = defaultdict(list)
    for check in checks:
        filters_by_target[check.module].append(check.test_filter)

    target_by_name = {target["name"]: target for target in targets if target["type"] == "test"}
    missing = filters_by_target.keys() - target_by_name.keys()
    if missing:
        raise ValueError(f"Unknown FFI test targets: {', '.join(sorted(missing))}")
    result = {}
    for module, filters in sorted(filters_by_target.items()):
        target = target_by_name[module]
        target_path = root / (target.get("path") or f"Tests/{module}")
        excluded = [target_path / p for p in target["exclude"]]
        sources = {}
        for path in sorted(target_path.rglob("*.swift")):
            if path.is_file() and not any(p == path or p in path.parents for p in excluded):
                sources[path] = scan(path.read_text(encoding="utf-8"))
        selected = {path for path, src in sources.items() if not src.has_test}
        suites = defaultdict(set)
        definitions = defaultdict(set)
        for path, src in sources.items():
            for name in src.suites:
                suites[name].add(path)
            for name in src.declarations:
                definitions[name].add(path)
        for test_filter in filters:
            matches = [name for name in suites if matches_suite(test_filter, name)]
            if not matches:
                raise ValueError(f"No Swift suite matches FFI filter {test_filter!r} in {target_path}")
            for name in matches:
                selected.update(suites[name])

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
        if not selected:
            raise ValueError(f"No test sources selected for {module}")
        result[module] = sorted(path.relative_to(target_path).as_posix() for path in selected)
        print(f"PR CI {module}: {len(selected)}/{len(sources)} Swift files", file=sys.stderr)
    return result


def package_targets(root: Path) -> list[dict]:
    # SwiftPM is the source of truth for target locations and exclusions.
    env = os.environ.copy()
    env.pop(ENV_KEY, None)
    package = subprocess.check_output(["swift", "package", "dump-package"], cwd=root, env=env)
    return json.loads(package)["targets"]


def main() -> int:
    try:
        checks = select_checks(parse_manifest(DEFAULT_MANIFEST), scope="ffi")
        if not checks:
            raise ValueError("No Lean FFI filters in Scripts/lean_checks.tsv")
        result = resolve(REPO_ROOT, package_targets(REPO_ROOT), checks)
    except (OSError, ValueError, re.error, subprocess.CalledProcessError) as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 1
    print(json.dumps(result, sort_keys=True, separators=(",", ":")))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
