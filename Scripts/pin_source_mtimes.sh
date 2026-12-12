#!/usr/bin/env bash
set -euo pipefail
unset CDPATH

cd "$(dirname "${BASH_SOURCE[0]}")/.."

epoch="${1:-}"
if [[ -z "$epoch" ]]; then
    epoch="$(git show -s --format=%ct HEAD)"
fi
if ! [[ "$epoch" =~ ^[0-9]+$ ]]; then
    echo "error: pin_source_mtimes.sh requires a numeric Unix timestamp (got '$epoch')" >&2
    exit 1
fi

python3 -B - "$epoch" <<'PY'
import os
import sys

ts = int(sys.argv[1])
top_files = [
    "Package.swift",
    "Package.resolved",
    "Scripts/build_lean.sh",
]
top_dirs = [
    "Sources",
    "Tests",
    "Plugins",
    "Scripts/lean_bindings",
]
skip_dirs = {
    os.path.normpath("Sources/LeanParser/.lake"),
}

def pin(path: str) -> None:
    if os.path.islink(path):
        return
    try:
        os.utime(path, (ts, ts))
    except FileNotFoundError:
        pass

for path in top_files:
    if os.path.exists(path):
        pin(path)

dirs_to_pin = []
for root_dir in top_dirs:
    if not os.path.isdir(root_dir):
        continue
    for dirpath, dirnames, filenames in os.walk(root_dir):
        norm_dir = os.path.normpath(dirpath)
        dirnames[:] = [
            d for d in dirnames
            if os.path.normpath(os.path.join(norm_dir, d)) not in skip_dirs
        ]
        for filename in filenames:
            pin(os.path.join(dirpath, filename))
        dirs_to_pin.append(dirpath)

for dirpath in reversed(dirs_to_pin):
    pin(dirpath)
PY
