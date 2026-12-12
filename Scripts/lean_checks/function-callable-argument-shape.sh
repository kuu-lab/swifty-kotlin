run_lean_check '^CompilerCoreSemaTests\.FunctionCallableArgumentShapeTests/(receiverPlacementAndLazyProbes)' "$@"
run_lean_integration_check '^CompilerCoreSemaTests\.FunctionCallableArgumentShapeTests/(competingExtensionsAndFunctionProperties|receiverFunctionValueCompetesWithOverloads)' "$@"
