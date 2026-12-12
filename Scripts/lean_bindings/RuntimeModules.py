#!/usr/bin/env python3
import argparse
import fnmatch
import os
import re
import sys


def parse_target_globs(lakefile_path: str, target_name: str) -> list:
    with open(lakefile_path, "r", encoding="utf-8") as f:
        lines = f.readlines()

    in_lean_lib = False
    current_name = None
    current_roots = None
    current_globs = None

    def extract_array(start_idx: int, initial_rhs: str):
        buf = initial_rhs
        idx = start_idx
        while "]" not in buf and idx + 1 < len(lines):
            idx += 1
            buf += " " + lines[idx]
        bracket_start = buf.find("[")
        bracket_end = buf.find("]", bracket_start + 1)
        if bracket_start == -1 or bracket_end == -1:
            return [], idx
        inner = buf[bracket_start + 1 : bracket_end]
        return re.findall(r'"([^"]+)"', inner), idx

    def finish_section():
        if in_lean_lib and current_name == target_name:
            if current_globs is not None:
                return current_globs
            if current_roots is not None:
                return current_roots
            return [target_name]
        return None

    idx = 0
    while idx < len(lines):
        raw = lines[idx]
        stripped = raw.split("#", 1)[0].strip()
        if stripped.startswith("["):
            found = finish_section()
            if found is not None:
                return found
            in_lean_lib = stripped == "[[lean_lib]]"
            current_name = None
            current_roots = None
            current_globs = None
            idx += 1
            continue

        if in_lean_lib and "=" in stripped:
            key, rhs = [part.strip() for part in stripped.split("=", 1)]
            if key == "name":
                m = re.match(r'^"([^"]+)"$', rhs)
                if m:
                    current_name = m.group(1)
            elif key == "roots":
                current_roots, idx = extract_array(idx, rhs)
            elif key == "globs":
                current_globs, idx = extract_array(idx, rhs)
        idx += 1

    found = finish_section()
    if found is not None:
        return found
    raise RuntimeError(f"lean_lib target '{target_name}' not found in {lakefile_path}")


def is_generated_runtime_rel(rel_path: str) -> bool:
    if rel_path == "ParserProofs/GeneratedEnumCodes.lean":
        return True
    if not rel_path.startswith("ParserProofs/Runtime/"):
        return False
    base = os.path.basename(rel_path)
    return base == "TypedScalar.lean" or fnmatch.fnmatch(base, "TypedDispatch*.lean")


def expand_glob(source_dir: str, glob_spec: str) -> list:
    results = []
    if glob_spec.endswith(".+"):
        prefix = glob_spec[:-2]
        rel_prefix = prefix.replace(".", "/")
        root_file = os.path.join(source_dir, rel_prefix + ".lean")
        if os.path.isfile(root_file):
            results.append(rel_prefix + ".lean")
        root_dir = os.path.join(source_dir, rel_prefix)
        if os.path.isdir(root_dir):
            for dirpath, dirnames, filenames in os.walk(root_dir):
                dirnames.sort()
                for filename in sorted(filenames):
                    if filename.endswith(".lean"):
                        full = os.path.join(dirpath, filename)
                        rel = os.path.relpath(full, source_dir).replace(os.sep, "/")
                        results.append(rel)
    elif glob_spec.endswith(".*"):
        prefix = glob_spec[:-2]
        rel_prefix = prefix.replace(".", "/")
        root_file = os.path.join(source_dir, rel_prefix + ".lean")
        if os.path.isfile(root_file):
            results.append(rel_prefix + ".lean")
        root_dir = os.path.join(source_dir, rel_prefix)
        if os.path.isdir(root_dir):
            for filename in sorted(os.listdir(root_dir)):
                if filename.endswith(".lean"):
                    full = os.path.join(root_dir, filename)
                    if os.path.isfile(full):
                        rel = os.path.relpath(full, source_dir).replace(os.sep, "/")
                        results.append(rel)
    else:
        rel = glob_spec.replace(".", "/") + ".lean"
        if os.path.isfile(os.path.join(source_dir, rel)):
            results.append(rel)
    return results


def parse_header_imports(path: str) -> list:
    with open(path, "r", encoding="utf-8") as f:
        text = f.read()

    n = len(text)
    i = 0
    imports = []

    def skip_ws_and_comments(pos: int) -> int:
        while pos < n:
            ch = text[pos]
            if ch in " \t\r\n":
                pos += 1
            elif ch == "-" and pos + 1 < n and text[pos + 1] == "-":
                nl = text.find("\n", pos + 2)
                pos = n if nl == -1 else nl + 1
            elif ch == "/" and pos + 1 < n and text[pos + 1] == "-":
                depth = 1
                pos += 2
                while pos < n and depth > 0:
                    if text[pos] == "/" and pos + 1 < n and text[pos + 1] == "-":
                        depth += 1
                        pos += 2
                    elif text[pos] == "-" and pos + 1 < n and text[pos + 1] == "/":
                        depth -= 1
                        pos += 2
                    else:
                        pos += 1
            else:
                break
        return pos

    def read_token(pos: int):
        end = pos
        while end < n and (text[end].isalnum() or text[end] in "_."):
            end += 1
        return text[pos:end], end

    while True:
        i = skip_ws_and_comments(i)
        if i >= n:
            break
        tok, next_i = read_token(i)
        if tok == "prelude":
            i = next_i
            continue
        if tok == "import":
            i = skip_ws_and_comments(next_i)
            mod, next_i = read_token(i)
            if not mod:
                break
            imports.append(mod)
            i = next_i
            continue
        break

    return imports


def resolve_runtime_modules(source_dir: str, target_name: str, exclude_generated: bool) -> list:
    lakefile_path = os.path.join(source_dir, "lakefile.toml")
    globs = parse_target_globs(lakefile_path, target_name)

    visited = set()
    stack = []
    for glob_spec in globs:
        for rel in expand_glob(source_dir, glob_spec):
            if exclude_generated and is_generated_runtime_rel(rel):
                continue
            if rel not in visited:
                stack.append(rel)

    while stack:
        rel = stack.pop()
        if rel in visited:
            continue
        if exclude_generated and is_generated_runtime_rel(rel):
            continue
        full_path = os.path.join(source_dir, rel)
        if not os.path.isfile(full_path):
            continue
        visited.add(rel)
        for mod in parse_header_imports(full_path):
            imp_rel = mod.replace(".", "/") + ".lean"
            if imp_rel in visited:
                continue
            if exclude_generated and is_generated_runtime_rel(imp_rel):
                continue
            if os.path.isfile(os.path.join(source_dir, imp_rel)):
                stack.append(imp_rel)

    return sorted(visited)


def main() -> int:
    parser = argparse.ArgumentParser(description="List Lean modules reachable from a Lake library target.")
    parser.add_argument("--source-dir", default="Sources/LeanParser")
    parser.add_argument("--target", default="ParserRuntime")
    parser.add_argument("--exclude-generated", action="store_true")
    parser.add_argument("--format", choices=("paths", "modules", "ir"), default="paths")
    args = parser.parse_args()

    source_dir = args.source_dir.rstrip("/")
    rels = resolve_runtime_modules(source_dir, args.target, args.exclude_generated)
    for rel in rels:
        if args.format == "paths":
            print(f"{source_dir}/{rel}")
        elif args.format == "modules":
            print(rel[:-5].replace("/", "."))
        elif args.format == "ir":
            print(f"{source_dir}/.lake/build/ir/{rel[:-5]}.c")
    return 0


if __name__ == "__main__":
    sys.exit(main())
