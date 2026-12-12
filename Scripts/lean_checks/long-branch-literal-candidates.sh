run_lean_check '^CompilerCoreSemaTests\.BranchLongLiteralJoinTests/(leanCandidatesRespectTypePairing)' "$@"
run_lean_integration_check '^CompilerCoreSemaTests\.BranchLongLiteralJoinTests/(literalsJoinLongBranches|intExpressionsAreNotWidened|ineligibleBranchPreservesEarlierLiteral)' "$@"
