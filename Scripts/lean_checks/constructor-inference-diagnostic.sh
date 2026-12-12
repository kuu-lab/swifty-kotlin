#!/usr/bin/env bash
# shellcheck disable=SC2148
run_lean_check '^CompilerCoreSemaTests\.ConstructorInferenceDiagnosticLeanMigrationTests/(scansParametersInOrderAndStopsOnTheFirstDiagnostic)' "$@"
run_lean_integration_check '^CompilerCoreSemaTests\.ConstructorInferenceDiagnosticLeanMigrationTests/(semaPreservesLexicalEvidenceAndDiagnosticOrder)' "$@"
