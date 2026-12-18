import Init.Data.List.Sort.Lemmas
import Std
import Std.Data.HashMap
import Std.Data.HashSet

set_option warningAsError true

/-!
Lean model of JVM annotation-constructor argument mapping.

The host supplies the binding's explicit parameter target when one exists, the
spread bit, and an oracle bit saying whether each value-parameter symbol is
present.  The scan otherwise owns the production mapping rule: the binding
falls back to the argument position, validation is ordered as spread, range,
duplicate, then missing symbol, and the scan stops at the first invalid row.
-/
namespace ParserProofs.JVMAnnotationArgumentMapping

inductive InvalidReason where
  | spread
  | outOfRange
  | duplicate
  | missingSymbol
  deriving Repr, DecidableEq

inductive Row where
  | valid (parameter : Nat)
  | invalid (parameter : Nat) (reason : InvalidReason)
  deriving Repr, DecidableEq

def Row.isValid : Row → Bool
  | .valid _ => true
  | .invalid _ _ => false

structure Argument where
  hasBinding : Bool
  bindingParameter : Nat
  spread : Bool
  deriving Repr, DecidableEq

structure State where
  supplied : List Nat
  deriving Repr, DecidableEq

def initialState : State := ⟨[]⟩

/-- Explicit binding entries win; entries absent from the binding fall back to
    their source argument position. -/
def candidateParameter (argument : Argument) (argumentIndex : Nat) : Nat :=
  if argument.hasBinding then argument.bindingParameter else argumentIndex

/-- Validate one argument in the same precedence order as the production
    guard.  A valid row records the parameter as supplied for duplicate
    detection by later source arguments. -/
def step (parameterSymbols : List Bool) (state : State) (argumentIndex : Nat)
    (argument : Argument) : Row × State :=
  let parameter := candidateParameter argument argumentIndex
  if argument.spread then
    (.invalid parameter .spread, state)
  else if parameter >= parameterSymbols.length then
    (.invalid parameter .outOfRange, state)
  else if state.supplied.contains parameter then
    (.invalid parameter .duplicate, state)
  else if !(parameterSymbols[parameter]?.getD false) then
    (.invalid parameter .missingSymbol, state)
  else
    (.valid parameter, ⟨parameter :: state.supplied⟩)

/-- Scan arguments in source order.  Recursion continues only after a valid
    row, so the result is the valid prefix followed by at most one invalid row. -/
def scan (parameterSymbols : List Bool) : List Argument → State → Nat → List Row
  | [], _, _ => []
  | argument :: rest, state, argumentIndex =>
      let (row, next) := step parameterSymbols state argumentIndex argument
      row :: (if row.isValid then scan parameterSymbols rest next (argumentIndex + 1) else [])

def plan (parameterSymbols : List Bool) (arguments : List Argument) : List Row :=
  scan parameterSymbols arguments initialState 0

def complete (parameterSymbols : List Bool) (arguments : List Argument) : Bool :=
  let rows := plan parameterSymbols arguments
  rows.length == arguments.length && rows.all Row.isValid

theorem binding_fallback_uses_argument_position (bindingParameter argumentIndex : Nat) :
    candidateParameter ⟨false, bindingParameter, false⟩ argumentIndex = argumentIndex := by
  simp [candidateParameter]

theorem explicit_binding_overrides_argument_position (bindingParameter argumentIndex : Nat) :
    candidateParameter ⟨true, bindingParameter, false⟩ argumentIndex = bindingParameter := by
  simp [candidateParameter]

theorem spread_has_first_validation_precedence (parameterSymbols : List Bool) (state : State)
    (argumentIndex parameter : Nat) (hasBinding : Bool) :
    (step parameterSymbols state argumentIndex ⟨hasBinding, parameter, true⟩).1
      = .invalid (candidateParameter ⟨hasBinding, parameter, true⟩ argumentIndex) .spread := by
  simp [step]

theorem range_precedes_duplicate_and_missing_symbol (parameterSymbols : List Bool) (state : State)
    (argumentIndex parameter : Nat) (hasBinding : Bool)
    (hrange : candidateParameter ⟨hasBinding, parameter, false⟩ argumentIndex >= parameterSymbols.length) :
    (step parameterSymbols state argumentIndex ⟨hasBinding, parameter, false⟩).1
      = .invalid (candidateParameter ⟨hasBinding, parameter, false⟩ argumentIndex) .outOfRange := by
  simp [step, hrange]

theorem duplicate_precedes_missing_symbol (parameterSymbols : List Bool) (state : State)
    (argumentIndex parameter : Nat) (hasBinding : Bool)
    (hrange : ¬candidateParameter ⟨hasBinding, parameter, false⟩ argumentIndex >= parameterSymbols.length)
    (hin : candidateParameter ⟨hasBinding, parameter, false⟩ argumentIndex ∈ state.supplied) :
    (step parameterSymbols state argumentIndex ⟨hasBinding, parameter, false⟩).1
      = .invalid (candidateParameter ⟨hasBinding, parameter, false⟩ argumentIndex) .duplicate := by
  simp [step, hrange, hin]

theorem missing_symbol_is_reached_after_earlier_checks :
    (step [false] initialState 0 ⟨false, 0, false⟩).1 = .invalid 0 .missingSymbol := by
  simp [step, candidateParameter, initialState]

theorem scan_empty_is_empty (parameterSymbols : List Bool) (state : State) (start : Nat) :
    scan parameterSymbols [] state start = [] := by
  simp [scan]

/-- First-invalid truncation never scans beyond the input: the output is
    always a prefix-shaped result no longer than the source argument list. -/
theorem scan_length_bounded (parameterSymbols : List Bool) (arguments : List Argument) :
    ∀ state start, (scan parameterSymbols arguments state start).length ≤ arguments.length := by
  induction arguments with
  | nil =>
      intro state start
      simp [scan]
  | cons argument rest ih =>
      intro state start
      simp [scan]
      by_cases hvalid : (step parameterSymbols state start argument).1.isValid
      · simp [hvalid, ih]
      · simp [hvalid]

theorem scan_stops_at_first_duplicate_instance :
    plan [true, true]
      [⟨false, 0, false⟩, ⟨true, 0, false⟩, ⟨false, 0, false⟩]
        = [.valid 0, .invalid 0 .duplicate] := by
  decide

theorem invalid_final_argument_has_input_length_but_is_not_complete_instance :
    plan [true, true] [⟨false, 0, false⟩, ⟨true, 0, false⟩]
        = [.valid 0, .invalid 0 .duplicate]
      ∧ complete [true, true] [⟨false, 0, false⟩, ⟨true, 0, false⟩] = false := by
  decide

theorem validation_precedence_instance :
    plan [] [⟨false, 0, true⟩] = [.invalid 0 .spread]
      ∧ plan [false] [⟨false, 0, false⟩] = [.invalid 0 .missingSymbol]
      ∧ plan [true] [⟨false, 0, false⟩, ⟨true, 0, false⟩]
        = [.valid 0, .invalid 0 .duplicate] := by
  decide

end ParserProofs.JVMAnnotationArgumentMapping

namespace ParserProofs.JVMAnnotationProxyOrder

def javaStringHash (units : List UInt16) : UInt32 :=
  units.foldl (fun hash unit => hash * 31 + unit.toUInt32) 0

def spread (hash : UInt32) : UInt32 :=
  hash ^^^ (hash >>> 16)

def tableCapacity (defaultCount : Nat) : Nat := Id.run do
  let mut capacity := 1
  while defaultCount > capacity * 3 / 4 do
    capacity := capacity * 2
  return capacity

private def bucket (capacity : Nat) (units : List UInt16) : Nat :=
  (spread (javaStringHash units)).toNat % capacity

private def memberKey (capacity : Nat) (name : Option (List UInt16)) : Nat :=
  match name with
  | some units => bucket capacity units
  | none => capacity

private def indexedMembers (names : List (Option (List UInt16))) : List (Nat × Nat) :=
  let capacity := tableCapacity (names.countP Option.isSome)
  names.zipIdx.map fun (name, index) => (memberKey capacity name, index)

private def bucketLE (a b : Nat × Nat) : Bool :=
  a.1 ≤ b.1

-- Doubling splits each old bucket by the next hash bit while preserving its
-- insertion order. With the final capacity, a stable sort gives the same order.
-- Required members use a key above every bucket and retain declaration order.
def memberOrder (names : List (Option (List UInt16))) : List Nat :=
  ((indexedMembers names).mergeSort bucketLE).map Prod.snd

theorem memberOrder_permutation (names : List (Option (List UInt16))) :
    (memberOrder names).Perm (names.zipIdx.map Prod.snd) := by
  simpa [memberOrder, indexedMembers, List.map_map, Function.comp_def] using
    (List.mergeSort_perm (indexedMembers names) bucketLE).map Prod.snd

theorem memberOrder_preserves_equal_key_order {names : List (Option (List UInt16))}
    {a b : Nat × Nat} (sameKey : a.1 = b.1) (inDeclarationOrder : List.Sublist [a, b] (indexedMembers names)) :
    List.Sublist [a.2, b.2] (memberOrder names) := by
  have stable := List.pair_sublist_mergeSort (le := bucketLE)
    (by
      intro x y z xy yz
      simp only [bucketLE, decide_eq_true_eq] at *
      exact Nat.le_trans xy yz)
    (by intro x y; simpa [bucketLE, Bool.or_eq_true] using Nat.le_total x.1 y.1)
    (by simp [bucketLE, sameKey]) inDeclarationOrder
  exact stable.map Prod.snd

end ParserProofs.JVMAnnotationProxyOrder

namespace ParserProofs.JVMAnnotationValue

structure ByteInput where
  size : Nat
  byteAt : Nat → UInt8

def bigEndian (input : ByteInput) (pos : Nat) : Nat → Nat
  | 0 => 0
  | width + 1 => bigEndian input pos width * 256 + (input.byteAt (pos + width)).toNat

def readWord (input : ByteInput) (pos width : Nat) : Option Nat :=
  if pos + width ≤ input.size then some (bigEndian input pos width) else none

def signed (width bits : Nat) : Int :=
  if bits < 2 ^ (width - 1) then (bits : Int) else (bits : Int) - 2 ^ width

inductive Kind where
  | integral (tag : UInt8)
  | constant | boolean | string | classType | enumEntry | annotation | array
  deriving DecidableEq

def kindForTag : UInt8 → Option Kind
  | 66 => some (.integral 66)
  | 67 => some (.integral 67)
  | 83 => some (.integral 83)
  | 68 | 70 | 73 | 74 => some .constant
  | 90 => some .boolean
  | 115 => some .string
  | 99 => some .classType
  | 101 => some .enumEntry
  | 64 => some .annotation
  | 91 => some .array
  | _ => none

def Kind.code : Kind → UInt8
  | .integral tag => tag
  | .constant => 1
  | .boolean => 90
  | .string => 115
  | .classType => 99
  | .enumEntry => 101
  | .annotation => 64
  | .array => 91

structure Entry where
  kind : Kind
  first : Nat
  second : Nat
  name : Nat
  deriving DecidableEq

structure ScanResult where
  endOffset : Nat
  entries : Array Entry
  deriving DecidableEq

def payload (input : ByteInput) (pos : Nat) (kind : Kind) : Option (Nat × Nat × Nat) := do
  let first ← readWord input pos 2
  match kind with
  | .enumEntry | .annotation =>
    let second ← readWord input (pos + 2) 2
    pure (pos + 4, first, second)
  | _ => pure (pos + 2, first, 0)

def scanValue (input : ByteInput) (skip : Bool) :
    (fuel pos name : Nat) → Array Entry → Option ScanResult
  | 0, _, _, _ => none
  | fuel + 1, pos, name, entries => do
    if pos ≥ input.size then none else
      let kind ← kindForTag (input.byteAt pos)
      let (next, first, second) ← payload input (pos + 1) kind
      let entries := if skip then entries else entries.push ⟨kind, first, second, name⟩
      let mut result : ScanResult := ⟨next, entries⟩
      match kind with
      | .annotation =>
        -- The decoding path historically checks depth on entering the annotation body,
        -- even when it has no pairs. The skip path only checks on entering a value.
        if !skip && fuel == 0 then return ← none
        for _ in [:second] do
          let name ← readWord input result.endOffset 2
          result ← scanValue input skip fuel (result.endOffset + 2) name result.entries
      | .array =>
        for _ in [:first] do
          result ← scanValue input skip fuel result.endOffset 0 result.entries
      | _ => pure ()
      return result

def scan (input : ByteInput) (skip : Bool) : Option ScanResult :=
  scanValue input skip 64 0 0 #[]

theorem word_big_endian_u2 (input : ByteInput) (pos : Nat) :
    bigEndian input pos 2 = (input.byteAt pos).toNat * 256 + (input.byteAt (pos + 1)).toNat := by
  simp [bigEndian]

theorem word_big_endian_append (input : ByteInput) (pos width : Nat) :
    bigEndian input pos (width + 1) =
      bigEndian input pos width * 256 + (input.byteAt (pos + width)).toNat := rfl

theorem bigEndian_lt (input : ByteInput) (pos width : Nat) :
    bigEndian input pos width < 256 ^ width := by
  induction width with
  | zero => simp [bigEndian]
  | succ width ih =>
    have byteBound := UInt8.toNat_lt (input.byteAt (pos + width))
    simp only [bigEndian, Nat.pow_succ]
    omega

set_option maxRecDepth 4096 in
theorem signed_constant_i32 (input : ByteInput) (pos : Nat) :
    signed 32 (bigEndian input pos 4) =
      (bigEndian input pos 4 : Int) - (if (input.byteAt pos).toNat < 128 then 0 else 2 ^ 32) := by
  have h1 := UInt8.toNat_lt (input.byteAt (pos + 1))
  have h2 := UInt8.toNat_lt (input.byteAt (pos + 2))
  have h3 := UInt8.toNat_lt (input.byteAt (pos + 3))
  unfold signed
  simp only [bigEndian, Nat.add_zero, Nat.zero_mul, Nat.zero_add]
  split <;> split <;> first | rfl | (simp only [Nat.reducePow] at *; omega)

set_option maxRecDepth 4096 in
theorem signed_constant_i64 (input : ByteInput) (pos : Nat) :
    signed 64 (bigEndian input pos 8) =
      (bigEndian input pos 8 : Int) - (if (input.byteAt pos).toNat < 128 then 0 else 2 ^ 64) := by
  have h1 := UInt8.toNat_lt (input.byteAt (pos + 1))
  have h2 := UInt8.toNat_lt (input.byteAt (pos + 2))
  have h3 := UInt8.toNat_lt (input.byteAt (pos + 3))
  have h4 := UInt8.toNat_lt (input.byteAt (pos + 4))
  have h5 := UInt8.toNat_lt (input.byteAt (pos + 5))
  have h6 := UInt8.toNat_lt (input.byteAt (pos + 6))
  have h7 := UInt8.toNat_lt (input.byteAt (pos + 7))
  unfold signed
  simp only [bigEndian, Nat.add_zero, Nat.zero_mul, Nat.zero_add]
  split <;> split <;> first | rfl | (simp only [Nat.reducePow] at *; omega)

theorem one_index_shape (input : ByteInput) (pos : Nat) (kind : Kind)
    (h₁ : kind ≠ .enumEntry) (h₂ : kind ≠ .annotation) :
    payload input pos kind = (readWord input pos 2).map (fun first => (pos + 2, first, 0)) := by
  cases kind <;> simp_all [payload, Option.map, bind, pure] <;>
    cases readWord input pos 2 <;> rfl

theorem enum_shape (input : ByteInput) (pos : Nat) :
    payload input pos .enumEntry = (do
      let type ← readWord input pos 2
      let name ← readWord input (pos + 2) 2
      pure (pos + 4, type, name)) := rfl

theorem annotation_shape (input : ByteInput) (pos : Nat) :
    payload input pos .annotation = (do
      let descriptor ← readWord input pos 2
      let count ← readWord input (pos + 2) 2
      pure (pos + 4, descriptor, count)) := rfl

theorem depth_exhausted (input : ByteInput) (skip : Bool) (pos name : Nat) (entries : Array Entry) :
    scanValue input skip 0 pos name entries = none := rfl

theorem annotation_requires_child_depth (input : ByteInput) (pos name : Nat)
    (entries : Array Entry) (inBounds : pos < input.size) (tag : input.byteAt pos = 64) :
    scanValue input false 1 pos name entries = none := by
  rw [scanValue]
  simp only [Nat.not_le_of_lt inBounds, ↓reduceIte, tag, kindForTag, bind]
  cases h : payload input (pos + 1) .annotation <;> simp [Option.bind, h]

theorem truncated_word (input : ByteInput) (pos width : Nat) (h : input.size < pos + width) :
    readWord input pos width = none := by simp [readWord, Nat.not_le.mpr h]

theorem missing_tag (input : ByteInput) (skip : Bool) (fuel pos name : Nat)
    (entries : Array Entry) (h : input.size ≤ pos) :
    scanValue input skip fuel pos name entries = none := by
  cases fuel <;> simp [scanValue, h]

theorem invalid_tag (input : ByteInput) (skip : Bool) (fuel pos name : Nat)
    (entries : Array Entry) (h : kindForTag (input.byteAt pos) = none) :
    scanValue input skip fuel pos name entries = none := by
  cases fuel with
  | zero => rfl
  | succ fuel =>
    rw [scanValue]
    split <;> simp [h, bind]

theorem truncated_payload (input : ByteInput) (skip : Bool) (fuel pos name : Nat)
    (entries : Array Entry) (kind : Kind)
    (tag : kindForTag (input.byteAt pos) = some kind)
    (truncated : payload input (pos + 1) kind = none) :
    scanValue input skip fuel pos name entries = none := by
  cases fuel with
  | zero => rfl
  | succ fuel =>
    rw [scanValue]
    split <;> simp [tag, truncated, bind]

private def fixture (bytes : Array UInt8) : ByteInput :=
  ⟨bytes.size, fun index => bytes[index]!⟩

private def nest (header : Array UInt8) (depth : Nat) (leaf : Array UInt8) : Array UInt8 :=
  (List.replicate depth header).foldr (· ++ ·) leaf

example : (scan (fixture (nest #[91, 0, 1] 63 #[91, 0, 0])) false).isSome = true := by native_decide
example : scan (fixture (nest #[91, 0, 1] 64 #[91, 0, 0])) false = none := by native_decide
example : scan (fixture (nest #[91, 0, 1] 63 #[64, 0, 1, 0, 0])) false = none := by native_decide
example : scan (fixture (nest #[91, 0, 1] 63 #[64, 0, 1, 0, 0])) true =
    some ⟨194, #[]⟩ := by native_decide
example : scan (fixture #[64, 0, 1, 0, 1, 0, 2, 91, 0, 2, 73, 1, 2, 115, 0, 3]) false =
    some ⟨16, #[⟨.annotation, 1, 1, 0⟩, ⟨.array, 2, 0, 2⟩,
      ⟨.constant, 258, 0, 0⟩, ⟨.string, 3, 0, 0⟩]⟩ := by decide +kernel
example : scan (fixture #[64, 0, 1, 0, 1, 0, 2, 91, 0, 2, 73, 1, 2, 115, 0]) true =
    none := by decide +kernel

end ParserProofs.JVMAnnotationValue

/-!
# JVM repeatable annotation grouping (KUU-4980)

Plans how an ordered list of annotation descriptors is emitted into a
classfile: single uses pass through in place, repeated uses of one descriptor
are grouped into a container annotation. Descriptor equality is decided by the
host through interned numeric ids; the ordering and error classification
decisions are made here.

Properties fixed by evaluation below: first-appearance order of descriptors,
in-group original order, single pass-through, missing-container errors, and
the explicit-container conflict.
-/

namespace ParserProofs.JVMRepeatableAnnotations

inductive Item where
  | single (index : Nat)
  | container (members : List Nat)
  deriving DecidableEq, Repr

inductive PlanError where
  | missingContainer (descriptor : Nat)
  | explicitContainerMixed (descriptor : Nat)
  deriving DecidableEq, Repr

inductive PlanResult where
  | success (items : List Item)
  | failure (error : PlanError)
  deriving DecidableEq, Repr

/-- First-appearance order of descriptor ids. -/
def collectOrder (ids : List Nat) : List Nat := Id.run do
  let mut seen : Std.HashSet Nat := {}
  let mut reversed : List Nat := []
  for id in ids do
    if !seen.contains id then
      seen := seen.insert id
      reversed := id :: reversed
  return reversed.reverse

/-- Indices of one descriptor id in the use list, in original order. -/
def indexLoop : List Nat → Nat → Nat → List Nat → List Nat
  | [], _, _, acc => acc.reverse
  | id :: rest, target, pos, acc =>
    if id == target then indexLoop rest target (pos + 1) (pos :: acc)
    else indexLoop rest target (pos + 1) acc

def groupIndices (ids : List Nat) (target : Nat) : List Nat := indexLoop ids target 0 []

/-- Plan the emission for annotation descriptor ids `ids`. `containerOf` maps
    a descriptor id to its container id, or 0 when no container exists. -/
def plan (ids : List Nat) (containerOf : Nat → Nat) : PlanResult := Id.run do
  let mut seen : Std.HashSet Nat := {}
  let mut orderReversed : List Nat := []
  let mut membersByDescriptor : Std.HashMap Nat (List Nat) := {}
  for (id, index) in ids.zipIdx do
    if !seen.contains id then
      seen := seen.insert id
      orderReversed := id :: orderReversed
    membersByDescriptor := membersByDescriptor.insert id (index :: membersByDescriptor.getD id [])
  let mut itemsReversed : List Item := []
  for descriptor in orderReversed.reverse do
    let members := (membersByDescriptor.getD descriptor []).reverse
    match members with
    | [] => pure ()
    | [index] =>
      itemsReversed := .single index :: itemsReversed
    | _ =>
      let container := containerOf descriptor
      if container == 0 then
        return .failure (.missingContainer descriptor)
      else if seen.contains container then
        return .failure (.explicitContainerMixed descriptor)
      else
        itemsReversed := .container members :: itemsReversed
  return .success itemsReversed.reverse

private def lookup (containers : List Nat) (descriptor : Nat) : Nat :=
  containers.getD (descriptor - 1) 0

-- First-appearance order is preserved across interleaved descriptors.
theorem first_appearance_order :
    collectOrder [5, 2, 5, 9, 2] = [5, 2, 9] ∧
    collectOrder [] = [] ∧
    collectOrder [1, 1, 1] = [1] := by simp [collectOrder]

-- Group members keep their original relative order.
theorem group_members_in_original_order :
    groupIndices [5, 2, 5, 9, 2, 5] 5 = [0, 2, 5] ∧
    groupIndices [5, 2, 5, 9, 2, 5] 9 = [3] ∧
    groupIndices [5, 2] 7 = [] := by decide

-- Single uses pass through in place.
theorem single_use_passes_through :
    plan [1, 2, 3] (lookup []) = .success [.single 0, .single 1, .single 2] := by
  simp [plan, Std.HashMap.getD_insert]

-- Repeated uses group member indices in original order.
theorem repeated_use_groups_in_order :
    plan [1, 2, 1, 2, 1] (lookup [10, 20]) =
      .success [.container [0, 2, 4], .container [1, 3]] := by
  simp [plan, lookup, Std.HashMap.getD_insert]

-- Mixed single and repeated descriptors keep first-appearance output order.
theorem mixed_single_and_repeated :
    plan [1, 2, 1, 3] (lookup [10]) =
      .success [.container [0, 2], .single 1, .single 3] := by
  simp [plan, lookup, Std.HashMap.getD_insert]

-- A repeated descriptor without a container is an error naming it.
theorem missing_container_is_an_error :
    plan [1, 1] (lookup []) = .failure (.missingContainer 1) ∧
    plan [2, 1, 1] (lookup []) = .failure (.missingContainer 1) := by
  simp [plan, lookup, Std.HashMap.getD_insert]

-- A repeated annotation and its explicit container cannot be used together.
theorem explicit_container_conflict :
    plan [1, 10, 1] (lookup [10]) = .failure (.explicitContainerMixed 1) := by
  simp [plan, lookup, Std.HashMap.getD_insert]

-- The first failing descriptor in first-appearance order wins.
theorem first_failure_in_order_wins :
    plan [3, 3, 1, 1] (lookup []) = .failure (.missingContainer 3) := by
  simp [plan, lookup, Std.HashMap.getD_insert]

end ParserProofs.JVMRepeatableAnnotations
