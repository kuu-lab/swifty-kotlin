(
    cd Sources/LeanParser
    "$lake_bin" env "$lean_bin" ParserProofs/Tests/SequenceBuilderCallRewritePlan.lean
)
run_lean_check '^CompilerCoreKIRLoweringTests\.SequenceBuilderCallRewriteLeanTests/' "$@"
