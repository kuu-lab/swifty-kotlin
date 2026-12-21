#!/usr/bin/env python3
"""Guard the PR-only Lean FFI execution profile and selected Swift tests."""

from __future__ import annotations

from collections import defaultdict
from dataclasses import dataclass
from pathlib import Path
import re
import shlex
import subprocess
import sys

from check_lean import DEFAULT_MANIFEST, MODULE_RE, REPO_ROOT, LeanCheck, parse_manifest, select_checks
from resolve_ci_test_sources import (
    SUITE_PREFIX, TYPE_DECLARATIONS, matches_method, matches_suite, method_pattern,
    package_targets, resolve, scan, swift_tokens, test_method_declarations,
)

GUARD_ENV = ("KSWIFTK_FORBID_STDLIB_BUILD_IN_TESTS", "LEAN_CHECK_SKIP_ENUM_GEN")
FORBIDDEN_CALLS = (
    ("TestStdlibCache", ".", "shared", ".", "prepare", "("),
    ("TestStdlibCache", ".", "prepare", "("),
    ("StdlibArtifactBuilder", ".", "build", "("),
)


def named_step(workflow: str, name: str) -> list[str]:
    lines = workflow.splitlines()
    pattern = re.compile(r"^( +)- name: " + re.escape(name) + r"\s*$")
    matches = [(i, m) for i, line in enumerate(lines) if (m := pattern.fullmatch(line))]
    if len(matches) != 1:
        raise ValueError(f"expected exactly one CI step named {name!r}")
    index, match = matches[0]
    indentation = len(match.group(1))
    end = index + 1
    while end < len(lines):
        line = lines[end]
        if line.strip() and not line.lstrip().startswith("#"):
            if len(line) - len(line.lstrip()) <= indentation:
                break
        end += 1
    return lines[index + 1:end]


def validate_workflow(workflow: str) -> None:
    step = named_step(workflow, "Run Lean FFI regression checks")
    env_indices = [i for i, line in enumerate(step) if re.fullmatch(r"\s+env:\s*", line)]
    if len(env_indices) != 1:
        raise ValueError("Lean FFI regression step needs an explicit env mapping")
    index = env_indices[0]
    indent = len(step[index]) - len(step[index].lstrip())
    env_lines = []
    for line in step[index + 1:]:
        if not line.strip() or line.lstrip().startswith("#"):
            continue
        if len(line) - len(line.lstrip()) <= indent:
            break
        env_lines.append(line.strip())
    for key in GUARD_ENV:
        values = [line.split(":", 1)[1].strip() for line in env_lines if line.startswith(key + ":")]
        if values not in (["1"], ['"1"'], ["'1'"]):
            raise ValueError(f"Lean FFI regression step must set {key}=1")
    runs = [line.strip()[4:].strip() for line in step if re.match(r"^\s+run:", line)]
    if len(runs) != 1 or shlex.split(runs[0]) != [
        "LEAN_CHECK_SCOPE=ffi", "bash", "Scripts/check_lean.sh", "--skip-build", "$SWIFT_XSWIFTC_FLAGS",
    ]:
        raise ValueError("Lean FFI regression step must run scope=ffi with --skip-build")

    hints = "\n".join(named_step(workflow, "Reproduce hints"))
    hints = re.sub(r"\\\n[ \t]*", " ", hints)
    commands = [shlex.split(line.strip()) for line in hints.splitlines()
                if "bash Scripts/check_lean.sh" in line and not line.lstrip().startswith("#")]
    expected = {f"{key}=1" for key in GUARD_ENV} | {"LEAN_CHECK_SCOPE=ffi"}
    if len(commands) != 1 or len(commands[0]) != len(expected) + 4:
        raise ValueError("Reproduce hints must show the guarded Lean FFI command")
    command = commands[0]
    if set(command[:len(expected)]) != expected or command[len(expected):] != [
        "bash", "Scripts/check_lean.sh", "--skip-build", "${flags[@]}",
    ]:
        raise ValueError("Reproduce hints must use the same guarded Lean FFI execution profile")


@dataclass(frozen=True)
class Method:
    suite: str
    name: str
    body: tuple[str, ...]


def braces(tokens: list[str]) -> dict[int, int]:
    stack: list[int] = []
    pairs: dict[int, int] = {}
    for i, token in enumerate(tokens):
        if token == "{":
            stack.append(i)
        elif token == "}":
            if not stack:
                raise ValueError("unmatched Swift closing brace")
            pairs[stack.pop()] = i
    if stack:
        raise ValueError("unmatched Swift opening brace")
    return pairs


def opening_brace(tokens: list[str], start: int) -> int | None:
    # Parameters and attributes can contain closures; those are not a method
    # or type body. The Swift token scanner already removes comments/literals.
    nesting: list[str] = []
    matching = {"(": ")", "[": "]", "{": "}"}
    for index in range(start, len(tokens)):
        token = tokens[index]
        if token == "{" and not nesting:
            return index
        if token in matching:
            nesting.append(token)
        elif token in matching.values():
            if not nesting or matching[nesting.pop()] != token:
                return None
        elif not nesting and token in {";", "@Test", "func", "let", "var", "init", "deinit"}:
            return None
    return None


def enumerate_methods(source: str) -> list[Method]:
    tokens = list(swift_tokens(source))
    declarations, complete = test_method_declarations(tokens)
    if not complete:
        raise ValueError("Swift test declarations could not be enumerated completely")
    if not declarations:
        return []
    pairs = braces(tokens)
    types: list[tuple[int, int, str]] = []
    for index, token in enumerate(tokens[:-1]):
        if token not in TYPE_DECLARATIONS or not tokens[index + 1].isidentifier():
            continue
        if index and tokens[index - 1] in {".", "case"}:
            continue
        if tokens[index + 1] in {"func", "var", "let"}:
            continue
        name = tokens[index + 1]
        end = index + 2
        if token == "extension":
            while end + 1 < len(tokens) and tokens[end] == "." and tokens[end + 1].isidentifier():
                name += "." + tokens[end + 1]
                end += 2
        opening = opening_brace(tokens, end)
        if opening is not None and opening in pairs:
            types.append((opening, pairs[opening], name))
    methods: list[Method] = []
    for index in sorted(declarations):
        opening = opening_brace(tokens, index + 2)
        if opening is None or opening not in pairs:
            raise ValueError(f"unable to enumerate Swift test body for {tokens[index + 1]}")
        scopes = sorted((scope for scope in types if scope[0] < index < scope[1]), key=lambda s: s[0])
        if not scopes:
            raise ValueError(f"unable to determine Swift test suite for {tokens[index + 1]}")
        suite = ".".join(scope[2] for scope in scopes)
        methods.append(Method(suite, tokens[index + 1], tuple(tokens[opening + 1:pairs[opening]])))
    return methods


def unsupported_method_filter(test_filter: str) -> bool:
    prefix = MODULE_RE.match(test_filter)
    if prefix is None:
        return True
    suffix = test_filter[prefix.end():]
    suite = SUITE_PREFIX.match(suffix)
    # A whole-suite filter is supported. Signature-aware filters are not safe
    # for this token scanner; refuse them rather than silently broadening.
    remainder = suffix[suite.end():] if suite else suffix
    return remainder.startswith("/") and len(remainder) > 1 and method_pattern(test_filter) is None


def forbidden_calls(body: tuple[str, ...]) -> list[str]:
    return ["".join(pattern[:-1]) for pattern in FORBIDDEN_CALLS
            if any(body[i:i + len(pattern)] == pattern for i in range(len(body) - len(pattern) + 1))]


def check_selected_tests(root: Path, targets: list[dict], checks: list[LeanCheck]) -> int:
    if not checks:
        raise ValueError("no Lean FFI checks registered")
    selected = resolve(root, targets, checks)
    target_by_name = {target["name"]: target for target in targets if target["type"] == "test"}
    filters_by_module: dict[str, list[str]] = defaultdict(list)
    for check in checks:
        if unsupported_method_filter(check.test_filter):
            raise ValueError(f"cannot enumerate signature-aware FFI filter {check.test_filter!r}")
        filters_by_module[check.module].append(check.test_filter)
    matched = set()
    count = 0
    violations: list[str] = []
    for module, paths in selected.items():
        target = target_by_name[module]
        target_path = root / (target.get("path") or f"Tests/{module}")
        filters = filters_by_module[module]
        for name in paths:
            path = target_path / name
            source = path.read_text(encoding="utf-8")
            info = scan(source)
            if not info.has_test or not any(matches_suite(f, suite) for f in filters for suite in info.suites):
                continue
            try:
                methods = enumerate_methods(source)
            except ValueError as exc:
                raise ValueError(f"{path.relative_to(root)}: {exc}") from exc
            for method in methods:
                matching = [f for f in filters if matches_method(f, method.suite, method.name)]
                if not matching:
                    continue
                matched.update(matching)
                count += 1
                for call in forbidden_calls(method.body):
                    violations.append(f"{path.relative_to(root)}: {module}.{method.suite}/{method.name}: direct {call}")
    missing = sorted({check.test_filter for check in checks} - matched)
    if missing:
        raise ValueError("could not enumerate selected Lean FFI filters:\n  " + "\n  ".join(missing))
    if violations:
        raise ValueError("selected Lean FFI tests must not directly build the stdlib:\n  " + "\n  ".join(violations))
    return count


def main() -> int:
    try:
        validate_workflow((REPO_ROOT / ".github/workflows/ci.yml").read_text(encoding="utf-8"))
        checks = select_checks(parse_manifest(DEFAULT_MANIFEST), scope="ffi")
        count = check_selected_tests(REPO_ROOT, package_targets(REPO_ROOT), checks)
    except (OSError, ValueError, re.error, subprocess.CalledProcessError) as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 1
    print(f"Lean FFI hygiene: verified {count} selected test methods.")
    return 0


def self_test() -> int:
    """Lightweight regression fixtures; no real Swift or Lean invocation."""
    import tempfile
    import unittest

    class HygieneTests(unittest.TestCase):
        def test_workflow(self):
            workflow = r'''
      - name: Run Lean FFI regression checks
        env:
          KSWIFTK_FORBID_STDLIB_BUILD_IN_TESTS: "1"
          LEAN_CHECK_SKIP_ENUM_GEN: "1"
        run: LEAN_CHECK_SCOPE=ffi bash Scripts/check_lean.sh --skip-build $SWIFT_XSWIFTC_FLAGS
      - name: Reproduce hints
        run: |
          KSWIFTK_FORBID_STDLIB_BUILD_IN_TESTS=1 LEAN_CHECK_SKIP_ENUM_GEN=1 LEAN_CHECK_SCOPE=ffi \
            bash Scripts/check_lean.sh --skip-build "${flags[@]}"
'''
            validate_workflow(workflow)
            for wrong in (
                workflow.replace('LEAN_CHECK_SKIP_ENUM_GEN: "1"', 'LEAN_CHECK_SKIP_ENUM_GEN: "0"'),
                workflow.replace('KSWIFTK_FORBID_STDLIB_BUILD_IN_TESTS: "1"', '# KSWIFTK_FORBID_STDLIB_BUILD_IN_TESTS: "1"'),
                workflow.replace('LEAN_CHECK_SKIP_ENUM_GEN=1 LEAN_CHECK_SCOPE=ffi', 'LEAN_CHECK_SCOPE=ffi'),
                workflow.replace('LEAN_CHECK_SCOPE=ffi bash', 'LEAN_CHECK_SCOPE=all bash'),
                workflow.replace('--skip-build $SWIFT_XSWIFTC_FLAGS', '$SWIFT_XSWIFTC_FLAGS'),
            ):
                with self.assertRaises(ValueError):
                    validate_workflow(wrong)

        def test_selected_methods(self):
            with tempfile.TemporaryDirectory() as directory:
                root = Path(directory)
                source_dir = root / 'Tests' / 'ExampleTests'
                source_dir.mkdir(parents=True)
                (source_dir / 'Suite.swift').write_text(r'''
struct Suite {
    @Test func safe() {
        // TestStdlibCache.shared.prepare()
        /* nested /* StdlibArtifactBuilder.build() */ comment */
        let text = #"TestStdlibCache.shared.prepare()"#
        let multiline = """
          StdlibArtifactBuilder.build()
          """
    }
    @Test(arguments: [0, 2]) func unsafe(value: Int) {
        TestStdlibCache . shared . prepare ()
        StdlibArtifactBuilder.build()
    }
}
''', encoding='utf-8')
                (source_dir / 'SuiteExtension.swift').write_text('''
                    extension Suite { @Test func safeExtension() {} }
                ''', encoding='utf-8')
                targets = [{"name": "ExampleTests", "type": "test", "path": "Tests/ExampleTests", "exclude": []}]
                def check(test_filter: str):
                    return check_selected_tests(root, targets, [LeanCheck("ffi", test_filter, "ExampleTests")])
                self.assertEqual(check(r"^ExampleTests\.Suite/safe"), 2)
                with self.assertRaisesRegex(ValueError, "TestStdlibCache.shared.prepare"):
                    check(r"^ExampleTests\.Suite/unsafe")
                with self.assertRaisesRegex(ValueError, "StdlibArtifactBuilder.build"):
                    check(r"^ExampleTests\.Suite/")
                with self.assertRaises(ValueError):
                    check(r"^ExampleTests\.Suite/missing")
                with self.assertRaisesRegex(ValueError, "signature-aware"):
                    check(r"^ExampleTests\.Suite/safe\(\)$")

        def test_scope_and_body(self):
            methods = enumerate_methods("struct Outer { struct Inner { @Test func probe() { if true { StdlibArtifactBuilder.build() } } } }")
            self.assertEqual([(m.suite, m.name) for m in methods], [("Outer.Inner", "probe")])
            self.assertEqual(forbidden_calls(methods[0].body), ["StdlibArtifactBuilder.build"])
            self.assertEqual(forbidden_calls(tuple(swift_tokens("TestStdlibCache.prepare()"))), ["TestStdlibCache.prepare"])
            with self.assertRaises(ValueError):
                enumerate_methods("struct Broken { @Test func broken() {")

    return 0 if unittest.TextTestRunner(verbosity=2).run(
        unittest.defaultTestLoader.loadTestsFromTestCase(HygieneTests)
    ).wasSuccessful() else 1


if __name__ == "__main__":
    if sys.argv[1:] == ["--self-test"]:
        raise SystemExit(self_test())
    if sys.argv[1:]:
        print("usage: check_lean_ffi_hygiene.py [--self-test]", file=sys.stderr)
        raise SystemExit(2)
    raise SystemExit(main())
