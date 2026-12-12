set_option warningAsError true

namespace ParserProofs

def sbCallOther : Nat := 0
def sbCallSequenceBuild : Nat := 1
def sbCallIteratorBuild : Nat := 2
def sbCallYield : Nat := 3
def sbCallYieldAll : Nat := 4

def sbActionNone : Nat := 0
def sbActionMarkSequenceBuild : Nat := 1
def sbActionMarkIteratorBuild : Nat := 2
def sbActionYield : Nat := 3
def sbActionYieldAll : Nat := 4

structure SequenceBuilderCallInput where
  callKind : Nat
  argumentCount : Nat
  fqNameCount : Nat
  fqName0 : Nat
  fqName1 : Nat
  fqName2 : Nat
  fqName3 : Nat
  expectedFQName0 : Nat
  expectedFQName1 : Nat
  expectedFQName2 : Nat
  expectedFQName3 : Nat
  isSuspend : Bool
  canBoxYieldValue : Bool
  deriving DecidableEq

structure SequenceBuilderCallPlan where
  action : Nat
  boxYieldValue : Bool
  canThrow : Bool
  deriving DecidableEq

def sequenceScopeOwnerMatches (input : SequenceBuilderCallInput) : Bool :=
  input.fqNameCount == 4
    && input.fqName0 == input.expectedFQName0
    && input.fqName1 == input.expectedFQName1
    && input.fqName2 == input.expectedFQName2
    && input.fqName3 == input.expectedFQName3
    && input.isSuspend

def sequenceBuilderCallPlan (input : SequenceBuilderCallInput) : SequenceBuilderCallPlan :=
  if input.callKind == sbCallSequenceBuild then
    ⟨sbActionMarkSequenceBuild, false, false⟩
  else if input.callKind == sbCallIteratorBuild then
    ⟨sbActionMarkIteratorBuild, false, false⟩
  else if input.callKind == sbCallYield
      && sequenceScopeOwnerMatches input
      && input.argumentCount == 2 then
    ⟨sbActionYield, input.canBoxYieldValue, false⟩
  else if input.callKind == sbCallYieldAll
      && sequenceScopeOwnerMatches input
      && input.argumentCount == 2 then
    ⟨sbActionYieldAll, false, true⟩
  else
    ⟨sbActionNone, false, false⟩

end ParserProofs

namespace ParserProofs.SequenceBuilderExtensionElementTypes

inductive CallSyntax where
  | unqualified
  | memberCall
  | safeMemberCall
  deriving DecidableEq, Repr

inductive CandidateKind where
  | none
  | scopeExtension
  | memberExtension
  deriving DecidableEq, Repr

inductive TypeProjection where
  | none
  | invariant
  | inProjection
  | outProjection
  | star
  deriving DecidableEq, Repr

structure CallFacts where
  callSyntax : CallSyntax
  explicitReceiver : Option Nat
  candidate : CandidateKind
  expressionTypeIsValid : Bool
  signatureHasReceiver : Bool
  implicitExtensionReceiver : Option Nat
  outerReceiver : Option Nat
  receiverIsSequenceScope : Bool
  projection : TypeProjection
  projectedType : Nat
  deriving DecidableEq, Repr

inductive Event where
  | enterLambda (receiver : Option Nat)
  | exitLambda
  | call (facts : CallFacts)
  deriving DecidableEq, Repr

def callUsesBuilder (builder active : Nat) (call : CallFacts) : Bool :=
  match call.callSyntax with
  | .unqualified =>
    match call.implicitExtensionReceiver with
    | some receiver => receiver == builder
    | none =>
      match call.candidate with
      | .memberExtension => active == builder
      | _ =>
        match call.outerReceiver with
        | some receiver => receiver == builder
        | none => active == builder
  | .memberCall | .safeMemberCall => call.explicitReceiver == some builder

def projectedElementType (projection : TypeProjection) (type : Nat) : Option Nat :=
  match projection with
  | .invariant | .inProjection | .outProjection => some type
  | .none | .star => none

def selectElementType (builder active : Nat) (call : CallFacts) : Option Nat :=
  if callUsesBuilder builder active call
      && call.candidate != .none
      && call.expressionTypeIsValid
      && call.signatureHasReceiver
      && call.receiverIsSequenceScope then
    projectedElementType call.projection call.projectedType
  else
    none

def collectElementTypes (builder : Nat) : List Event → Nat → List Nat → List Nat
  | [], _, _ => []
  | Event.enterLambda receiver :: rest, active, stack =>
    collectElementTypes builder rest (receiver.getD active) (active :: stack)
  | Event.exitLambda :: rest, active, stack =>
    match stack with
    | [] => collectElementTypes builder rest active []
    | parent :: parents => collectElementTypes builder rest parent parents
  | Event.call facts :: rest, active, stack =>
    match selectElementType builder active facts with
    | some type => type :: collectElementTypes builder rest active stack
    | none => collectElementTypes builder rest active stack

def sequenceBuilderElementTypes (builder : Nat) (events : List Event) : List Nat :=
  collectElementTypes builder events builder []

def optionFromFields (present value : Nat) : Option Nat :=
  if present == 0 then none else some value

def decodeCallSyntax : Nat → Option CallSyntax
  | 0 => some .unqualified
  | 1 => some .memberCall
  | 2 => some .safeMemberCall
  | _ => none

def decodeCandidateKind : Nat → Option CandidateKind
  | 0 => some .none
  | 1 => some .scopeExtension
  | 2 => some .memberExtension
  | _ => none

def decodeProjection : Nat → Option TypeProjection
  | 0 => some .none
  | 1 => some .invariant
  | 2 => some .inProjection
  | 3 => some .outProjection
  | 4 => some .star
  | _ => none

def decodeEvents : List Nat → Option (List Event)
  | [] => some []
  | 0 :: hasReceiver :: receiver :: rest => do
    let remaining ← decodeEvents rest
    pure (Event.enterLambda (optionFromFields hasReceiver receiver) :: remaining)
  | 1 :: rest => do
    let remaining ← decodeEvents rest
    pure (Event.exitLambda :: remaining)
  | 2 :: syntaxCode :: explicitPresent :: explicitReceiver :: candidateCode :: typeValid :: signatureHasReceiver
      :: implicitPresent :: implicitReceiver :: outerPresent :: outerReceiver :: scopeMatch :: projectionCode
      :: projectedType :: rest => do
    let callSyntax ← decodeCallSyntax syntaxCode
    let candidate ← decodeCandidateKind candidateCode
    let projection ← decodeProjection projectionCode
    let remaining ← decodeEvents rest
    let facts : CallFacts := {
      callSyntax := callSyntax
      explicitReceiver := optionFromFields explicitPresent explicitReceiver
      candidate := candidate
      expressionTypeIsValid := typeValid != 0
      signatureHasReceiver := signatureHasReceiver != 0
      implicitExtensionReceiver := optionFromFields implicitPresent implicitReceiver
      outerReceiver := optionFromFields outerPresent outerReceiver
      receiverIsSequenceScope := scopeMatch != 0
      projection := projection
      projectedType := projectedType
    }
    pure (Event.call facts :: remaining)
  | _ => none

end ParserProofs.SequenceBuilderExtensionElementTypes

namespace ParserProofs.SequenceFlatMapPlan

inductive Operation where
  | flatMap
  | flatMapIndexed
  deriving DecidableEq, Repr

inductive CallbackForm where
  | packedFunctionValue
  | expandedCalleeEnvironment
  deriving DecidableEq, Repr

inductive Action where
  | preserve
  | unpackPackedFunctionValue
  | useExpandedCalleeEnvironment
  deriving DecidableEq, Repr

structure Input where
  operation : UInt8
  callbackForm : UInt8
  receiverIsSequence : Bool
  receiverIsArray : Bool
  isSequenceStdlibFunction : Bool
  deriving DecidableEq, Repr

def decodeOperation : UInt8 → Option Operation
  | 0 => some .flatMap
  | 1 => some .flatMapIndexed
  | _ => none

def decodeCallbackForm : UInt8 → Option CallbackForm
  | 0 => some .packedFunctionValue
  | 1 => some .expandedCalleeEnvironment
  | _ => none

def action (input : Input) : Action :=
  if !input.isSequenceStdlibFunction || !input.receiverIsSequence || input.receiverIsArray then
    .preserve
  else
    match decodeOperation input.operation, decodeCallbackForm input.callbackForm with
    | some .flatMap, some .packedFunctionValue => .unpackPackedFunctionValue
    | some .flatMap, some .expandedCalleeEnvironment => .useExpandedCalleeEnvironment
    | some .flatMapIndexed, some .packedFunctionValue => .unpackPackedFunctionValue
    | some .flatMapIndexed, some .expandedCalleeEnvironment => .useExpandedCalleeEnvironment
    | _, _ => .preserve

def propagatesSequenceResult (input : Input) : Bool :=
  action input != .preserve

def packedFlatMapInput : Input := {
  operation := 0
  callbackForm := 0
  receiverIsSequence := true
  receiverIsArray := false
  isSequenceStdlibFunction := true
}

def expandedIndexedFlatMapInput : Input := {
  operation := 1
  callbackForm := 1
  receiverIsSequence := true
  receiverIsArray := false
  isSequenceStdlibFunction := true
}

theorem flat_map_unpacks_packed_function_value :
    action packedFlatMapInput = .unpackPackedFunctionValue := by
  rfl

theorem indexed_flat_map_uses_expanded_callee_environment :
    action expandedIndexedFlatMapInput = .useExpandedCalleeEnvironment := by
  rfl

theorem source_backed_shadow_is_preserved (input : Input)
    (h : input.isSequenceStdlibFunction = false) : action input = .preserve := by
  simp [action, h]

theorem arrays_are_not_sequence_flat_map_receivers (input : Input)
    (h : input.receiverIsArray = true) : action input = .preserve := by
  simp [action, h]

theorem sequence_result_propagates_only_after_rewrite (input : Input) :
    propagatesSequenceResult input = (action input != .preserve) := by
  rfl

end ParserProofs.SequenceFlatMapPlan

namespace ParserProofs

inductive SequencePlusMinusOperation where
  | plus
  | plusElement
  | minus
  | minusElement
  deriving DecidableEq, Inhabited

inductive SequencePlusMinusArgument where
  | element
  | sequence
  | list
  | array
  | set
  | map
  deriving DecidableEq, Inhabited

inductive SequencePlusMinusAction where
  | notApplicable
  | plusCollection
  | plusSingleElement
  | plusElement
  | minusElement
  | preserveSourceCall
  deriving DecidableEq, Inhabited

structure SequencePlusMinusPlan where
  action : SequencePlusMinusAction
  tracksSequenceResult : Bool
  deriving DecidableEq, Inhabited

def isRuntimeCollectionArgument (argument : SequencePlusMinusArgument) : Bool :=
  match argument with
  | .sequence | .list | .array => true
  | .element | .set | .map => false

def selectSequencePlusMinusPlan
    (receiverIsTracked : Bool)
    (operation : SequencePlusMinusOperation)
    (argument : SequencePlusMinusArgument)
    (hasResult : Bool) : SequencePlusMinusPlan :=
  let action :=
    if !receiverIsTracked then .notApplicable
    else match operation with
      | .plus =>
          if isRuntimeCollectionArgument argument then .plusCollection
          else if argument == .set then .preserveSourceCall
          else .plusSingleElement
      | .plusElement => .plusElement
      | .minus =>
          if isRuntimeCollectionArgument argument || argument == .set then .preserveSourceCall
          else .minusElement
      | .minusElement => .minusElement
  let tracksSequenceResult := hasResult && (match action with
    | .notApplicable | .preserveSourceCall => false
    | .plusCollection | .plusSingleElement | .plusElement | .minusElement => true)
  { action, tracksSequenceResult }

theorem sequencePlusWithoutReceiverIsNotApplicable
    (operation : SequencePlusMinusOperation)
    (argument : SequencePlusMinusArgument)
    (hasResult : Bool) :
    (selectSequencePlusMinusPlan false operation argument hasResult).action = .notApplicable := by
  cases operation <;> cases argument <;> cases hasResult <;>
    simp [selectSequencePlusMinusPlan, isRuntimeCollectionArgument]

theorem sequencePlusSetPreservesSourceCall (hasResult : Bool) :
    (selectSequencePlusMinusPlan true .plus .set hasResult).action = .preserveSourceCall := rfl

theorem sequenceMinusSetPreservesSourceCall (hasResult : Bool) :
    (selectSequencePlusMinusPlan true .minus .set hasResult).action = .preserveSourceCall := rfl

theorem sequencePlusMapUsesSingleElement (hasResult : Bool) :
    (selectSequencePlusMinusPlan true .plus .map hasResult).action = .plusSingleElement := rfl

theorem sequenceMinusMapUsesSingleElement (hasResult : Bool) :
    (selectSequencePlusMinusPlan true .minus .map hasResult).action = .minusElement := rfl

theorem explicitElementOperationsStayElements (argument : SequencePlusMinusArgument) (hasResult : Bool) :
    (selectSequencePlusMinusPlan true .plusElement argument hasResult).action = .plusElement ∧
    (selectSequencePlusMinusPlan true .minusElement argument hasResult).action = .minusElement := by
  cases argument <;> cases hasResult <;> simp [selectSequencePlusMinusPlan, isRuntimeCollectionArgument]

theorem preservedSourceCallDoesNotTrackResult (operation : SequencePlusMinusOperation) (argument : SequencePlusMinusArgument) :
    (selectSequencePlusMinusPlan true operation argument true).action = .preserveSourceCall →
    !(selectSequencePlusMinusPlan true operation argument true).tracksSequenceResult := by
  cases operation <;> cases argument <;>
    simp [selectSequencePlusMinusPlan, isRuntimeCollectionArgument]

end ParserProofs

namespace ParserProofs.SequenceProvenanceFacts

-- Bit positions mirror the `Classification` raw values in
-- CollectionLiteralLoweringPass+RewriteState.swift: `.sequence` (confirmed
-- `RuntimeSequenceBox` provenance) is bit 4, `.sequenceSourceObject` is bit 5,
-- and `.sequenceType` (statically Sequence-typed, origin unknown) is bit 16.
-- The remaining runtime-axis classifications occupy bits 12 through 15 and the
-- static-type axis occupies bits 0-3 and 6-11.

/-- Bits 4 and 5 as a mask: `1 <<< 4 ||| 1 <<< 5`. -/
def provenancePairMask : Nat := 48

/-- Drop a contradictory Sequence provenance pair by clearing both facts.

    Branch merging seeds destination slots with the union of each branch's
    facts (`seedCopy`), so one slot can end up claiming `RuntimeSequenceBox`
    and source-object provenance at once even though no single runtime value
    can be both. Clearing is XOR with the pair mask, which flips exactly bits
    4 and 5 because both are known to be set in that branch of the guard. -/
def resolveProvenance (facts : Nat) : Nat :=
  if facts.testBit 4 && facts.testBit 5 then facts ^^^ provenancePairMask else facts

/-- Any runtime-axis fact outside the two Sequence provenance bits:
    `listIterator` (12), `mapIterator` (13), `iteratorBuilder` (14), and
    `ulongRangeIterator` (15). -/
def otherRuntimeFact (facts : Nat) : Bool :=
  facts.testBit 12 || facts.testBit 13 || facts.testBit 14 || facts.testBit 15

/-- Any runtime-axis fact: the provenance bits 4 and 5 plus bits 12-15. -/
def anyRuntimeFact (facts : Nat) : Bool :=
  facts.testBit 4 || facts.testBit 5 || otherRuntimeFact facts

/-- Any static-type fact: bits 0-3, 6-11, and the `.sequenceType` bit 16. -/
def anyStaticFact (facts : Nat) : Bool :=
  facts.testBit 0 || facts.testBit 1 || facts.testBit 2 || facts.testBit 3 ||
  facts.testBit 6 || facts.testBit 7 || facts.testBit 8 || facts.testBit 9 ||
  facts.testBit 10 || facts.testBit 11 || facts.testBit 16

/-- The runtime representation a value's facts commit to, mirroring
    `sequenceRuntimeRepresentation(of:)` in the lowering pass. -/
inductive Representation where
  | runtimeBox | sourceObject | notSequence | unknown
  deriving DecidableEq, Repr

def representation (facts : Nat) : Representation :=
  if facts.testBit 4 && facts.testBit 5 then .unknown
  else if otherRuntimeFact facts && (facts.testBit 4 || facts.testBit 5) then .unknown
  else if facts.testBit 4 then .runtimeBox
  else if facts.testBit 5 then .sourceObject
  else if facts.testBit 16 then .unknown
  else if anyStaticFact facts || anyRuntimeFact facts then .notSequence
  else .unknown

/-- ABI tag of the representation decision: runtimeBox 0, sourceObject 1,
    notSequence 2, unknown 3. -/
def representationTag (facts : Nat) : UInt8 :=
  match representation facts with
  | .runtimeBox => 0
  | .sourceObject => 1
  | .notSequence => 2
  | .unknown => 3

-- MARK: - Bit arithmetic for the pair mask

theorem pairMask_testBit (i : Nat) :
    provenancePairMask.testBit i = (decide (4 = i) || decide (5 = i)) := by
  have shape : provenancePairMask = 2 ^ 4 ||| 2 ^ 5 := rfl
  rw [shape, Nat.testBit_or, Nat.testBit_two_pow, Nat.testBit_two_pow]

private theorem decide_eq_false_of_ne (n i : Nat) (h : i ≠ n) : decide (n = i) = false := by
  cases value : decide (n = i) with
  | false => rfl
  | true => exact absurd (of_decide_eq_true value).symm h

-- MARK: - Resolution invariants

/-- Resolution never leaves a contradictory pair behind. -/
theorem resolveProvenance_never_both (facts : Nat) :
    ((resolveProvenance facts).testBit 4 && (resolveProvenance facts).testBit 5) = false := by
  unfold resolveProvenance
  by_cases both : (facts.testBit 4 && facts.testBit 5) = true
  · simp only [both, reduceIte]
    have bit4 : facts.testBit 4 = true := (Bool.and_eq_true_iff.mp both).1
    rw [Nat.testBit_xor, pairMask_testBit, bit4]
    simp
  · have guard : (facts.testBit 4 && facts.testBit 5) = false := by
      cases value : (facts.testBit 4 && facts.testBit 5) with
      | false => rfl
      | true => exact absurd value both
    simp [guard]

/-- Resolution is the identity unless both provenance bits are set. -/
theorem resolveProvenance_of_not_both (facts : Nat)
    (h : (facts.testBit 4 && facts.testBit 5) = false) :
    resolveProvenance facts = facts := by
  unfold resolveProvenance
  simp [h]

/-- Resolution never touches any classification outside bits 4 and 5. -/
theorem resolveProvenance_preserves_testBit (facts i : Nat) (h4 : i ≠ 4) (h5 : i ≠ 5) :
    (resolveProvenance facts).testBit i = facts.testBit i := by
  unfold resolveProvenance
  by_cases both : (facts.testBit 4 && facts.testBit 5) = true
  · simp only [both, reduceIte]
    rw [Nat.testBit_xor, pairMask_testBit, decide_eq_false_of_ne 4 i h4,
      decide_eq_false_of_ne 5 i h5]
    cases facts.testBit i <;> rfl
  · have guard : (facts.testBit 4 && facts.testBit 5) = false := by
      cases value : (facts.testBit 4 && facts.testBit 5) with
      | false => rfl
      | true => exact absurd value both
    simp [guard]

/-- Clearing is stable: a resolved mask never re-triggers the rewrite. -/
theorem resolveProvenance_idempotent (facts : Nat) :
    resolveProvenance (resolveProvenance facts) = resolveProvenance facts :=
  resolveProvenance_of_not_both _ (resolveProvenance_never_both facts)

-- MARK: - Representation decision table

/-- A confirmed `RuntimeSequenceBox` requires exclusive runtime evidence:
    the box bit with no source-object bit and no other runtime-axis fact. -/
theorem representation_runtimeBox_iff (facts : Nat) :
    representation facts = .runtimeBox ↔
      facts.testBit 4 = true ∧ facts.testBit 5 = false ∧ otherRuntimeFact facts = false := by
  unfold representation
  cases b4 : facts.testBit 4 <;> cases b5 : facts.testBit 5 <;>
    cases bo : otherRuntimeFact facts <;> cases b16 : facts.testBit 16 <;>
    cases blast : (anyStaticFact facts || anyRuntimeFact facts) <;> simp_all

/-- A confirmed source object requires exclusive runtime evidence. -/
theorem representation_sourceObject_iff (facts : Nat) :
    representation facts = .sourceObject ↔
      facts.testBit 4 = false ∧ facts.testBit 5 = true ∧ otherRuntimeFact facts = false := by
  unfold representation
  cases b4 : facts.testBit 4 <;> cases b5 : facts.testBit 5 <;>
    cases bo : otherRuntimeFact facts <;> cases b16 : facts.testBit 16 <;>
    cases blast : (anyStaticFact facts || anyRuntimeFact facts) <;> simp_all

/-- `notSequence` requires the absence of both provenance bits and of the
    static `.sequenceType` bit, plus at least one surviving classification. -/
theorem representation_notSequence_iff (facts : Nat) :
    representation facts = .notSequence ↔
      facts.testBit 4 = false ∧ facts.testBit 5 = false ∧ facts.testBit 16 = false ∧
        (anyStaticFact facts || anyRuntimeFact facts) = true := by
  unfold representation
  cases b4 : facts.testBit 4 <;> cases b5 : facts.testBit 5 <;>
    cases bo : otherRuntimeFact facts <;> cases b16 : facts.testBit 16 <;>
    cases blast : (anyStaticFact facts || anyRuntimeFact facts) <;> simp_all

/-- Everything else is unknown: a provenance clash, provenance mixed with an
    unrelated runtime fact, a bare static `.sequenceType`, or no facts at all. -/
theorem representation_unknown_iff (facts : Nat) :
    representation facts = .unknown ↔
      (facts.testBit 4 = true ∧ facts.testBit 5 = true) ∨
      (otherRuntimeFact facts = true ∧ (facts.testBit 4 = true ∨ facts.testBit 5 = true)) ∨
      (facts.testBit 4 = false ∧ facts.testBit 5 = false ∧ facts.testBit 16 = true) ∨
      (facts.testBit 4 = false ∧ facts.testBit 5 = false ∧ facts.testBit 16 = false ∧
        (anyStaticFact facts || anyRuntimeFact facts) = false) := by
  unfold representation
  cases b4 : facts.testBit 4 <;> cases b5 : facts.testBit 5 <;>
    cases bo : otherRuntimeFact facts <;> cases b16 : facts.testBit 16 <;>
    cases blast : (anyStaticFact facts || anyRuntimeFact facts) <;> simp_all

/-- A decisive runtime-box classification is never contradictory, so
    resolution leaves it untouched. -/
theorem resolveProvenance_eq_self_of_runtimeBox (facts : Nat)
    (h : representation facts = .runtimeBox) : resolveProvenance facts = facts := by
  have decisive := (representation_runtimeBox_iff facts).mp h
  apply resolveProvenance_of_not_both
  rw [decisive.2.1]
  cases facts.testBit 4 <;> rfl

/-- A decisive source-object classification is never contradictory either. -/
theorem resolveProvenance_eq_self_of_sourceObject (facts : Nat)
    (h : representation facts = .sourceObject) : resolveProvenance facts = facts := by
  have decisive := (representation_sourceObject_iff facts).mp h
  apply resolveProvenance_of_not_both
  rw [decisive.1]
  cases facts.testBit 5 <;> rfl

end ParserProofs.SequenceProvenanceFacts

namespace ParserProofs.SequenceProvenanceFacts

-- MARK: - Decision-table instances (executable specification)
--
-- Every combination the migration must preserve, phrased as closed masks.
-- Bit 0 is `list`, bit 4 `sequence` (RuntimeSequenceBox), bit 5
-- `sequenceSourceObject`, bit 12 `listIterator`, bit 16 `sequenceType`.

/-- A lone runtime-box fact is decisive. -/
example : representation (1 <<< 4) = .runtimeBox := by native_decide

/-- A lone source-object fact is decisive. -/
example : representation (1 <<< 5) = .sourceObject := by native_decide

/-- A statically Sequence-typed value of unknown origin stays unknown even
    though the static bit is set. -/
example : representation (1 <<< 16) = .unknown := by native_decide

/-- A lone unrelated runtime fact (here `listIterator`, bit 12) is positive
    evidence against Sequence. -/
example : representation (1 <<< 12) = .notSequence := by native_decide

/-- A lone static collection fact (here `list`, bit 0) is positive evidence
    against Sequence. -/
example : representation (1 <<< 0) = .notSequence := by native_decide

/-- The empty input carries no evidence either way. -/
example : representation 0 = .unknown := by native_decide

/-- The contradictory pair produced by a branch merge is unknown, and
    resolution drops it to the empty mask. -/
example :
    representation ((1 <<< 4) ||| (1 <<< 5)) = .unknown ∧
    resolveProvenance ((1 <<< 4) ||| (1 <<< 5)) = 0 := by native_decide

/-- Provenance mixed with an unrelated runtime fact is unknown on both the
    box and the source-object side. -/
example :
    representation ((1 <<< 4) ||| (1 <<< 12)) = .unknown ∧
    representation ((1 <<< 5) ||| (1 <<< 12)) = .unknown := by native_decide

/-- Provenance wins over static evidence: a runtime box that is also
    statically Sequence-typed is still a decisive box. -/
example : representation ((1 <<< 4) ||| (1 <<< 16)) = .runtimeBox := by native_decide

/-- A static `.sequenceType` shadowed by other static facts stays unknown:
    the static bit 16 dominates the static-type axis. -/
example : representation ((1 <<< 16) ||| (1 <<< 0)) = .unknown := by native_decide

/-- Resolution of a clashing union preserves every unrelated fact: the
    merged `listIterator` evidence survives and decides `notSequence`. -/
example :
    representation (resolveProvenance ((1 <<< 4) ||| (1 <<< 5) ||| (1 <<< 12))) = .notSequence := by
  native_decide

/-- The seeded-union scenario end to end: two branches copy a runtime box
    and a source object into one slot; the union is contradictory, resolution
    clears both bits, and the slot is indistinguishable from the empty input. -/
example :
    let union := (1 <<< 4) ||| (1 <<< 5)
    representation union = .unknown ∧
    resolveProvenance union = 0 ∧
    representation (resolveProvenance union) = representation 0 := by native_decide

/-- Resolution is transparent for every mask without a clash. -/
example : resolveProvenance ((1 <<< 4) ||| (1 <<< 16)) = (1 <<< 4) ||| (1 <<< 16) := by native_decide

end ParserProofs.SequenceProvenanceFacts

namespace ParserProofs.SequenceTerminalPlan

inductive Terminal where
  | first
  | firstOrNull
  | last
  | lastOrNull
  | single
  | singleOrNull
  | count
  deriving DecidableEq, Repr

inductive ReceiverRepresentation where
  | notSequence
  | runtimeBox
  | sourceObject
  | unknown
  deriving DecidableEq, Repr

inductive Action where
  | unmatched
  | preserveSourceCall
  | keepSourceImplementation
  | rewriteRuntimeCall
  deriving DecidableEq, Repr

structure Input where
  names : List UInt8
  hasResolvedSymbol : Bool
  isFunctionSymbol : Bool
  sourceBackedSymbol : Bool
  hasReceiver : Bool
  receiver : ReceiverRepresentation
  argumentCount : Nat
  deriving DecidableEq, Repr

structure Decision where
  action : Action
  terminal : Option Terminal
  deriving DecidableEq, Repr

def asciiBytes (text : String) : List UInt8 := text.toUTF8.data.toList

def splitNames : List UInt8 → Option (List UInt8 × List UInt8)
  | [] => none
  | 0 :: rest => some ([], rest)
  | byte :: rest =>
    match splitNames rest with
    | some (head, tail) => some (byte :: head, tail)
    | none => none

def terminalBySimpleName (name : List UInt8) : Option Terminal :=
  if name == asciiBytes "first" then some .first
  else if name == asciiBytes "firstOrNull" then some .firstOrNull
  else if name == asciiBytes "last" then some .last
  else if name == asciiBytes "lastOrNull" then some .lastOrNull
  else if name == asciiBytes "single" then some .single
  else if name == asciiBytes "singleOrNull" then some .singleOrNull
  else if name == asciiBytes "count" then some .count
  else none

def terminalByFQName (name : List UInt8) : Option Terminal :=
  if name == asciiBytes "kotlin.sequences.first" || name == asciiBytes "kotlin.collections.first" then some .first
  else if name == asciiBytes "kotlin.sequences.firstOrNull" || name == asciiBytes "kotlin.collections.firstOrNull" then some .firstOrNull
  else if name == asciiBytes "kotlin.sequences.last" || name == asciiBytes "kotlin.collections.last" then some .last
  else if name == asciiBytes "kotlin.sequences.lastOrNull" || name == asciiBytes "kotlin.collections.lastOrNull" then some .lastOrNull
  else if name == asciiBytes "kotlin.sequences.single" || name == asciiBytes "kotlin.collections.single" then some .single
  else if name == asciiBytes "kotlin.sequences.singleOrNull" || name == asciiBytes "kotlin.collections.singleOrNull" then some .singleOrNull
  else if name == asciiBytes "kotlin.sequences.count" || name == asciiBytes "kotlin.collections.count" then some .count
  else none

def terminalForInput (input : Input) : Option Terminal :=
  match splitNames input.names with
  | none => none
  | some (calleeName, declarationFQName) =>
    if input.hasResolvedSymbol then
      if input.isFunctionSymbol then terminalByFQName declarationFQName else none
    else
      terminalBySimpleName calleeName

def decide (input : Input) : Decision :=
  if input.sourceBackedSymbol && input.hasReceiver && input.receiver != .runtimeBox then
    ⟨.preserveSourceCall, none⟩
  else
    match terminalForInput input with
    | none => ⟨.unmatched, none⟩
    | some terminal =>
      if input.argumentCount == 1 && input.receiver == .runtimeBox then
        ⟨.rewriteRuntimeCall, some terminal⟩
      else
        ⟨.keepSourceImplementation, some terminal⟩

def encodeAction : Action → UInt64
  | .unmatched => 0
  | .preserveSourceCall => 1
  | .keepSourceImplementation => 2
  | .rewriteRuntimeCall => 3

def encodeTerminal : Option Terminal → UInt64
  | none => 0
  | some .first => 1
  | some .firstOrNull => 2
  | some .last => 3
  | some .lastOrNull => 4
  | some .single => 5
  | some .singleOrNull => 6
  | some .count => 7

def encodeDecision (input : Input) : Array UInt64 :=
  let result := decide input
  #[encodeAction result.action, encodeTerminal result.terminal]

theorem source_backed_non_box_receiver_keeps_source_call (input : Input)
    (sourceBacked : input.sourceBackedSymbol = true)
    (hasReceiver : input.hasReceiver = true)
    (notRuntimeBox : input.receiver ≠ .runtimeBox) :
    (decide input).action = .preserveSourceCall := by
  simp [decide, sourceBacked, hasReceiver, notRuntimeBox]

end ParserProofs.SequenceTerminalPlan
