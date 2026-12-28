import ParserProofs.SemaReceiverExtension
import ParserProofs.Runtime.SemaReceiverExtensionRuntime

section

/-! ## DefinitelyNullReceiverMemberProbe -/

namespace ParserProofs.Tests.DefinitelyNullReceiverMemberProbe

open ParserProofs.DefinitelyNullReceiverMemberProbe

private def accessible : CandidateFact := ⟨true, true, false⟩
private def privateInaccessible : CandidateFact := ⟨true, false, true⟩
private def internalInaccessible : CandidateFact := ⟨true, false, false⟩
private def missingSymbol : CandidateFact := ⟨false, false, false⟩

example : nullnessGate false true = .queryDeclaredType := by decide
example : nullnessGate true true = .none := by decide
example : nullnessGate false false = .none := by decide
example : nullnessGate true false = .none := by decide

example : declaredTypeGate true = .lookupDeclaredMembers := by decide
example : declaredTypeGate false = .none := by decide
example : preLookupAction false true true = .lookupDeclaredMembers := by decide
example : preLookupAction false true false = .none := by decide
example : preLookupAction true true true = .none := by decide
example : preLookupAction false false true = .none := by decide

example : selectCandidateFacts [] =
    { action := .none
      inaccessiblePrivateIndex := none
      accessibleIndexes := [] } := by decide

example : selectCandidateFacts [privateInaccessible, accessible] =
    { action := .resolveAccessible
      inaccessiblePrivateIndex := none
      accessibleIndexes := [1] } := by decide

example : selectCandidateFacts [missingSymbol, privateInaccessible, internalInaccessible] =
    { action := .inaccessiblePrivate
      inaccessiblePrivateIndex := some 1
      accessibleIndexes := [] } := by decide

example : selectCandidateFacts [missingSymbol, internalInaccessible] =
    { action := .none
      inaccessiblePrivateIndex := none
      accessibleIndexes := [] } := by decide

example : selectCandidateFacts [accessible, privateInaccessible, accessible] =
    { action := .resolveAccessible
      inaccessiblePrivateIndex := none
      accessibleIndexes := [0, 2] } := by decide

example : resolverOutcome true false = .unsafeCall := by decide
example : resolverOutcome true true = .unsafeCall := by decide
example : resolverOutcome false true = .unsafeCall := by decide
example : resolverOutcome false false = .none := by decide

private def selectionWords (words : Array UInt64) : Bool × UInt64 × UInt64 × Array UInt64 :=
  let selected := ParserProofs.Runtime.DefinitelyNullReceiverCandidateSelection.run ⟨words⟩
  (selected.valid, selected.action, selected.inaccessiblePrivateIndexPlusOne, selected.accessibleIndexes)

#guard selectionWords #[0] == (true,0,0,#[])
#guard selectionWords #[1,1,0,1] == (true,2,1,#[])
#guard selectionWords #[4,0,0,1,1,0,0,1,0,1,1,0,1] == (true,2,3,#[])
#guard selectionWords #[3,1,0,1,1,1,1,1,1,0] == (true,1,0,#[1,2])
#guard selectionWords #[3,0,1,1,1,0,0,0,0,1] == (true,0,0,#[])
#guard selectionWords #[2,2,0,3,1,0,1] == (true,2,1,#[])
#guard selectionWords #[] == (false,0,0,#[])
#guard selectionWords #[1,1,0] == (false,0,0,#[])
#guard selectionWords #[1,1,0,1,0] == (false,0,0,#[])
#guard selectionWords #[18446744073709551615] == (false,0,0,#[])

#guard ParserProofs.DefinitelyNullReceiverMemberProbe.firstInaccessiblePrivateIndex
    [missingSymbol, internalInaccessible, privateInaccessible, privateInaccessible] ==
  (ParserProofs.DefinitelyNullReceiverMemberProbe.inaccessiblePrivateIndexes
    [missingSymbol, internalInaccessible, privateInaccessible, privateInaccessible]).head?
#guard ParserProofs.DefinitelyNullReceiverMemberProbe.firstInaccessiblePrivateIndex
    [internalInaccessible, accessible, missingSymbol] ==
  (ParserProofs.DefinitelyNullReceiverMemberProbe.inaccessiblePrivateIndexes
    [internalInaccessible, accessible, missingSymbol]).head?

end ParserProofs.Tests.DefinitelyNullReceiverMemberProbe

end

section

/-! ## ImplicitMemberProbe -/

namespace ParserProofs.Tests.ImplicitMemberProbe

open ParserProofs.ImplicitMemberProbe

private def shape (kind : ExpressionKind) : ArgumentShape :=
  ⟨kind, .notBinary, .notUnary, .other⟩

example : acquisitionMethod (shape .intLiteral) = .inferLiteral := by decide
example : acquisitionMethod (shape .longLiteral) = .inferLiteral := by decide
example : acquisitionMethod (shape .uintLiteral) = .inferLiteral := by decide
example : acquisitionMethod (shape .ulongLiteral) = .inferLiteral := by decide
example : acquisitionMethod (shape .floatLiteral) = .inferLiteral := by decide
example : acquisitionMethod (shape .doubleLiteral) = .inferLiteral := by decide
example : acquisitionMethod (shape .charLiteral) = .inferLiteral := by decide
example : acquisitionMethod (shape .nullLiteral) = .inferLiteral := by decide
example : acquisitionMethod (shape .boolLiteral) = .inferLiteral := by decide
example : acquisitionMethod (shape .stringLiteral) = .inferLiteral := by decide
example : acquisitionMethod (shape .stringTemplate) = .stringType := by decide
example : acquisitionMethod (shape .nameRef) = .inferNameRefThenCompanion := by decide
example : acquisitionMethod ⟨.binary, .equal, .notUnary, .other⟩ = .booleanType := by decide
example : acquisitionMethod ⟨.binary, .logicalOr, .notUnary, .other⟩ = .booleanType := by decide
example : acquisitionMethod ⟨.binary, .add, .notUnary, .other⟩ = .unavailable := by decide
example : acquisitionMethod ⟨.binary, .elvis, .notUnary, .other⟩ = .unavailable := by decide
example : acquisitionMethod ⟨.unaryExpr, .notBinary, .unaryPlus, .intLiteral⟩ =
    .inferSignedIntegerUnary := by decide
example : acquisitionMethod ⟨.unaryExpr, .notBinary, .unaryMinus, .intLiteral⟩ =
    .inferSignedIntegerUnary := by decide
example : acquisitionMethod ⟨.unaryExpr, .notBinary, .unaryPlus, .longLiteral⟩ = .unavailable := by decide
example : acquisitionMethod ⟨.unaryExpr, .notBinary, .logicalNot, .intLiteral⟩ = .unavailable := by decide
example : acquisitionMethod (shape .other) = .unavailable := by decide
example :
    methodsForShapes [
      shape .boolLiteral,
      shape .nameRef,
      ⟨.binary, .lessThan, .notUnary, .other⟩,
      ⟨.unaryExpr, .notBinary, .unaryMinus, .intLiteral⟩,
      shape .stringTemplate
    ] = [
      .inferLiteral,
      .inferNameRefThenCompanion,
      .booleanType,
      .inferSignedIntegerUnary,
      .stringType
    ] := by decide

end ParserProofs.Tests.ImplicitMemberProbe

end

section

/-! ## RangeSourceMemberResolution -/

namespace ParserProofs.Tests.RangeSourceMemberResolution

open ParserProofs.RangeSourceMemberResolution

example : markerKind false none true false false false true false .int = some .ulongRange := by decide
example : markerKind false none true false false false false true .long = some .uintRange := by decide
example : markerKind false none true false false false false false .long = some .longRange := by decide
example : markerKind false none true false true false false false .int = none := by decide
example : markerKind true none true false false false true false .int = none := by decide
example : memberCallReceiverKind (some .uintRange) true = some .uintProgression := by decide
example : memberCallReceiverKind (some .ulongRange) true = some .ulongProgression := by decide
example : lookupTypeKind (some .ulongProgression) = some .ulongProgression := by decide
example : lookupTypeKind (some .iterable) = none := by decide
example : decodeReceiverKind (encodeReceiverKind .charProgression) = some .charProgression := by decide

end ParserProofs.Tests.RangeSourceMemberResolution

end

set_option warningAsError true

namespace ParserProofs.Tests.SourceBackedFlatMapOverload

open ParserProofs

def candidate (receiverIsIterable hasTransformFunction transformReturnsSequence : Bool) :
    FlatMapCandidate := {
  isFunction := true
  isSourceBacked := true
  hasSignature := true
  parameterCount := 1
  hasReceiver := true
  receiverIsIterable := receiverIsIterable
  hasTransformFunction := hasTransformFunction
  transformReturnsSequence := transformReturnsSequence
}

def ineligibleCandidate : FlatMapCandidate := {
  isFunction := false
  isSourceBacked := true
  hasSignature := true
  parameterCount := 1
  hasReceiver := true
  receiverIsIterable := true
  hasTransformFunction := true
  transformReturnsSequence := true
}

example : selectSourceBackedFlatMapOverload true
    [ineligibleCandidate, candidate true true false, candidate true true true] = some 2 := by
  rfl

example : selectSourceBackedFlatMapOverload true
    [candidate true true false, candidate true true true] = some 1 := by
  rfl

example : selectSourceBackedFlatMapOverload true
    [candidate false true true, candidate true true false, candidate true true true] = some 2 := by
  rfl

example : selectSourceBackedFlatMapOverload true
    [candidate true false false, candidate true true false] = some 0 := by
  rfl

example : selectSourceBackedFlatMapOverload false
    [candidate false true true, candidate true true false] = some 1 := by
  rfl

example : selectSourceBackedFlatMapOverload true [] = none := by
  rfl

-- The public offset-aware wrapper retains arbitrary Nat starts.
#guard ParserProofs.firstCandidateIndex ParserProofs.candidateIsEligible
    [ineligibleCandidate, candidate true true true, candidate true true false] 17 == some 18
#guard ParserProofs.firstCandidateIndex ParserProofs.candidateIsEligible
    [ineligibleCandidate, candidate true true true] 18446744073709551616 == some 18446744073709551617
#guard ParserProofs.firstCandidateIndex ParserProofs.candidateIsEligible
    [ineligibleCandidate] 17 == none
#guard ParserProofs.firstCandidateIndex ParserProofs.candidateIsEligible [] 17 == none

end ParserProofs.Tests.SourceBackedFlatMapOverload

namespace ParserProofs.Tests.SourceBackedFlatMapTypedWire

open ParserProofs.Runtime.SourceBackedFlatMapOverloadTyped

#guard !(run ⟨#[1, 0]⟩).valid
#guard !(run ⟨#[2, 0, 0]⟩).valid
#guard !(run ⟨#[0, 0, 0]⟩).valid
#guard !(run ⟨#[0, 1, 1, 1, 1, 1, 1, 1, 0, 1, 1]⟩).valid
#guard !(run ⟨#[1, 2, 0]⟩).valid
#guard !(run ⟨#[1, 1, 1]⟩).valid
#guard (run ⟨#[1, 0, 0]⟩).valid
#guard (run ⟨#[1, 0, 0]⟩).selected == UInt64.ofNat 18446744073709551615
#guard (run ⟨#[1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1]⟩).selected == 0
#guard (run ⟨#[1, 1, 1, 1, 1, 1, 1, 1, 0, 1, 1]⟩).valid
#guard (run ⟨#[1, 1, 1, 1, 1, 1, 1, 1, 0, 1, 1]⟩).selected == UInt64.ofNat 18446744073709551615


private def flatMapWire (words : Array UInt64) : Bool × UInt64 :=
  let result := ParserProofs.Runtime.SourceBackedFlatMapOverloadTyped.run ⟨words⟩
  (result.valid, result.selected)

#guard flatMapWire #[1, 1, 3, 1, 1, 1, 1, 1, 1, 1, 0,
  1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1] == (true, 1)
#guard flatMapWire #[1, 1, 2, 1, 1, 1, 1, 1, 1, 0, 0,
  1, 1, 1, 1, 1, 1, 1, 0] == (true, 0)
#guard flatMapWire #[1, 0, 2, 0, 1, 1, 1, 1, 1, 1, 0,
  255, 1, 1, 1, 1, 1, 1, 0] == (true, 1)
#guard flatMapWire #[1, 1, 1, 0, 1, 1, 1, 1, 1, 1, 1] ==
  (true, 18446744073709551615)

end ParserProofs.Tests.SourceBackedFlatMapTypedWire
