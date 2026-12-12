import Std

namespace ParserProofs.JVMClassSignature

def maxDepth : Nat := 64

private def identifierByte (byte : UInt8) : Bool :=
  !(".;[/<>:".toUTF8.data.contains byte)

private def identifierEnd (bytes : ByteArray) (start : Nat) : Nat → Nat
  | 0 => start
  | fuel + 1 =>
    if (bytes[start]?).any identifierByte then identifierEnd bytes (start + 1) fuel
    else start

theorem identifierEnd_extent (bytes : ByteArray) (start fuel : Nat) :
    let stop := identifierEnd bytes start fuel
    start ≤ stop ∧ stop ≤ start + fuel ∧
    (∀ i, start ≤ i → i < stop → (bytes[i]?).any identifierByte = true) ∧
    (stop = start + fuel ∨ (bytes[stop]?).any identifierByte = false) := by
  induction fuel generalizing start with
  | zero =>
    simp [identifierEnd]
    intro i hLow hHigh
    omega
  | succ fuel ih =>
    simp only [identifierEnd]
    split
    · rename_i h
      obtain ⟨hStart, hStop, hBytes, hEnd⟩ := ih (start + 1)
      refine ⟨by omega, by omega, ?_, ?_⟩
      · intro i hLow hHigh
        by_cases he : i = start
        · simpa [he] using h
        · exact hBytes i (by omega) hHigh
      · rcases hEnd with he | he
        · exact Or.inl (by omega)
        · exact Or.inr he
    · rename_i h
      exact ⟨Nat.le_refl start, by omega, fun _ hLow hHigh => (by omega),
        Or.inr (Bool.eq_false_iff.mpr h)⟩

private def identifier (bytes : ByteArray) (start : Nat) : Option Nat :=
  let stop := identifierEnd bytes start (bytes.size - start)
  if start < stop then some stop else none

private def primitive (byte : UInt8) : Bool :=
  "BCDFIJSZ".toUTF8.data.contains byte

structure Terminated (bytes : ByteArray) where
  semicolon : Nat
  atSemicolon : bytes[semicolon]? = some 59

private def terminate (bytes : ByteArray) (index : Nat) : Option (Terminated bytes) :=
  if h : bytes[index]? = some 59 then some ⟨index, h⟩ else none

private def typeVariable (bytes : ByteArray) (start : Nat) : Option (Terminated bytes) := do
  terminate bytes (← identifier bytes (start + 1))

private def typeArguments (bytes : ByteArray) (reference : Nat → Option Nat)
    (cursor : Nat) : Nat → Option Nat
  | 0 => none
  | fuel + 1 => do
    match bytes[cursor]? with
    | some 62 => return cursor + 1
    | some 42 => typeArguments bytes reference (cursor + 1) fuel
    | some byte =>
      let start := if byte == 43 || byte == 45 then cursor + 1 else cursor
      typeArguments bytes reference (← reference start) fuel
    | none => none

structure ClassExtent (bytes : ByteArray) where
  ending : Terminated bytes
  firstArguments : Option Nat

private def classSegments (bytes : ByteArray) (reference : Nat → Option Nat)
    (cursor : Nat) (inPackage : Bool) (firstArguments : Option Nat) :
    Nat → Option (ClassExtent bytes)
  | 0 => none
  | fuel + 1 => do
    let boundary ← identifier bytes cursor
    if bytes[boundary]? == some 47 then
      if inPackage then classSegments bytes reference (boundary + 1) true none fuel else none
    else
      let (ending, firstArguments) ←
        if bytes[boundary]? == some 60 then do
          let start := boundary + 1
          if bytes[start]? == some 62 then none else
            let ending ← typeArguments bytes reference start (bytes.size - start)
            pure (ending, firstArguments.or (some boundary))
        else pure (boundary, firstArguments)
      if bytes[ending]? == some 46 then
        classSegments bytes reference (ending + 1) false firstArguments fuel
      else
        return ⟨← terminate bytes ending, firstArguments⟩

def referenceEnd (bytes : ByteArray) (start : Nat) : Nat → Option Nat
  | 0 => none
  | room + 1 => do
    match bytes[start]? with
    | some 76 =>
      let extent ← classSegments bytes (fun next => referenceEnd bytes next room)
        (start + 1) true none (bytes.size - start)
      return extent.ending.semicolon + 1
    | some 84 => return (← typeVariable bytes start).semicolon + 1
    | some 91 =>
      if room == 0 then none
      else if (bytes[start + 1]?).any primitive then some (start + 2)
      else referenceEnd bytes (start + 1) room
    | _ => none

theorem referenceEnd_depth_exhausted (bytes : ByteArray) (start : Nat) :
    referenceEnd bytes start 0 = none := rfl

theorem referenceEnd_typeVariable_terminated (bytes : ByteArray) (start stop : Nat)
    (hLead : bytes[start]? = some 84) (h : referenceEnd bytes start (room + 1) = some stop) :
    bytes[stop - 1]? = some 59 := by
  simp only [referenceEnd, hLead] at h
  cases hType : typeVariable bytes start with
  | none => simp [hType] at h
  | some t =>
    simp [hType] at h
    rw [← h, Nat.add_sub_cancel]
    exact t.atSemicolon

theorem referenceEnd_class_terminated (bytes : ByteArray) (start stop room : Nat)
    (hLead : bytes[start]? = some 76) (h : referenceEnd bytes start (room + 1) = some stop) :
    bytes[stop - 1]? = some 59 := by
  simp only [referenceEnd, hLead] at h
  cases hClass : classSegments bytes (fun next => referenceEnd bytes next room)
      (start + 1) true none (bytes.size - start) with
  | none => simp [hClass] at h
  | some extent =>
    simp [hClass] at h
    rw [← h, Nat.add_sub_cancel]
    exact extent.ending.atSemicolon

theorem referenceEnd_primitive_array (bytes : ByteArray) (start room : Nat)
    (hLead : bytes[start]? = some 91) (hElement : (bytes[start + 1]?).any primitive = true) :
    referenceEnd bytes start (room + 2) = some (start + 2) := by
  simp [referenceEnd, hLead, hElement]

theorem referenceEnd_primitive_rejected (bytes : ByteArray) (start room : Nat) (byte : UInt8)
    (hByte : bytes[start]? = some byte) (hPrimitive : primitive byte = true) :
    referenceEnd bytes start (room + 1) = none := by
  simp only [referenceEnd, hByte]
  have hClass : primitive (76 : UInt8) = false := by decide +kernel
  have hVariable : primitive (84 : UInt8) = false := by decide +kernel
  have hArray : primitive (91 : UInt8) = false := by decide +kernel
  split <;> simp_all

inductive Part where
  | parameter (start stop : Nat)
  | bound (start stop : Nat)
  | supertype (start stop : Nat) (firstArguments : Option Nat)
  deriving DecidableEq, Repr

private def appendBound (bytes : ByteArray) (start : Nat) (parts : Array Part) :
    Option (Nat × Array Part) := do
  let stop ← referenceEnd bytes start maxDepth
  return (stop, parts.push (.bound start stop))

private def interfaceBounds (bytes : ByteArray) (cursor : Nat) (parts : Array Part) :
    Nat → Option (Nat × Array Part)
  | 0 => none
  | fuel + 1 => do
    if bytes[cursor]? == some 58 then
      let (next, parts) ← appendBound bytes (cursor + 1) parts
      interfaceBounds bytes next parts fuel
    else return (cursor, parts)

theorem interfaceBounds_preserve_order (bytes : ByteArray) (cursor stop fuel : Nat) (parts : Array Part)
    (hColon : bytes[cursor]? = some 58)
    (hBound : referenceEnd bytes (cursor + 1) maxDepth = some stop) :
    interfaceBounds bytes cursor parts (fuel + 1) =
      interfaceBounds bytes stop (parts.push (.bound (cursor + 1) stop)) fuel := by
  simp [interfaceBounds, appendBound, hColon, hBound]

private def beginsClassBound (bytes : ByteArray) (start : Nat) : Bool :=
  match bytes[start]? with
  | some 91 => true
  | some 76 | some 84 =>
    let nameEnd := identifierEnd bytes start (bytes.size - start)
    bytes[nameEnd]? != some 58
  | _ => false

private def parameters (bytes : ByteArray) (cursor : Nat) (parts : Array Part) :
    Nat → Option (Nat × Array Part)
  | 0 => none
  | fuel + 1 => do
    let stop ← identifier bytes cursor
    if bytes[stop]? != some 58 then none else
      let parts := parts.push (.parameter cursor stop)
      let afterColon := stop + 1
      let (next, parts) ←
        if beginsClassBound bytes afterColon then appendBound bytes afterColon parts
        else pure (afterColon, parts)
      let (next, parts) ← interfaceBounds bytes next parts (bytes.size - next + 1)
      if bytes[next]? == some 62 then return (next + 1, parts)
      else parameters bytes next parts fuel

structure Scanned (bytes : ByteArray) where
  parts : Array Part
  atEnd : bytes[bytes.size - 1]? = some 59

private def supertypes (bytes : ByteArray) (cursor : Nat) (parts : Array Part) :
    Nat → Option (Scanned bytes)
  | 0 => none
  | fuel + 1 => do
    if bytes[cursor]? != some 76 then none else
      let extent ← classSegments bytes (fun start => referenceEnd bytes start (maxDepth - 1))
        (cursor + 1) true none (bytes.size - cursor)
      let last := extent.ending.semicolon
      let next := last + 1
      let parts := parts.push (.supertype cursor next extent.firstArguments)
      if h : next = bytes.size then
        have hl : bytes.size - 1 = last := by omega
        return ⟨parts, hl ▸ extent.ending.atSemicolon⟩
      else supertypes bytes next parts fuel

def scan (bytes : ByteArray) : Option (Scanned bytes) := do
  let (cursor, parts) ←
    if bytes[0]? == some 60 then parameters bytes 1 #[] bytes.size
    else pure (0, #[])
  supertypes bytes cursor parts (bytes.size - cursor)

theorem rejectsUnterminatedSignature (bytes : ByteArray)
    (h : bytes[bytes.size - 1]? ≠ some 59) : scan bytes = none := by
  cases hs : scan bytes with
  | none => rfl
  | some result => exact (h result.atEnd).elim

private def parts (signature : String) : Option (Array Part) :=
  (scan signature.toUTF8).map Scanned.parts

theorem orderedClassAndInterfaceBounds :
    parts "<T:LA;:LB;U::LC;>LD<TT;>;LE<TU;>;" =
      some #[.parameter 1 2, .bound 3 6, .bound 7 10, .parameter 10 11, .bound 13 16,
        .supertype 17 25 (some 19), .supertype 25 33 (some 27)] := by decide +kernel

theorem unicodeIdentifierAndWildcardArray :
    parts "<型:>L包<+[I-[[J*>;" =
      some #[.parameter 1 4, .supertype 6 21 (some 10)] := by decide +kernel

theorem unclosedTypeArgumentsRejected :
    parts "LFoo<Ljava/lang/String;" = none := by decide +kernel

theorem primitiveWildcardRejected :
    parts "LFoo<+I>;" = none := by decide +kernel

end ParserProofs.JVMClassSignature
