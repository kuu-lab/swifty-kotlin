#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/../.."
bash Scripts/swift_test.sh --filter '^CompilerCoreTests\.CompilerPluginLombokTests/conflictingOfAndExcludeSelectPropertiesInDeclarationOrder' --no-parallel
