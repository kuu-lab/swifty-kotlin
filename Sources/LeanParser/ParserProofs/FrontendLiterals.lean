import Init
import Std.Data.HashSet.Lemmas

set_option warningAsError true

namespace ParserProofs.ArrayListConstructorPlan

inductive Action where
  | empty
  | collectionCopy
  | initialCapacity
  deriving DecidableEq, Repr

structure Input where
  argumentCount : Nat
  signatureParameterCount : Nat
  hasResolvedConstructor : Bool
  signatureParameterIsCollection : Bool
  firstArgumentIsCollection : Bool
  secondArgumentIsCollection : Bool
  deriving DecidableEq, Repr

structure Decision where
  dropSyntheticReceiver : Bool
  action : Action
  deriving DecidableEq, Repr

def plan (input : Input) : Decision := Id.run do
  let dropSyntheticReceiver :=
    input.hasResolvedConstructor && input.argumentCount == input.signatureParameterCount + 1
  let argumentCount := input.argumentCount - if dropSyntheticReceiver then 1 else 0
  let firstArgumentIsCollection :=
    if dropSyntheticReceiver then input.secondArgumentIsCollection else input.firstArgumentIsCollection
  let resolvedCopyConstructor :=
    input.hasResolvedConstructor && input.signatureParameterCount == 1 && input.signatureParameterIsCollection
  let action :=
    if argumentCount == 1 && (resolvedCopyConstructor || firstArgumentIsCollection) then
      Action.collectionCopy
    else if argumentCount == 1 then
      Action.initialCapacity
    else
      Action.empty
  return { dropSyntheticReceiver, action }

theorem drop_synthetic_receiver_matches_signature_arity (input : Input) :
    (plan input).dropSyntheticReceiver =
      (input.hasResolvedConstructor && input.argumentCount == input.signatureParameterCount + 1) := by
  rfl

end ParserProofs.ArrayListConstructorPlan

set_option warningAsError true

namespace CharacterLiteralRecovery

def isLineBreak (byte : UInt8) : Bool := byte == 0x0A || byte == 0x0D

def isSurplus (byte : UInt8) : Bool := byte != 0x27 && !isLineBreak byte

@[specialize]
def scan (read : Nat → UInt8) (offset : Nat) : Nat → Nat × Bool
  | 0 => (offset, false)
  | remaining + 1 =>
    let byte := read offset
    if byte == 0x27 then (offset + 1, true)
    else if isLineBreak byte then (offset, false)
    else scan read (offset + 1) remaining

theorem scanSkipsSurplusPrefix (read : Nat → UInt8) (offset width remaining : Nat)
    (surplus : ∀ i, i < width → isSurplus (read (offset + i)) = true) :
    scan read offset (width + remaining) = scan read (offset + width) remaining := by
  induction width generalizing offset with
  | zero => simp
  | succ width ih =>
    have first := surplus 0 (by omega)
    simp [isSurplus, bne] at first
    have rest (i : Nat) (within : i < width) : isSurplus (read (offset + 1 + i)) = true := by
      rw [show offset + 1 + i = offset + (i + 1) from by omega]
      exact surplus (i + 1) (by omega)
    rw [show width + 1 + remaining = width + remaining + 1 from by omega]
    rw [show offset + (width + 1) = offset + 1 + width from by omega]
    simpa [scan, first.1, first.2] using ih (offset + 1) rest

theorem scanConsumesFirstQuote (read : Nat → UInt8) (offset width remaining : Nat)
    (surplus : ∀ i, i < width → isSurplus (read (offset + i)) = true)
    (quote : read (offset + width) = 0x27) :
    scan read offset (width + (remaining + 1)) = (offset + width + 1, true) := by
  rw [scanSkipsSurplusPrefix read offset width (remaining + 1) surplus]
  simp [scan, quote]

theorem scanLeavesFirstLineBreak (read : Nat → UInt8) (offset width remaining : Nat)
    (surplus : ∀ i, i < width → isSurplus (read (offset + i)) = true)
    (lineBreak : isLineBreak (read (offset + width)) = true) :
    scan read offset (width + (remaining + 1)) = (offset + width, false) := by
  have notQuote : (read (offset + width) == 0x27) = false := by
    cases quote : (read (offset + width) == 0x27)
    · rfl
    · have byte : read (offset + width) = 0x27 := by simpa using quote
      rw [byte] at lineBreak
      contradiction
  rw [scanSkipsSurplusPrefix read offset width (remaining + 1) surplus]
  simp [scan, notQuote, lineBreak]

theorem scanStopsAtEOF (read : Nat → UInt8) (offset width : Nat)
    (surplus : ∀ i, i < width → isSurplus (read (offset + i)) = true) :
    scan read offset width = (offset + width, false) := by
  simpa [scan] using scanSkipsSurplusPrefix read offset width 0 surplus

theorem scanCursorInBounds (read : Nat → UInt8) (offset remaining : Nat) :
    offset ≤ (scan read offset remaining).1 ∧ (scan read offset remaining).1 ≤ offset + remaining := by
  induction remaining generalizing offset with
  | zero => simp [scan]
  | succ remaining ih =>
    simp only [scan]
    split
    · simp
    · split
      · simp
      · have bounds := ih (offset + 1)
        omega

end CharacterLiteralRecovery

set_option warningAsError true

namespace ParserProofs.CollectionLiteralOf

def invalidDeclarationSite (isCompanionMember : Bool) : Bool :=
  !isCompanionMember

structure Member where
  hasOfName : Bool
  hasOperator : Bool
  hasVararg : Bool

def Member.isCandidate (member : Member) : Bool :=
  member.hasOfName && member.hasOperator

def diagnosticTargets (members : List Member) : List Nat :=
  if members.any (fun member => member.isCandidate && member.hasVararg) then
    []
  else
    members.zipIdx.filterMap fun (member, index) =>
      if member.isCandidate then some index else none

theorem diagnostics_suppressed_by_vararg_candidate (members : List Member)
    (hasVararg : members.any (fun member => member.isCandidate && member.hasVararg) = true) :
    diagnosticTargets members = [] := by
  simp [diagnosticTargets, hasVararg]

theorem diagnostics_follow_candidate_order (members : List Member)
    (noVararg : members.any (fun member => member.isCandidate && member.hasVararg) = false) :
    diagnosticTargets members =
      (members.zipIdx.filter fun (member, _) => member.isCandidate).map Prod.snd := by
  simp only [diagnosticTargets, noVararg, Bool.false_eq_true, ite_false]
  generalize members.zipIdx = indexed
  induction indexed with
  | nil => rfl
  | cons pair rest ih =>
    cases pair with
    | mk member index =>
      cases h : member.isCandidate <;> simp [h, ih]

end ParserProofs.CollectionLiteralOf

set_option warningAsError true

namespace ParserProofs.ComparableCharCompareTo

inductive ReceiverShape where
  | other
  | directName
  | nullAssertedName
  deriving DecidableEq, Repr

inductive RewriteRoute where
  | fallback
  | directPrimitiveCompare
  | nullMergedPrimitiveCompare
  deriving DecidableEq, Repr

structure Facts where
  singleArgument : Bool
  compareToName : Bool
  knownComparableCallee : Bool
  receiverShape : ReceiverShape
  receiverNonEscaping : Bool
  safeCall : Bool
  receiverNullable : Bool
  deriving DecidableEq, Repr

def receiverEligible (shape : ReceiverShape) (nonEscaping : Bool) : Bool :=
  match shape with
  | .other => false
  | .directName => nonEscaping
  | .nullAssertedName => nonEscaping

def eligible (facts : Facts) : Bool :=
  facts.singleArgument &&
    facts.compareToName &&
    facts.knownComparableCallee &&
    receiverEligible facts.receiverShape facts.receiverNonEscaping

def route (facts : Facts) : RewriteRoute :=
  if !eligible facts then
    .fallback
  else if facts.safeCall then
    .nullMergedPrimitiveCompare
  else
    .directPrimitiveCompare

def unwrapReceiver (facts : Facts) : Bool :=
  match route facts with
  | .nullMergedPrimitiveCompare => facts.receiverNullable
  | _ => false

def usesNullableResult (facts : Facts) : Bool :=
  match route facts with
  | .nullMergedPrimitiveCompare => true
  | _ => false

def defersArgumentEvaluation (facts : Facts) : Bool :=
  match route facts with
  | .nullMergedPrimitiveCompare => true
  | _ => false

def receiverShapeCode : ReceiverShape → Nat
  | .other => 0
  | .directName => 1
  | .nullAssertedName => 2

def receiverShapeFromCode : Nat → ReceiverShape
  | 1 => .directName
  | 2 => .nullAssertedName
  | _ => .other

def routeCode : RewriteRoute → Nat
  | .fallback => 0
  | .directPrimitiveCompare => 1
  | .nullMergedPrimitiveCompare => 2

theorem receiver_shape_code_roundtrip (shape : ReceiverShape) :
    receiverShapeFromCode (receiverShapeCode shape) = shape := by
  cases shape <;> rfl

theorem ineligible_call_falls_back (facts : Facts)
    (h : eligible facts = false) :
    route facts = .fallback := by
  simp [route, h]

theorem eligible_normal_call_rewrites_direct (facts : Facts)
    (h : eligible facts = true) (safe : facts.safeCall = false) :
    route facts = .directPrimitiveCompare := by
  simp [route, h, safe]

theorem eligible_safe_call_rewrites_null_merged (facts : Facts)
    (h : eligible facts = true) (safe : facts.safeCall = true) :
    route facts = .nullMergedPrimitiveCompare := by
  simp [route, h, safe]

theorem fallback_disables_nullable_controls (facts : Facts)
    (h : route facts = .fallback) :
    unwrapReceiver facts = false ∧ usesNullableResult facts = false ∧
      defersArgumentEvaluation facts = false := by
  simp [unwrapReceiver, usesNullableResult, defersArgumentEvaluation, h]

theorem direct_rewrite_disables_nullable_controls (facts : Facts)
    (h : route facts = .directPrimitiveCompare) :
    unwrapReceiver facts = false ∧ usesNullableResult facts = false ∧
      defersArgumentEvaluation facts = false := by
  simp [unwrapReceiver, usesNullableResult, defersArgumentEvaluation, h]

theorem null_merged_rewrite_controls_nullable_result_and_argument_timing (facts : Facts)
    (h : route facts = .nullMergedPrimitiveCompare) :
    usesNullableResult facts = true ∧ defersArgumentEvaluation facts = true := by
  simp [usesNullableResult, defersArgumentEvaluation, h]

theorem null_merged_unwraps_exactly_nullable_receivers (facts : Facts)
    (h : route facts = .nullMergedPrimitiveCompare) :
    unwrapReceiver facts = facts.receiverNullable := by
  simp [unwrapReceiver, h]

theorem other_receiver_is_never_eligible (facts : Facts)
    (shape : facts.receiverShape = .other) :
    eligible facts = false := by
  cases facts with
  | mk single compare known receiverShape nonEscaping safe nullable =>
    cases single <;> cases compare <;> cases known <;> cases receiverShape <;>
      cases nonEscaping <;> simp [eligible, receiverEligible] at shape ⊢

theorem clean_direct_name_receiver_is_eligible (safeCall receiverNullable : Bool) :
    eligible {
      singleArgument := true
      compareToName := true
      knownComparableCallee := true
      receiverShape := .directName
      receiverNonEscaping := true
      safeCall := safeCall
      receiverNullable := receiverNullable
    } = true := rfl

theorem clean_null_asserted_name_receiver_is_eligible (safeCall receiverNullable : Bool) :
    eligible {
      singleArgument := true
      compareToName := true
      knownComparableCallee := true
      receiverShape := .nullAssertedName
      receiverNonEscaping := true
      safeCall := safeCall
      receiverNullable := receiverNullable
    } = true := rfl

theorem escaped_receiver_is_not_eligible (shape : ReceiverShape)
    (safeCall receiverNullable : Bool) :
    eligible {
      singleArgument := true
      compareToName := true
      knownComparableCallee := true
      receiverShape := shape
      receiverNonEscaping := false
      safeCall := safeCall
      receiverNullable := receiverNullable
    } = false := by
  cases shape <;> rfl

theorem call_shape_does_not_change_eligibility (facts : Facts) :
    eligible { facts with safeCall := true } =
      eligible { facts with safeCall := false } := rfl

theorem receiver_nullability_does_not_change_eligibility (facts : Facts) :
    eligible { facts with receiverNullable := true } =
      eligible { facts with receiverNullable := false } := rfl

end ParserProofs.ComparableCharCompareTo

set_option warningAsError true

namespace ParserProofs.ComparableCharComponents

def findRoot (parents : Array Nat) (x : Nat) : Nat → Nat
  | 0 => x
  | fuel + 1 =>
    let parent := parents.getD x x
    if parent == x then x else findRoot parents parent fuel

def unionNodes (parents : Array Nat) (a b : Nat) : Array Nat :=
  let rootA := findRoot parents a (parents.size + 1)
  let rootB := findRoot parents b (parents.size + 1)
  if rootA == rootB then parents else parents.set! rootB rootA

def buildParents (count : Nat) (edges : List (Nat × Nat)) : Array Nat :=
  edges.foldl (fun parents edge => unionNodes parents edge.1 edge.2) (List.range count).toArray

def selectIndices (count : Nat) (edges : List (Nat × Nat)) (bad : List Nat) : List Nat :=
  let parents := buildParents count edges
  let nodes := List.range count
  nodes.filter fun index =>
    let root := findRoot parents index (parents.size + 1)
    !nodes.any fun other =>
      bad.contains other && findRoot parents other (parents.size + 1) == root

private def badRootStep (parents : Array Nat) (count : Nat)
    (set : Std.HashSet Nat) (other : Nat) : Std.HashSet Nat :=
  if other < count then set.insert (findRoot parents other (parents.size + 1)) else set

private theorem badRootFold_contains (parents : Array Nat) (count : Nat)
    (bad : List Nat) (set : Std.HashSet Nat) (root : Nat) :
    (bad.foldl (badRootStep parents count) set).contains root =
      (set.contains root ||
        (List.range count).any fun other =>
          bad.contains other && findRoot parents other (parents.size + 1) == root) := by
  induction bad generalizing set with
  | nil => simp
  | cons b rest ih =>
    rw [List.foldl_cons, ih]
    simp only [badRootStep]
    by_cases hlt : b < count
    · simp only [hlt, ↓reduceIte, Std.HashSet.contains_insert]
      apply Bool.eq_iff_iff.mpr
      simp only [Bool.or_eq_true, List.any_eq_true, Bool.and_eq_true, List.contains_iff_mem,
        List.mem_cons, List.mem_range]
      constructor
      · rintro ((hb | hs) | ⟨other, hr, hmem, heq⟩)
        · exact Or.inr ⟨b, hlt, Or.inl rfl, hb⟩
        · exact Or.inl hs
        · exact Or.inr ⟨other, hr, Or.inr hmem, heq⟩
      · rintro (hs | ⟨other, hr, rfl | hmem, heq⟩)
        · exact Or.inl (Or.inr hs)
        · exact Or.inl (Or.inl heq)
        · exact Or.inr ⟨other, hr, hmem, heq⟩
    · simp only [hlt, ↓reduceIte]
      apply Bool.eq_iff_iff.mpr
      simp only [Bool.or_eq_true, List.any_eq_true, Bool.and_eq_true, List.contains_iff_mem,
        List.mem_cons, List.mem_range]
      constructor
      · rintro (hs | ⟨other, hr, hmem, heq⟩)
        · exact Or.inl hs
        · exact Or.inr ⟨other, hr, Or.inr hmem, heq⟩
      · rintro (hs | ⟨other, hr, rfl | hmem, heq⟩)
        · exact Or.inl hs
        · exact absurd hr hlt
        · exact Or.inr ⟨other, hr, hmem, heq⟩

private def selectIndicesFast (count : Nat) (edges : List (Nat × Nat)) (bad : List Nat) : List Nat :=
  let parents := buildParents count edges
  let nodes := List.range count
  let badRoots := bad.foldl (badRootStep parents count) ({} : Std.HashSet Nat)
  nodes.filter fun index =>
    !badRoots.contains (findRoot parents index (parents.size + 1))

@[csimp] private theorem selectIndices_eq_fast : @selectIndices = @selectIndicesFast := by
  funext count edges bad
  simp only [selectIndices, selectIndicesFast]
  apply List.filter_congr
  intro index _
  rw [badRootFold_contains]
  simp

theorem chain_without_escape_is_accepted_instance :
    selectIndices 4 [(0, 1), (1, 2)] [] = [0, 1, 2, 3] := by
  decide

theorem cycle_escape_rejects_whole_component_instance :
    selectIndices 4 [(0, 1), (1, 2), (2, 0)] [1] = [3] := by
  decide

theorem isolated_escape_rejects_only_isolated_node_instance :
    selectIndices 3 [(0, 1)] [2] = [0, 1] := by
  decide

theorem chain_tail_capture_rejects_chain_but_not_isolated_instance :
    selectIndices 4 [(0, 1), (1, 2)] [2] = [3] := by
  decide

theorem edge_order_does_not_change_selection_instance :
    selectIndices 5 [(2, 1), (0, 1), (3, 4)] [4] =
      selectIndices 5 [(3, 4), (1, 2), (1, 0)] [4] := by
  decide

end ParserProofs.ComparableCharComponents

namespace ParserProofs.ComparableCharEscape

inductive UseKind where
  | value | statement | memberReceiver
  | equalOperand | notEqualOperand
  | lessThanOperand | lessOrEqualOperand | greaterThanOperand | greaterOrEqualOperand
  | otherBinaryOperand | typeSubject | whenSubject
  | copySource | assignmentValue | compoundAssignment
  deriving DecidableEq

structure Use where
  kind : UseKind
  depth : Nat := 0
  declarationDepth : Nat := 0
  namedCompareTo : Bool := false
  singleArgument : Bool := false
  candidateTarget : Bool := false
  charValue : Bool := false

inductive Decision where
  | ignore | box | copy
  deriving DecidableEq

def isCaptured (use : Use) : Bool :=
  use.depth > use.declarationDepth

def classify (use : Use) : Decision :=
  match use.kind with
  | .assignmentValue => if use.charValue then .ignore else .box
  | .copySource => if use.candidateTarget && !isCaptured use then .copy else .box
  | .value | .otherBinaryOperand | .compoundAssignment => .box
  | .memberReceiver =>
    if use.namedCompareTo && use.singleArgument && !isCaptured use then .ignore else .box
  | .statement | .equalOperand | .notEqualOperand | .lessThanOperand | .lessOrEqualOperand
  | .greaterThanOperand | .greaterOrEqualOperand | .typeSubject | .whenSubject =>
    if isCaptured use then .box else .ignore

theorem capturedReceiverBoxes (depth declarationDepth : Nat) (namedCompareTo singleArgument : Bool)
    (captured : declarationDepth < depth) :
    classify { kind := .memberReceiver, depth, declarationDepth, namedCompareTo, singleArgument } = .box := by
  simp [classify, isCaptured, captured]

theorem capturedStatementBoxes (depth declarationDepth : Nat) (captured : declarationDepth < depth) :
    classify { kind := .statement, depth, declarationDepth } = .box := by
  simp [classify, isCaptured, captured]

theorem copyIffNotCapturedAndCandidate (depth declarationDepth : Nat) (candidateTarget : Bool) :
    classify { kind := .copySource, depth, declarationDepth, candidateTarget } = .copy ↔
      depth ≤ declarationDepth ∧ candidateTarget = true := by
  cases candidateTarget <;> simp [classify, isCaptured, Nat.not_lt]

end ParserProofs.ComparableCharEscape

-- KUU-4920: physical expansion of FlatString arguments at the runtime ABI.
-- Each string aggregate argument occupies four consecutive ABI slots
-- (data pointer, length, byte count, hash) while every other argument keeps
-- a single slot, preserving the relative order of normal arguments.

namespace ParserProofs

inductive FlatStringField where
  | data | length | byteCount | hash
  deriving BEq

def flatStringFields : List FlatStringField :=
  [.data, .length, .byteCount, .hash]

inductive FlatSlot where
  | single (argument : Nat)
  | field (argument field : Nat)
  deriving Repr

def expandFrom : List Bool → Nat → List FlatSlot
  | [], _ => []
  | true :: rest, i =>
    (List.range flatStringFields.length).map (.field i) ++ expandFrom rest (i + 1)
  | false :: rest, i => .single i :: expandFrom rest (i + 1)

/-- The physical argument plan: for each logical argument in order, either
    one pass-through slot or the four aggregate fields in ABI order. -/
def expandArguments (isString : List Bool) : List FlatSlot :=
  expandFrom isString 0

/-- Every block is either a single pass-through slot or the four consecutive
    fields of one aggregate in ABI order 0, 1, 2, 3. -/
def validBlocks : List FlatSlot → Prop
  | [] => True
  | .single _ :: rest => validBlocks rest
  | .field a 0 :: .field b 1 :: .field c 2 :: .field d 3 :: rest =>
    a = b ∧ b = c ∧ c = d ∧ validBlocks rest
  | _ => False

theorem expandFrom_valid_blocks : ∀ (isString : List Bool) (start : Nat),
    validBlocks (expandFrom isString start) := by
  intro isString
  induction isString with
  | nil => intro start; exact True.intro
  | cons head rest ih =>
    intro start
    cases head
    · simp only [expandFrom, validBlocks]
      exact ih (start + 1)
    · simp [expandFrom, flatStringFields]
      exact ⟨rfl, rfl, rfl, ih (start + 1)⟩

theorem expandArguments_valid_blocks (isString : List Bool) :
    validBlocks (expandArguments isString) :=
  expandFrom_valid_blocks isString 0

/-- Normal (non-string) arguments keep their input order. -/
def singleArguments : List FlatSlot → List Nat
  | [] => []
  | .single a :: rest => a :: singleArguments rest
  | .field _ _ :: rest => singleArguments rest

/-- The indices of the normal arguments, in order. -/
def nonStringIndices : List Bool → Nat → List Nat
  | [], _ => []
  | true :: rest, i => nonStringIndices rest (i + 1)
  | false :: rest, i => i :: nonStringIndices rest (i + 1)

/-- Normal (non-string) arguments keep their input order: the pass-through
    slots of the expansion are exactly the non-string positions, ascending. -/
theorem expandFrom_singles : ∀ (isString : List Bool) (start : Nat),
    singleArguments (expandFrom isString start) = nonStringIndices isString start := by
  intro isString
  induction isString with
  | nil => intro start; rfl
  | cons head rest ih =>
    intro start
    cases head
    · show start :: singleArguments (expandFrom rest (start + 1)) = start :: nonStringIndices rest (start + 1)
      exact congrArg (start :: ·) (ih (start + 1))
    · show singleArguments (expandFrom rest (start + 1)) = nonStringIndices rest (start + 1)
      exact ih (start + 1)

end ParserProofs

-- KUU-4919: restoring a FlatString return value into its result slot.
-- The runtime returns the four aggregate fields; the value is stored either
-- as the aggregate itself (when the result type is the string aggregate) or
-- bridged back to the raw runtime representation.

namespace ParserProofs

inductive RestoreMode where
  | aggregate
  | bridged
  | failure

/-- The storage decision for a flat-string return value: the aggregate is
    stored directly when the result type is the string aggregate; otherwise
    it must be bridged, which fails when no bridge exists for the type. -/
def restoreMode (resultIsAggregate bridgeable : Bool) : RestoreMode :=
  if resultIsAggregate then .aggregate
  else if bridgeable then .bridged
  else .failure

/-- The decision is deterministic and total: every input maps to exactly one mode. -/
theorem restoreMode_total (resultIsAggregate bridgeable : Bool) :
    restoreMode resultIsAggregate bridgeable = .aggregate ∨
    restoreMode resultIsAggregate bridgeable = .bridged ∨
    restoreMode resultIsAggregate bridgeable = .failure := by
  cases resultIsAggregate <;> cases bridgeable <;> simp [restoreMode]

/-- The aggregate is used directly exactly when the result type is the aggregate. -/
theorem restoreMode_aggregate_iff (resultIsAggregate bridgeable : Bool) :
    restoreMode resultIsAggregate bridgeable = .aggregate ↔ resultIsAggregate = true := by
  cases resultIsAggregate <;> cases bridgeable <;> simp [restoreMode]

/-- Bridging is only needed for non-aggregate results, and failure only when
    neither direct storage nor a bridge is available. -/
theorem restoreMode_failure_iff (resultIsAggregate bridgeable : Bool) :
    restoreMode resultIsAggregate bridgeable = .failure ↔
      resultIsAggregate = false ∧ bridgeable = false := by
  cases resultIsAggregate <;> cases bridgeable <;> simp [restoreMode]

end ParserProofs


set_option warningAsError true

namespace ParserProofs.IntegerLiteral

inductive Kind where
  | int | long | uint | ulong
  deriving DecidableEq

inductive Result where
  | int (value : Int)
  | long (value : Int)
  | uint (value : Nat)
  | ulong (value : Nat)
  | invalidMagnitude
  | signedOverflow
  deriving DecidableEq, Repr

inductive UnsignedKind where
  | ubyte | ushort | uint | ulong

def UnsignedKind.exclusiveLimit : UnsignedKind → Nat
  | .ubyte => 2^8
  | .ushort => 2^16
  | .uint => 2^32
  | .ulong => 2^64

inductive CoercionLiteral where
  | int | uint | ulong
  deriving DecidableEq

def UnsignedKind.coercionLiteral : UnsignedKind → CoercionLiteral
  | .ubyte | .ushort => .int
  | .uint => .uint
  | .ulong => .ulong

def coerceSigned (target : UnsignedKind) (value : Int) : Option CoercionLiteral :=
  if 0 ≤ value ∧ value < Int.ofNat target.exclusiveLimit then
    some target.coercionLiteral
  else none

theorem coerceSigned_eq_some_iff (target : UnsignedKind) (value : Int) (literal : CoercionLiteral) :
    coerceSigned target value = some literal ↔
      0 ≤ value ∧ value < Int.ofNat target.exclusiveLimit ∧ target.coercionLiteral = literal := by
  by_cases fits : 0 ≤ value ∧ value < Int.ofNat target.exclusiveLimit
  · simp [coerceSigned, fits]
  · simp [coerceSigned, ← and_assoc]

private def uint64Max : Nat := UnsignedKind.ulong.exclusiveLimit - 1

private def splitRadix : List UInt8 → Nat × List UInt8
  | 48 :: marker :: rest =>
    if marker == 120 || marker == 88 then (16, rest)
    else if marker == 98 || marker == 66 then (2, rest)
    else (10, 48 :: marker :: rest)
  | digits => (10, digits)

private def digitValue (radix : Nat) (byte : UInt8) : Option Nat :=
  let code := byte.toNat
  if 48 ≤ code ∧ code ≤ 57 ∧ code - 48 < radix then some (code - 48)
  else if radix = 16 ∧ 65 ≤ code ∧ code ≤ 70 then some (code - 55)
  else if radix = 16 ∧ 97 ≤ code ∧ code ≤ 102 then some (code - 87)
  else none

private def step (radix acc digit : Nat) : Nat := acc * radix + digit

-- Bound the intermediate accumulator even for arbitrarily long malformed tokens.
private def accumulate (radix acc : Nat) (digits : List Nat) : Option Nat :=
  if acc ≤ uint64Max then
    match digits with
    | [] => some acc
    | digit :: rest => accumulate radix (step radix acc digit) rest
  else none

def magnitude? (radix : Nat) : List Nat → Option Nat
  | [] => none
  | digit :: rest => accumulate radix digit rest

def signedValue (negative : Bool) (magnitude : Nat) : Int :=
  if negative then -(Int.ofNat magnitude) else Int.ofNat magnitude

def classifySigned (forceLong : Bool) (value : Int) : Result :=
  if value < -(2^63) ∨ 2^63 ≤ value then .signedOverflow
  else if forceLong || decide (value < -(2^31) ∨ 2^31 ≤ value) then .long value
  else .int value

def classifyUnsigned (forceLong : Bool) (magnitude : Nat) : Result :=
  if forceLong || decide (UnsignedKind.uint.exclusiveLimit ≤ magnitude) then .ulong magnitude else .uint magnitude

private def normalize (bytes : List UInt8) : List UInt8 := bytes.filter (· != 95)

def decode (kind : Kind) (bytes : List UInt8) : Result :=
  let signed := kind == .int || kind == .long
  let bytes := normalize bytes
  let negative := signed && bytes.head? == some 45
  let (radix, body) := splitRadix (if negative then bytes.drop 1 else bytes)
  -- The lexer owns suffix recognition and diagnostics. The old value decoder
  -- filtered non-digits, including suffixes and malformed exponent punctuation.
  match magnitude? radix (body.filterMap (digitValue radix)) with
  | none => .invalidMagnitude
  | some magnitude =>
    if signed then classifySigned (kind == .long) (signedValue negative magnitude)
    else classifyUnsigned (kind == .ulong) magnitude

-- Prefix minus folds just Int.MIN_VALUE. This follows the old strict magnitude
-- check, which did not filter non-digits after normalizing underscores.
def isIntMinMagnitude (bytes : List UInt8) : Bool :=
  let (radix, body) := splitRadix (normalize bytes)
  let body := if body.head? == some 43 then body.drop 1 else body
  let digits := body.filterMap (digitValue radix)
  digits.length == body.length && magnitude? radix digits == some (2^31)

private theorem foldl_ge (radix acc : Nat) (digits : List Nat) (h : 0 < radix) :
    acc ≤ digits.foldl (step radix) acc := by
  induction digits generalizing acc with
  | nil => exact Nat.le_refl _
  | cons digit rest ih =>
    exact Nat.le_trans (Nat.le_trans (Nat.le_mul_of_pos_right acc h) (Nat.le_add_right _ _))
      (ih (step radix acc digit))

private theorem accumulate_eq_some_iff (radix acc value : Nat) (digits : List Nat)
    (h : 0 < radix) :
    accumulate radix acc digits = some value ↔
      value = digits.foldl (step radix) acc ∧ value ≤ uint64Max := by
  induction digits generalizing acc with
  | nil =>
    simp [accumulate, eq_comm]
    omega
  | cons digit rest ih =>
    by_cases bound : acc ≤ uint64Max
    · simp [accumulate, bound, ih]
    · have exceeds := foldl_ge radix acc (digit :: rest) h
      constructor
      · simp [accumulate, bound]
      · rintro ⟨rfl, within⟩
        exact False.elim (bound (Nat.le_trans exceeds within))

theorem decode_empty (kind : Kind) : decode kind [] = .invalidMagnitude := by
  cases kind <;> rfl

theorem magnitude_empty (radix : Nat) : magnitude? radix [] = none := rfl

theorem magnitude_eq_some_iff (radix digit value : Nat) (rest : List Nat) (h : 0 < radix) :
    magnitude? radix (digit :: rest) = some value ↔
      value = rest.foldl (fun acc digit => acc * radix + digit) digit ∧ value ≤ 2^64 - 1 :=
  accumulate_eq_some_iff radix digit value rest h

theorem magnitude_overflow (radix digit : Nat) (rest : List Nat) (h : 0 < radix)
    (overflow : 2^64 ≤ rest.foldl (fun acc digit => acc * radix + digit) digit) :
    magnitude? radix (digit :: rest) = none := by
  cases result : magnitude? radix (digit :: rest) with
  | none => rfl
  | some value =>
    have ⟨eq, within⟩ := (magnitude_eq_some_iff radix digit value rest h).mp result
    omega

theorem signed_int_iff (forceLong : Bool) (value : Int) :
    classifySigned forceLong value = .int value ↔
      forceLong = false ∧ -(2^31) ≤ value ∧ value < 2^31 := by
  grind [classifySigned]

theorem signed_long_iff (forceLong : Bool) (value : Int) :
    classifySigned forceLong value = .long value ↔
      -(2^63) ≤ value ∧ value < 2^63 ∧
        (forceLong = true ∨ value < -(2^31) ∨ 2^31 ≤ value) := by
  grind [classifySigned]

theorem signed_overflow_iff (forceLong negative : Bool) (magnitude : Nat) :
    classifySigned forceLong (signedValue negative magnitude) = .signedOverflow ↔
      (if negative then 2^63 < magnitude else 2^63 ≤ magnitude) := by
  grind [classifySigned, signedValue]

theorem unsigned_int_iff (forceLong : Bool) (value : Nat) :
    classifyUnsigned forceLong value = .uint value ↔ forceLong = false ∧ value < 2^32 := by
  grind [classifyUnsigned, UnsignedKind.exclusiveLimit]

theorem unsigned_long_iff (forceLong : Bool) (value : Nat) :
    classifyUnsigned forceLong value = .ulong value ↔ forceLong = true ∨ 2^32 ≤ value := by
  grind [classifyUnsigned, UnsignedKind.exclusiveLimit]

end ParserProofs.IntegerLiteral

namespace ParserProofs.LongBranchLiteralCandidates

inductive BranchKind where
  | long
  | nothing
  | int
  | other
  deriving DecidableEq

def candidates (kinds : List BranchKind) (pairedCount : Nat) : List Nat :=
  let paired := kinds.take pairedCount
  if .long ∈ kinds ∧ .other ∉ paired then
    paired.zipIdx.filterMap fun (kind, index) => if kind = .int then some index else none
  else []

theorem noCandidatesWithoutLong (kinds : List BranchKind) (pairedCount : Nat)
    (noLong : .long ∉ kinds) : candidates kinds pairedCount = [] := by
  simp [candidates, noLong]

theorem noCandidatesWithIncompatibleBranch (kinds : List BranchKind) (pairedCount : Nat)
    (incompatible : .other ∈ kinds.take pairedCount) : candidates kinds pairedCount = [] := by
  simp [candidates, incompatible]

theorem candidateIndex (kinds : List BranchKind) (pairedCount index : Nat) :
    index ∈ candidates kinds pairedCount ↔
      .long ∈ kinds ∧ .other ∉ kinds.take pairedCount ∧
        (kinds.take pairedCount)[index]? = some .int := by
  simp only [candidates]
  split <;> rename_i condition
  · simp [List.mem_zipIdx_iff_getElem?, condition.1, condition.2]
  · simp
    exact fun hasLong allCompatible _ => condition ⟨hasLong, allCompatible⟩

end ParserProofs.LongBranchLiteralCandidates

namespace RawStringLineEndings

def normalize (bytes : ByteArray) : ByteArray := Id.run do
  let mut result := ByteArray.emptyWithCapacity bytes.size
  let mut previousWasCR := false
  for byte in bytes do
    if byte == 0x0D then
      result := result.push 0x0A
    else if byte != 0x0A || !previousWasCR then
      result := result.push byte
    previousWasCR := byte == 0x0D
  return result

example :
    (normalize ⟨#[0x0A, 0x0D, 0x0D, 0x0A, 0x0A, 0x0D]⟩).data =
      #[0x0A, 0x0A, 0x0A, 0x0A, 0x0A] := by decide

example :
    (normalize ⟨#[0xC3, 0xA9, 0x00, 0x0D, 0x0A, 0xE2, 0x80, 0xA8]⟩).data =
      #[0xC3, 0xA9, 0x00, 0x0A, 0xE2, 0x80, 0xA8] := by decide

end RawStringLineEndings

namespace RawStringQuoteRun

/-- The half-open body and delimiter ranges are `[0, bodyEnd)` and `[bodyEnd, delimiterEnd)`.
An empty delimiter range means the run does not close the string. -/
structure Split where
  bodyEnd : Nat
  delimiterEnd : Nat

def split (length : Nat) : Split :=
  if length < 3 then ⟨length, length⟩ else ⟨length - 3, length⟩

theorem shortRun (length : Nat) (h : length < 3) : split length = ⟨length, length⟩ := by
  simp [split, h]

theorem exactlyThree : split 3 = ⟨0, 3⟩ := by
  rfl

theorem longRun (length : Nat) (h : 4 ≤ length) : split length = ⟨length - 3, length⟩ := by
  have h' : ¬ length < 3 := by omega
  simp [split, h']

theorem rangesPartitionRun (length : Nat) :
    (split length).bodyEnd ≤ (split length).delimiterEnd ∧ (split length).delimiterEnd = length := by
  unfold split
  split <;> simp

theorem rangesDoNotOverlap (length byte : Nat) :
    ¬ (byte < (split length).bodyEnd ∧
      (split length).bodyEnd ≤ byte ∧ byte < (split length).delimiterEnd) := by
  omega

theorem splitAtEOF (start length : Nat) :
    start + (split length).delimiterEnd = start + length ∧
      (start + (split length).bodyEnd = start + length ↔ length < 3) := by
  unfold split
  split <;> simp_all <;> omega

end RawStringQuoteRun

/-
  TemplateScan.lean — Lean model of the brace-depth scan inside string template
  expressions (`scanTemplateExpression` in KotlinLexer+Strings.swift).

  Byte-level state machine walking the template body tracking `{`/`}` depth
  while skipping trivia (whitespace, line comments, nested block comments) and
  backticked identifiers.  Quotes and nested template starts are *pause*
  events: the scan stops there and the host lexer performs the recursive scan
  before resuming, so the model never needs string-internal rules.  A `}`
  inside a string, char literal, comment or backticked identifier can never be
  observed as a closing brace — the central property proved in the test module.

  Modes: 0 = normal, 1 = line comment, 2 = block comment, 3 = backtick.

  Event triples (type, start, end):
    1 openBrace / 2 midCloseBrace / 3 finalCloseBrace / 4 unterminated /
    5 stringNormal / 6 stringRaw / 7 charLiteral / 8 nestedTemplate
-/

namespace ParserProofs

inductive TSResult where
  | pause (depth : Nat) (events : List (Nat × Nat × Nat))
  | terminal (events : List (Nat × Nat × Nat))
  deriving Repr, DecidableEq

/-- The scan.  `tsScan mode bcDepth depth pos input acc` — structurally
    recursive on `input`; every call site consumes at least one byte or
    terminates.  Normal-mode byte dispatch is inlined in each branch so the
    recursion stays visibly structural. -/
def tsScan : Nat → Nat → Nat → Nat → List UInt8 → List (Nat × Nat × Nat) → TSResult
  -- normal mode, EOF
  | 0, _, _, pos, [], acc =>
      TSResult.terminal (acc.reverse ++ [(4, pos, pos)])
  -- normal mode, at least two lookahead bytes after the head
  | 0, bcDepth, depth, pos, b1 :: b2 :: b3 :: rest, acc =>
      if b1 == 0x2F && b2 == 0x2F then
        tsScan 1 bcDepth depth (pos + 2) (b3 :: rest) acc
      else if b1 == 0x2F && b2 == 0x2A then
        tsScan 2 1 depth (pos + 2) (b3 :: rest) acc
      else if b1 == 0x24 && b2 == 0x7B then
        TSResult.pause depth (acc.reverse ++ [(8, pos, pos + 2)])
      else if b1 == 0x22 && b2 == 0x22 && b3 == 0x22 then
        TSResult.pause depth (acc.reverse ++ [(6, pos, pos + 3)])
      else if b1 == 0x22 then
        TSResult.pause depth (acc.reverse ++ [(5, pos, pos + 1)])
      else if b1 == 0x27 then
        TSResult.pause depth (acc.reverse ++ [(7, pos, pos + 1)])
      else if b1 == 0x60 then
        tsScan 3 bcDepth depth (pos + 1) (b2 :: b3 :: rest) acc
      else if b1 == 0x7B then
        tsScan 0 bcDepth (depth + 1) (pos + 1) (b2 :: b3 :: rest) ((1, pos, pos + 1) :: acc)
      else if b1 == 0x7D then
        if depth == 1 then TSResult.terminal (acc.reverse ++ [(3, pos, pos + 1)])
        else tsScan 0 bcDepth (depth - 1) (pos + 1) (b2 :: b3 :: rest) ((2, pos, pos + 1) :: acc)
      else
        tsScan 0 bcDepth depth (pos + 1) (b2 :: b3 :: rest) acc
  -- normal mode, exactly one lookahead byte
  | 0, bcDepth, depth, pos, [b1, b2], acc =>
      if b1 == 0x2F && b2 == 0x2F then
        tsScan 1 bcDepth depth (pos + 2) [] acc
      else if b1 == 0x2F && b2 == 0x2A then
        tsScan 2 1 depth (pos + 2) [] acc
      else if b1 == 0x24 && b2 == 0x7B then
        TSResult.pause depth (acc.reverse ++ [(8, pos, pos + 2)])
      else if b1 == 0x22 then
        TSResult.pause depth (acc.reverse ++ [(5, pos, pos + 1)])
      else if b1 == 0x27 then
        TSResult.pause depth (acc.reverse ++ [(7, pos, pos + 1)])
      else if b1 == 0x60 then
        tsScan 3 bcDepth depth (pos + 1) [b2] acc
      else if b1 == 0x7B then
        tsScan 0 bcDepth (depth + 1) (pos + 1) [b2] ((1, pos, pos + 1) :: acc)
      else if b1 == 0x7D then
        if depth == 1 then TSResult.terminal (acc.reverse ++ [(3, pos, pos + 1)])
        else tsScan 0 bcDepth (depth - 1) (pos + 1) [b2] ((2, pos, pos + 1) :: acc)
      else
        tsScan 0 bcDepth depth (pos + 1) [b2] acc
  -- normal mode, last byte
  | 0, bcDepth, depth, pos, [b1], acc =>
      if b1 == 0x22 then
        TSResult.pause depth (acc.reverse ++ [(5, pos, pos + 1)])
      else if b1 == 0x27 then
        TSResult.pause depth (acc.reverse ++ [(7, pos, pos + 1)])
      else if b1 == 0x60 then
        tsScan 3 bcDepth depth (pos + 1) [] acc
      else if b1 == 0x7B then
        tsScan 0 bcDepth (depth + 1) (pos + 1) [] ((1, pos, pos + 1) :: acc)
      else if b1 == 0x7D then
        if depth == 1 then TSResult.terminal (acc.reverse ++ [(3, pos, pos + 1)])
        else tsScan 0 bcDepth (depth - 1) (pos + 1) [] ((2, pos, pos + 1) :: acc)
      else
        tsScan 0 bcDepth depth (pos + 1) [] acc
  -- line comment mode: runs until 0x0A (exclusive), then normal handles it
  | 1, _, _, pos, [], acc =>
      TSResult.terminal (acc.reverse ++ [(4, pos, pos)])
  | 1, bcDepth, depth, pos, b :: rest, acc =>
      if b == 0x0A then tsScan 0 bcDepth depth (pos + 1) rest acc
      else tsScan 1 bcDepth depth (pos + 1) rest acc
  -- block comment mode: bcDepth counts nested `/*`
  | 2, _, _, pos, [], acc =>
      TSResult.terminal (acc.reverse ++ [(4, pos, pos)])
  | 2, bcDepth, depth, pos, b1 :: b2 :: rest, acc =>
      if b1 == 0x2F && b2 == 0x2A then
        tsScan 2 (bcDepth + 1) depth (pos + 2) rest acc
      else if b1 == 0x2A && b2 == 0x2F then
        if bcDepth == 1 then tsScan 0 0 depth (pos + 2) rest acc
        else tsScan 2 (bcDepth - 1) depth (pos + 2) rest acc
      else
        tsScan 2 bcDepth depth (pos + 1) (b2 :: rest) acc
  | 2, bcDepth, depth, pos, [_], acc =>
      tsScan 2 bcDepth depth (pos + 1) [] acc
  -- backtick mode: runs to closing backtick (inclusive)
  | 3, _, _, pos, [], acc =>
      TSResult.terminal (acc.reverse ++ [(4, pos, pos)])
  | 3, bcDepth, depth, pos, b :: rest, acc =>
      if b == 0x60 then tsScan 0 bcDepth depth (pos + 1) rest acc
      else tsScan 3 bcDepth depth (pos + 1) rest acc
  -- unreachable mode fallback for totality
  | _, _, _, _, _, acc => TSResult.terminal acc.reverse

/-- Entry point: scan a template expression body starting at `pos` with brace
    depth `depth` (1 for a fresh template body). -/
def tsScanBody (input : List UInt8) (pos depth : Nat) : TSResult :=
  tsScan 0 0 depth pos input []

end ParserProofs
