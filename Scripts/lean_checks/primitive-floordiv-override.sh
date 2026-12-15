run_lean_check '^CompilerCoreSemaTests\.PrimitiveFloorDivOverrideLeanMigrationTests/(candidateWordBitsReachTheLeanDecoder)' "$@"
run_lean_integration_check '^CompilerCoreSemaTests\.PrimitiveFloorDivOverrideLeanMigrationTests/(minimalSemaUserExtensionWinsAndPrimitiveFallbackRemains)' "$@"
