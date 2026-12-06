run_lean_check '^CompilerCoreTests\.JVMCollectionAggregatePlanTests/' "$@"
run_lean_check '^CompilerBackendTests\.JVMBackendTests/collectionAggregatesUseLeanPlansAndMatchKotlin' "$@"
run_lean_check '^CompilerBackendTests\.JVMBackendTests/iterableRunningReduce' "$@"
run_lean_check '^CompilerBackendTests\.JVMBackendTests/rangeAverageResolvesAgainstOfficialStdlib' "$@"
