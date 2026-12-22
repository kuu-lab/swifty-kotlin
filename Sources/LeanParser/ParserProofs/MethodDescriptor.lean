namespace ParserProofs.MethodDescriptor

private def identStart (b : UInt8) : Bool :=
  (65 ≤ b && b ≤ 90) || (97 ≤ b && b ≤ 122) || b == 95

private def identPart (b : UInt8) : Bool := identStart b || (48 ≤ b && b ≤ 57)

/-- The class reader accepts ASCII identifiers separated by '/' or '$'. -/
private def referenceEnd (bytes : ByteArray) (start : Nat) : Option Nat := Id.run do
  let mut atStart := true
  for i in [start:bytes.size] do
    let b := bytes[i]!
    if b == 59 then return if atStart then none else some (i + 1)
    if b == 47 || b == 36 then
      if atStart then return none
      atStart := true
    else
      if !(if atStart then identStart b else identPart b) then return none
      atStart := false
  return none

structure Field where
  dimensions : Nat
  /-- Byte width of the component (one for scalars, including both delimiters for references). -/
  componentWidth : Nat

def Field.next (f : Field) (start : Nat) : Nat := start + f.dimensions + f.componentWidth

theorem array_width (f : Field) (start : Nat) :
    f.next start - start = f.dimensions + f.componentWidth := by
  unfold Field.next
  omega

inductive Primitive where
  | byte | short | char | int | long | float | double | boolean | void

def primitive (b : UInt8) : Option Primitive :=
  match b with
  | 66 => some .byte
  | 83 => some .short
  | 67 => some .char
  | 73 => some .int
  | 74 => some .long
  | 70 => some .float
  | 68 => some .double
  | 90 => some .boolean
  | 86 => some .void
  | _ => none

def scalarAllowed (b : UInt8) (dimensions : Nat) (allowVoid : Bool) : Bool :=
  match primitive b with
  | none => false
  | some .void => allowVoid && dimensions == 0
  | some _ => true

def arrayComponentStart (bytes : ByteArray) (start stop : Nat) : Nat := Id.run do
  for i in [start:stop] do
    if bytes[i]? != some 91 then return i
  return stop

theorem void_only_as_result (dimensions : Nat) (allowVoid : Bool) :
    scalarAllowed 86 dimensions allowVoid = true ↔ allowVoid = true ∧ dimensions = 0 := by
  simp [scalarAllowed, primitive]

/-- A reference at the end of the array prefixes includes its terminating semicolon. -/
def referenceField (start marker semi : Nat) : Field := ⟨marker - start, semi + 1 - marker⟩

theorem reference_consumes_terminator {start marker semi : Nat}
    (h₁ : start ≤ marker) (h₂ : marker ≤ semi) :
    (referenceField start marker semi).next start = semi + 1 := by
  simp [referenceField, Field.next]
  omega

private def field (bytes : ByteArray) (start : Nat) (allowVoid : Bool) : Option Field := Id.run do
  let component := arrayComponentStart bytes start (min bytes.size (start + 256))
  let dimensions := component - start
  if dimensions > 255 then return none
  let some marker := bytes[component]? | return none
  if marker == 76 then
    let some stop := referenceEnd bytes (component + 1) | return none
    return some (referenceField start component (stop - 1))
  if scalarAllowed marker dimensions allowVoid then
    return some ⟨dimensions, 1⟩
  return none

/-- Each accepted boundary advances into the input and stays within its extent. -/
private def boundary (bytes : ByteArray) (start : Nat) (allowVoid : Bool) : Option Nat := do
  let f ← field bytes start allowVoid
  let stop := f.next start
  if start < stop ∧ stop ≤ bytes.size then some stop else none

theorem boundary_in_input {bytes : ByteArray} {start stop : Nat} {allowVoid : Bool}
    (h : boundary bytes start allowVoid = some stop) : start < stop ∧ stop ≤ bytes.size := by
  unfold boundary at h
  cases e : field bytes start allowVoid with
  | none => simp [e] at h
  | some f =>
    simp [e] at h
    exact h.2 ▸ h.1

private def resultEnd (bytes : ByteArray) (start : Nat) : Option Nat := do
  let stop ← boundary bytes start true
  if stop == bytes.size then some stop else none

theorem return_consumes_remainder {bytes : ByteArray} {start stop : Nat}
    (h : resultEnd bytes start = some stop) : stop = bytes.size := by
  unfold resultEnd at h
  cases e : boundary bytes start true with
  | none => simp [e] at h
  | some n =>
    simp [e] at h
    exact h.2.symm.trans h.1

/-- Exclusive ends of parameters followed by the result. Empty signals invalid input. -/
@[export kswiftk_lean_method_descriptor_ends]
def ends (bytes : ByteArray) : Array Nat := Id.run do
  if bytes[0]? != some 40 then return #[]
  let mut pos := 1
  let mut result := #[]
  for _ in [0:bytes.size] do
    if bytes[pos]? == some 41 then
      let some stop := resultEnd bytes (pos + 1) | return #[]
      return result.push stop
    let some stop := boundary bytes pos false | return #[]
    result := result.push stop
    pos := stop
  return #[]

end ParserProofs.MethodDescriptor

/-! Lowered constructor plans use the descriptor boundaries above. -/

namespace ParserProofs.JVMLoweredConstructor

def visibility (flags : UInt32) : Option Bool :=
  match (flags >>> 1) &&& 7 with
  | 2 => some true
  | 3 => some false
  | _ => none

def hasDefault (flags : UInt8) : Bool := flags &&& 2 != 0

private def markerSuffix := "Lkotlin/jvm/internal/DefaultConstructorMarker;)V".toUTF8

structure Plan where
  descriptorPrefix : Nat
  stripMarker : Bool
  defaults : Array UInt8
  deriving Repr

def plan (descriptor parameterFlags : ByteArray) (resolvedParameterCount : Nat) : Option Plan := do
  if parameterFlags.isEmpty || resolvedParameterCount != parameterFlags.size then none else
    let stripMarker := descriptor.size ≥ markerSuffix.size &&
      (descriptor.extract (descriptor.size - markerSuffix.size) descriptor.size).data == markerSuffix.data
    let defaults := parameterFlags.data.map fun flags => if hasDefault flags then 1 else 0
    let ends := MethodDescriptor.ends descriptor
    if ends.size != parameterFlags.size + (if stripMarker then 2 else 1) ||
        descriptor[descriptor.size - 1]? != some 86 ||
        !(stripMarker || defaults.contains 1) then none else
      some ⟨descriptor.size - (if stripMarker then markerSuffix.size else 0), stripMarker, defaults⟩

theorem accepted_preserves_parameter_positions {descriptor flags : ByteArray} {count : Nat}
    {result : Plan} (h : plan descriptor flags count = some result) :
    result.defaults.size = flags.size := by
  unfold plan at h
  split at h
  · contradiction
  · dsimp at h
    split at h <;> split at h <;> cases h <;> simp only [Array.size_map, ByteArray.size]

end ParserProofs.JVMLoweredConstructor
