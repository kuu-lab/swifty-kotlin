run_lean_check '^CompilerCoreSemaTests\.UnsafeVarianceSymbolsTests/(resolvesAnnotatedBasesInReferenceOrder|collectsLocalSymbolsFromResolvedTypes)' "$@"
run_lean_integration_check '^CompilerCoreSemaTests\.UnsafeVarianceSymbolsTests/(recordsUnsafeVarianceSymbolsInFunctionSignature)' "$@"
