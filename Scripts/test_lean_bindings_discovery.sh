#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DESCRIBE_LEAN="$REPO_ROOT/Scripts/lean_bindings/Describe.lean"
RUNTIME_DIR="$REPO_ROOT/Sources/LeanParser/ParserProofs/Runtime"

if grep -qE '^(import ParserProofs\.|#describe )' "$DESCRIBE_LEAN"; then
  echo "FAIL: Scripts/lean_bindings/Describe.lean must not list individual modules or #describe entries; annotate Sources/LeanParser/ParserProofs/Runtime modules with '-- @describe word [ParserProofs.Runtime.<Module>.<function>]' or '-- @describe scalar [ParserProofs.Runtime.<Module>.<function>]'." >&2
  exit 1
fi

count=0
while IFS= read -r lean_file; do
  mod_name="$(basename "$lean_file" .lean)"
  while IFS= read -r line; do
    spec="${line#-- @describe }"
    read -r abi fn rest <<< "$spec"
    if [[ "$abi" != "word" && "$abi" != "scalar" ]] || [[ -n "${rest:-}" ]]; then
      echo "FAIL: invalid -- @describe directive in $lean_file: $line" >&2
      exit 1
    fi
    if [[ -n "${fn:-}" && ! "$fn" =~ ^ParserProofs\.Runtime\.[A-Za-z][A-Za-z0-9]*\.[A-Za-z_][A-Za-z0-9_]*$ ]]; then
      echo "FAIL: -- @describe function must be fully qualified in $lean_file: $line" >&2
      exit 1
    fi
    if [[ -z "${fn:-}" ]] && ! grep -qxF "namespace ParserProofs.Runtime.${mod_name}" "$lean_file"; then
      echo "FAIL: -- @describe requires a fully qualified function when $lean_file does not declare namespace ParserProofs.Runtime.$mod_name" >&2
      exit 1
    fi
    if [[ ! "$mod_name" =~ ^[A-Za-z][A-Za-z0-9]*$ ]]; then
      echo "FAIL: non-alphanumeric Lean runtime module name: $lean_file" >&2
      exit 1
    fi
    count=$((count + 1))
  done < <(grep -E '^-- @describe ' "$lean_file" || true)
done < <(find "$RUNTIME_DIR" -maxdepth 1 -type f -name '*.lean' ! -name 'TypedDispatch*.lean' ! -name 'TypedScalar.lean' | LC_ALL=C sort)

if (( count == 0 )); then
  echo "FAIL: no -- @describe directives found under $RUNTIME_DIR" >&2
  exit 1
fi

echo "PASS: validated $count Lean binding directives"
