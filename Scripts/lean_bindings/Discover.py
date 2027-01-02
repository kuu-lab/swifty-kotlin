#!/usr/bin/env python3
"""Discover annotated runtime bindings with the same line contract as the shell build."""
import argparse
import os
from pathlib import Path
import re
import sys

MODULE = re.compile(r"[A-Za-z][A-Za-z0-9]*\Z")
FUNCTION = re.compile(r"ParserProofs\.Runtime\.[A-Za-z][A-Za-z0-9]*\.[A-Za-z_][A-Za-z0-9_]*\Z")
# Existing borrowed token scanners live in the shared parser-token namespace.
# Do not broaden ordinary record ABI namespaces.
BORROWED_TOKEN_FUNCTION = re.compile(r"TypeArguments\.FFI\.[A-Za-z_][A-Za-z0-9_]*\Z")
DIRECTIVE = "-- @describe "


def active_source_lines(source: str) -> list[str]:
    """Exclude lines inside Lean block comments and multiline strings."""
    token = re.compile(r"""(?P<char>'(?:[^'\\\n]|\\.)')|--|/-|(?P<raw>r(?P<hashes>#*)")|(?P<string>")""")
    block = re.compile(r"/-|-/")
    # Ordinary nonquote runs are separated by the same two-character
    # escapes; avoid one regex repetition frame per ordinary character.
    quoted = re.compile(r'[^"\\]*(?:\\[\s\S][^"\\]*)*"')
    pos = line = 0
    inactive = []
    while match := token.search(source, pos):
        line += source.count("\n", pos, match.start())
        end = match.end()
        if match[0] == "--":
            newline = source.find("\n", end)
            end = len(source) if newline < 0 else newline
        elif match[0] == "/-":
            depth = 1
            while depth:
                marker = block.search(source, end)
                if marker is None:
                    raise ValueError("unterminated Lean block comment")
                end = marker.end()
                depth += 1 if marker[0] == "/-" else -1
        elif match["raw"]:
            terminator = '"' + match["hashes"]
            close = source.find(terminator, end)
            if close < 0:
                raise ValueError("unterminated Lean raw string")
            end = close + len(terminator)
        elif match["string"]:
            close = quoted.match(source, end)
            if close is None:
                raise ValueError("unterminated Lean string")
            end = close.end()
        newline_count = source.count("\n", match.start(), end)
        if newline_count:
            # Token ranges are scanned in order. The next inactive interval
            # starts after the current line, never before this interval ends.
            inactive.append((line + 1, line + newline_count + 1))
        line += newline_count
        pos = end
    lines = source.split("\n")
    if not inactive:
        return lines
    active = []
    previous = 0
    for start, end in inactive:
        active.extend(lines[previous:start])
        previous = end
    active.extend(lines[previous:])
    return active


def discover(runtime_dir: Path):
    modules = []
    describes = []
    first_occurrence = {}
    for file in sorted(runtime_dir.iterdir(), key=lambda path: os.fsencode(path.name)):
        if (file.is_symlink() or not file.is_file() or not file.name.endswith(".lean")
                or file.name == "TypedScalar.lean" or file.name.startswith("TypedDispatch")):
            continue
        # Preserve raw line semantics: shell grep strips LF, but not CR, and
        # read -r splits only its default IFS (space/tab here).
        lines = active_source_lines(file.read_bytes().decode("utf-8"))
        module = file.name[:-5]
        namespace = f"namespace ParserProofs.Runtime.{module}"
        has_describe = False
        for line in lines:
            if not line.startswith(DIRECTIVE):
                continue
            fields = re.split(r"[ \t]+", line[len(DIRECTIVE):].strip(" \t"), maxsplit=6)
            abi = fields[0]
            fn = fields[1] if len(fields) > 1 else ""
            callbacks = fields[2:]
            token_function = abi in ("borrowedTokenScan", "borrowedQueryScan") and BORROWED_TOKEN_FUNCTION.fullmatch(fn)
            if abi in ("borrowedQueryScan", "borrowedMultiQueryScan", "borrowedByteEventScan", "borrowedByteScan"):
                counts = {"borrowedQueryScan": (1,), "borrowedMultiQueryScan": (2, 3, 4, 5), "borrowedByteEventScan": (3, 4),
                          "borrowedByteScan": (2,)}[abi]
                pattern = BORROWED_TOKEN_FUNCTION if token_function else FUNCTION
                numeric_byte_events = (abi == "borrowedByteEventScan" and
                                       fn == "ParserProofs.Runtime.NumericLiteralScanFFI.scan" and
                                       callbacks == ["ParserProofs.Runtime.NumericLiteralScanFFI.byteAt", "ParserProofs.Runtime.NumericLiteralScanFFI.emit"])
                declaration_byte_events = (abi == "borrowedByteEventScan" and
                                           fn == "ParserProofs.Runtime.DeclarationIdentifiersFFI.identifierSpans" and
                                           callbacks == ["ParserProofs.Runtime.DeclarationIdentifiersFFI.byteAt", "ParserProofs.Runtime.DeclarationIdentifiersFFI.emit"])
                shared_tokens = (abi == "borrowedMultiQueryScan" and
                                 fn == "ParserProofs.Runtime.LambdaArrowSelectionFFI.lambdaArrowSelectionFrom" and
                                 callbacks == ["TypeArguments.FFI.readToken", "ParserProofs.Runtime.LambdaArrowSelectionFFI.prefixValid"])
                if not (numeric_byte_events or declaration_byte_events) and (len(callbacks) not in counts or not (shared_tokens or all(pattern.fullmatch(name) for name in (fn, *callbacks)))):
                    raise ValueError(f"Invalid -- @describe directive in {file}: {line}")
            elif abi not in ("word", "scalar", "borrowedTokenScan", "borrowedScalarScan", "borrowedScalarEventScan") or len(fields) > 2:
                raise ValueError(f"Invalid -- @describe directive in {file}: {line}")
            if not fn:
                if namespace not in lines:
                    raise ValueError(f"-- @describe requires a fully qualified function when {file} does not declare {namespace}")
                fn = f"ParserProofs.Runtime.{module}.run"
            elif not (FUNCTION.fullmatch(fn) or token_function):
                raise ValueError(f"-- @describe function must be fully qualified: {file}: {line}")
            if not MODULE.fullmatch(module):
                raise ValueError(f"Lean runtime module name must be alphanumeric: {file}")
            operation = (abi, fn)
            if operation in first_occurrence:
                raise ValueError(f"Duplicate -- @describe {abi} {fn} in {file}; first declared in {first_occurrence[operation]}")
            first_occurrence[operation] = file
            describes.append(f"#describe {abi} {fn}" + (" " + " ".join(callbacks) if callbacks else ""))
            has_describe = True
        if has_describe:
            modules.append(f"ParserProofs.Runtime.{module}")
    if not modules:
        raise ValueError(f"No -- @describe directives found under {runtime_dir}")
    return modules, describes


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--runtime-dir", type=Path, required=True)
    parser.add_argument("--modules-output", type=Path)
    parser.add_argument("--describes-output", type=Path)
    parser.add_argument("--count", action="store_true")
    args = parser.parse_args()
    try:
        modules, describes = discover(args.runtime_dir)
        if args.modules_output:
            args.modules_output.write_text("\n".join(modules) + "\n", encoding="utf-8")
        if args.describes_output:
            args.describes_output.write_text("\n".join(describes) + "\n", encoding="utf-8")
        if args.count:
            print(len(describes))
    except (OSError, UnicodeError, ValueError) as error:
        print(f"error: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
