(
    cd Sources/LeanParser
    "$lake_bin" env "$lean_bin" --run ../../Tests/Formal/JVMInstructionLengthVectors.lean
)
run_lean_check '^CompilerCoreTests\.JVMReifiedClonesTests/' "$@"
