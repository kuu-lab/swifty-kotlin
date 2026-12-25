#!/usr/bin/env python3
"""Discover annotated runtime bindings with the same line contract as the shell build."""
import argparse
import os
from pathlib import Path
import re
import sys

MODULE = re.compile(r"[A-Za-z][A-Za-z0-9]*\Z")
FUNCTION = re.compile(r"ParserProofs\.Runtime\.[A-Za-z][A-Za-z0-9]*\.[A-Za-z_][A-Za-z0-9_]*\Z")
DIRECTIVE = "-- @describe "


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
        lines = file.read_bytes().decode("utf-8").split("\n")
        module = file.name[:-5]
        namespace = f"namespace ParserProofs.Runtime.{module}"
        has_describe = False
        for line in lines:
            if not line.startswith(DIRECTIVE):
                continue
            fields = re.split(r"[ \t]+", line[len(DIRECTIVE):].strip(" \t"), maxsplit=2)
            abi = fields[0]
            fn = fields[1] if len(fields) > 1 else ""
            if abi not in ("word", "scalar") or len(fields) > 2:
                raise ValueError(f"Invalid -- @describe directive in {file}: {line}")
            if not fn:
                if namespace not in lines:
                    raise ValueError(f"-- @describe requires a fully qualified function when {file} does not declare {namespace}")
                fn = f"ParserProofs.Runtime.{module}.run"
            elif not FUNCTION.fullmatch(fn):
                raise ValueError(f"-- @describe function must be fully qualified: {file}: {line}")
            if not MODULE.fullmatch(module):
                raise ValueError(f"Lean runtime module name must be alphanumeric: {file}")
            operation = (abi, fn)
            if operation in first_occurrence:
                raise ValueError(f"Duplicate -- @describe {abi} {fn} in {file}; first declared in {first_occurrence[operation]}")
            first_occurrence[operation] = file
            describes.append(f"#describe {abi} {fn}")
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
