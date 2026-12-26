#!/usr/bin/env bash
set -euo pipefail
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

python3 -B - <<'PY'
import builtins
import contextlib
import hashlib
import io
from pathlib import Path
import sys
import tempfile
from unittest.mock import patch

script = Path("Scripts/build_lean.sh").read_text()
marker = '> "$object_plan" <<\'PY\'\n'
planner = script.split(marker, 1)[1].split("\nPY\n", 1)[0]
code = compile(planner, "build_lean.sh:object_plan", "exec")
chunk_size = 1024 * 1024
real_open = builtins.open

with tempfile.TemporaryDirectory() as tmp:
    root = Path(tmp)
    bridge_dir, ir_dir = root / "bridge-cache", root / "ir-cache"
    bridge_dir.mkdir()
    ir_dir.mkdir()
    header = root / "header.h"
    header.write_text("uint64_t kswiftk_lean_used(uint64_t);\n")
    bridge = root / "bridge.c"
    bridge.write_text("uint64_t f(void) { return kswiftk_lean_used(1); }\n")
    ir_sources = []
    for size in (0, 1, chunk_size - 1, chunk_size, chunk_size + 1, 2 * chunk_size + 7):
        src = root / f"ir-{size}.c"
        src.write_bytes((b"\x00\xffabc" * ((size + 4) // 5))[:size])
        ir_sources.append(src)
    sources = [bridge, *ir_sources]
    paths = {str(p) for p in ir_sources}
    fail_at = None

    class BoundedIR:
        def __init__(self, file, path):
            self.file, self.path, self.reads = file, path, 0

        def __enter__(self):
            return self

        def __exit__(self, *args):
            self.file.close()

        def read(self, size=-1):
            assert 0 < size <= chunk_size, f"unbounded IR read: {size}"
            self.reads += 1
            if self.path == fail_at and self.reads == 2:
                raise OSError("injected IR read failure")
            return self.file.read(size)

    def guarded_open(path, *args, **kwargs):
        file = real_open(path, *args, **kwargs)
        return BoundedIR(file, str(path)) if str(path) in paths else file

    def run():
        output = io.StringIO()
        arguments = ["planner", str(bridge_dir), str(ir_dir), str(header), "1", *map(str, sources)]
        with patch.object(sys, "argv", arguments), patch.object(builtins, "open", guarded_open):
            with contextlib.redirect_stdout(output):
                exec(code, {})
        return [line.split("\t") for line in output.getvalue().splitlines()]

    def expected_ir(src):
        digest = hashlib.sha256(f"{len(str(src))}:{src}\0".encode())
        digest.update(src.read_bytes())
        return str(ir_dir / (digest.hexdigest() + ".o"))

    fresh = run()
    assert fresh[0][:3] == ["1", "bridge", str(bridge)]
    assert len(fresh) == len(sources)
    for row, src in zip(fresh[1:], ir_sources):
        assert row == ["1", "ir", str(src), expected_ir(src)], row
    for row in fresh:
        Path(row[3]).write_bytes(b"cached")
    cached = run()
    assert cached == [["0", *row[1:]] for row in fresh]

    # A failed translation-unit read must propagate, never substitute a partial
    # digest or run the cache-removal loop after incomplete discovery.
    stale = ir_dir / "unrelated-old.o"
    stale.write_bytes(b"previous-cache-entry")
    fail_at = str(ir_sources[-1])
    try:
        run()
    except OSError as error:
        assert str(error) == "injected IR read failure"
    else:
        raise AssertionError("expected read failure")
    assert stale.read_bytes() == b"previous-cache-entry"
    assert all(Path(row[3]).read_bytes() == b"cached" for row in fresh)
    fail_at = None

    # Content change crosses the same bounded reads but must miss exactly one
    # old object; normal complete discovery retains the existing eviction rule.
    changed = ir_sources[-1]
    with changed.open("r+b") as file:
        file.seek(chunk_size)
        file.write(b"X")
    after = run()
    assert after[:-1] == cached[:-1]
    assert after[-1] == ["1", "ir", str(changed), expected_ir(changed)]
    assert after[-1][3] != cached[-1][3]
    assert not Path(cached[-1][3]).exists()
    assert not stale.exists()

print("PASS: bounded IR reads preserve exact SHA, cache hits, content invalidation and read failure")
PY
