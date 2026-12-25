import ParserProofs.SemaReceiverExtension

section

/-! ## ArrayMemberFallback -/

namespace ParserProofs.Tests.ArrayMemberFallback

open ParserProofs

example : isKnownArrayMemberTag 1 = true := rfl
example : isKnownArrayMemberTag 3 = false := rfl
example : isKnownArrayMemberTag 11 = true := rfl
example : isKnownArrayMemberTag 12 = false := rfl
example : arrayMemberArityIsValid 3 0 = false := rfl
example : arrayMemberArityIsValid 3 1 = false := rfl
example : arrayMemberArityIsValid 3 2 = false := rfl
example : arrayMemberArityIsValid 3 3 = false := rfl
example : arrayMemberArityIsValid 4 2 = true := rfl
example : arrayMemberArityIsValid 4 1 = false := rfl
example : arrayMemberArityIsValid 5 1 = true := rfl
example : arrayMemberArityIsValid 5 4 = true := rfl
example : arrayMemberArityIsValid 5 5 = false := rfl
example : arrayMemberReturnsCollection 1 = true := rfl
example : arrayMemberReturnsCollection 4 = true := rfl
example : arrayMemberReturnsCollection 5 = false := rfl
example : arrayMemberResultKind 1 = 7 := rfl
example : arrayMemberResultKind 2 = 8 := rfl
example : arrayMemberResultKind 3 = 0 := rfl
example : arrayMemberResultKind 7 = 1 := rfl
example : arrayMemberResultKind 8 = 5 := rfl
example : arrayMemberResultKind 9 = 2 := rfl
example : arrayMemberResultKind 11 = 4 := rfl
example : arrayMemberFallbackDecision 1 0 = ⟨1, 1, 1, 7⟩ := rfl
example : arrayMemberFallbackDecision 3 0 = ⟨0, 0, 0, 0⟩ := rfl
example : arrayMemberFallbackDecision 3 1 = ⟨0, 0, 0, 0⟩ := rfl
example : arrayMemberFallbackDecision 3 2 = ⟨0, 0, 0, 0⟩ := rfl
example : arrayMemberFallbackDecision 3 3 = ⟨0, 0, 0, 0⟩ := rfl
example : arrayMemberFallbackDecision 8 1 = ⟨1, 1, 0, 5⟩ := rfl
example : arrayMemberFallbackDecision 12 0 = ⟨0, 0, 0, 0⟩ := rfl

end ParserProofs.Tests.ArrayMemberFallback

end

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

section

/-! ## SourceBackedFlatMapOverload -/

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

example : selectSourceBackedFlatMapOverload .sequence true
    [ineligibleCandidate, candidate false true false, candidate false true true] = some 2 := by
  rfl

example : selectSourceBackedFlatMapOverload .sequence true
    [candidate false true false, candidate false true true] = some 1 := by
  rfl

example : selectSourceBackedFlatMapOverload .iterable true
    [candidate false true true, candidate true true false, candidate true true true] = some 2 := by
  rfl

example : selectSourceBackedFlatMapOverload .sequence true
    [candidate false false false, candidate false true false] = some 0 := by
  rfl

example : selectSourceBackedFlatMapOverload .iterable false
    [candidate false true true, candidate true true false] = some 1 := by
  rfl

example : selectSourceBackedFlatMapOverload .sequence true [] = none := by
  rfl

end ParserProofs.Tests.SourceBackedFlatMapOverload

end
