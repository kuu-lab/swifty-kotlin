#!/usr/bin/env bash
# The source closure must fail like Lake for an absent explicit module.
set -euo pipefail
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/ParserProofs"
printf 'def one : Nat := 1\n' > "$tmp/ParserProofs/One.lean"
modules() { python3 "$script_dir/lean_bindings/RuntimeModules.py" --source-dir "$tmp" --format modules "$@"; }
reject() {
    rc=0
    modules "$@" > "$tmp/out" 2> "$tmp/err" || rc=$?
    [[ "$rc" == 1 && ! -s "$tmp/out" ]]
    grep -F 'missing explicit Lean target module' "$tmp/err"
}
config() {
    printf 'name = "fixture"\n[[lean_lib]]\nname = "ParserRuntime"\n%s = ["ParserProofs.One", "%s"]\n' "$1" "$2" > "$tmp/lakefile.toml"
}
for key in roots globs; do
    config "$key" ParserProofs.Missing
    reject
    reject --exclude-generated
    printf 'def two : Nat := 2\n' > "$tmp/ParserProofs/Missing.lean"
    [[ "$(modules)" == $'ParserProofs.Missing\nParserProofs.One' ]]
    rm "$tmp/ParserProofs/Missing.lean"
    config "$key" ParserProofs.GeneratedEnumCodes
    reject
    [[ "$(modules --exclude-generated)" == ParserProofs.One ]]
done
echo 'Explicit Lean target roots validated'
