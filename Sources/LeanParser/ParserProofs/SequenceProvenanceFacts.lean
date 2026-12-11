set_option warningAsError true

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
