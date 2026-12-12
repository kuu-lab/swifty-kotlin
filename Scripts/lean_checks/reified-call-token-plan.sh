run_lean_check '^CompilerCoreKIRLoweringTests\.(ReifiedCallTokenPlanLeanMigrationTests|ReifiedCallTokenPlanKIRTests)/' "$@"
run_lean_integration_check '^CompilerCoreSemaTests\.SourceReferenceVarargArtifactABITests/storageCompatibilityAndReifiedArity' "$@"
