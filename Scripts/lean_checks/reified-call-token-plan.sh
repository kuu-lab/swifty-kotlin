run_lean_check '^CompilerCoreKIRLoweringTests\.(ReifiedCallTokenPlanLeanMigrationTests|ReifiedCallTokenPlanKIRTests)/' "$@"
run_lean_check '^CompilerCoreSemaTests\.SourceReferenceVarargArtifactABITests/storageCompatibilityAndReifiedArity' "$@"
