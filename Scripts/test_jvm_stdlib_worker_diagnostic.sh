#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
python3 -B Scripts/tests/test_diagnose_jvm_stdlib_workers.py
