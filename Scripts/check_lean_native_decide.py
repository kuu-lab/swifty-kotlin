#!/usr/bin/env python3
"""Keep production Lean native_decide uses at or below the reviewed per-file budget."""

import os
from pathlib import Path, PurePosixPath
import re
import sys


ROOT = Path(__file__).resolve().parent.parent
SOURCE = Path("Sources/LeanParser/ParserProofs")
BASELINE = Path("Scripts/lean_native_decide_baseline.tsv")
TOKEN = re.compile(
    r"""(?P<char>'(?:[^'\\
]|\\.)')|"""
    r'--|/-|(?P<raw>r(?P<hashes>#*)")|(?P<string>")|(?P<word>[\w\'!?]+)'
)
QUOTED = re.compile(r'(?:[^"\\]|\\[\s\S])*"')
BLOCK_DELIMITER = re.compile(r"/-|-/")


def code_tokens(source: str):
    """Yield bare Lean tokens, skipping strings and nested comments."""
    offset, line = 0, 1
    while match := TOKEN.search(source, offset):
        line += source.count("\n", offset, match.start())
        start = match.start()
        end = match.end()
        if match[0] == "--":
            newline = source.find("\n", end)
            end = len(source) if newline == -1 else newline
        elif match[0] == "/-":
            depth = 1
            while depth:
                marker = BLOCK_DELIMITER.search(source, end)
                if marker is None:
                    raise ValueError(f"line {line}: unterminated Lean block comment")
                end = marker.end()
                depth += 1 if marker[0] == "/-" else -1
        elif match["raw"]:
            terminator = '"' + match["hashes"]
            close = source.find(terminator, end)
            if close == -1:
                raise ValueError(f"line {line}: unterminated Lean raw string")
            end = close + len(terminator)
        elif match["string"]:
            close = QUOTED.match(source, end)
            if close is None:
                raise ValueError(f"line {line}: unterminated Lean string")
            end = close.end()
        elif match["word"]:
            yield match[0], line
        line += source.count("\n", start, end)
        offset = end


def uses(path: Path) -> list[int]:
    return [
        line
        for token, line in code_tokens(path.read_text(encoding="utf-8"))
        if token == "native_decide"
    ]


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
    base = root / SOURCE
    if not base.is_dir() or base.is_symlink():
        raise ValueError(f"{SOURCE}: missing or symlinked production proof root")
    limits = read_baseline(root)
    violations: list[str] = []
    # os.walk reports unreadable paths instead of silently dropping them.
    def fail(error: OSError) -> None:
        raise error

    paths = sorted(
        Path(directory) / name
        for directory, directories, files in os.walk(base, onerror=fail)
        for name in directories + files
    )
    for path in paths:
        relative = path.relative_to(base)
        if path.is_symlink():
            violations.append(f"{SOURCE / relative}: cannot check a symlinked proof source")
        elif path.is_file() and path.suffix == ".lean":
            try:
                lines = uses(path)
            except (OSError, ValueError) as error:
                violations.append(f"{SOURCE / relative}: {error}")
                continue
            allowed = limits.get(relative, 0)
            if len(lines) > allowed:
                violations.append(
                    f"{SOURCE / relative}:{lines[0]}: {len(lines)} native_decide uses exceed "
                    f"the reviewed limit of {allowed} (lines {', '.join(map(str, lines))}). "
                    "Use kernel-checked decide or a structural proof."
                )
    return violations


def main() -> int:
    try:
        violations = check(ROOT)
    except (OSError, ValueError) as error:
        violations = [str(error)]
    if violations:
        print("\n".join(violations), file=sys.stderr)
        return 1
    print("Production Lean native_decide stays within its reviewed per-file budget.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
