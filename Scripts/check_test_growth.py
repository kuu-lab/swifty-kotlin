#!/usr/bin/env python3
"""Advisory review checks for narrowly recognizable Swift test growth."""
import argparse
import re
import subprocess

FFI_SMOKE = "Tests/CompilerCoreSemaTests/Sema/LeanFFITests.swift"
RUNTIME_PIN = re.compile(
    r'^\s*#(?:expect|require)\((?:callees|callNames|runtimeCallees)'
    r'\.contains\("(?:__)?kk_[A-Za-z0-9_]+"\)\)\s*$'
)
SIMPLE_WRAPPER = re.compile(
    r'^[ \t]*@Test(?:[ \t]+|[ \t]*\n\s*)func \w+\(\) throws \{\s*\n'
    r'\s*let (?P<source>\w+) = try (?:CompilerTestSupport\.)?diffCaseSource'
    r'\("[\w.-]+\.kt"(?:, file: #filePath)?\)\s*\n'
    r'\s*try assertKotlinOutput\(\s*(?P=source),\s*'
    r'(?:moduleName: "[\w.-]+",\s*)?expected: "(?:[^"\\\n]|\\.)*"'
    r'\s*\)\s*\n\s*\}',
    re.MULTILINE,
)


def changed_lines(diff):
    old_path = new_path = ""
    old_number = new_number = None
    for line in diff.splitlines():
        if line.startswith("diff --git "):
            old_path = new_path = ""
            old_number = new_number = None
        elif line.startswith("--- a/") and old_number is None:
            old_path = line[6:].removesuffix("\t")
        elif line.startswith("+++ b/") and new_number is None:
            new_path = line[6:].removesuffix("\t")
        elif line.startswith("@@ "):
            match = re.search(r" -(\d+)(?:,\d+)? \+(\d+)(?:,\d+)? @@", line)
            old_number, new_number = map(int, match.groups()) if match else (None, None)
        elif old_number is not None and new_number is not None:
            if line.startswith("+"):
                if new_path.endswith(".swift"):
                    yield "+", new_path, new_number, line[1:]
                new_number += 1
            elif line.startswith("-"):
                if old_path.endswith(".swift"):
                    yield "-", old_path, old_number, line[1:]
                old_number += 1
            elif line.startswith(" "):
                old_number += 1
                new_number += 1


STDLIB_OPT_IN = re.compile(r"\bincludeStdlib:\s*true\b")


def stdlib_opt_in_count(text):
    # A narrow advisory, not a Swift parser: ignore ordinary strings and
    # line comments, and count only recognizable same-line literal opt-ins.
    code = re.sub(r'"(?:[^"\\]|\\.)*"|//.*$', "", text)
    return len(STDLIB_OPT_IN.findall(code))


def advisories(diff, read_file):
    additions = {}
    stdlib_delta = 0
    first_stdlib_addition = None
    for sign, path, line, text in changed_lines(diff):
        count = stdlib_opt_in_count(text)
        if path != FFI_SMOKE and not any(part in {"Fixtures", "GoldenCases", "SharedFixtures"} for part in path.split("/")[:-1]):
            stdlib_delta += count if sign == "+" else -count
            if sign == "+" and count and first_stdlib_addition is None:
                first_stdlib_addition = path, line
        if sign == "-":
            continue
        additions.setdefault(path, set()).add(line)
        if path == FFI_SMOKE and count:
            yield path, line, "Keep FFI smoke tests stdlib-independent; put stdlib integration coverage in its domain suite."
        if path.startswith("Tests/CompilerCoreKIRLoweringTests/") and "ABI" not in path and RUNTIME_PIN.fullmatch(text):
            yield path, line, "Positive runtime-symbol name pin: prefer a behavior or structural assertion unless this is an ABI contract."
    if stdlib_delta > 0 and first_stdlib_addition is not None:
        path, line = first_stdlib_addition
        yield path, line, f"Net stdlib opt-in growth: +{stdlib_delta}; use stdlib-free fixtures where possible."
    for path, lines in additions.items():
        if not path.startswith("Tests/CompilerBackendTests/"):
            continue
        source = read_file(path)
        for match in SIMPLE_WRAPPER.finditer(source):
            start = source.count("\n", 0, match.start()) + 1
            end = start + match[0].count("\n")
            if start in lines and set(range(start, end + 1)) <= lines:
                yield path, start, "New simple stdout-only fixture wrapper: prefer a Kotlin diff_cases domain suite when equivalent."


def git(*args):
    return subprocess.check_output(["git", *args], text=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("base")
    parser.add_argument("head", nargs="?", default="HEAD")
    args = parser.parse_args()
    base, head = (git("rev-parse", "--verify", "--end-of-options", ref + "^{commit}").strip() for ref in (args.base, args.head))
    diff = git("diff", "--unified=0", "--no-color", "--no-ext-diff", "--find-renames", base, head, "--", "Tests")
    for path, line, message in advisories(diff, lambda path: git("show", f"{head}:{path}")):
        # Plain log messages avoid treating untrusted Git paths as Actions commands.
        print(f"{path}:{line}: warning: {message}")


if __name__ == "__main__":
    main()
