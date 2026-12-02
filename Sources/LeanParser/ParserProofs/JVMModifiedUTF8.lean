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
  · rename_i ascii
    simp only [List.cons_append, List.nil_append, List.length_cons, List.length_nil]
    rw [decodeFrom.eq_def]
    simp [lead, UInt8.toNat_ofNat', Nat.mod_eq_of_lt (show unit.toNat < 256 by omega), ascii]
  · rename_i nonAscii
    split
    · rename_i two
      have leadValue : (192 + unit.toNat / 64) % 256 = 192 + unit.toNat / 64 := by omega
      have next : (128 + unit.toNat % 64) % 256 = 128 + unit.toNat % 64 := by omega
      have twoByteLead : 192 ≤ 192 + unit.toNat / 64 ∧ 192 + unit.toNat / 64 < 224 := by omega
      have notASCII : ¬ (0 < 192 + unit.toNat / 64 ∧ 192 + unit.toNat / 64 < 128) := by omega
      have cont : 128 ≤ 128 + unit.toNat % 64 ∧ 128 + unit.toNat % 64 < 192 := by omega
      have value : (192 + unit.toNat / 64 - 192) * 64 + (128 + unit.toNat % 64 - 128) =
          unit.toNat := by omega
      simp only [List.cons_append, List.nil_append, List.length_cons, List.length_nil]
      rw [decodeFrom.eq_def]
      simp [lead, UInt8.toNat_ofNat', leadValue, next, twoByteLead, notASCII, continuation, cont, value]
    · rename_i three
      have leadValue : (224 + unit.toNat / 4096) % 256 = 224 + unit.toNat / 4096 := by omega
      have middle : (128 + unit.toNat / 64 % 64) % 256 = 128 + unit.toNat / 64 % 64 := by omega
      have last : (128 + unit.toNat % 64) % 256 = 128 + unit.toNat % 64 := by omega
      have threeByteLead : 224 ≤ 224 + unit.toNat / 4096 ∧ 224 + unit.toNat / 4096 < 240 := by omega
      have notTwo : ¬ (192 ≤ 224 + unit.toNat / 4096 ∧ 224 + unit.toNat / 4096 < 224) := by omega
      have notASCII : ¬ (0 < 224 + unit.toNat / 4096 ∧ 224 + unit.toNat / 4096 < 128) := by omega
      have cont₁ : 128 ≤ 128 + unit.toNat / 64 % 64 ∧ 128 + unit.toNat / 64 % 64 < 192 := by omega
      have cont₂ : 128 ≤ 128 + unit.toNat % 64 ∧ 128 + unit.toNat % 64 < 192 := by omega
      have value : (224 + unit.toNat / 4096 - 224) * 4096 +
          (128 + unit.toNat / 64 % 64 - 128) * 64 + (128 + unit.toNat % 64 - 128) =
          unit.toNat := by omega
      simp only [List.cons_append, List.nil_append, List.length_cons, List.length_nil]
      rw [decodeFrom.eq_def]
      simp [lead, UInt8.toNat_ofNat', leadValue, middle, last, threeByteLead, notTwo, notASCII,
        continuation, cont₁, cont₂, value]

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
  have highWide : ¬ high.toNat < 2048 := by omega
  have lowWide : ¬ low.toNat < 2048 := by omega
  have highASCII : ¬ (0 < high.toNat ∧ high.toNat < 128) := by omega
  have lowASCII : ¬ (0 < low.toNat ∧ low.toNat < 128) := by omega
  simp [encode, encodeUnit, highWide, lowWide, highASCII, lowASCII]

theorem byteCountBounds (units : List UInt16) :
    units.length ≤ (encode units).length ∧ (encode units).length ≤ 3 * units.length := by
  induction units with
  | nil => simp [encode]
  | cons first rest ih =>
    simp only [encode, List.flatMap_cons, List.length_append, List.length_cons] at *
    have width : 1 ≤ (encodeUnit first).length ∧ (encodeUnit first).length ≤ 3 := by
      by_cases ascii : 0 < first.toNat ∧ first.toNat < 128 <;>
        by_cases two : first.toNat < 2048 <;> simp [encodeUnit, ascii, two]
    omega

theorem classfilePayload (units : List UInt16) (bytes : List UInt8) :
    encodeClassfile units = some bytes ↔ bytes = encode units ∧ bytes.length ≤ maxByteCount := by
  by_cases fits : (encode units).length ≤ maxByteCount
  · simp [encodeClassfile, fits, eq_comm (a := encode units)]
    exact fun h => h ▸ fits
  · simp [encodeClassfile, fits]
    intro h
    rw [h]
    omega

theorem classfileLengthField (units : List UInt16) (bytes : List UInt8)
    (h : encodeClassfile units = some bytes) :
    (UInt16.ofNat bytes.length).toNat = bytes.length := by
  have fits := ((classfilePayload units bytes).mp h).2
  exact UInt16.toNat_ofNat_of_lt' (by simpa [maxByteCount, UInt16.size] using Nat.lt_succ_of_le fits)

theorem classfileLengthRejected (units : List UInt16) :
    encodeClassfile units = none ↔ maxByteCount < (encode units).length := by
  by_cases fits : (encode units).length ≤ maxByteCount <;> simp [encodeClassfile, fits] <;> omega

theorem tooManyUnits (units : List UInt16) (h : maxByteCount < units.length) :
    encodeClassfile units = none := by
  rw [classfileLengthRejected]
  exact Nat.lt_of_lt_of_le h (byteCountBounds units).1

end ParserProofs.JVMModifiedUTF8
