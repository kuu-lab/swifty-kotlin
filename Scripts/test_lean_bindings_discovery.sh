#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DESCRIBE_LEAN="$REPO_ROOT/Scripts/lean_bindings/Describe.lean"
RUNTIME_DIR="$REPO_ROOT/Sources/LeanParser/ParserProofs/Runtime"

if grep -qE '^(import ParserProofs\.|#describe )' "$DESCRIBE_LEAN"; then
  echo "FAIL: Scripts/lean_bindings/Describe.lean must not list individual modules or #describe entries; annotate Sources/LeanParser/ParserProofs/Runtime modules with '-- @describe word [ParserProofs.Runtime.<Module>.<function>]' or '-- @describe scalar [ParserProofs.Runtime.<Module>.<function>]'." >&2
  exit 1
fi

count=$(python3 -B "$REPO_ROOT/Scripts/lean_bindings/Discover.py" --runtime-dir "$RUNTIME_DIR" --count)
echo "PASS: validated $count Lean binding directives"

# Exercise the discovery contract separately from the current repository data.
fixture=$(mktemp -d "${TMPDIR:-/tmp}/lean-discovery.XXXXXX")
trap 'rm -rf "$fixture"' EXIT
mkdir "$fixture/runtime"
cat > "$fixture/runtime/Alpha.lean" <<'EOF'
namespace ParserProofs.Runtime.Alpha
-- @describe word
 -- @describe invalid
-- @describe scalar ParserProofs.Runtime.Other.explicit
-- @describe borrowedTokenScan ParserProofs.Runtime.Borrowed.scan
-- @describe borrowedQueryScan TypeArguments.FFI.feedback TypeArguments.FFI.parseElement
-- @describe borrowedTokenScan TypeArguments.FFI.startScan
-- @describe borrowedScalarScan ParserProofs.Runtime.TemplateIdentifierScan.run
-- @describe borrowedScalarEventScan ParserProofs.Runtime.StringBodyScanFFI.compute
-- @describe borrowedQueryScan ParserProofs.Runtime.NominalInvokeApplicabilityFFI.selectTier ParserProofs.Runtime.NominalInvokeApplicabilityFFI.readTier
-- @describe borrowedQueryScan ParserProofs.Runtime.AbstractActualMemberFlagsFFI.run ParserProofs.Runtime.AbstractActualMemberFlagsFFI.query
-- @describe borrowedQueryScan ParserProofs.Runtime.LateinitIsInitializedFFI.compute ParserProofs.Runtime.LateinitIsInitializedFFI.readFact
-- @describe borrowedQueryScan ParserProofs.Runtime.ExpectActualFunctionSignatureFFI.run ParserProofs.Runtime.ExpectActualFunctionSignatureFFI.query
-- @describe borrowedQueryScan ParserProofs.Runtime.JVMContextResolutionFFI.compute ParserProofs.Runtime.JVMContextResolutionFFI.probe
-- @describe borrowedQueryScan ParserProofs.Runtime.MethodIdentity.compute ParserProofs.Runtime.MethodIdentity.readField
-- @describe borrowedQueryScan ParserProofs.Runtime.ClassifierLookupFFI.compute ParserProofs.Runtime.ClassifierLookupFFI.query
-- @describe borrowedByteEventScan ParserProofs.Runtime.ZipDirectoryFFI.decodeDirectory ParserProofs.Runtime.ZipDirectoryFFI.readByte ParserProofs.Runtime.ZipDirectoryFFI.emitEntry ParserProofs.Runtime.ZipDirectoryFFI.setErrorName
-- @describe borrowedByteEventScan ParserProofs.Runtime.JVMRawMethodCodeFFI.methodScan ParserProofs.Runtime.JVMRawMethodCodeFFI.readByte ParserProofs.Runtime.JVMRawMethodCodeFFI.matchesName ParserProofs.Runtime.JVMRawMethodCodeFFI.writeWord ParserProofs.Runtime.JVMRawMethodCodeFFI.emitRow
-- @describe borrowedByteEventScan ParserProofs.Runtime.JVMRawMethodCodeFFI.codeScan ParserProofs.Runtime.JVMRawMethodCodeFFI.readByte ParserProofs.Runtime.JVMRawMethodCodeFFI.matchesName ParserProofs.Runtime.JVMRawMethodCodeFFI.writeWord ParserProofs.Runtime.JVMRawMethodCodeFFI.emitRow
-- @describe borrowedQueryScan ParserProofs.Runtime.ActualTypeAlias.target ParserProofs.Runtime.ActualTypeAlias.readFact
-- @describe borrowedQueryScan ParserProofs.Runtime.ActualTypeAlias.member ParserProofs.Runtime.ActualTypeAlias.readFact
-- @describe borrowedMultiQueryScan ParserProofs.Runtime.ComponentOperatorExtensionFFI.compute ParserProofs.Runtime.ComponentOperatorExtensionFFI.loadFallback ParserProofs.Runtime.ComponentOperatorExtensionFFI.readWord
-- @describe borrowedMultiQueryScan ParserProofs.Runtime.KlibExternalConstructorFFI.select ParserProofs.Runtime.KlibExternalConstructorFFI.readArity ParserProofs.Runtime.KlibExternalConstructorFFI.readCompatibility
-- @describe borrowedMultiQueryScan ParserProofs.Runtime.FunctionCallableArgumentShapeFFI.acceptsFromSwift ParserProofs.Runtime.FunctionCallableArgumentShapeFFI.dispatchMatches ParserProofs.Runtime.FunctionCallableArgumentShapeFFI.probeArgument ParserProofs.Runtime.FunctionCallableArgumentShapeFFI.acceptsProbedArgument
-- @describe borrowedMultiQueryScan ParserProofs.Runtime.RuntimeArrayComponentFFI.compute ParserProofs.Runtime.RuntimeArrayComponentFFI.query ParserProofs.Runtime.RuntimeArrayComponentFFI.emit
-- @describe borrowedMultiQueryScan ParserProofs.Runtime.ObjectLiteralOuterReceiversFFI.compute ParserProofs.Runtime.ObjectLiteralOuterReceiversFFI.read ParserProofs.Runtime.ObjectLiteralOuterReceiversFFI.emit
-- @describe borrowedMultiQueryScan ParserProofs.Runtime.NestedCallTypeContainmentFFI.compute ParserProofs.Runtime.NestedCallTypeContainmentFFI.readNodeWord ParserProofs.Runtime.NestedCallTypeContainmentFFI.readChildWord
-- @describe borrowedMultiQueryScan ParserProofs.Runtime.TypeVariableSearchFFI.search ParserProofs.Runtime.TypeVariableSearchFFI.loadNode ParserProofs.Runtime.TypeVariableSearchFFI.readChild
-- @describe borrowedMultiQueryScan ParserProofs.Runtime.NestedCallExpectedTypeFFI.compute ParserProofs.Runtime.NestedCallExpectedTypeFFI.readShape ParserProofs.Runtime.NestedCallExpectedTypeFFI.readArgument ParserProofs.Runtime.NestedCallExpectedTypeFFI.isLinkedHashMap ParserProofs.Runtime.NestedCallExpectedTypeFFI.emitInvariantArgument
-- @describe borrowedMultiQueryScan ParserProofs.Runtime.AnnotationConstantFFI.compute ParserProofs.Runtime.AnnotationConstantFFI.readNode ParserProofs.Runtime.AnnotationConstantFFI.readArgument
-- @describe borrowedMultiQueryScan ParserProofs.Runtime.JVMMetadataIndexedTypesFFI.expandFromSwift ParserProofs.Runtime.JVMMetadataIndexedTypesFFI.loadNode ParserProofs.Runtime.JVMMetadataIndexedTypesFFI.readChild ParserProofs.Runtime.JVMMetadataIndexedTypesFFI.finishNode
-- @describe borrowedMultiQueryScan ParserProofs.Runtime.JavaCheckedListFFI.compute ParserProofs.Runtime.JavaCheckedListFFI.readWord ParserProofs.Runtime.JavaCheckedListFFI.liftedArity
-- @describe borrowedMultiQueryScan ParserProofs.Runtime.EffectiveSAMFFI.compute ParserProofs.Runtime.EffectiveSAMFFI.readConcreteKey ParserProofs.Runtime.EffectiveSAMFFI.query
-- @describe borrowedMultiQueryScan ParserProofs.Runtime.ImportedObjectDispatchReceiversFFI.resolve ParserProofs.Runtime.ImportedObjectDispatchReceiversFFI.readWord ParserProofs.Runtime.ImportedObjectDispatchReceiversFFI.query
-- @describe borrowedMultiQueryScan ParserProofs.Runtime.InlineMetadataDependenciesFFI.compute ParserProofs.Runtime.InlineMetadataDependenciesFFI.readRoot ParserProofs.Runtime.InlineMetadataDependenciesFFI.loadRow ParserProofs.Runtime.InlineMetadataDependenciesFFI.readEdge ParserProofs.Runtime.InlineMetadataDependenciesFFI.emitSymbol
-- @describe borrowedMultiQueryScan ParserProofs.Runtime.NominalLayoutOrderFFI.compute ParserProofs.Runtime.NominalLayoutOrderFFI.readRoot ParserProofs.Runtime.NominalLayoutOrderFFI.loadParents ParserProofs.Runtime.NominalLayoutOrderFFI.readParent ParserProofs.Runtime.NominalLayoutOrderFFI.emit
-- @describe borrowedMultiQueryScan ParserProofs.Runtime.CallableReferenceTargetFFI.compute ParserProofs.Runtime.CallableReferenceTargetFFI.readCandidate ParserProofs.Runtime.CallableReferenceTargetFFI.expectedContextCode ParserProofs.Runtime.CallableReferenceTargetFFI.bindingCode ParserProofs.Runtime.CallableReferenceTargetFFI.allowsUnmatched
-- @describe borrowedMultiQueryScan ParserProofs.Runtime.LocalOperatorExtensionFFI.compute ParserProofs.Runtime.LocalOperatorExtensionFFI.query ParserProofs.Runtime.LocalOperatorExtensionFFI.writeWord
-- @describe borrowedMultiQueryScan ParserProofs.Runtime.TestSuiteHooksFFI.compute ParserProofs.Runtime.TestSuiteHooksFFI.readFlags ParserProofs.Runtime.TestSuiteHooksFFI.nameLT ParserProofs.Runtime.TestSuiteHooksFFI.write
-- @describe borrowedMultiQueryScan ParserProofs.Runtime.KlibPublicSignatureFFI.run ParserProofs.Runtime.KlibPublicSignatureFFI.readNode ParserProofs.Runtime.KlibPublicSignatureFFI.assembleNode
-- @describe borrowedMultiQueryScan ParserProofs.Runtime.MavenDependencyTraversalFFI.compute ParserProofs.Runtime.MavenDependencyTraversalFFI.readExcluded ParserProofs.Runtime.MavenDependencyTraversalFFI.readEdge ParserProofs.Runtime.MavenDependencyTraversalFFI.loadDescriptor ParserProofs.Runtime.MavenDependencyTraversalFFI.emitRequest ParserProofs.Runtime.MavenDependencyTraversalFFI.finishModule
-- @describe borrowedMultiQueryScan ParserProofs.Runtime.ConstraintSolutionSelectionFFI.compute ParserProofs.Runtime.ConstraintSolutionSelectionFFI.readInput ParserProofs.Runtime.ConstraintSolutionSelectionFFI.lowerCandidate ParserProofs.Runtime.ConstraintSolutionSelectionFFI.upperCandidate ParserProofs.Runtime.ConstraintSolutionSelectionFFI.isSubtype ParserProofs.Runtime.ConstraintSolutionSelectionFFI.emitDecision
-- @describe borrowedMultiQueryScan ParserProofs.Runtime.FunctionValueSAMFFI.plan ParserProofs.Runtime.FunctionValueSAMFFI.query ParserProofs.Runtime.FunctionValueSAMFFI.writeBinding
-- @describe borrowedQueryScan ParserProofs.Runtime.NearestOverrideCandidatesFFI.compute ParserProofs.Runtime.NearestOverrideCandidatesFFI.readMembers
-- @describe borrowedQueryScan ParserProofs.Runtime.InlineSnapshotSchedulingFFI.scheduleSnapshots ParserProofs.Runtime.InlineSnapshotSchedulingFFI.readDependencies
-- @describe borrowedQueryScan ParserProofs.Runtime.JVMAnnotationValue.compute ParserProofs.Runtime.JVMAnnotationValue.byteAt
-- @describe borrowedQueryScan ParserProofs.Runtime.JVMAnnotationValue.constantBits ParserProofs.Runtime.JVMAnnotationValue.byteAt
-- @describe borrowedMultiQueryScan ParserProofs.Runtime.ImportedMethodResolutionFFI.resolve ParserProofs.Runtime.ImportedMethodResolutionFFI.readWord ParserProofs.Runtime.ImportedMethodResolutionFFI.readSignature ParserProofs.Runtime.ImportedMethodResolutionFFI.loadShape
-- @describe borrowedMultiQueryScan ParserProofs.Runtime.KlibCallableSignatureFFI.compute ParserProofs.Runtime.KlibCallableSignatureFFI.readInput ParserProofs.Runtime.KlibCallableSignatureFFI.resolveType
EOF
printf '%s\n' '-- @describe word ParserProofs.Runtime.Zeta.run' > "$fixture/runtime/Zeta.lean"
printf '%s\n' '-- @describe invalid' > "$fixture/runtime/TypedDispatch0.lean"
printf '%s\n' '-- @describe invalid' > "$fixture/runtime/TypedScalar.lean"
ln -s TypedScalar.lean "$fixture/runtime/Linked.lean"
python3 -B "$REPO_ROOT/Scripts/lean_bindings/Discover.py" --runtime-dir "$fixture/runtime" \
    --modules-output "$fixture/modules" --describes-output "$fixture/describes"
printf '%s\n' ParserProofs.Runtime.Alpha ParserProofs.Runtime.Zeta > "$fixture/expected-modules"
printf '%s\n' '#describe word ParserProofs.Runtime.Alpha.run' \
    '#describe scalar ParserProofs.Runtime.Other.explicit' '#describe borrowedTokenScan ParserProofs.Runtime.Borrowed.scan' \
    '#describe borrowedQueryScan TypeArguments.FFI.feedback TypeArguments.FFI.parseElement' \
    '#describe borrowedTokenScan TypeArguments.FFI.startScan' '#describe borrowedScalarScan ParserProofs.Runtime.TemplateIdentifierScan.run' '#describe borrowedScalarEventScan ParserProofs.Runtime.StringBodyScanFFI.compute' '#describe borrowedQueryScan ParserProofs.Runtime.NominalInvokeApplicabilityFFI.selectTier ParserProofs.Runtime.NominalInvokeApplicabilityFFI.readTier' '#describe borrowedQueryScan ParserProofs.Runtime.AbstractActualMemberFlagsFFI.run ParserProofs.Runtime.AbstractActualMemberFlagsFFI.query' '#describe borrowedQueryScan ParserProofs.Runtime.LateinitIsInitializedFFI.compute ParserProofs.Runtime.LateinitIsInitializedFFI.readFact' '#describe borrowedQueryScan ParserProofs.Runtime.ExpectActualFunctionSignatureFFI.run ParserProofs.Runtime.ExpectActualFunctionSignatureFFI.query' '#describe borrowedQueryScan ParserProofs.Runtime.JVMContextResolutionFFI.compute ParserProofs.Runtime.JVMContextResolutionFFI.probe' '#describe borrowedQueryScan ParserProofs.Runtime.MethodIdentity.compute ParserProofs.Runtime.MethodIdentity.readField' '#describe borrowedQueryScan ParserProofs.Runtime.ClassifierLookupFFI.compute ParserProofs.Runtime.ClassifierLookupFFI.query' '#describe borrowedByteEventScan ParserProofs.Runtime.ZipDirectoryFFI.decodeDirectory ParserProofs.Runtime.ZipDirectoryFFI.readByte ParserProofs.Runtime.ZipDirectoryFFI.emitEntry ParserProofs.Runtime.ZipDirectoryFFI.setErrorName' '#describe borrowedByteEventScan ParserProofs.Runtime.JVMRawMethodCodeFFI.methodScan ParserProofs.Runtime.JVMRawMethodCodeFFI.readByte ParserProofs.Runtime.JVMRawMethodCodeFFI.matchesName ParserProofs.Runtime.JVMRawMethodCodeFFI.writeWord ParserProofs.Runtime.JVMRawMethodCodeFFI.emitRow' '#describe borrowedByteEventScan ParserProofs.Runtime.JVMRawMethodCodeFFI.codeScan ParserProofs.Runtime.JVMRawMethodCodeFFI.readByte ParserProofs.Runtime.JVMRawMethodCodeFFI.matchesName ParserProofs.Runtime.JVMRawMethodCodeFFI.writeWord ParserProofs.Runtime.JVMRawMethodCodeFFI.emitRow' '#describe borrowedQueryScan ParserProofs.Runtime.ActualTypeAlias.target ParserProofs.Runtime.ActualTypeAlias.readFact' '#describe borrowedQueryScan ParserProofs.Runtime.ActualTypeAlias.member ParserProofs.Runtime.ActualTypeAlias.readFact' '#describe borrowedMultiQueryScan ParserProofs.Runtime.ComponentOperatorExtensionFFI.compute ParserProofs.Runtime.ComponentOperatorExtensionFFI.loadFallback ParserProofs.Runtime.ComponentOperatorExtensionFFI.readWord' '#describe borrowedMultiQueryScan ParserProofs.Runtime.KlibExternalConstructorFFI.select ParserProofs.Runtime.KlibExternalConstructorFFI.readArity ParserProofs.Runtime.KlibExternalConstructorFFI.readCompatibility' '#describe borrowedMultiQueryScan ParserProofs.Runtime.FunctionCallableArgumentShapeFFI.acceptsFromSwift ParserProofs.Runtime.FunctionCallableArgumentShapeFFI.dispatchMatches ParserProofs.Runtime.FunctionCallableArgumentShapeFFI.probeArgument ParserProofs.Runtime.FunctionCallableArgumentShapeFFI.acceptsProbedArgument' '#describe borrowedMultiQueryScan ParserProofs.Runtime.RuntimeArrayComponentFFI.compute ParserProofs.Runtime.RuntimeArrayComponentFFI.query ParserProofs.Runtime.RuntimeArrayComponentFFI.emit' '#describe borrowedMultiQueryScan ParserProofs.Runtime.ObjectLiteralOuterReceiversFFI.compute ParserProofs.Runtime.ObjectLiteralOuterReceiversFFI.read ParserProofs.Runtime.ObjectLiteralOuterReceiversFFI.emit' '#describe borrowedMultiQueryScan ParserProofs.Runtime.NestedCallTypeContainmentFFI.compute ParserProofs.Runtime.NestedCallTypeContainmentFFI.readNodeWord ParserProofs.Runtime.NestedCallTypeContainmentFFI.readChildWord' '#describe borrowedMultiQueryScan ParserProofs.Runtime.TypeVariableSearchFFI.search ParserProofs.Runtime.TypeVariableSearchFFI.loadNode ParserProofs.Runtime.TypeVariableSearchFFI.readChild' '#describe borrowedMultiQueryScan ParserProofs.Runtime.NestedCallExpectedTypeFFI.compute ParserProofs.Runtime.NestedCallExpectedTypeFFI.readShape ParserProofs.Runtime.NestedCallExpectedTypeFFI.readArgument ParserProofs.Runtime.NestedCallExpectedTypeFFI.isLinkedHashMap ParserProofs.Runtime.NestedCallExpectedTypeFFI.emitInvariantArgument' '#describe borrowedMultiQueryScan ParserProofs.Runtime.AnnotationConstantFFI.compute ParserProofs.Runtime.AnnotationConstantFFI.readNode ParserProofs.Runtime.AnnotationConstantFFI.readArgument' '#describe borrowedMultiQueryScan ParserProofs.Runtime.JVMMetadataIndexedTypesFFI.expandFromSwift ParserProofs.Runtime.JVMMetadataIndexedTypesFFI.loadNode ParserProofs.Runtime.JVMMetadataIndexedTypesFFI.readChild ParserProofs.Runtime.JVMMetadataIndexedTypesFFI.finishNode' '#describe borrowedMultiQueryScan ParserProofs.Runtime.JavaCheckedListFFI.compute ParserProofs.Runtime.JavaCheckedListFFI.readWord ParserProofs.Runtime.JavaCheckedListFFI.liftedArity' '#describe borrowedMultiQueryScan ParserProofs.Runtime.EffectiveSAMFFI.compute ParserProofs.Runtime.EffectiveSAMFFI.readConcreteKey ParserProofs.Runtime.EffectiveSAMFFI.query' '#describe borrowedMultiQueryScan ParserProofs.Runtime.ImportedObjectDispatchReceiversFFI.resolve ParserProofs.Runtime.ImportedObjectDispatchReceiversFFI.readWord ParserProofs.Runtime.ImportedObjectDispatchReceiversFFI.query' '#describe borrowedMultiQueryScan ParserProofs.Runtime.InlineMetadataDependenciesFFI.compute ParserProofs.Runtime.InlineMetadataDependenciesFFI.readRoot ParserProofs.Runtime.InlineMetadataDependenciesFFI.loadRow ParserProofs.Runtime.InlineMetadataDependenciesFFI.readEdge ParserProofs.Runtime.InlineMetadataDependenciesFFI.emitSymbol' '#describe borrowedMultiQueryScan ParserProofs.Runtime.NominalLayoutOrderFFI.compute ParserProofs.Runtime.NominalLayoutOrderFFI.readRoot ParserProofs.Runtime.NominalLayoutOrderFFI.loadParents ParserProofs.Runtime.NominalLayoutOrderFFI.readParent ParserProofs.Runtime.NominalLayoutOrderFFI.emit' '#describe borrowedMultiQueryScan ParserProofs.Runtime.CallableReferenceTargetFFI.compute ParserProofs.Runtime.CallableReferenceTargetFFI.readCandidate ParserProofs.Runtime.CallableReferenceTargetFFI.expectedContextCode ParserProofs.Runtime.CallableReferenceTargetFFI.bindingCode ParserProofs.Runtime.CallableReferenceTargetFFI.allowsUnmatched' '#describe borrowedMultiQueryScan ParserProofs.Runtime.LocalOperatorExtensionFFI.compute ParserProofs.Runtime.LocalOperatorExtensionFFI.query ParserProofs.Runtime.LocalOperatorExtensionFFI.writeWord' '#describe borrowedMultiQueryScan ParserProofs.Runtime.TestSuiteHooksFFI.compute ParserProofs.Runtime.TestSuiteHooksFFI.readFlags ParserProofs.Runtime.TestSuiteHooksFFI.nameLT ParserProofs.Runtime.TestSuiteHooksFFI.write' '#describe borrowedMultiQueryScan ParserProofs.Runtime.KlibPublicSignatureFFI.run ParserProofs.Runtime.KlibPublicSignatureFFI.readNode ParserProofs.Runtime.KlibPublicSignatureFFI.assembleNode' '#describe borrowedMultiQueryScan ParserProofs.Runtime.MavenDependencyTraversalFFI.compute ParserProofs.Runtime.MavenDependencyTraversalFFI.readExcluded ParserProofs.Runtime.MavenDependencyTraversalFFI.readEdge ParserProofs.Runtime.MavenDependencyTraversalFFI.loadDescriptor ParserProofs.Runtime.MavenDependencyTraversalFFI.emitRequest ParserProofs.Runtime.MavenDependencyTraversalFFI.finishModule' '#describe borrowedMultiQueryScan ParserProofs.Runtime.ConstraintSolutionSelectionFFI.compute ParserProofs.Runtime.ConstraintSolutionSelectionFFI.readInput ParserProofs.Runtime.ConstraintSolutionSelectionFFI.lowerCandidate ParserProofs.Runtime.ConstraintSolutionSelectionFFI.upperCandidate ParserProofs.Runtime.ConstraintSolutionSelectionFFI.isSubtype ParserProofs.Runtime.ConstraintSolutionSelectionFFI.emitDecision' '#describe borrowedMultiQueryScan ParserProofs.Runtime.FunctionValueSAMFFI.plan ParserProofs.Runtime.FunctionValueSAMFFI.query ParserProofs.Runtime.FunctionValueSAMFFI.writeBinding' '#describe borrowedQueryScan ParserProofs.Runtime.NearestOverrideCandidatesFFI.compute ParserProofs.Runtime.NearestOverrideCandidatesFFI.readMembers' '#describe borrowedQueryScan ParserProofs.Runtime.InlineSnapshotSchedulingFFI.scheduleSnapshots ParserProofs.Runtime.InlineSnapshotSchedulingFFI.readDependencies' '#describe borrowedQueryScan ParserProofs.Runtime.JVMAnnotationValue.compute ParserProofs.Runtime.JVMAnnotationValue.byteAt' '#describe borrowedQueryScan ParserProofs.Runtime.JVMAnnotationValue.constantBits ParserProofs.Runtime.JVMAnnotationValue.byteAt' '#describe borrowedMultiQueryScan ParserProofs.Runtime.ImportedMethodResolutionFFI.resolve ParserProofs.Runtime.ImportedMethodResolutionFFI.readWord ParserProofs.Runtime.ImportedMethodResolutionFFI.readSignature ParserProofs.Runtime.ImportedMethodResolutionFFI.loadShape' '#describe borrowedMultiQueryScan ParserProofs.Runtime.KlibCallableSignatureFFI.compute ParserProofs.Runtime.KlibCallableSignatureFFI.readInput ParserProofs.Runtime.KlibCallableSignatureFFI.resolveType' '#describe word ParserProofs.Runtime.Zeta.run' > "$fixture/expected-describes"
cmp "$fixture/expected-modules" "$fixture/modules"
cmp "$fixture/expected-describes" "$fixture/describes"
reject() {
    local name=$1 directive=$2
    printf '%s\n' "$directive" > "$fixture/runtime/$name.lean"
    if python3 -B "$REPO_ROOT/Scripts/lean_bindings/Discover.py" --runtime-dir "$fixture/runtime" --count > /dev/null 2>&1; then
        echo "FAIL: accepted invalid directive '$directive' in $name.lean" >&2
        exit 1
    fi
    rm "$fixture/runtime/$name.lean"
}
reject InvalidABI '-- @describe bogus ParserProofs.Runtime.Other.run'
reject OutsideBorrowedNamespace '-- @describe borrowedTokenScan Other.FFI.scan'
reject OutsideBorrowedScalarNamespace '-- @describe borrowedScalarScan TypeArguments.FFI.scan'
reject OutsideBorrowedScalarEventNamespace '-- @describe borrowedScalarEventScan TypeArguments.FFI.scan'
reject MixedTokenQuery '-- @describe borrowedQueryScan TypeArguments.FFI.scan ParserProofs.Runtime.Other.read'
reject MixedRuntimeQuery '-- @describe borrowedQueryScan ParserProofs.Runtime.Other.scan TypeArguments.FFI.read'
reject TokenMultiQuery '-- @describe borrowedMultiQueryScan TypeArguments.FFI.scan TypeArguments.FFI.read TypeArguments.FFI.emit'
reject MissingTokenQuery '-- @describe borrowedQueryScan TypeArguments.FFI.scan'
reject MissingQuery '-- @describe borrowedQueryScan ParserProofs.Runtime.NominalInvokeApplicabilityFFI.selectTier'
reject BadQuery '-- @describe borrowedQueryScan ParserProofs.Runtime.NominalInvokeApplicabilityFFI.selectTier readTier'
reject ExtraQuery '-- @describe borrowedQueryScan ParserProofs.Runtime.NominalInvokeApplicabilityFFI.selectTier ParserProofs.Runtime.NominalInvokeApplicabilityFFI.readTier extra'
reject MissingByteWriter '-- @describe borrowedByteEventScan ParserProofs.Runtime.ZipDirectoryFFI.decodeDirectory ParserProofs.Runtime.ZipDirectoryFFI.readByte ParserProofs.Runtime.ZipDirectoryFFI.emitEntry'
reject ExtraByteCallback '-- @describe borrowedByteEventScan ParserProofs.Runtime.ZipDirectoryFFI.decodeDirectory ParserProofs.Runtime.ZipDirectoryFFI.readByte ParserProofs.Runtime.ZipDirectoryFFI.emitEntry ParserProofs.Runtime.ZipDirectoryFFI.setErrorName extra'
reject ExtraRawByteCallback '-- @describe borrowedByteEventScan ParserProofs.Runtime.JVMRawMethodCodeFFI.methodScan ParserProofs.Runtime.JVMRawMethodCodeFFI.readByte ParserProofs.Runtime.JVMRawMethodCodeFFI.matchesName ParserProofs.Runtime.JVMRawMethodCodeFFI.writeWord ParserProofs.Runtime.JVMRawMethodCodeFFI.emitRow extra'
reject ExtraMultiQuery '-- @describe borrowedMultiQueryScan ParserProofs.Runtime.NestedCallExpectedTypeFFI.compute ParserProofs.Runtime.NestedCallExpectedTypeFFI.readShape ParserProofs.Runtime.NestedCallExpectedTypeFFI.readArgument ParserProofs.Runtime.NestedCallExpectedTypeFFI.isLinkedHashMap ParserProofs.Runtime.NestedCallExpectedTypeFFI.emitInvariantArgument ParserProofs.Runtime.NestedCallExpectedTypeFFI.emitInvariantArgument'
reject MissingMultiQuery '-- @describe borrowedMultiQueryScan ParserProofs.Runtime.ComponentOperatorExtensionFFI.compute ParserProofs.Runtime.ComponentOperatorExtensionFFI.loadFallback'
reject WordInBorrowedNamespace '-- @describe word TypeArguments.FFI.scan'
reject ScalarInBorrowedNamespace '-- @describe scalar TypeArguments.FFI.scan'
reject Extra '-- @describe word ParserProofs.Runtime.Other.run extra'
reject MissingNamespace '-- @describe scalar'
reject Unqualified '-- @describe word run'
reject 'Invalid-Name' '-- @describe word ParserProofs.Runtime.Other.run'
reject '' '-- @describe word ParserProofs.Runtime.Other.run'
# The same operation would elaborate to the same schema and collide in
# Generate.py, so reject it before invoking Lake or Lean.
cp "$fixture/runtime/Alpha.lean" "$fixture/Alpha.backup"
printf '%s\n' '-- @describe word ParserProofs.Runtime.Alpha.run' >> "$fixture/runtime/Alpha.lean"
if python3 -B "$REPO_ROOT/Scripts/lean_bindings/Discover.py" --runtime-dir "$fixture/runtime" --count > "$fixture/duplicate.out" 2>"$fixture/duplicate.err"; then
    echo 'FAIL: accepted duplicate directive in the same module' >&2
    exit 1
fi
grep -Fq 'Duplicate -- @describe word ParserProofs.Runtime.Alpha.run' "$fixture/duplicate.err"
mv "$fixture/Alpha.backup" "$fixture/runtime/Alpha.lean"
reject DuplicateAcrossFiles '-- @describe word ParserProofs.Runtime.Alpha.run'
reject SharedTokenWrongOwner '-- @describe borrowedMultiQueryScan ParserProofs.Runtime.Other.scan TypeArguments.FFI.readToken ParserProofs.Runtime.LambdaArrowSelectionFFI.prefixValid'
reject SharedTokenWrongQuery '-- @describe borrowedMultiQueryScan ParserProofs.Runtime.LambdaArrowSelectionFFI.lambdaArrowSelectionFrom TypeArguments.FFI.other ParserProofs.Runtime.LambdaArrowSelectionFFI.prefixValid'
reject SharedTokenWrongPrefix '-- @describe borrowedMultiQueryScan ParserProofs.Runtime.LambdaArrowSelectionFFI.lambdaArrowSelectionFrom TypeArguments.FFI.readToken ParserProofs.Runtime.Other.validate'
# Different ABI keys have separate operation identities; discovery does
# not impose new type/ABI restrictions beyond its existing contract.
printf '%s\n' '-- @describe scalar ParserProofs.Runtime.Alpha.run' > "$fixture/runtime/OtherABI.lean"
python3 -B "$REPO_ROOT/Scripts/lean_bindings/Discover.py" --runtime-dir "$fixture/runtime" --count | grep -qx 49
rm "$fixture/runtime/OtherABI.lean"
mkdir "$fixture/empty"
if python3 -B "$REPO_ROOT/Scripts/lean_bindings/Discover.py" --runtime-dir "$fixture/empty" --count > /dev/null 2>&1; then
    echo 'FAIL: accepted empty runtime directory' >&2
    exit 1
fi
echo 'PASS: binding discovery ordering and invalid-directive checks'

# Multi-line lexer spans leave their starting line active, exclude the
# subsequent lines (including the closing line), and may be adjacent.
python3 -B - "$REPO_ROOT/Scripts/lean_bindings/Discover.py" <<'PYRANGE'
import importlib.util, sys, tracemalloc
spec=importlib.util.spec_from_file_location("discover",sys.argv[1])
m=importlib.util.module_from_spec(spec);spec.loader.exec_module(m)
for source, expected in (
    ("",[""]),
    ("one\ntwo\n",["one","two",""]),
    ("before /- a\nx -/ /- b\ny -/\nafter\n",["before /- a","after",""]),
    ("before /- a\n/- nested\n-/\nend -/\nafter",["before /- a","after"]),
    ('r#"\nline\n"# /- other\n-/\n-- @describe word\n',['r#"',"-- @describe word",""]),
    ('"a\nline\\\nend"\n-- @describe scalar',['"a',"-- @describe scalar"]),
    ("-- ordinary\n/- a\nlast -/",["-- ordinary","/- a"]),
    ("a\r\n/- a\r\nb -/\r\nafter\r\n",["a\r","/- a\r","after\r",""]),
):
    assert m.active_source_lines(source)==expected,(repr(source),m.active_source_lines(source))
for source, expected in (
    ("/- incomplete\n","unterminated Lean block comment"),
    ('r#"incomplete\n',"unterminated Lean raw string"),
    ('"incomplete\n',"unterminated Lean string"),
):
    try:m.active_source_lines(source)
    except ValueError as error:assert str(error)==expected
    else:raise AssertionError("accepted unterminated text")
# A single inactive range should not allocate one Python integer/set entry
# per line. Full splitline semantics and final empty line are still required.
source='r#"\n'+'word\n'*100000+' "#\n-- @describe word\n'
tracemalloc.start()
assert m.active_source_lines(source)==['r#"',"-- @describe word",""]
_,peak=tracemalloc.get_traced_memory()
tracemalloc.stop()
assert peak<8*1024*1024,peak
print("PASS disjoint inactive ranges, adjacent spans, trailing lines and bounded allocation")
PYRANGE
