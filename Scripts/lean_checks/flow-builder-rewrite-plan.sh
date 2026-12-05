# shellcheck disable=SC2148
(
    cd Sources/LeanParser
    "$lake_bin" env "$lean_bin" ParserProofs/Tests/FlowBuilderRewritePlan.lean
)
run_lean_check '^CompilerCoreKIRLoweringTests\.FlowBuilderRewriteLoweringTests/' "$@"
