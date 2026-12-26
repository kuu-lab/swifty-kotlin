#!/usr/bin/env bash
# Binding generation must not install partial or unrelated #describe output.
set -euo pipefail
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
python3 - "$tmp" <<'PY'
import json,pathlib,sys
root=pathlib.Path(sys.argv[1])
def op(name):
    mod="ParserProofs.Runtime."+name
    return {"module":mod,"signature":{"abi":"word","function":mod+".run",
        "input":{"name":mod+".Input","fields":[["value","UInt64"]]},
        "output":{"name":mod+".Result","fields":[["value","UInt64"]]}}}
a,b,c=map(op,["Alpha","Beta","Gamma"])
for name,ops in {"valid":[a,b],"partial":[a],"empty":[],"wrong":[a,c],"duplicate":[a,a]}.items():
    (root/name).write_text("".join(json.dumps(row)+"\n" for row in ops))
(root/"directives").write_text("#describe word ParserProofs.Runtime.Beta.run\n#describe word ParserProofs.Runtime.Alpha.run\n")
PY
generate() { python3 "$script_dir/lean_bindings/Generate.py" "$tmp/out" "$@" < "$tmp/$input"; }
mkdir "$tmp/out"
for input in partial empty wrong duplicate; do
    rc=0
    generate --expected-directives "$tmp/directives" > "$tmp/stdout" 2> "$tmp/stderr" || rc=$?
    [[ "$rc" != 0 && -z "$(ls -A "$tmp/out")" ]]
    grep -F 'Lean describe output does not match directives' "$tmp/stderr"
done
input=valid
generate --expected-directives "$tmp/directives"
mv "$tmp/out" "$tmp/checked"
mkdir "$tmp/out"
generate
diff -r "$tmp/checked" "$tmp/out"
echo 'Lean binding schema coverage verified'
