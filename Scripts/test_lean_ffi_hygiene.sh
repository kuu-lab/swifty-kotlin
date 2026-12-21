#!/usr/bin/env bash
# The PR gate must not directly prepare/build Kotlin stdlib from FFI test bodies.
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
export PYTHONDONTWRITEBYTECODE=1

# Dry-run enumerates the FFI filters without building Lean or Swift.
LEAN_CHECK_SCOPE=ffi LEANCHECK_DRY_RUN=1 bash Scripts/check_lean.sh --skip-build >/dev/null
# Uses the real package targets and the same resolver as CI, not an invented list.
python3 Scripts/check_lean_ffi_hygiene.py --self-test
python3 Scripts/check_lean_ffi_hygiene.py
