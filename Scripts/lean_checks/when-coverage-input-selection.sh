run_lean_check '^CompilerCoreSemaTests\.WhenCoverageInputSelectionLeanTests/' "$@"
run_lean_integration_check '^CompilerCoreSemaTests\.WhenDataFlowExhaustivenessTests/testCoverageInputSelectionRespectsAliasesAndGuards' "$@"
