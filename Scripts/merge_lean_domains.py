#!/usr/bin/env python3
"""Merge Lean modules that share a domain, up to about 1000 lines.

A domain is the first CamelCase word of the file name. Runtime modules drop a
trailing Runtime or FFI before that word, and spellings that differ only by
case (Jvm and JVM) share a domain. ParserProofs, ParserProofs/Runtime, and
TestSources/ParserProofs/Tests stay separate. A proof module the runtime library reaches
does not merge with one it does not reach.

Files already over 1000 lines stay as they are. Merged sources keep their
namespaces. Each source sits in its own section so a top-level `open` does not
leak into the next source. Runtime `@describe` lines name the original
function, so the C symbol does not follow the new file name.

Run from the repository root:

    python3 Scripts/merge_lean_domains.py          # print the plan
    python3 Scripts/merge_lean_domains.py --apply  # write it
"""

from __future__ import annotations

import os
import re
import sys
from collections import Counter, defaultdict

from check_lean_native_decide import TOKEN as LEAN_TOKEN, QUOTED, BLOCK_DELIMITER

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SOURCE = os.path.join(ROOT, "Sources", "LeanParser")
BUDGET = 1000
PINNED = {"ParserProofs/MethodDescriptor.lean"}
COMMENT = (
    "-- Each source is wrapped in `section` so a top-level `open` stays inside that source."
)

sys.path.insert(0, os.path.join(ROOT, "Scripts", "lean_bindings"))
import RuntimeModules  # noqa: E402
from check_lean_native_decide import code_tokens  # noqa: E402

IMPORT_RE = re.compile(r"^import\s+([A-Za-z_][A-Za-z0-9_.]*)\s*$")
TOKEN_RE = re.compile(r"[A-Z]+(?![a-z])|[A-Z][a-z]+|[0-9]+")
DECL_RE = re.compile(
    r"^(?:(?:private|protected|noncomputable|unsafe|partial|scoped)\s+)*"
    r"(?:def|theorem|lemma|abbrev|structure|inductive|class|axiom|opaque|instance)\s+"
    r"(?:«[^»]+»|[A-Za-z_][A-Za-z0-9_']*)"
)
NS_RE = re.compile(r"^namespace\s+(\S+)\s*$")
END_RE = re.compile(r"^end(?:\s+(\S+))?\s*$")
SECTION_RE = re.compile(r"^section(?:\s+(\S+))?\s*$")
MUTUAL_RE = re.compile(r"^mutual\s*$")
# The directive is a single comment line; \s would also consume a following end.
DESCRIBE_RE = re.compile(r"^-- @describe (word|scalar)(?:[ \t]+(\S+))?[ \t]*$", re.M)
INIT_RE = re.compile(r"initialize_leanParserProofs_ParserProofs_Runtime_([A-Za-z][A-Za-z0-9]*)")
IDENT_RE = re.compile(r"[A-Za-z][A-Za-z0-9]*")


class ScanError(Exception):
    pass


def tokens(stem: str) -> list[str]:
    found = TOKEN_RE.findall(stem)
    return found or [stem]


def split_dotted(name: str) -> list[str]:
    parts: list[str] = []
    buf = ""
    depth = 0
    for ch in name:
        if ch == "«":
            depth += 1
            buf += ch
        elif ch == "»":
            depth = max(0, depth - 1)
            buf += ch
        elif ch == "." and depth == 0:
            if buf:
                parts.append(buf)
            buf = ""
        else:
            buf += ch
    if buf:
        parts.append(buf)
    return parts


def strip_comments(text: str) -> str:
    """Mask Lean comments/literals before scanning declaration and scope syntax."""
    out: list[str] = []
    pos = 0
    while match := LEAN_TOKEN.search(text, pos):
        out.append(text[pos:match.start()])
        end = match.end()
        if match[0] == "--":
            newline = text.find("\n", end)
            end = len(text) if newline < 0 else newline
        elif match[0] == "/-":
            depth = 1
            while depth:
                marker = BLOCK_DELIMITER.search(text, end)
                if marker is None:
                    raise ScanError("unterminated Lean block comment")
                end = marker.end()
                depth += 1 if marker[0] == "/-" else -1
        elif match["raw"]:
            terminator = '"' + match["hashes"]
            close = text.find(terminator, end)
            if close < 0:
                raise ScanError("unterminated Lean raw string")
            end = close + len(terminator)
        elif match["string"]:
            close = QUOTED.match(text, end)
            if close is None:
                raise ScanError("unterminated Lean string")
            end = close.end()
        elif not match["char"]:
            out.append(match[0])
            pos = end
            continue
        # Preserve token separation and newlines, including a comment with no
        # adjacent whitespace (Lean treats it as a separator).
        out.append("".join("\n" if char == "\n" else " " for char in text[match.start():end]))
        pos = end
    out.append(text[pos:])
    return "".join(out)


def scan_decls(text: str) -> set[tuple[tuple[str, ...], str]] | None:
    stack: list[tuple[str, str | None]] = []
    found: set[tuple[tuple[str, ...], str]] = set()
    try:
        for raw in strip_comments(text).splitlines():
            if raw.startswith((" ", "\t")) or not raw.strip():
                continue
            if MUTUAL_RE.match(raw):
                stack.append(("mut", None))
                continue
            if section := SECTION_RE.match(raw):
                stack.append(("sec", section.group(1)))
                continue
            ns = NS_RE.match(raw)
            if ns:
                for part in split_dotted(ns.group(1)):
                    stack.append(("ns", part))
                continue
            end = END_RE.match(raw)
            if end:
                if end.group(1):
                    # A named section's scope is not a declaration namespace.
                    if stack and stack[-1] == ("sec", end.group(1)):
                        stack.pop()
                        continue
                    parts = split_dotted(end.group(1))
                    tail = stack[-len(parts) :]
                    if len(tail) != len(parts) or any(
                        frame != ("ns", part) for frame, part in zip(tail, parts)
                    ):
                        raise ScanError(raw)
                    del stack[-len(parts) :]
                elif not stack:
                    raise ScanError(raw)
                else:
                    stack.pop()
                continue
            decl = DECL_RE.match(raw)
            if not decl:
                continue
            name = decl.group(0).split()[-1]
            ns_name = tuple(part for kind, part in stack if kind == "ns" and part)
            found.add((ns_name, name))
    except ScanError:
        return None
    # Lean permits namespaces and sections to remain open at module EOF.
    # Their implicit close will not happen when another source is appended
    # inside a merged module, so leave these sources in separate files.
    if stack:
        return None
    return found


def layer_of(rel: str) -> str | None:
    if rel.startswith("ParserProofs/Runtime/"):
        return "runtime"
    if rel.startswith("TestSources/ParserProofs/Tests/"):
        return "tests"
    if rel.startswith("ParserProofs/Contracts/"):
        return "contracts"
    if rel.startswith("ParserProofs/") and rel.count("/") == 1:
        return "proof"
    return None


def module_of(rel: str) -> str:
    return rel.removeprefix("TestSources/")[: -len(".lean")].replace("/", ".")


def dest_rel(layer: str, name: str) -> str:
    if layer == "runtime":
        return f"ParserProofs/Runtime/{name}.lean"
    if layer == "tests":
        return f"TestSources/ParserProofs/Tests/{name}.lean"
    if layer == "contracts":
        return f"ParserProofs/Contracts/{name}.lean"
    return f"ParserProofs/{name}.lean"


def domain_stem(stem: str, layer: str) -> str:
    key = stem
    if layer == "runtime":
        if key.endswith("Runtime") and len(key) > len("Runtime"):
            key = key[: -len("Runtime")]
        if key.endswith("FFI") and len(key) > len("FFI"):
            key = key[: -len("FFI")]
    return key


def generated_module(mod: str) -> bool:
    return mod in {
        "ParserProofs.GeneratedEnumCodes",
        "ParserProofs.Runtime.TypedScalar",
    } or mod.startswith("ParserProofs.Runtime.TypedDispatch")


def read_text(path: str) -> str:
    with open(path, encoding="utf-8") as handle:
        return handle.read()


def header_lines(text: str) -> tuple[dict[int, str], set[int]]:
    """Recognize active header lines, not identical text inside comments/literals."""
    first_token: dict[int, str] = {}
    for token, line in code_tokens(text):
        first_token.setdefault(line, token)
    imports = {}
    settings = set()
    lines = text.splitlines()
    for index, line in enumerate(lines, 1):
        if first_token.get(index) == "import" and (match := IMPORT_RE.match(line)):
            imports[index] = match.group(1)
        elif first_token.get(index) == "set_option" and line.strip() == "set_option warningAsError true":
            settings.add(index)
    # Remove the tool's canonical generated header comment only before the
    # first body token, never if an identical line is part of a string value.
    first_body = min((line for line in first_token if line not in imports and line not in settings),
                     default=len(lines) + 1)
    comments = set()
    for index, line in enumerate(lines, 1):
        if line != COMMENT:
            continue
        next_line = index + 1
        while next_line <= len(lines) and not lines[next_line - 1].strip():
            next_line += 1
        # Already-merged sections can contain nested canonical comments; the
        # next real section command distinguishes them from literal content.
        if index < first_body or (next_line <= len(lines)
                and lines[next_line - 1] == "section"
                and first_token.get(next_line) == "section"):
            comments.add(index)
    return imports, settings | comments


def import_mods(text: str) -> list[str]:
    imports, _ = header_lines(text)
    return list(imports.values())


def body_without_header(text: str) -> str:
    imports, settings = header_lines(text)
    return "\n".join(line for index, line in enumerate(text.splitlines(), 1)
                     if index not in imports and index not in settings).strip("\n")


def body_is_wrapped_sections(body: str) -> bool:
    from check_lean_native_decide import code_tokens

    # Recognize complete existing section wrappers with nested sections.
    # Ignore text inside comments/strings and reject code between wrappers.
    try:
        active: dict[int, list[str]] = {}
        for token, line in code_tokens(body):
            active.setdefault(line, []).append(token)
    except ValueError:
        return False
    if not active or scan_decls(body) is None:
        return False
    lines = body.split("\n")
    depth = 0
    saw_inner = False
    for line, tokens in active.items():
        raw = lines[line - 1]
        if tokens == ["section"] and not raw.startswith((" ", "\t")):
            depth += 1
            if depth > 1:
                saw_inner = True
        elif tokens == ["end"] and not raw.startswith((" ", "\t")):
            depth -= 1
            if depth < 0:
                return False
        elif depth == 0:
            return False
    return depth == 0 and saw_inner


def active_describes(text: str):
    """Yield column-zero describe directives, excluding opaque Lean payloads."""
    from check_lean_native_decide import code_tokens

    lines = text.split("\n")
    for token, line in code_tokens(text, include_line_comments=True):
        if not token.startswith("-- @describe ") or token != lines[line - 1]:
            continue
        match = DESCRIBE_RE.fullmatch(token)
        if match:
            yield line - 1, match


def explicit_describe(text: str, stem: str) -> str:
    lines = text.split("\n")
    for index, match in active_describes(text):
        if not match.group(2):
            lines[index] = f"-- @describe {match.group(1)} ParserProofs.Runtime.{stem}.run"
    return "\n".join(lines)


def describe_names(text: str, stem: str) -> list[str]:
    names = []
    for _, match in active_describes(text):
        fn = match.group(2) or f"ParserProofs.Runtime.{stem}.run"
        names.append(f"{match.group(1)} {fn}")
    return names


class Source:
    def __init__(self, rel: str, text: str, reachable: bool):
        self.rel = rel
        self.text = text
        self.layer = layer_of(rel) or ""
        self.stem = os.path.basename(rel)[: -len(".lean")]
        self.module = module_of(rel)
        self.lines = text.count("\n") + (0 if text.endswith("\n") or text == "" else 1)
        self.imports = import_mods(text)
        self.reachable = reachable
        self.decls = scan_decls(text)
        self.pinned = rel in PINNED

    @property
    def directory(self) -> str:
        return os.path.dirname(self.rel)


def load_sources() -> list[Source]:
    reachable = {
        rel
        for pkg, rel in RuntimeModules.resolve_runtime_modules(SOURCE, "ParserRuntime", True)
        if not pkg
    }
    sources = []
    for source_root in ("ParserProofs", "TestSources/ParserProofs/Tests"):
        for dirpath, dirnames, filenames in os.walk(os.path.join(SOURCE, source_root)):
            dirnames[:] = [name for name in dirnames if name != ".lake"]
            for filename in filenames:
                if not filename.endswith(".lean"):
                    continue
                full = os.path.join(dirpath, filename)
                rel = os.path.relpath(full, SOURCE).replace(os.sep, "/")
                if RuntimeModules.is_generated_runtime_rel(rel):
                    continue
                if layer_of(rel) is None:
                    continue
                sources.append(Source(rel, read_text(full), rel in reachable))
    return sources


def canonical_domains(sources: list[Source]) -> dict[tuple[str, str, str], str]:
    groups: dict[tuple[str, str], set[str]] = defaultdict(set)
    raw: dict[Source, tuple[str, str, str]] = {}
    for source in sources:
        pool = "reach" if source.layer == "proof" and source.reachable else "open"
        if source.layer != "proof":
            pool = "-"
        token = tokens(domain_stem(source.stem, source.layer))[0]
        raw[source] = (source.layer, pool, token)
        groups[(source.layer, pool)].add(token)
    canon: dict[tuple[str, str, str], str] = {}
    for (layer, pool), tokens_here in groups.items():
        by_fold: dict[str, list[str]] = defaultdict(list)
        for token in tokens_here:
            by_fold[token.casefold()].append(token)
        for folded in by_fold.values():
            caps = [token for token in folded if token.isupper()]
            chosen = sorted(caps, key=len)[-1] if caps else sorted(folded)[0]
            for token in folded:
                canon[(layer, pool, token)] = chosen
    return {id(source): canon[raw[source]] for source in sources}


def chunk_lines(text: str) -> int:
    body = body_without_header(text)
    if not body:
        return 2
    return body.count("\n") + 1 + 2


def estimate(files: list[Source]) -> int:
    imports = {mod for source in files for mod in source.imports}
    return sum(chunk_lines(source.text) for source in files) + len(imports) + 5 + max(0, len(files) - 1)


def project_deps(sources: list[Source]) -> dict[str, set[str]]:
    known = {source.module for source in sources}
    return {
        source.module: {mod for mod in source.imports if mod in known}
        for source in sources
    }


def merge_would_cycle(deps: dict[str, set[str]], members: set[str]) -> bool:
    # Contracting members creates a cycle when a path leaves the set and returns.
    seen: set[str] = set()
    queue = list(members)
    while queue:
        node = queue.pop()
        outside = node not in members
        for nxt in deps.get(node, ()):
            if nxt in members:
                if outside:
                    return True
                continue
            if nxt not in seen:
                seen.add(nxt)
                queue.append(nxt)
    return False


def namespaces_conflict(left: Source, right: Source) -> bool:
    if left.decls is None or right.decls is None:
        return True
    left_spaces = {ns for ns, _name in left.decls}
    right_spaces = {ns for ns, _name in right.decls}
    for ns_a in left_spaces:
        for ns_b in right_spaces:
            if ns_a == ns_b or ns_a[: len(ns_b)] == ns_b or ns_b[: len(ns_a)] == ns_a:
                return True
    return False


def can_join(current: list[Source], source: Source, deps: dict[str, set[str]]) -> bool:
    if source.lines > BUDGET or source.pinned:
        return False
    if frozenset(source.imports) != frozenset(current[0].imports):
        return False
    if any(namespaces_conflict(item, source) for item in current):
        return False
    modules = {item.module for item in current}
    modules.add(source.module)
    if estimate(current + [source]) > BUDGET or merge_would_cycle(deps, modules):
        return False
    return True


def pack(files: list[Source], deps: dict[str, set[str]]) -> list[list[Source]]:
    remaining = sorted(files, key=lambda source: source.stem)
    bins: list[list[Source]] = []
    while remaining:
        seed = remaining.pop(0)
        if seed.lines > BUDGET or seed.pinned or seed.decls is None:
            bins.append([seed])
            continue
        current = [seed]
        later: list[Source] = []
        for source in remaining:
            if can_join(current, source, deps):
                current.append(source)
            else:
                later.append(source)
        bins.append(current)
        remaining = later
    return bins


def colliding(files: list[Source]) -> set[str]:
    owner: dict[tuple[tuple[str, ...], str], Source] = {}
    bad: set[str] = set()
    for source in files:
        if source.decls is None:
            bad.add(source.rel)
            continue
        for decl in source.decls:
            previous = owner.get(decl)
            if previous is not None and previous is not source:
                bad.add(source.rel)
            else:
                owner[decl] = source
    return bad


def bad_rels(files: list[Source], deps: dict[str, set[str]]) -> set[str]:
    found: set[str] = set()
    for bin_files in pack(files, deps):
        if len(bin_files) > 1:
            found.update(colliding(bin_files))
    return found


def eject_clean(files: list[Source], deps: dict[str, set[str]]) -> tuple[list[list[Source]], list[str]]:
    notes: list[str] = []
    remaining = list(files)
    ejected: list[Source] = []
    while True:
        bad = bad_rels(remaining, deps)
        if not bad:
            break
        moved = [source for source in remaining if source.rel in bad]
        remaining = [source for source in remaining if source.rel not in bad]
        ejected.extend(moved)
        notes.append(", ".join(sorted(bad)))
        if not remaining:
            break
    bins = pack(remaining, deps) if remaining else []
    bins.extend([source] for source in ejected)
    return bins, notes


def quotient_has_cycle(deps: dict[str, set[str]], bins: list[Bin]) -> bool:
    owner: dict[str, int] = {}
    for index, bin in enumerate(bins):
        for source in bin.files:
            owner[source.module] = index
    edges: dict[int, set[int]] = defaultdict(set)
    for mod, dests in deps.items():
        for dest in dests:
            left, right = owner[mod], owner[dest]
            if left != right:
                edges[left].add(right)
    indeg = {index: 0 for index in range(len(bins))}
    for dests in edges.values():
        for dest in dests:
            indeg[dest] += 1
    ready = [index for index, degree in indeg.items() if degree == 0]
    seen = 0
    while ready:
        index = ready.pop()
        seen += 1
        for dest in edges[index]:
            indeg[dest] -= 1
            if indeg[dest] == 0:
                ready.append(dest)
    return seen != len(bins)


def span_name(files: list[Source]) -> str:
    if len(files) == 1:
        return files[0].stem
    parsed = [tokens(source.stem) for source in files]
    prefix: list[str] = []
    for index in range(min(len(parts) for parts in parsed)):
        column = {parts[index] for parts in parsed}
        if len(column) == 1:
            prefix.append(parsed[0][index])
        else:
            break
    first = parsed[0][len(prefix) :]
    last = parsed[-1][len(prefix) :]
    if not first or not last:
        return "".join(prefix) or files[0].stem
    if first[0] == last[0]:
        return "".join(prefix + [first[0]])
    return "".join(prefix + [first[0], "To", last[0]])


def allocate(name: str, files: list[Source], used: set[tuple[str, str]]) -> str:
    directory = files[0].directory
    members = {source.stem for source in files}
    candidates = [name, files[0].stem + "And" + tokens(files[-1].stem)[-1], files[0].stem]
    if len(files) > 2:
        candidates.append(files[1].stem)
    for candidate in candidates:
        if not IDENT_RE.fullmatch(candidate):
            continue
        taken = (directory, candidate) in used and candidate not in members
        if taken:
            continue
        used.add((directory, candidate))
        return candidate
    raise SystemExit(f"no free module name for {directory}/{name}")


class Bin:
    def __init__(self, files: list[Source], name: str):
        self.files = files
        self.name = name
        self.layer = files[0].layer
        self.rel = dest_rel(self.layer, name)
        self.module = module_of(self.rel)

    @property
    def merged(self) -> bool:
        return len(self.files) > 1


def topo(files: list[Source]) -> list[Source]:
    by_module = {source.module: source for source in files}
    inside = set(by_module)
    deps = {
        source.module: sorted(mod for mod in source.imports if mod in inside and mod != source.module)
        for source in files
    }
    waiting = {module: set(need) for module, need in deps.items()}
    ready = sorted(module for module, need in waiting.items() if not need)
    ordered: list[Source] = []
    while ready:
        module = ready.pop(0)
        ordered.append(by_module[module])
        for other, need in waiting.items():
            if module in need:
                need.remove(module)
                if not need and other not in {item.module for item in ordered} and other not in ready:
                    ready.append(other)
        ready.sort()
    if len(ordered) != len(files):
        raise ScanError("import cycle")
    return ordered


def render(bin: Bin, module_map: dict[str, str]) -> str:
    ordered = topo(bin.files)
    imports: list[str] = []
    seen: set[str] = set()
    chunks: list[str] = []
    for source in ordered:
        for mod in source.imports:
            mapped = module_map.get(mod, mod)
            if mapped == bin.module or mapped in seen:
                continue
            seen.add(mapped)
            imports.append(f"import {mapped}")
        body = body_without_header(source.text)
        if source.layer == "runtime":
            body = explicit_describe(body, source.stem)
        if not body_is_wrapped_sections(body):
            body = f"section\n{body}\nend"
        chunks.append(body)
    imports.sort()
    parts = []
    if imports:
        parts.append("\n".join(imports))
        parts.append("")
    parts.append("set_option warningAsError true")
    parts.append("")
    parts.append(COMMENT)
    parts.append("")
    parts.append("\n\n".join(chunks))
    parts.append("")
    return "\n".join(parts)


def shrink_over_budget(bins: list[Bin], module_map: dict[str, str]) -> tuple[list[Bin], list[str]]:
    notes: list[str] = []
    kept: list[Bin] = []
    taken = {bin.rel for bin in bins}
    for bin in bins:
        if not bin.merged:
            kept.append(bin)
            continue
        changed = False
        while len(bin.files) > 1 and len(render(bin, module_map).splitlines()) > BUDGET:
            moved = bin.files[-1]
            bin.files = bin.files[:-1]
            changed = True
            notes.append(f"{moved.stem} stays separate so {bin.name} can stay within {BUDGET} lines")
            single = Bin([moved], moved.stem)
            taken.add(single.rel)
            kept.append(single)
        if not changed:
            kept.append(bin)
            continue
        taken.discard(bin.rel)
        if len(bin.files) == 1:
            bin.name = bin.files[0].stem
        else:
            bin.name = span_name(bin.files)
        bin.rel = dest_rel(bin.layer, bin.name)
        if bin.rel in taken:
            bin.name = bin.files[0].stem + "And" + tokens(bin.files[-1].stem)[-1]
            bin.rel = dest_rel(bin.layer, bin.name)
        bin.module = module_of(bin.rel)
        taken.add(bin.rel)
        kept.append(bin)
    return kept, notes


def payload(text: str, stem: str, runtime: bool) -> Counter[str]:
    if runtime:
        text = explicit_describe(text, stem)
    counts: Counter[str] = Counter()
    for line in body_without_header(text).splitlines():
        if line.strip():
            counts[line] += 1
    return counts


def build_plan(sources: list[Source]) -> tuple[list[Bin], list[str]]:
    deps = project_deps(sources)
    domains = canonical_domains(sources)
    grouped: dict[tuple[str, str, str], list[Source]] = defaultdict(list)
    notes: list[str] = []
    for source in sources:
        if source.pinned:
            grouped[("pinned", source.rel, source.stem)].append(source)
            continue
        pool = "reach" if source.layer == "proof" and source.reachable else "open"
        if source.layer != "proof":
            pool = "-"
        token = tokens(domain_stem(source.stem, source.layer))[0]
        domain = domains[id(source)]
        grouped[(source.layer, pool, domain)].append(source)
        if token != domain:
            notes.append(f"{source.rel} joins domain {domain}")

    used: set[tuple[str, str]] = {(source.directory, source.stem) for source in sources}
    planned: list[list[Source]] = []
    for key in sorted(grouped, key=lambda item: (item[0], item[1], item[2])):
        files = grouped[key]
        if key[0] == "pinned" or len(files) == 1:
            planned.append(files)
            continue
        bins, ejected = eject_clean(files, deps)
        notes.extend(f"ejected {item}" for item in ejected)
        planned.extend(bins)

    named: list[Bin] = []
    multi = []
    for files in planned:
        if len(files) == 1:
            named.append(Bin(files, files[0].stem))
        else:
            multi.append(files)
    for files in multi:
        name = allocate(span_name(files), files, used)
        named.append(Bin(files, name))
    if quotient_has_cycle(deps, named):
        raise SystemExit("merged modules still import each other in a cycle")
    return named, notes


def module_map_for(bins: list[Bin]) -> dict[str, str]:
    mapping = {}
    for bin in bins:
        for source in bin.files:
            mapping[source.module] = bin.module
    return mapping


def check_plan(sources: list[Source], bins: list[Bin], module_map: dict[str, str], rendered: dict[str, str]) -> None:
    before: Counter[str] = Counter()
    after: Counter[str] = Counter()
    for source in sources:
        before.update(payload(source.text, source.stem, source.layer == "runtime"))
    extra_section = 0
    extra_end = 0
    for bin in bins:
        if bin.merged:
            text = rendered[bin.rel]
            if len(text.splitlines()) > BUDGET:
                raise SystemExit(f"{bin.rel} is {len(text.splitlines())} lines")
            after.update(payload(text, bin.name, bin.layer == "runtime"))
            for source in bin.files:
                body = body_without_header(source.text)
                if source.layer == "runtime":
                    body = explicit_describe(body, source.stem)
                if not body_is_wrapped_sections(body):
                    extra_section += 1
                    extra_end += 1
                if describe_names(source.text, source.stem) != describe_names(
                    explicit_describe(source.text, source.stem), source.stem
                ):
                    raise SystemExit(f"describe rewrite drifted in {source.rel}")
        else:
            after.update(payload(bin.files[0].text, bin.files[0].stem, bin.layer == "runtime"))
    after[ "section" ] -= extra_section
    after["end"] -= extra_end
    if before != after:
        missing = before - after
        added = after - before
        sample_missing = ", ".join(repr(line) for line, _ in list(missing.items())[:8])
        sample_added = ", ".join(repr(line) for line, _ in list(added.items())[:8])
        raise SystemExit(
            f"payload mismatch missing={sum(missing.values())} [{sample_missing}] "
            f"added={sum(added.values())} [{sample_added}]"
        )

    live = {bin.module for bin in bins}
    for bin in bins:
        text = rendered[bin.rel] if bin.merged else bin.files[0].text
        for mod in import_mods(explicit_describe(text, bin.name) if False else text):
            mapped = module_map.get(mod, mod)
            if mapped.startswith("ParserProofs") and mapped not in live and not generated_module(mapped):
                raise SystemExit(f"{bin.rel} imports missing module {mapped}")

    before_desc = []
    after_desc = []
    for source in sources:
        if source.layer == "runtime":
            before_desc.extend(describe_names(source.text, source.stem))
    for bin in bins:
        if bin.layer != "runtime":
            continue
        text = rendered[bin.rel] if bin.merged else bin.files[0].text
        after_desc.extend(describe_names(text, bin.name))
    if sorted(before_desc) != sorted(after_desc):
        lost = sorted(set(before_desc) - set(after_desc))[:12]
        gained = sorted(set(after_desc) - set(before_desc))[:12]
        raise SystemExit(f"resolved @describe set changed lost={lost} gained={gained}")


def rewrite_imports(text: str, module_map: dict[str, str], self_module: str | None) -> str:
    lines = []
    seen: set[str] = set()
    newline = text.endswith("\n")
    imports, _ = header_lines(text)
    for index, line in enumerate(text.splitlines(), 1):
        if index not in imports:
            lines.append(line)
            continue
        module = imports[index]
        mapped = module_map.get(module, module)
        if mapped == self_module or mapped in seen:
            continue
        seen.add(mapped)
        lines.append(f"import {mapped}")
    rendered = "\n".join(lines)
    if newline or rendered:
        rendered += "\n"
    return rendered


def rewrite_bridge(bridge: str, bins: list[Bin]) -> str:
    stem_map: dict[str, str] = {}
    for bin in bins:
        if bin.layer != "runtime":
            continue
        for source in bin.files:
            stem_map[source.stem] = bin.name
    for old, new in sorted(stem_map.items(), key=lambda item: -len(item[0])):
        if old == new:
            continue
        bridge = re.sub(
            rf"(initialize_leanParserProofs_ParserProofs_Runtime_){re.escape(old)}(?![A-Za-z0-9])",
            rf"\1{new}",
            bridge,
        )
    surviving = {bin.name for bin in bins if bin.layer == "runtime"}
    # Bridge.c still names two initializers whose files are already gone.
    # Only symbols that named a file in this plan have to survive the rewrite.
    missing = (set(INIT_RE.findall(bridge)) & set(stem_map)) - surviving
    if missing:
        raise SystemExit(f"Bridge.c still initializes missing modules: {sorted(missing)}")
    return bridge


def formal_paths() -> list[str]:
    folder = os.path.join(ROOT, "Tests", "Formal")
    if not os.path.isdir(folder):
        return []
    return sorted(
        os.path.join(folder, name) for name in os.listdir(folder) if name.endswith(".lean")
    )


def apply(bins: list[Bin], module_map: dict[str, str], rendered: dict[str, str]) -> None:
    for rel, text in rendered.items():
        path = os.path.join(SOURCE, rel)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path + ".merge-tmp", "w", encoding="utf-8") as handle:
            handle.write(text)
    replaced = {bin.rel for bin in bins if bin.merged}
    for bin in bins:
        if not bin.merged:
            continue
        for source in bin.files:
            if source.rel not in replaced:
                os.remove(os.path.join(SOURCE, source.rel))
    for rel in replaced:
        os.replace(os.path.join(SOURCE, rel) + ".merge-tmp", os.path.join(SOURCE, rel))

    for bin in bins:
        if bin.merged:
            continue
        source = bin.files[0]
        path = os.path.join(SOURCE, source.rel)
        updated = rewrite_imports(read_text(path), module_map, source.module)
        if updated != read_text(path):
            with open(path, "w", encoding="utf-8") as handle:
                handle.write(updated)
    for path in formal_paths():
        text = read_text(path)
        updated = rewrite_imports(text, module_map, None)
        if updated != text:
            with open(path, "w", encoding="utf-8") as handle:
                handle.write(updated)

    bridge_path = os.path.join(SOURCE, "Bridge.c")
    rewritten = rewrite_bridge(read_text(bridge_path), bins)
    with open(bridge_path, "w", encoding="utf-8") as handle:
        handle.write(rewritten)


def summarize(sources: list[Source], bins: list[Bin], notes: list[str], rendered: dict[str, str]) -> str:
    lines = []
    before: Counter[str] = Counter(source.layer for source in sources)
    after: Counter[str] = Counter(bin.layer for bin in bins)
    merged = [bin for bin in bins if bin.merged]
    lines.append(
        f"files {len(sources)} -> {len(bins)}  merged_bins {len(merged)}  "
        f"sources_in_bins {sum(len(bin.files) for bin in merged)}"
    )
    for layer in ("proof", "runtime", "tests", "contracts"):
        lines.append(f"  {layer}: {before[layer]} -> {after[layer]}")
    over = [source for source in sources if source.lines > BUDGET]
    lines.append(f"left whole because over {BUDGET}: {len(over)}")
    lines.append("merged:")
    for bin in sorted(merged, key=lambda item: item.rel):
        count = len(rendered[bin.rel].splitlines())
        members = ", ".join(source.stem for source in bin.files)
        lines.append(f"  {count:4d}  {bin.rel}  <=  {members}")
    if notes:
        lines.append("notes:")
        for note in notes:
            lines.append(f"  {note}")
    return "\n".join(lines) + "\n"


def main() -> int:
    apply_changes = "--apply" in sys.argv
    sources = load_sources()
    bins, notes = build_plan(sources)
    module_map = module_map_for(bins)
    rendered = {bin.rel: render(bin, module_map) for bin in bins if bin.merged}
    bins, shrink_notes = shrink_over_budget(bins, module_map)
    notes.extend(shrink_notes)
    if shrink_notes:
        module_map = module_map_for(bins)
        rendered = {bin.rel: render(bin, module_map) for bin in bins if bin.merged}
        for bin in bins:
            if bin.merged and len(rendered[bin.rel].splitlines()) > BUDGET:
                raise SystemExit(f"{bin.rel} still exceeds {BUDGET}")
    rels = [bin.rel for bin in bins]
    if len(rels) != len(set(rels)):
        raise SystemExit("two merged modules resolved to the same path")
    covered = [source.rel for bin in bins for source in bin.files]
    if sorted(covered) != sorted(source.rel for source in sources):
        raise SystemExit("plan dropped or duplicated a source file")
    check_plan(sources, bins, module_map, rendered)
    rewrite_bridge(read_text(os.path.join(SOURCE, "Bridge.c")), bins)
    summary = summarize(sources, bins, notes, rendered)
    plan_path = os.path.join(ROOT, ".audit", "lean-domain-merge-plan.txt")
    os.makedirs(os.path.dirname(plan_path), exist_ok=True)
    with open(plan_path, "w", encoding="utf-8") as handle:
        handle.write(summary)
    sys.stdout.write(summary)
    if apply_changes:
        apply(bins, module_map, rendered)
        print("applied")
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except BrokenPipeError:
        raise SystemExit(0)
