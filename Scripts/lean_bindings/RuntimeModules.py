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
            buf += " " + lines[idx].split("#", 1)[0]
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
    if glob_spec.endswith((".+", ".*")):
        prefix = glob_spec[:-2]
        rel_prefix = prefix.replace(".", "/")
        # Lake's .* includes the named module and all descendants; .+
        # includes descendants only. The required .* root is validated
        # by the same source-closure check as an imported local module.
        if glob_spec.endswith(".*"):
            results.append(rel_prefix + ".lean")
        root_dir = os.path.join(source_dir, rel_prefix)
        if os.path.isdir(root_dir):
            def fail_walk(error):
                raise RuntimeImportError(f"cannot enumerate Lean target glob {glob_spec}: {error}") from error

            for dirpath, dirnames, filenames in os.walk(root_dir, onerror=fail_walk):
                dirnames.sort()
                for filename in sorted(filenames):
                    if filename.endswith(".lean"):
                        full = os.path.join(dirpath, filename)
                        rel = os.path.relpath(full, source_dir).replace(os.sep, "/")
                        results.append(rel)
    else:
        rel = glob_spec.replace(".", "/") + ".lean"
        if os.path.isfile(os.path.join(source_dir, rel)):
            results.append(rel)
    return results


HEADER_COMMENT_DELIMITER = re.compile(r"/-|-/")
# Unicode \w is the original isalnum + underscore set. Keep the existing
# Lean prime, punctuation and letter-like continuation characters.
HEADER_IDENTIFIER = re.compile(r"[\w.'!?\u2100-\u214f]+")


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
                    delimiter = HEADER_COMMENT_DELIMITER.search(text, pos)
                    if delimiter is None:
                        pos = n
                        break
                    depth += 1 if delimiter[0] == "/-" else -1
                    pos = delimiter.end()
            else:
                break
        return pos

    def read_token(pos: int):
        end = pos
        while end < n:
            if text[end] == "«":
                close = text.find("»", end + 1)
                if close == -1:
                    raise RuntimeImportError(f"{path}: unterminated quoted import identifier")
                end = close + 1
            elif match := HEADER_IDENTIFIER.match(text, end):
                end = match.end()
            else:
                break
        return text[pos:end], end

    while True:
        i = skip_ws_and_comments(i)
        if i >= n:
            break
        tok, next_i = read_token(i)
        if tok in ("prelude", "module", "public", "private", "meta"):
            i = next_i
            continue
        if tok == "import":
            i = skip_ws_and_comments(next_i)
            mod, next_i = read_token(i)
            if mod == "all":
                i = skip_ws_and_comments(next_i)
                mod, next_i = read_token(i)
            if not mod:
                break
            imports.append(mod)
            i = next_i
            continue
        break

    return imports


LOCAL_MODULE_ROOTS = {"ParserProofs", "BackendProofs", "SemaProofs", "KIRProofs"}
RUNTIME_PACKAGES = {"Batteries": "batteries"}
PROOF_ONLY_PACKAGE_ROOTS = (
    "Mathlib", "Aesop", "Qq", "ProofWidgets", "Plausible", "ImportGraph", "LeanSearchClient", "Cli",
)


class RuntimeImportError(RuntimeError):
    pass


def module_components(module: str) -> list:
    # A dot inside a quoted Lean name is part of its filename, not a
    # directory separator (e.g. ParserProofs.«A.B» -> ParserProofs/A.B.lean).
    parts = [part[1:-1] if part.startswith("«") else part
             for part in re.findall(r"«[^»]*»|[^.«»]+", module)]
    if not parts or any(not part or part in (".", "..") or
                        any(ch in part for ch in "/\\\r\n") for part in parts):
        raise RuntimeImportError(f"Unsupported module filename in import {module}")
    return parts


def package_dir(source_dir: str, package: str) -> str:
    return os.path.join(source_dir, ".lake", "packages", package)


def resolve_runtime_modules(source_dir: str, target_name: str, exclude_generated: bool) -> list:
    """Returns (root, rel) pairs: root is "" for this package or a Lake package name."""
    lakefile_path = os.path.join(source_dir, "lakefile.toml")
    globs = parse_target_globs(lakefile_path, target_name)

    visited = set()
    stack = []
    for glob_spec in globs:
        matches = expand_glob(source_dir, glob_spec)
        if not matches and not glob_spec.endswith((".+", ".*")):
            rel = glob_spec.replace(".", "/") + ".lean"
            if not (exclude_generated and is_generated_runtime_rel(rel)):
                raise RuntimeImportError(f"{target_name}: missing explicit Lean target module {rel}")
        stack.extend(("", rel, None) for rel in matches)

    while stack:
        root, rel, importer = stack.pop()
        if (root, rel) in visited:
            continue
        if not root and exclude_generated and is_generated_runtime_rel(rel):
            continue
        base = package_dir(source_dir, root) if root else source_dir
        full_path = os.path.join(base, rel)
        if not os.path.isfile(full_path):
            if root:
                visited.add((root, rel))
                continue
            raise RuntimeImportError(f"{importer or target_name}: missing local Lean module {rel}")
        visited.add((root, rel))
        for mod in parse_header_imports(full_path):
            parts = module_components(mod)
            head = parts[0]
            imp_rel = "/".join(parts) + ".lean"
            if head in PROOF_ONLY_PACKAGE_ROOTS:
                raise RuntimeImportError(
                    f"{os.path.join(base, rel)} imports {mod}, but {head} is proof-only: "
                    f"modules reachable from {target_name} may import only Init, Std and {', '.join(RUNTIME_PACKAGES)}"
                )
            if head in RUNTIME_PACKAGES:
                stack.append((RUNTIME_PACKAGES[head], imp_rel, full_path))
            elif not root and (head in LOCAL_MODULE_ROOTS or os.path.isfile(os.path.join(source_dir, imp_rel))):
                stack.append(("", imp_rel, full_path))

    return sorted(visited)


def main() -> int:
    parser = argparse.ArgumentParser(description="List Lean modules reachable from a Lake library target.")
    parser.add_argument("--source-dir", default="Sources/LeanParser")
    parser.add_argument("--target", default="ParserRuntime")
    parser.add_argument("--exclude-generated", action="store_true")
    parser.add_argument("--format", choices=("paths", "modules", "ir"), default="paths")
    args = parser.parse_args()

    source_dir = args.source_dir.rstrip("/")
    try:
        entries = resolve_runtime_modules(source_dir, args.target, args.exclude_generated)
    except RuntimeImportError as error:
        print(f"error: {error}", file=sys.stderr)
        return 1
    # Validate every input before printing any IR paths. Callers consuming a
    # list must never receive a seemingly usable prefix of an incomplete build.
    if args.format == "ir":
        paths = []
        for root, rel in entries:
            base = f"{source_dir}/.lake/packages/{root}" if root else source_dir
            ir = f"{base}/.lake/build/ir/{rel[:-5]}.c"
            if not os.path.isfile(ir):
                print(f"error: Missing Lean IR {ir}. Run lake build ParserRuntime first.", file=sys.stderr)
                return 1
            paths.append(ir)
        for ir in paths:
            print(ir)
        return 0

    for root, rel in entries:
        base = f"{source_dir}/.lake/packages/{root}" if root else source_dir
        if args.format == "paths":
            # Lake package sources are pinned by lake-manifest.json, which the fingerprint hashes.
            if not root:
                print(f"{base}/{rel}")
        elif args.format == "modules":
            print(".".join(f"«{part}»" if "." in part else part
                           for part in rel[:-5].split("/")))
    return 0


if __name__ == "__main__":
    sys.exit(main())
