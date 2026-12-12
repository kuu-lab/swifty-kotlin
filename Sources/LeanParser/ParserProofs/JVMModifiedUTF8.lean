namespace ParserProofs.JVMModifiedUTF8

def maxByteCount : Nat := 65535

def encodeUnit (unit : UInt16) : List UInt8 :=
  let n := unit.toNat
  if 0 < n ∧ n < 128 then
    [UInt8.ofNat n]
  else if n < 2048 then
    [UInt8.ofNat (192 + n / 64), UInt8.ofNat (128 + n % 64)]
  else
    [UInt8.ofNat (224 + n / 4096), UInt8.ofNat (128 + n / 64 % 64), UInt8.ofNat (128 + n % 64)]

def encode (units : List UInt16) : List UInt8 :=
  units.flatMap encodeUnit

def encodeClassfile (units : List UInt16) : Option (List UInt8) :=
  let bytes := encode units
  if bytes.length ≤ maxByteCount then some bytes else none

private def continuation (byte : UInt8) : Prop :=
  128 ≤ byte.toNat ∧ byte.toNat < 192

private instance (byte : UInt8) : Decidable (continuation byte) :=
  inferInstanceAs (Decidable (_ ∧ _))

private inductive Lead
  | ascii | two | three | invalid

private def lead (byte : UInt8) : Lead :=
  let n := byte.toNat
  if 0 < n ∧ n < 128 then .ascii
  else if 192 ≤ n ∧ n < 224 then .two
  else if 224 ≤ n ∧ n < 240 then .three
  else .invalid

-- The error is the number of bytes the old reader consumed before rejecting the entry.
-- Preserve its acceptance of overlong two- and three-byte sequences.
def decodeFrom (bytes : List UInt8) (offset : Nat) (units : List UInt16) :
    Except Nat (List UInt16) :=
  match bytes with
  | [] => .ok units.reverse
  | first :: tail =>
    match lead first with
    | .ascii =>
      decodeFrom tail (offset + 1) (UInt16.ofNat first.toNat :: units)
    | .two =>
      match tail with
      | second :: rest =>
        if continuation second then
          let unit := (first.toNat - 192) * 64 + (second.toNat - 128)
          decodeFrom rest (offset + 2) (UInt16.ofNat unit :: units)
        else .error (offset + 2)
      | [] => .error (offset + 1)
    | .three =>
      match tail with
      | second :: third :: rest =>
        if continuation second ∧ continuation third then
          let unit := (first.toNat - 224) * 4096 + (second.toNat - 128) * 64 + (third.toNat - 128)
          decodeFrom rest (offset + 3) (UInt16.ofNat unit :: units)
        else .error (offset + 3)
      | _ => .error (offset + 1)
    | .invalid => .error (offset + 1)
termination_by bytes.length

def decode (bytes : List UInt8) : Except Nat (List UInt16) :=
  decodeFrom bytes 0 []

private theorem decodeEncodedUnit (unit : UInt16) (rest : List UInt8)
    (offset : Nat) (units : List UInt16) :
    decodeFrom (encodeUnit unit ++ rest) offset units =
      decodeFrom rest (offset + (encodeUnit unit).length) (unit :: units) := by
  have upper : unit.toNat < 65536 := UInt16.toNat_lt unit
  unfold encodeUnit
  dsimp only
  split
  · simp only [List.cons_append, List.nil_append, List.length_cons, List.length_nil]
    rw [decodeFrom.eq_def]
    have hlead : lead (UInt8.ofNat unit.toNat) = .ascii := by grind [lead]
    simp only [hlead]
    congr 2
    apply UInt16.toNat_inj.mp
    grind
  · split
    · simp only [List.cons_append, List.nil_append, List.length_cons, List.length_nil]
      rw [decodeFrom.eq_def]
      dsimp only
      have hlead : lead (UInt8.ofNat (192 + unit.toNat / 64)) = .two := by grind [lead]
      have hcont : continuation (UInt8.ofNat (128 + unit.toNat % 64)) := by grind [continuation]
      rw [hlead]
      simp only [hcont, ↓reduceIte]
      have harg : UInt16.ofNat (((UInt8.ofNat (192 + unit.toNat / 64)).toNat - 192) * 64 +
          ((UInt8.ofNat (128 + unit.toNat % 64)).toNat - 128)) = unit :=
        UInt16.toNat_inj.mp (by grind)
      grind
    · simp only [List.cons_append, List.nil_append, List.length_cons, List.length_nil]
      rw [decodeFrom.eq_def]
      dsimp only
      have hlead : lead (UInt8.ofNat (224 + unit.toNat / 4096)) = .three := by grind [lead]
      have hcont₁ : continuation (UInt8.ofNat (128 + unit.toNat / 64 % 64)) := by grind [continuation]
      have hcont₂ : continuation (UInt8.ofNat (128 + unit.toNat % 64)) := by grind [continuation]
      rw [hlead]
      simp only [hcont₁, hcont₂, and_self, ↓reduceIte]
      have harg : UInt16.ofNat (((UInt8.ofNat (224 + unit.toNat / 4096)).toNat - 224) * 4096 +
          ((UInt8.ofNat (128 + unit.toNat / 64 % 64)).toNat - 128) * 64 +
          ((UInt8.ofNat (128 + unit.toNat % 64)).toNat - 128)) = unit :=
        UInt16.toNat_inj.mp (by grind)
      grind

private theorem decodeEncodedFrom (input units : List UInt16) (offset : Nat) :
    decodeFrom (encode input) offset units = .ok (units.reverse ++ input) := by
  induction input generalizing units offset with
  | nil => rw [encode, List.flatMap_nil, decodeFrom.eq_1, List.append_nil]
  | cons first rest ih =>
    rw [encode, List.flatMap_cons, decodeEncodedUnit, ← encode, ih]
    simp [List.reverse_cons, List.append_assoc]

theorem decodeEncode (units : List UInt16) : decode (encode units) = .ok units := by
  simpa [decode] using decodeEncodedFrom units [] 0

theorem nulBytes : encodeUnit 0 = [0xC0, 0x80] := by decide

theorem supplementaryWidth (high low : UInt16)
    (h : 0xD800 ≤ high.toNat ∧ high.toNat < 0xDC00)
    (l : 0xDC00 ≤ low.toNat ∧ low.toNat < 0xE000) :
    (encode [high, low]).length = 6 := by
  grind [encode, encodeUnit]

theorem byteCountBounds (units : List UInt16) :
    units.length ≤ (encode units).length ∧ (encode units).length ≤ 3 * units.length := by
  induction units <;> grind [encode, encodeUnit]

theorem classfilePayload (units : List UInt16) (bytes : List UInt8) :
    encodeClassfile units = some bytes ↔ bytes = encode units ∧ bytes.length ≤ maxByteCount := by
  grind [encodeClassfile]

theorem classfileLengthField (units : List UInt16) (bytes : List UInt8)
    (h : encodeClassfile units = some bytes) :
    (UInt16.ofNat bytes.length).toNat = bytes.length := by
  have fits := ((classfilePayload units bytes).mp h).2
  exact UInt16.toNat_ofNat_of_lt' (by simpa [maxByteCount, UInt16.size] using Nat.lt_succ_of_le fits)

theorem classfileLengthRejected (units : List UInt16) :
    encodeClassfile units = none ↔ maxByteCount < (encode units).length := by
  grind [encodeClassfile]

theorem tooManyUnits (units : List UInt16) (h : maxByteCount < units.length) :
    encodeClassfile units = none := by
  rw [classfileLengthRejected]
  exact Nat.lt_of_lt_of_le h (byteCountBounds units).1

end ParserProofs.JVMModifiedUTF8
