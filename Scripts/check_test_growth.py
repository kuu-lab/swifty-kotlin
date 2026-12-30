#!/usr/bin/env python3
"""Advisory review checks for narrowly recognizable Swift test growth."""
import argparse
from bisect import bisect_left
import codecs
import os
import re
import subprocess

FFI_SMOKE = "Tests/CompilerCoreSemaTests/Sema/LeanFFIStdlibContractTests.swift"
RUNTIME_PIN_TARGETS = (
    "Tests/CompilerCoreKIRLoweringTests/",
    "Tests/CompilerCoreSemaTests/",
    "Tests/CompilerCoreTests/",
    "Tests/CompilerBackendTests/",
)
RUNTIME_PIN = re.compile(
    r'^\s*#(?:expect|require)\((?:callees|callNames|runtimeCallees|ir|llvmIR|dump)'
    r'\.contains\("@?(?:__)?kk_[A-Za-z0-9_]+\(?"\)\)\s*$'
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


# Narrow default-mode stdout tests with a static inline Kotlin program.
# Additional options, assertions, arguments or interpolated inputs can encode
# a distinct artifact/runtime contract and are intentionally not recognized.
WRAPPER_START = r'^[ \t]*@Test(?:[ \t]+|[ \t]*\n\s*)func \w+\(\) throws \{\s*\n'
# A body is nonquote runs separated by a quote not followed by two
# more quotes. It still stops at the first triple delimiter, but does not
# allocate a repetition/backtrack frame for every nonquote character.
TRIPLE_BODY = r'(?:[^"]*"(?!""))*[^"]*'
KOTLIN_LITERAL = r'"""(?P<kotlin>' + TRIPLE_BODY + r')"""'
WRAPPER_END = (
    r'\s*,\s*(?:moduleName: "[\w.-]+",\s*)?expected:\s*'
    r'(?:"""' + TRIPLE_BODY + r'"""|"(?:[^"\\\n]|\\.)*")'
    r'\s*\)\s*\n\s*\}'
)
INLINE_WRAPPERS = (
    re.compile(WRAPPER_START + r'\s*try assertKotlinOutput\(\s*'
               + KOTLIN_LITERAL + WRAPPER_END, re.MULTILINE),
    re.compile(WRAPPER_START + r'\s*let (?P<source>\w+)\s*=\s*'
               + KOTLIN_LITERAL + r'\s*\n\s*try assertKotlinOutput\(\s*(?P=source)'
               + WRAPPER_END, re.MULTILINE),
)


def diff_lines(diff):
    """Yield physical Git patch lines, with bounded chunks and CRLF support."""
    start = 0
    while start < len(diff):
        # Git hunk counts use LF, not every Unicode/Python line separator.
        # Extend the chunk to a whole physical line (even a very long one).
        boundary = diff.find("\n", start + 65536)
        end = boundary + 1 if boundary != -1 else len(diff)
        lines = diff[start:end].split("\n")
        tail = lines.pop()
        for line in lines:
            yield line.removesuffix("\r")
        if tail:
            yield tail
        # Release the current chunk before allocating the next line list.
        del lines
        start = end


def diff_header_path(raw, prefix):
    # Git's patch headers C-quote unusual names, including octal bytes
    # for non-ASCII paths. Decode the path before classifying or reading it.
    raw = raw.removesuffix("\t")
    if raw.startswith('"') and raw.endswith('"'):
        raw = os.fsdecode(codecs.escape_decode(raw[1:-1].encode("utf-8"))[0])
    return raw[len(prefix):] if raw.startswith(prefix) else ""


def changed_lines(diff):
    old_path = new_path = ""
    old_number = new_number = None
    for line in diff_lines(diff):
        if line.startswith("diff --git "):
            old_path = new_path = ""
            old_number = new_number = None
        elif line.startswith("--- ") and old_number is None:
            old_path = diff_header_path(line[4:], "a/")
        elif line.startswith("+++ ") and new_number is None:
            new_path = diff_header_path(line[4:], "b/")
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
    # Removing text cannot introduce a colon required by the marker.
    if ":" not in text:
        return 0
    code = text
    if '"' in text or "//" in text:
        code = re.sub(r'"(?:[^"\\]|\\.)*"|//.*$', "", text)
    return len(STDLIB_OPT_IN.findall(code))


def covers_added_lines(lines, start, end):
    """Check a sorted, possibly duplicate list for contiguous coverage."""
    index = bisect_left(lines, start)
    expected = start
    while index < len(lines):
        line = lines[index]
        if line == expected:
            expected += 1
            if expected > end:
                return True
        elif line > expected:
            return False
        index += 1
    return False


def advisories(diff, read_file):
    additions = {}
    fixture_paths = {}

    def is_fixture_path(path):
        if path not in fixture_paths:
            fixture_paths[path] = any(
                part in {"Fixtures", "GoldenCases", "SharedFixtures"}
                for part in path.split("/")[:-1]
            )
        return fixture_paths[path]

    stdlib_delta = 0
    first_stdlib_addition = None
    for sign, path, line, text in changed_lines(diff):
        count = stdlib_opt_in_count(text)
        if path != FFI_SMOKE and not is_fixture_path(path):
            stdlib_delta += count if sign == "+" else -count
            if sign == "+" and count and first_stdlib_addition is None:
                first_stdlib_addition = path, line
        if sign == "-":
            continue
        # Only existing wrapper-eligible paths need added-line lists.
        # Remember ineligible paths without allocating a line collection.
        if path not in additions:
            additions[path] = ((list(), None) if path.startswith("Tests/CompilerBackendTests/")
                               and "ABI" not in path and not is_fixture_path(path) else None)
        wrapper_lines = additions[path]
        if wrapper_lines is not None:
            ordered, unordered = wrapper_lines
            if unordered is not None:
                unordered.add(line)
            elif not ordered or line > ordered[-1]:
                ordered.append(line)
            elif line < ordered[-1]:
                # Ordinary Git hunks are monotone. Fall back to the original
                # set representation for decreasing input, so repeated and
                # out-of-order hunks cannot retain unbounded duplicates.
                unordered = set(ordered)
                ordered.clear()
                unordered.add(line)
                additions[path] = (None, unordered)
            # Adjacent equal line numbers need no extra storage.
        if path == FFI_SMOKE and count:
            yield path, line, "Keep FFI smoke tests stdlib-independent; put stdlib integration coverage in its domain suite."
        if (path.startswith(RUNTIME_PIN_TARGETS) and "ABI" not in path
                and not is_fixture_path(path)
                and RUNTIME_PIN.fullmatch(text)):
            yield path, line, "Positive runtime-symbol name pin: prefer a behavior or structural assertion unless this is an ABI contract."
    if stdlib_delta > 0 and first_stdlib_addition is not None:
        path, line = first_stdlib_addition
        yield path, line, f"Net stdlib opt-in growth: +{stdlib_delta}; use stdlib-free fixtures where possible."
    for path, retained in additions.items():
        if retained is None:
            continue
        source = read_file(path)
        # All three wrapper expressions require this literal in raw source.
        if "assertKotlinOutput" not in source:
            continue
        ordered, unordered = retained
        # Only the nonmonotone fallback needs sorting, and only if the
        # source can actually contain a wrapper.
        lines = ordered if unordered is None else sorted(unordered)
        for pattern in (SIMPLE_WRAPPER, *INLINE_WRAPPERS):
            for match in pattern.finditer(source):
                if pattern is not SIMPLE_WRAPPER and (
                    "\\(" in match[0] or not re.search(r"\bfun\s+main\s*\(", match["kotlin"])
                ):
                    continue
                start = source.count("\n", 0, match.start()) + 1
                end = start + match[0].count("\n")
                if covers_added_lines(lines, start, end):
                    yield path, start, "New simple stdout-only fixture wrapper: prefer a Kotlin diff_cases domain suite when equivalent."


def new_diff_case_paths(diff):
    new_file = False
    for line in diff_lines(diff):
        if line.startswith("diff --git "):
            new_file = False
        elif line.startswith("new file mode "):
            new_file = True
        elif new_file and line.startswith("+++ "):
            path = diff_header_path(line[4:], "b/")
            if re.fullmatch(r"Scripts/diff_cases/[^/]+\.kt", path):
                yield path
            new_file = False


def diff_case_advisories(diff, read_file):
    # Respect the existing README preference, not a hard file-count rule.
    # Special execution contracts and explicit backend lanes may need their
    # own files. Report only small, ordinary new root cases.
    for path in new_diff_case_paths(diff):
        source = read_file(path)
        if 0 < len(source.splitlines()) <= 65 and not re.search(
            r"^\s*//\s*(?:DIFF_[A-Z_]+|XFAIL)\b", source, re.MULTILINE
        ):
            yield path, 1, "New small ordinary differential file: consider an existing domain suite to avoid per-file compiler startup."


def git(*args):
    # Text-mode subprocess decoding also translates bare CR into LF, which
    # would change Git's physical hunk line numbers inside source content.
    return subprocess.check_output(["git", *args]).decode("utf-8")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("base")
    parser.add_argument("head", nargs="?", default="HEAD")
    args = parser.parse_args()
    base, head = (git("rev-parse", "--verify", "--end-of-options", ref + "^{commit}").strip() for ref in (args.base, args.head))
    # Keep high bytes escaped even if the repository disables quotePath.
    # In particular, Unicode line separators in names must not split a header.
    diff = git("-c", "core.quotePath=true", "diff", "--unified=0", "--no-color", "--no-ext-diff", "--find-renames", base, head, "--", "Tests", "Scripts/diff_cases")
    # Keep the existing CRLF wrapper matching behavior without translating
    # embedded bare CR or Unicode separators into additional source lines.
    read_file = lambda path: git("show", f"{head}:{path}").replace("\r\n", "\n")
    for path, line, message in (*advisories(diff, read_file), *diff_case_advisories(diff, read_file)):
        # Plain log messages avoid treating untrusted Git paths as Actions commands.
        # In particular, a decoded newline must not create another log line.
        visible_path = (path if path.isprintable() else
                        "".join(ch if ch.isprintable() else ascii(ch)[1:-1] for ch in path))
        print(f"{visible_path}:{line}: warning: {message}")


if __name__ == "__main__":
    main()
