#!/usr/bin/env bash
# Lake .* means root plus recursive descendants; .+ excludes root.
set -euo pipefail
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/Fixture/Child"
for p in Fixture Fixture/Child Fixture/Child/Grand; do
    printf 'def x : Nat := 1\n' > "$tmp/$p.lean"
done
config() {
    printf 'name = "fixture"\n[[lean_lib]]\nname = "ParserRuntime"\nglobs = ["Fixture.%s"]\n' "$1" > "$tmp/lakefile.toml"
}
modules() { python3 "$script_dir/lean_bindings/RuntimeModules.py" --source-dir "$tmp" --format modules; }
config '*'
modules > "$tmp/actual"
printf 'Fixture\nFixture.Child.Grand\nFixture.Child\n' | LC_ALL=C sort > "$tmp/expected"
# Resolver output is ordered by source path, so compare the module set.
LC_ALL=C sort "$tmp/actual" > "$tmp/sorted"
diff -u "$tmp/expected" "$tmp/sorted"
# A nested directory symlink is not a recursive Lake source member.
mkdir "$tmp/Outside"
printf 'def x : Nat := 2\n' > "$tmp/Outside/Unselected.lean"
ln -s "$tmp/Outside" "$tmp/Fixture/Linked"
config '+'
modules > "$tmp/actual"
printf 'Fixture.Child\nFixture.Child.Grand\n' | LC_ALL=C sort > "$tmp/expected"
LC_ALL=C sort "$tmp/actual" > "$tmp/sorted"
diff -u "$tmp/expected" "$tmp/sorted"
# Deterministically fail a real os.walk/scandir step. Unlike chmod alone,
# this remains a regression when the test process has privileged filesystem access.
python3 - "$script_dir/lean_bindings/RuntimeModules.py" "$tmp" <<'PYWALK'
import contextlib
import errno
import io
import os
from pathlib import Path
import runpy
import sys
from unittest.mock import patch

script, root = Path(sys.argv[1]), Path(sys.argv[2])
blocked = root / "Fixture/Child"
real_scandir = os.scandir
# Give every ordinary module a valid IR path so the old incomplete scan also
# falsely succeeds in --format ir, rather than failing for unrelated IR absence.
for rel in ("Fixture.c", "Fixture/Child.c", "Fixture/Child/Grand.c"):
    path = root / ".lake/build/ir" / rel
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text("/* fixture */\n")

def failing_scandir(path):
    if Path(path) == blocked:
        raise PermissionError(errno.EACCES, "injected traversal denial", str(blocked))
    return real_scandir(path)

failures = []
for wildcard in ("*", "+"):
    (root / "lakefile.toml").write_text(
        'name = "fixture"\n[[lean_lib]]\nname = "ParserRuntime"\nglobs = ["Fixture.' + wildcard + '"]\n')
    for fmt in ("paths", "modules", "ir"):
        argv = [str(script), "--source-dir", str(root), "--format", fmt]
        stdout, stderr = io.StringIO(), io.StringIO()
        with patch("os.scandir", side_effect=failing_scandir), patch.object(sys, "argv", argv), \
                contextlib.redirect_stdout(stdout), contextlib.redirect_stderr(stderr):
            try:
                runpy.run_path(str(script), run_name="__main__")
            except SystemExit as error:
                status = error.code
        if not (status == 1 and stdout.getvalue() == ""
                and str(blocked) in stderr.getvalue() and "injected traversal denial" in stderr.getvalue()):
            failures.append((wildcard, fmt, status, stdout.getvalue(), stderr.getvalue()))
assert not failures, failures
PYWALK
config '+'
rm "$tmp/Fixture.lean"
modules > "$tmp/actual"
LC_ALL=C sort "$tmp/actual" > "$tmp/sorted"
diff -u "$tmp/expected" "$tmp/sorted"
config '*'
rc=0
modules > "$tmp/actual" 2> "$tmp/error" || rc=$?
[[ "$rc" == 1 && ! -s "$tmp/actual" ]]
grep -F 'missing local Lean module Fixture.lean' "$tmp/error"
printf 'name = "fixture"\n[[lean_lib]]\nname = "ParserRuntime"\nglobs = ["Absent.+", "Fixture.Child"]\n' > "$tmp/lakefile.toml"
modules > "$tmp/actual"
printf 'Fixture.Child\n' > "$tmp/expected"
diff -u "$tmp/expected" "$tmp/actual"
echo 'Lean recursive target glob semantics verified'
