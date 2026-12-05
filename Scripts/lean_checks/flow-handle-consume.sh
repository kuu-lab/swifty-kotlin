(
    cd Sources/LeanParser
    "$lake_bin" env "$lean_bin" ParserProofs/Tests/FlowHandleConsumePlan.lean
)
run_lean_check '^CompilerCoreKIRLoweringTests\.FlowHandleConsumePlanTests/' "$@"
