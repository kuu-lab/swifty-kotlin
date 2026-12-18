#!/usr/bin/env bash
set -euo pipefail
exec env PYTHONDONTWRITEBYTECODE=1 python3 "$(dirname "${BASH_SOURCE[0]}")/check_lean.py" "$@"
