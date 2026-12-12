#!/usr/bin/env bash
# shellcheck disable=SC2148
run_lean_check '^CompilerCoreSemaTests\.OrphanActualDiagnosticsTests/(planReturnsAllOrphansInInputOrder)' "$@"
run_lean_integration_check '^CompilerCoreSemaTests\.OrphanActualDiagnosticsTests/(reportsOrphanOverloadsAndOwnerAtTheirDeclarationSites|sameNameExpectUsesSignatureDiagnosticsAndKeepsOverloadLinks|bundledActualWithoutExpectIsExempt)' "$@"
