#!/usr/bin/env bash
set -euo pipefail
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/runtime"
cat > "$tmp/runtime/Alpha.lean" <<'LEAN'
/-
-- @describe scalar ParserProofs.Runtime.Alpha.ghost
/- nested
-- @describe invalid
-/
-/
namespace ParserProofs.Runtime.Alpha
def note := r#"
-- @describe bogus
"#
-- @describe word
def run : UInt64 := 0
end ParserProofs.Runtime.Alpha
LEAN
python3 -B "$script_dir/lean_bindings/Discover.py" --runtime-dir "$tmp/runtime" \
  --modules-output "$tmp/modules" --describes-output "$tmp/describes"
printf '%s\n' ParserProofs.Runtime.Alpha > "$tmp/expected-modules"
printf '%s\n' '#describe word ParserProofs.Runtime.Alpha.run' > "$tmp/expected-describes"
cmp "$tmp/expected-modules" "$tmp/modules"
cmp "$tmp/expected-describes" "$tmp/describes"
# A namespace mentioned exclusively in a block comment must not validate an
# implicit directive.
cat > "$tmp/runtime/Fake.lean" <<'LEAN'
/-
namespace ParserProofs.Runtime.Fake
-/
-- @describe scalar
LEAN
if python3 -B "$script_dir/lean_bindings/Discover.py" --runtime-dir "$tmp/runtime" >"$tmp/out" 2>&1; then
    echo 'comment-only namespace accepted' >&2
    exit 1
fi
grep -F 'requires a fully qualified function' "$tmp/out"
echo 'Lean binding discovery ignores inactive directive and namespace lines'

# Ordinary string runs retain the original quote/escape boundary and active
# line contract, including malformed quotes and multiline escaped characters.
python3 -B - "$script_dir/lean_bindings/Discover.py" <<'PYSTRING'
import importlib.util, random, re, sys, tracemalloc
spec=importlib.util.spec_from_file_location("discover",sys.argv[1])
m=importlib.util.module_from_spec(spec);spec.loader.exec_module(m)
original=re.compile(r'(?:[^"\\]|\\[\s\S])*"')
rng=random.Random(24930)
plain=["a"," ","--","/-","-/","\n","\r","\r\n","\u2028","\u2029","😀","π"]
escapes=["\\"+c for c in ('"','\\','n','\n','\r','\u2028','😀')]
for _ in range(5000):
    body="".join(rng.choices(plain+escapes,k=rng.randrange(30)))
    suffix=body+'"'
    assert original.match(suffix).end()==len(suffix),repr(suffix)
    source='def payload := "'+suffix+'\n-- @describe word\n'
    lines=source.split("\n")
    count=suffix.count("\n")
    assert m.active_source_lines(source)==[lines[0],*lines[count+1:]],repr(source)
    if _%10==0:
        assert original.match(body) is None
        try:m.active_source_lines('def payload := "'+body)
        except ValueError as error:assert str(error)=="unterminated Lean string"
        else:raise AssertionError("accepted unterminated ordinary string")
# Long ordinary runs used to reserve one backtracking frame per character.
source='"'+'x'*200000+'"\n-- @describe word\n'
tracemalloc.start()
assert m.active_source_lines(source)==source.split("\n")
_,peak=tracemalloc.get_traced_memory()
tracemalloc.stop()
assert peak<2*1024*1024,peak
print("PASS ordinary quoted runs preserve escapes, active lines, malformed input and bounded allocation")
PYSTRING
