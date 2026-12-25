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
config '+'
modules > "$tmp/actual"
printf 'Fixture.Child\nFixture.Child.Grand\n' | LC_ALL=C sort > "$tmp/expected"
LC_ALL=C sort "$tmp/actual" > "$tmp/sorted"
diff -u "$tmp/expected" "$tmp/sorted"
rm "$tmp/Fixture.lean"
modules > "$tmp/actual"
LC_ALL=C sort "$tmp/actual" > "$tmp/sorted"
diff -u "$tmp/expected" "$tmp/sorted"
config '*'
rc=0
modules > "$tmp/actual" 2> "$tmp/error" || rc=$?
[[ "$rc" == 1 && ! -s "$tmp/actual" ]]
grep -F 'missing local Lean module Fixture.lean' "$tmp/error"
echo 'Lean recursive target glob semantics verified'
