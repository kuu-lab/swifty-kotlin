#!/usr/bin/env bash
# shellcheck disable=SC2148
run_lean_check '^CompilerCoreSemaTests\.EffectiveSAMLeanTests/(missingRequirementKeysRetainPropertyRejection)' "$@"
run_lean_integration_check '^CompilerCoreSemaTests\.EffectiveSAMLeanTests/(genericDiamondSelectsTheMoreSpecificOwner|concreteMembersCoverInheritedFunctionAndProperty|inheritedAbstractPropertyPreventsSAMConversion|distinctRequirementsAndZeroRequirementsAreRejected)' "$@"
