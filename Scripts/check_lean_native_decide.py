#!/usr/bin/env python3
"""Check production Lean proof hygiene and the reviewed native-decision budget."""

import os
from pathlib import Path, PurePosixPath
import re
import sys


ROOT = Path(__file__).resolve().parent.parent
SOURCE = Path("Sources/LeanParser/ParserProofs")
BACKEND_SOURCE = Path("Sources/LeanParser/BackendProofs")
SEMA_SOURCE = Path("Sources/LeanParser/SemaProofs")
KIR_SOURCE = Path("Sources/LeanParser/KIRProofs")
# Preserve the existing ParserProofs-relative baseline keys. New domain paths
# use a disjoint prefix so the same filename cannot share an allowance.
PRODUCTION_SOURCES = (
    (SOURCE, Path()),
    (BACKEND_SOURCE, Path("BackendProofs")),
    (SEMA_SOURCE, Path("SemaProofs")),
    (KIR_SOURCE, Path("KIRProofs")),
)
BASELINE = Path("Scripts/lean_native_decide_baseline.tsv")
TOKEN = re.compile(
    r"""(?P<char>'(?:[^'\\
]|\\.)')|"""
    r'--|/-|(?P<raw>r(?P<hashes>#*)")|(?P<string>")|(?P<flag>[+-][a-zA-Z][\w]*)(?![!?])'
    r'|(?P<word>[\w\u2100-\u214f\'!?]+)|(?P<symbol>:=|[^\s])'
)
QUOTED = re.compile(r'(?:[^"\\]|\\[\s\S])*"')
BLOCK_DELIMITER = re.compile(r"/-|-/")


def code_tokens(source: str, *, include_line_comments: bool = False):
    """Yield Lean tokens, treating literals as opaque and skipping nested comments."""
    offset, line = 0, 1
    while match := TOKEN.search(source, offset):
        line += source.count("\n", offset, match.start())
        start = match.start()
        end = match.end()
        # The named alternatives are disjoint; the only unnamed matches
        # are the two comment openers. Ordinary tokens cannot contain LF.
        kind = match.lastgroup
        if kind in ("word", "flag", "symbol"):
            yield match[0], line
            offset = end
            continue
        if kind is None and match[0] == "--":
            newline = source.find("\n", end)
            end = len(source) if newline == -1 else newline
            if include_line_comments:
                yield source[start:end], line
        elif kind is None and match[0] == "/-":
            depth = 1
            while depth:
                marker = BLOCK_DELIMITER.search(source, end)
                if marker is None:
                    raise ValueError(f"line {line}: unterminated Lean block comment")
                end = marker.end()
                depth += 1 if marker[0] == "/-" else -1
        elif kind == "raw":
            terminator = '"' + match["hashes"]
            close = source.find(terminator, end)
            if close == -1:
                raise ValueError(f"line {line}: unterminated Lean raw string")
            end = close + len(terminator)
        elif kind == "string":
            quote = source.find('"', end)
            if quote < 0:
                raise ValueError(f"line {line}: unterminated Lean string")
            # Without an escape before the first quote, the regex would
            # terminate there. Avoid its per-character repetition state.
            if source.find("\\", end, quote) < 0:
                end = quote + 1
            else:
                close = QUOTED.match(source, end)
                if close is None:
                    raise ValueError(f"line {line}: unterminated Lean string")
                end = close.end()
        if kind in ("char", "raw", "string"):
            yield "<literal>", line
        line += source.count("\n", start, end)
        offset = end


def literal_true(located: list[tuple[str, int]], start: int) -> bool:
    """Match a literal true or Bool.true, optionally parenthesized."""
    cursor = start
    size = len(located)
    while cursor < size and located[cursor][0] == "(":
        cursor += 1
    if (cursor + 2 < size and located[cursor][0] == "Bool"
            and located[cursor + 1][0] == "." and located[cursor + 2][0] == "true"):
        end = cursor + 3
    elif cursor < size and located[cursor][0] == "true":
        end = cursor + 1
    else:
        return False
    close = end + cursor - start
    if close >= size:
        return False
    while end < close:
        if located[end][0] != ")":
            return False
        end += 1
    return located[close][0] in (",", "}")


def native_decide_option(located: list[tuple[str, int]], start: int) -> bool:
    """Recognize +native and explicit literal true in an inline decide config.

    This lexical guard does not elaborate arbitrary configuration expressions or macros.
    """
    cursor = start
    size = len(located)
    closing = {"(": ")", "{": "}", "[": "]"}
    while cursor < size:
        token = located[cursor][0]
        if re.fullmatch(r"[+-][a-zA-Z]\w*", token):
            if token == "+native":
                return True
            cursor += 1
            continue
        if (cursor + 3 >= size or token != "(" or located[cursor + 1][0] != "config"
                or located[cursor + 2][0] != ":=" or located[cursor + 3][0] != "{"):
            return False
        cursor += 4
        delimiters = [")", "}"]
        while cursor < size and delimiters:
            token = located[cursor][0]
            if (len(delimiters) == 2 and located[cursor - 1][0] in {"{", ","}
                    and token == "native" and cursor + 1 < size and located[cursor + 1][0] == ":="
                    and literal_true(located, cursor + 2)):
                return True
            if token in closing:
                delimiters.append(closing[token])
            elif token == delimiters[-1]:
                delimiters.pop()
            cursor += 1
    return False


def inspect_production(located: list[tuple[str, int]]) -> tuple[list[int], list[tuple[int, str]]]:
    # Lookahead uses the existing token tuples; no second projection.
    violations = []
    lines = []
    quoted_identifier = False
    for index, (token, line) in enumerate(located):
        # Native inspection retains its own semantics inside quoted identifiers.
        if token == "native_decide" or (token == "decide" and native_decide_option(located, index + 1)):
            lines.append(line)
        if token == "«":
            quoted_identifier = True
        if token == "»":
            quoted_identifier = False
        if quoted_identifier:
            continue
        if token == "example":
            violations.append((line, "production example; move concrete examples to TestSources/"))
        elif token == "partial" and index + 1 < len(located) and located[index + 1][0] == "def":
            violations.append((line, "production partial def; use a terminating definition"))
        elif (token == "import" and index + 1 < len(located) and located[index + 1][0] == "Std"
              and (index + 2 >= len(located) or located[index + 2][0] != ".")):
            violations.append((line, "umbrella import Std; import only required submodules"))
    return lines, violations


def read_baseline(root: Path) -> dict[Path, int]:
    limits: dict[Path, int] = {}
    for number, line in enumerate((root / BASELINE).read_text(encoding="utf-8").splitlines(), 1):
        if not line or line.startswith("#"):
            continue
        fields = line.split("\t")
        if len(fields) != 2 or not re.fullmatch(r"[1-9][0-9]*", fields[1]):
            raise ValueError(f"{BASELINE}:{number}: expected relative path<TAB>positive count")
        name = PurePosixPath(fields[0])
        if name.is_absolute() or ".." in name.parts or name.as_posix() != fields[0] or name.suffix != ".lean":
            raise ValueError(f"{BASELINE}:{number}: invalid relative Lean path {fields[0]!r}")
        path = Path(name)
        if path in limits:
            raise ValueError(f"{BASELINE}:{number}: duplicate path {name}")
        limits[path] = int(fields[1])
    return limits


def check(root: Path) -> list[str]:
    limits = read_baseline(root)
    violations: list[str] = []
    # os.walk reports unreadable paths instead of silently dropping them.
    def fail(error: OSError) -> None:
        raise error

    for source, baseline_prefix in PRODUCTION_SOURCES:
        base = root / source
        if not base.is_dir() or base.is_symlink():
            raise ValueError(f"{source}: missing or symlinked production proof root")
        paths = sorted(
            Path(directory) / name
            for directory, directories, files in os.walk(base, onerror=fail)
            for name in directories + files
        )
        for path in paths:
            relative = path.relative_to(base)
            if path.is_symlink():
                violations.append(f"{source / relative}: cannot check a symlinked proof source")
            elif path.is_file() and path.suffix == ".lean":
                try:
                    located = list(code_tokens(path.read_text(encoding="utf-8")))
                    lines, hygiene = inspect_production(located)
                    for line, message in hygiene:
                        violations.append(f"{source / relative}:{line}: {message}")
                except (OSError, ValueError) as error:
                    violations.append(f"{source / relative}: {error}")
                    continue
                allowed = limits.get(baseline_prefix / relative, 0)
                if len(lines) > allowed:
                    violations.append(
                        f"{source / relative}:{lines[0]}: {len(lines)} native decision uses exceed "
                        f"the reviewed limit of {allowed} (lines {', '.join(map(str, lines))}). "
                        "Use kernel-checked decide or a structural proof."
                    )
            elif path.suffix == ".lean" and not path.is_dir():
                violations.append(f"{source / relative}: cannot check a non-regular proof source")
    return violations


def main() -> int:
    try:
        violations = check(ROOT)
    except (OSError, ValueError) as error:
        violations = [str(error)]
    if violations:
        print("\n".join(violations), file=sys.stderr)
        return 1
    print("Production Lean proof hygiene and native-decision budget passed.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
