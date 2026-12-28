#!/usr/bin/env python3
"""Inventory executable Swift test migration candidates at an immutable Git commit.

This is an audit, not a parser or an automatic deletion tool. Only a narrowly
recognized default Native stdout wrapper can match a supplied parity receipt.
All other observed wrapper uses remain retained or require manual inspection.
"""
import argparse
from bisect import bisect_left
import hashlib
import json
import os
import re
import stat
import subprocess
import tempfile
from pathlib import PurePosixPath

MARKER_NAMES = ("assertKotlinOutput", "assertKotlinExecutableOutput", "diffCaseSource",
                "runRuntimeParity", "compileAndRunKotlin", "runKotlinExecutable")
MARKERS = re.compile(r"\b(?:" + "|".join(MARKER_NAMES) + r")\b")
FUNCTION = re.compile(r"\bfunc\s+(\w+)\s*\(")
COMMENT_DELIMITER = re.compile(r"/\*|\*/")
QUOTE_START = re.compile(r'(#+)?("""|")')
SHA = re.compile(r"[a-f0-9]{64}\Z")
FIXTURE = re.compile(r'\s*let (\w+) = try (?:CompilerTestSupport\.)?diffCaseSource\("([\w.-]+\.kt)"(?:, file: #filePath)?\)\s*')
LITERAL = re.compile(r'"""([\s\S]*?)"""')
NORMAL_STRING = r'"(?:[^"\\\n]|\\.)*"'
EXPECTED = rf'(?P<expected>{NORMAL_STRING}|"""[\s\S]*?"""(?:\s*\+\s*"\\n")?)'
SUFFIX = re.compile(rf'\s*,\s*moduleName:\s*"(?P<module>[\w.-]+)",\s*expected:\s*{EXPECTED}\s*\)\s*\}}\s*\Z')
EXCLUDED_DIRS = {"Fixtures", "GoldenCases", "SharedFixtures"}
MASK_OPENER = re.compile(r'//|/\*|[#"]')
BRACES = re.compile(r"[{}]")
MASK_ASCII = bytes(10 if i == 10 else 32 for i in range(256))


def sha(data):
    return hashlib.sha256(data.encode("utf-8")).hexdigest()


def git(repo, *args):
    # Inventory labels exact object identities, not Git replacement views.
    return subprocess.check_output(["git", "--no-replace-objects", "-C", repo, *args])


def tree(repo, commit):
    out = git(repo, "ls-tree", "-r", "-z", commit, "--", "Tests", "Scripts/diff_cases")
    files = {}
    for entry in out.split(b"\0"):
        if not entry:
            continue
        meta, path = entry.split(b"\t", 1)
        mode, kind, oid = meta.decode("ascii").split()
        if kind == "blob" and mode in {"100644", "100755"}:
            files[path.decode("utf-8")] = oid
    return files


def read_blobs(repo, oids, *, retain=None):
    """Read and validate exact blobs; optionally retain only needed decoded text."""
    distinct = sorted(set(oids))
    if not distinct:
        return {}
    command = ["git", "--no-replace-objects", "-C", repo, "cat-file", "--batch"]
    # A small private request file lets Git read requests while we consume
    # stdout, without a writer thread or two full pipes that can deadlock.
    # No output is spooled to disk.
    with tempfile.TemporaryFile() as request:
        for oid in distinct:
            request.write((oid + "\n").encode("ascii"))
        request.seek(0)
        with subprocess.Popen(command, stdin=request, stdout=subprocess.PIPE) as process:
            try:
                result = read_blob_stream(process.stdout, distinct, retain=retain)
            except (ValueError, OverflowError):
                # Keep Git's nonzero exit precedence over malformed output,
                # draining in bounded chunks without retaining the remainder.
                while process.stdout.read(1024 * 1024):
                    pass
                code = process.wait()
                if code:
                    raise subprocess.CalledProcessError(code, command) from None
                raise
            code = process.wait()
            if code:
                raise subprocess.CalledProcessError(code, command)
            return result


def read_blob_stream(stream, distinct, *, retain=None):
    result = {}
    for oid in distinct:
        # A full SHA-1/SHA-256, object kind, and decimal size fit comfortably
        # here; do not accumulate a malformed newline-free header.
        header = stream.readline(256)
        end = header.index(b"\n")
        reported, kind, count = header[:end].decode("ascii").split()
        if (reported, kind) != (oid, "blob"):
            raise ValueError("unexpected Git blob response")
        size = int(count)
        if size < 0:
            raise ValueError("malformed Git blob response")
        # Read only bytes actually supplied, even for a malformed huge size.
        payload = bytearray()
        while len(payload) < size:
            chunk = stream.read(min(size - len(payload), 1024 * 1024))
            if not chunk:
                break
            payload.extend(chunk)
        text = payload.decode("utf-8")
        if len(payload) != size or stream.read(1) != b"\n":
            raise ValueError("malformed Git blob response")
        # Git can report the requested OID for a corrupt loose object.
        # Check the exact Git object header and bytes, including blobs we
        # will discard. Full SHA-1/SHA-256 OIDs identify the object format.
        algorithm = {40: "sha1", 64: "sha256"}.get(len(oid))
        if algorithm is None:
            raise ValueError("unsupported Git blob object ID length")
        digest = hashlib.new(algorithm)
        digest.update(f"blob {size}\0".encode("ascii"))
        digest.update(payload)
        if digest.hexdigest() != oid:
            raise ValueError("Git blob content does not match requested OID")
        # Retention is decided only after the complete blob was validated.
        if retain is None or retain(oid, text):
            result[oid] = text
    if stream.read(1):
        raise ValueError("trailing Git blob response")
    return result


def swift_mask(source):
    """Mask comments/quoted literals; preserve character positions and newlines.

    Unsupported lexical shapes can only create retained/unclassified records.
    The separate full-method matcher, not this approximation, gates candidates.
    """
    n, i = len(source), 0
    # ASCII byte offsets equal character offsets. Keep the original
    # character-buffer path for Unicode and str subclasses.
    ascii_source = type(source) is str and source.isascii()
    if ascii_source:
        out = bytearray(source, "ascii")

        def blank(start, end):
            out[start:end] = out[start:end].translate(MASK_ASCII)
    else:
        out = list(source)

        def blank(start, end):
            for j in range(start, end):
                if out[j] != "\n":
                    out[j] = " "

    while i < n:
        opener = MASK_OPENER.search(source, i)
        if opener is None:
            break
        i = opener.start()
        if source.startswith("//", i):
            end = source.find("\n", i)
            end = n if end < 0 else end
            blank(i, end)
            i = end
        elif source.startswith("/*", i):
            start, depth = i, 1
            i += 2
            while i < n and depth:
                delimiter = COMMENT_DELIMITER.search(source, i)
                if delimiter is None:
                    i = n
                    break
                depth += 1 if delimiter[0] == "/*" else -1
                i = delimiter.end()
            blank(start, i)
        else:
            match = QUOTE_START.match(source, i) if source[i] in '#"' else None
            if not match:
                i += 1
                continue
            start = i
            hashes, quote = match.group(1) or "", match.group(2)
            close = quote + hashes
            i += len(match[0])
            if hashes:
                end = source.find(close, i)
                i = n if end < 0 else end + len(close)
                blank(start, i)
                continue
            while i < n:
                if source.startswith(close, i):
                    i += len(close)
                    break
                # A normal escaped delimiter is not the end of a string.
                if source[i] == "\\" and not hashes:
                    i += 2
                else:
                    i += 1
            blank(start, min(i, n))
    return out.decode("ascii") if ascii_source else "".join(out)


def methods(masked):
    # Preserve header identification and order; a protocol requirement or
    # another declaration is not a function body.
    headers = []
    for match in FUNCTION.finditer(masked):
        start = match.start()
        open_at = masked.find("{", match.end())
        if open_at < 0 or re.search(r"\bfunc\b|\}|;", masked[match.end():open_at]):
            continue
        headers.append((match.group(1), start, open_at))
    if not headers:
        return

    # Match each wanted opening brace in one scan, even when method bodies
    # overlap. Ignore unmatched closes and leave unmatched opens unresolved.
    # Only active wanted openings need storage, not every nested brace.
    pending = {open_at for _, _, open_at in headers}
    active, ends = [], {}
    depth = 0
    for brace in BRACES.finditer(masked, min(pending)):
        pos = brace.start()
        if brace.group() == "{":
            depth += 1
            if pos in pending:
                active.append((depth, pos))
        elif depth:
            if active and active[-1][0] == depth:
                _, opening = active.pop()
                ends[opening] = pos + 1
                pending.remove(opening)
                if not pending:
                    break
            depth -= 1

    for name, start, open_at in headers:
        if open_at in ends:
            end = ends[open_at]
            yield name, start, end, masked[start:end]


def decode_multiline(literal):
    if not literal.startswith('"""\n') or not literal.endswith('"""'):
        raise ValueError("unsupported Swift literal")
    body = literal[4:-3]
    final = body.rfind("\n")
    if final < 0:
        raise ValueError("missing multiline closing indent")
    indent = body[final + 1:]
    if indent.strip() or "\\" in body:
        raise ValueError("Swift escapes or unsupported indent")
    lines = body[:final].split("\n")
    if any(line and not line.startswith(indent) for line in lines):
        raise ValueError("inconsistent Swift indentation")
    return "\n".join(line[len(indent):] if line else "" for line in lines)


def decode_expected(value):
    if value.startswith('"""'):
        end = value.rfind('"""') + 3
        out = decode_multiline(value[:end])
        return out + ("\n" if value[end:].strip() else "")
    return json.loads(value)


def has_direct_test_tag(source, start):
    # The anchored pattern can span at most the current and preceding lines.
    # Start at their true physical line boundary, not an arbitrary suffix.
    last_newline = source.rfind("\n", 0, start)
    previous_newline = source.rfind("\n", 0, last_newline) if last_newline >= 0 else -1
    prefix = source[previous_newline + 1:start]
    return re.search(r"(?m)^[ \t]*@Test[ \t]*(?:\n[ \t]*)?\Z", prefix) is not None


def narrow_source(path, source, start, method, lookup):
    # Require an unparameterized Swift Testing method directly tagged @Test.
    # Full-method matching rejects additional assertions, flags, loops, and helpers.
    if not path.startswith("Tests/CompilerBackendTests/") or "ABI" in path or "/TestSupport/" in path:
        return None
    if not has_direct_test_tag(source, start):
        return None
    opening = re.match(r"func \w+\(\) throws \{\s*", method)
    if not opening:
        return None
    remaining = method[opening.end():]
    fixture = FIXTURE.match(remaining)
    fixture_path = None
    try:
        if fixture:
            variable, name = fixture.groups()
            fixture_path = "Tests/SharedFixtures/Kotlin/" + name
            kotlin = lookup(fixture_path)
            if kotlin is None:
                return None
            remaining = remaining[fixture.end():]
            call = re.match(r"try assertKotlinOutput\(\s*" + re.escape(variable) + r"\b", remaining)
            if not call:
                return None
            remaining = remaining[call.end():]
        else:
            assignment = re.match(r"let (\w+)\s*=\s*", remaining)
            if assignment:
                variable = assignment.group(1)
                remaining = remaining[assignment.end():]
            else:
                call = re.match(r"try assertKotlinOutput\(\s*", remaining)
                if not call:
                    return None
                remaining = remaining[call.end():]
            literal = LITERAL.match(remaining)
            if not literal:
                return None
            kotlin = decode_multiline(literal[0])
            remaining = remaining[literal.end():]
            if assignment:
                call = re.match(r"\s*try assertKotlinOutput\(\s*" + re.escape(variable) + r"\b", remaining)
                if not call:
                    return None
                remaining = remaining[call.end():]
        suffix = SUFFIX.fullmatch(remaining)
        if not suffix or not re.search(r"\bfun\s+main\s*\(", kotlin):
            return None
        expected = decode_expected(suffix["expected"])
        # Empty output often encodes a distinct success/failure or ABI contract.
        if not expected or re.search(r"(?m)^\s*//\s*(?:DIFF_|XFAIL)", kotlin):
            return None
        return {"kotlin_source_sha256": sha(kotlin), "expected_stdout_sha256": sha(expected),
                "fixture_path": fixture_path, "module_name": suffix["module"]}
    except (ValueError, TypeError, KeyError):
        return None


def record(commit, path, source, name, start, end, markers, lookup, source_file_sha256=None, source_line=None):
    method = source[start:end]
    line = source.count("\n", 0, start) + 1 if source_line is None else source_line
    row = {
        "commit": commit, "path": path, "method": name, "line": line,
        "source_file_sha256": source_file_sha256 if source_file_sha256 is not None else sha(source),
        "method_sha256": sha(method),
        "markers": sorted(set(markers)), "target": path.split("/")[1],
        "backend": "manual-review", "optimization": "manual-review",
        "stdlib": "manual-review", "stdlib_profile": "manual-review",
        "abi_contract": "manual-review", "diagnostic_contract": "manual-review",
        "owner": "unverified", "status": "retain-review",
        "reason": "non-narrow wrapper; flags, ABI, diagnostics or execution contract may differ",
    }
    row["id"] = sha(f"{commit}\n{path}\n{line}\n{name}\n{row['method_sha256']}")
    narrow = narrow_source(path, source, start, method, lookup) if name else None
    if narrow:
        row.update(narrow, backend="native", optimization="TestOptimization.defaultLevel",
                   stdlib="default-allowed", stdlib_profile="compiler-default-unresolved",
                   abi_contract="no-explicit-assertion-recognized",
                   diagnostic_contract="no-explicit-assertion-recognized",
                   status="needs-receipt",
                   reason="default stdout shape; actual artifact selection and parity unverified")
    return row


def has_raw_marker(source):
    # Masking only preserves characters or replaces them with spaces; it
    # cannot create a contiguous marker name. Check substrings, not word
    # boundaries, which can change during masking.
    return any(marker in source for marker in MARKER_NAMES)


def audit_file(commit, path, source, lookup):
    if not has_raw_marker(source):
        return []
    masked = swift_mask(source)
    uses = [(m.start(), m.group()) for m in MARKERS.finditer(masked)]
    if not uses:
        return []
    positions = [pos for pos, _ in uses]
    source_file_sha256 = sha(source)
    covered, rows = set(), []
    previous_start, line = 0, 1
    for name, start, end, body in methods(masked):
        # Marker positions are ordered. Select the same half-open interval
        # for each method, including nested/overlapping method bodies.
        first = bisect_left(positions, start)
        last = bisect_left(positions, end, lo=first)
        marks = uses[first:last]
        if marks:
            # methods() yields increasing start offsets, even for nested bodies.
            # Count only the newly covered source prefix, not all earlier lines.
            line += source.count("\n", previous_start, start)
            previous_start = start
            covered.update(pos for pos, _ in marks)
            rows.append(record(commit, path, source, name, start, end,
                               [marker for _, marker in marks], lookup, source_file_sha256,
                               source_line=line))
    leftover = [marker for pos, marker in uses if pos not in covered]
    if leftover:
        rows.append(record(commit, path, source, None, 0, len(source), leftover, lookup, source_file_sha256, source_line=1))
    return rows


def valid_receipt(row, receipt, lookup):
    """Validate correspondence, not the authenticity of supplied execution logs."""
    if row["status"] != "needs-receipt" or not isinstance(receipt, dict):
        return False
    for key in ("id", "commit", "method_sha256", "kotlin_source_sha256", "expected_stdout_sha256", "module_name"):
        if receipt.get(key) != row.get(key):
            return False
    dst = receipt.get("destination")
    if not isinstance(dst, str) or not re.fullmatch(r"Scripts/diff_cases/[\w.-]+\.kt", dst):
        return False
    body = lookup(dst)
    if body is None or receipt.get("destination_sha256") != sha(body):
        return False
    if re.search(r"(?m)^\s*//\s*(?:DIFF_SKIP_NATIVE|XFAIL|DIFF_EXPECT_EXIT)\b", body):
        return False
    owner = receipt.get("owner")
    if not isinstance(owner, str) or not owner.strip() or owner == "unverified":
        return False
    if (receipt.get("backend") != "native" or receipt.get("stock_version") != "2.4.20"
            or receipt.get("jdk_major") != 21 or receipt.get("compiler_commit") != row["commit"]
            or receipt.get("stdlib_profile") != "full"):
        return False
    target = receipt.get("target_triple")
    case = receipt.get("destination_case")
    # Linux hostDefault stores linux-gnu as the OS spelling and the
    # artifact manifest uses the exact arch-vendor-os string.
    if (not isinstance(target, str)
            or (target not in {"x86_64-unknown-linux-gnu", "aarch64-unknown-linux-gnu"}
                and not re.fullmatch(r"[\w.]+-[\w.]+-[\w.]+", target))):
        return False
    # TargetTriple.isWasm classifies the architecture by its case-sensitive prefix.
    # A consistent Wasm triple still contradicts this Native-only receipt lane.
    if target.split("-", 1)[0].startswith("wasm"):
        return False
    if (not isinstance(case, str) or not re.fullmatch(r"[A-Za-z_]\w*", case)
            or not re.search(r"\bfun\s+" + re.escape(case) + r"\s*\(", body)):
        return False
    for key in ("compiler_sha256", "stdlib_artifact_sha256", "stock_compiler_sha256",
                "stock_runtime_sha256"):
        if not isinstance(receipt.get(key), str) or not SHA.fullmatch(receipt[key]):
            return False
    runs = receipt.get("runs")
    if not isinstance(runs, list) or len(runs) != 6:
        return False
    seen = set()
    for run in runs:
        if not isinstance(run, dict):
            return False
        lane = run.get("lane")
        opt = run.get("optimization")
        if (not isinstance(lane, str) or lane not in {"stock", "original", "destination"}
                or type(opt) is not int or opt not in {0, 2}):
            return False
        key = (lane, opt)
        if key in seen:
            return False
        seen.add(key)
        if (type(run.get("exit")) is not int or run["exit"] != 0
                or type(run.get("compile_exit")) is not int or run["compile_exit"] != 0):
            return False
        if run.get("case_stdout_sha256") != row["expected_stdout_sha256"] or run.get("stderr_sha256") != sha(""):
            return False
        if lane == "stock":
            if (run.get("compiler_sha256") != receipt["stock_compiler_sha256"] or
                    run.get("runtime_sha256") != receipt["stock_runtime_sha256"]):
                return False
        elif (run.get("stdlib_mode") != "artifact" or
                run.get("stdlib_artifact_sha256") != receipt["stdlib_artifact_sha256"] or
                run.get("compiler_sha256") != receipt["compiler_sha256"] or
                run.get("target_triple") != target or
                run.get("stdlib_profile") != receipt["stdlib_profile"]):
            return False
        if lane == "original" and run.get("module_name") != row["module_name"]:
            return False
        if lane == "destination" and (run.get("whole_suite_passed") is not True or run.get("destination_case") != case):
            return False
    return len(seen) == 6


def inventory(repo, ref, receipts):
    commit = git(repo, "rev-parse", "--verify", "--end-of-options", ref + "^{commit}").decode().strip()
    files = tree(repo, commit)
    swift = sorted(p for p in files if p.startswith("Tests/") and p.endswith(".swift")
                   and not EXCLUDED_DIRS.intersection(PurePosixPath(p).parts[:-1]))
    kotlin = {p for p in files if p.endswith(".kt") and (
        p.startswith("Tests/SharedFixtures/Kotlin/") or p.startswith("Scripts/diff_cases/"))}
    read_paths = set(swift) | kotlin
    kotlin_oids = {files[p] for p in kotlin}
    # Still request and validate every exact blob. Keep all Kotlin identities,
    # including any shared with marker-free Swift, for later receipt/fixture
    # lookup. Marker-free Swift cannot yield inventory records.
    blobs = read_blobs(repo, [files[p] for p in read_paths],
                       retain=lambda oid, text: oid in kotlin_oids or has_raw_marker(text))
    lookup = lambda p: blobs.get(files.get(p))
    rows = []
    for path in swift:
        source = lookup(path)
        if source is not None:
            rows.extend(audit_file(commit, path, source, lookup))
    rows.sort(key=lambda row: (row["path"], row["line"], row["method"] or "", row["id"]))
    indexed = {}
    for receipt in receipts:
        if not isinstance(receipt, dict) or not isinstance(receipt.get("id"), str):
            raise ValueError("invalid receipt")
        if receipt["id"] in indexed:
            raise ValueError("duplicate receipt id")
        indexed[receipt["id"]] = receipt
    for row in rows:
        receipt = indexed.get(row["id"])
        if receipt is not None:
            if valid_receipt(row, receipt, lookup):
                row.update(status="receipt-matched", owner=receipt["owner"],
                           destination=receipt["destination"],
                           reason="supplied receipt matches exact identities; manual review required")
            else:
                row.update(reason="supplied receipt missing or invalid; retain original")
    return {"schema": 1, "commit": commit, "swift_files_scanned": len(swift),
            "unmatched_receipt_ids": sorted(set(indexed) - {r["id"] for r in rows}),
            "records": rows}


class DuplicateReceiptKey(ValueError):
    pass


def unique_receipt_object(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise DuplicateReceiptKey(f"duplicate receipt key: {key}")
        result[key] = value
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--repo", default=".")
    parser.add_argument("--ref", default="HEAD")
    parser.add_argument("--receipts", help="optional JSON array of supplied per-case receipts")
    args = parser.parse_args()
    receipts = []
    if args.receipts:
        mode = os.stat(args.receipts).st_mode
        # The documented input is a JSON file. Keep the existing directory
        # open diagnostic, but do not open a FIFO/device or other special file.
        if not (stat.S_ISREG(mode) or stat.S_ISDIR(mode)):
            parser.error("receipts must be a regular file")
        with open(args.receipts, encoding="utf-8") as stream:
            try:
                receipts = json.load(stream, object_pairs_hook=unique_receipt_object)
            except DuplicateReceiptKey as error:
                parser.error(str(error))
        if not isinstance(receipts, list):
            parser.error("receipts must be a JSON array")
    print(json.dumps(inventory(args.repo, args.ref, receipts), sort_keys=True, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
