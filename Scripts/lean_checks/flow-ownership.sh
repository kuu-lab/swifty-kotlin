(
    cd Sources/LeanParser
    "$lake_bin" env "$lean_bin" ParserProofs/Tests/FlowOwnershipPlan.lean
)
run_lean_check '^CompilerCoreKIRLoweringTests\.FlowScopeOwnershipTests/' "$@"
