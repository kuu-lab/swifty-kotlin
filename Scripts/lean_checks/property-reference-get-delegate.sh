#!/usr/bin/env bash
set -euo pipefail

run_lean_check '^CompilerCoreKIRLoweringTests\.PropertyReferenceGetDelegatePlannerTests/' "$@"
