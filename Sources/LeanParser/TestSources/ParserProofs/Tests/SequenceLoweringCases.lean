import ParserProofs.Sequence

section
open ParserProofs

private def sequenceOwnerInput (callKind argumentCount : Nat) (canBoxYieldValue : Bool := false) : SequenceBuilderCallInput :=
  {
    callKind := callKind
    argumentCount := argumentCount
    fqNameCount := 4
    fqName0 := 10
    fqName1 := 20
    fqName2 := 30
    fqName3 := 40
    expectedFQName0 := 10
    expectedFQName1 := 20
    expectedFQName2 := 30
    expectedFQName3 := 40
    isSuspend := true
    canBoxYieldValue := canBoxYieldValue
  }

theorem sequenceBuildTracksSequenceResultKind :
    sequenceBuilderCallPlan {
      (sequenceOwnerInput sbCallSequenceBuild 0) with
        fqNameCount := 0
        isSuspend := false
    } = ⟨sbActionMarkSequenceBuild, false, false⟩ := by
  decide

theorem iteratorBuildTracksIteratorResultKind :
    sequenceBuilderCallPlan {
      (sequenceOwnerInput sbCallIteratorBuild 0) with
        fqNameCount := 0
        isSuspend := false
    } = ⟨sbActionMarkIteratorBuild, false, false⟩ := by
  decide

theorem yieldRequiresSequenceScopeOwnerAndExactArity :
    sequenceBuilderCallPlan (sequenceOwnerInput sbCallYield 2 true) =
      ⟨sbActionYield, true, false⟩
    ∧ sequenceBuilderCallPlan (sequenceOwnerInput sbCallYield 1 true) =
      ⟨sbActionNone, false, false⟩
    ∧ sequenceBuilderCallPlan {
        (sequenceOwnerInput sbCallYield 2 true) with
          fqName2 := 31
      } = ⟨sbActionNone, false, false⟩
    ∧ sequenceBuilderCallPlan {
        (sequenceOwnerInput sbCallYield 2 true) with
          isSuspend := false
      } = ⟨sbActionNone, false, false⟩ := by
  decide

theorem yieldAllUsesTheThrowChannelOnlyForTheSequenceScopeCall :
    sequenceBuilderCallPlan (sequenceOwnerInput sbCallYieldAll 2) =
      ⟨sbActionYieldAll, false, true⟩
    ∧ sequenceBuilderCallPlan (sequenceOwnerInput sbCallYieldAll 3) =
      ⟨sbActionNone, false, false⟩ := by
  decide

end

section
set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.Tests.SequenceBuilderExtensionElementTypes

open ParserProofs.SequenceBuilderExtensionElementTypes

def call : CallFacts := {
  callSyntax := .unqualified
  explicitReceiver := none
  candidate := .scopeExtension
  expressionTypeIsValid := true
  signatureHasReceiver := true
  implicitExtensionReceiver := none
  outerReceiver := none
  receiverIsSequenceScope := true
  projection := .inProjection
  projectedType := 7
}

example : projectedElementType .invariant 7 = some 7 := by rfl
example : projectedElementType .inProjection 7 = some 7 := by rfl
example : projectedElementType .outProjection 7 = some 7 := by rfl
example : projectedElementType .star 7 = none := by rfl
example : projectedElementType .none 7 = none := by rfl
example : selectElementType 10 10 call = some 7 := by decide
example : selectElementType 10 10 { call with candidate := .memberExtension } = some 7 := by decide
example : selectElementType 10 10 { call with candidate := .none } = none := by decide
example : selectElementType 10 10 { call with expressionTypeIsValid := false } = none := by decide
example : selectElementType 10 10 { call with signatureHasReceiver := false } = none := by decide
example : selectElementType 10 10 { call with receiverIsSequenceScope := false } = none := by decide
example : selectElementType 10 10 { call with projection := .star } = none := by decide
example : selectElementType 10 10 { call with projection := .none } = none := by decide
example : selectElementType 10 10 { call with callSyntax := .memberCall, explicitReceiver := some 10 } = some 7 := by decide
example : selectElementType 10 10 { call with callSyntax := .safeMemberCall, explicitReceiver := some 20 } = none := by decide
example : selectElementType 10 10 { call with implicitExtensionReceiver := some 20, outerReceiver := some 10 } = none := by decide
example : selectElementType 10 20 { call with outerReceiver := some 10 } = some 7 := by decide
example : selectElementType 10 10 { call with candidate := .memberExtension, outerReceiver := some 20 } = some 7 := by decide
example : sequenceBuilderElementTypes 10 [
    .enterLambda none,
    .call call,
    .enterLambda (some 20),
    .call call,
    .exitLambda,
    .call call,
    .exitLambda
  ] = [7, 7] := by decide

end ParserProofs.Tests.SequenceBuilderExtensionElementTypes
end

section
namespace ParserProofs.SequenceTerminalPlan.Tests

open ParserProofs.SequenceTerminalPlan

def input (name : String) (receiver : ReceiverRepresentation) (argumentCount : Nat) : Input :=
  { names := asciiBytes name ++ [0]
    hasResolvedSymbol := false
    isFunctionSymbol := false
    sourceBackedSymbol := false
    hasReceiver := true
    receiver := receiver
    argumentCount := argumentCount }

example : (decide (input "first" .runtimeBox 1)).terminal = some .first := by rfl
example : (decide (input "firstOrNull" .runtimeBox 1)).terminal = some .firstOrNull := by rfl
example : (decide (input "last" .runtimeBox 1)).terminal = some .last := by rfl
example : (decide (input "lastOrNull" .runtimeBox 1)).terminal = some .lastOrNull := by rfl
example : (decide (input "single" .runtimeBox 1)).terminal = some .single := by rfl
example : (decide (input "singleOrNull" .runtimeBox 1)).terminal = some .singleOrNull := by rfl
example : (decide (input "count" .runtimeBox 1)).terminal = some .count := by rfl

example :
    terminalForInput { (input "first" .runtimeBox 1) with
      names := asciiBytes "first" ++ [0] ++ asciiBytes "kotlin.sequences.first"
      hasResolvedSymbol := true
      isFunctionSymbol := true } = some .first := by rfl

example :
    terminalForInput { (input "first" .runtimeBox 1) with
      names := asciiBytes "first" ++ [0] ++ asciiBytes "other.package.first"
      hasResolvedSymbol := true
      isFunctionSymbol := true } = none := by rfl

example :
    terminalForInput { (input "first" .runtimeBox 1) with
      names := asciiBytes "first" ++ [0] ++ asciiBytes "kotlin.sequences.first"
      hasResolvedSymbol := true
      isFunctionSymbol := false } = none := by rfl

example :
    (decide { (input "single" .runtimeBox 1) with argumentCount := 2 }) =
      ⟨.keepSourceImplementation, some .single⟩ := by rfl

example :
    (decide { (input "singleOrNull" .runtimeBox 1) with argumentCount := 2 }) =
      ⟨.keepSourceImplementation, some .singleOrNull⟩ := by rfl

example :
    (decide { (input "first" .sourceObject 1) with sourceBackedSymbol := true }) =
      ⟨.preserveSourceCall, none⟩ := by rfl

example :
    (decide { (input "last" .unknown 1) with sourceBackedSymbol := true }) =
      ⟨.preserveSourceCall, none⟩ := by rfl

end ParserProofs.SequenceTerminalPlan.Tests
end

end

section
namespace ParserProofs.Tests.SequenceProvenanceExamples

open ParserProofs.SequenceProvenanceFacts

-- MARK: - Decision-table instances (executable specification)
--
-- Every combination the migration must preserve, phrased as closed masks.
-- Bit 0 is `list`, bit 4 `sequence` (RuntimeSequenceBox), bit 5
-- `sequenceSourceObject`, bit 12 `listIterator`, bit 16 `sequenceType`.

/-- A lone runtime-box fact is decisive. -/
example : representation (1 <<< 4) = .runtimeBox := by decide

/-- A lone source-object fact is decisive. -/
example : representation (1 <<< 5) = .sourceObject := by decide

/-- A statically Sequence-typed value of unknown origin stays unknown even
    though the static bit is set. -/
example : representation (1 <<< 16) = .unknown := by decide

/-- A lone unrelated runtime fact (here `listIterator`, bit 12) is positive
    evidence against Sequence. -/
example : representation (1 <<< 12) = .notSequence := by decide

/-- A lone static collection fact (here `list`, bit 0) is positive evidence
    against Sequence. -/
example : representation (1 <<< 0) = .notSequence := by decide

/-- The empty input carries no evidence either way. -/
example : representation 0 = .unknown := by decide

/-- The contradictory pair produced by a branch merge is unknown, and
    resolution drops it to the empty mask. -/
example :
    representation ((1 <<< 4) ||| (1 <<< 5)) = .unknown ∧
    resolveProvenance ((1 <<< 4) ||| (1 <<< 5)) = 0 := by decide

/-- Provenance mixed with an unrelated runtime fact is unknown on both the
    box and the source-object side. -/
example :
    representation ((1 <<< 4) ||| (1 <<< 12)) = .unknown ∧
    representation ((1 <<< 5) ||| (1 <<< 12)) = .unknown := by decide

/-- Provenance wins over static evidence: a runtime box that is also
    statically Sequence-typed is still a decisive box. -/
example : representation ((1 <<< 4) ||| (1 <<< 16)) = .runtimeBox := by decide

/-- A static `.sequenceType` shadowed by other static facts stays unknown:
    the static bit 16 dominates the static-type axis. -/
example : representation ((1 <<< 16) ||| (1 <<< 0)) = .unknown := by decide

/-- Resolution of a clashing union preserves every unrelated fact: the
    merged `listIterator` evidence survives and decides `notSequence`. -/
example :
    representation (resolveProvenance ((1 <<< 4) ||| (1 <<< 5) ||| (1 <<< 12))) = .notSequence := by
  decide

/-- The seeded-union scenario end to end: two branches copy a runtime box
    and a source object into one slot; the union is contradictory, resolution
    clears both bits, and the slot is indistinguishable from the empty input. -/
example :
    let union := (1 <<< 4) ||| (1 <<< 5)
    representation union = .unknown ∧
    resolveProvenance union = 0 ∧
    representation (resolveProvenance union) = representation 0 := by decide

/-- Resolution is transparent for every mask without a clash. -/
example : resolveProvenance ((1 <<< 4) ||| (1 <<< 16)) = (1 <<< 4) ||| (1 <<< 16) := by decide

end ParserProofs.Tests.SequenceProvenanceExamples

end
