namespace ParserProofs.MetadataConstBase64

private def pad : UInt8 := 61

private def alphabet (n : UInt8) : UInt8 :=
  if n < 26 then n + 65
  else if n < 52 then n + 71
  else if n < 62 then n - 4
  else if n = 62 then 43 else 47

private def sextet (byte : UInt8) : Option UInt8 :=
  if 65 ≤ byte ∧ byte ≤ 90 then some (byte - 65)
  else if 97 ≤ byte ∧ byte ≤ 122 then some (byte - 71)
  else if 48 ≤ byte ∧ byte ≤ 57 then some (byte + 4)
  else if byte = 43 then some 62
  else if byte = 47 then some 63
  else none

private def first (a : UInt8) : UInt8 := a >>> 2
private def second (a b : UInt8) : UInt8 := ((a &&& 3) <<< 4) ||| (b >>> 4)
private def third (b c : UInt8) : UInt8 := ((b &&& 15) <<< 2) ||| (c >>> 6)
private def fourth (c : UInt8) : UInt8 := c &&& 63

private def byte1 (a b : UInt8) : UInt8 := (a <<< 2) ||| (b >>> 4)
private def byte2 (b c : UInt8) : UInt8 := (b <<< 4) ||| (c >>> 2)
private def byte3 (c d : UInt8) : UInt8 := (c <<< 6) ||| d

private def encodeLoop : List UInt8 → List UInt8 → List UInt8
  | a :: b :: c :: rest, acc =>
    encodeLoop rest (alphabet (fourth c) :: alphabet (third b c) ::
      alphabet (second a b) :: alphabet (first a) :: acc)
  | [a, b], acc =>
    (pad :: alphabet (third b 0) :: alphabet (second a b) :: alphabet (first a) :: acc).reverse
  | [a], acc =>
    (pad :: pad :: alphabet (second a 0) :: alphabet (first a) :: acc).reverse
  | [], acc => acc.reverse

def encode (bytes : List UInt8) : List UInt8 := encodeLoop bytes []

-- The legacy decoder accepts surplus trailing padding and ignores unused sextet bits.
private def decodeLoop : List UInt8 → List UInt8 → Option (List UInt8)
  | [], acc => some acc.reverse
  | input@(a :: rest), acc =>
    if a == pad then
      if rest.all (· == pad) then
        if acc.isEmpty then
          if input.length ≥ 4 then some [0] else none
        else some acc.reverse
      else none
    else
      match rest with
      | b :: c :: d :: tail => do
        let x ← sextet a
        let y ← sextet b
        let acc := byte1 x y :: acc
        if c == pad || d == pad then
          if !(tail.all (· == pad)) then none else do
            let z ← if c == pad then some 0 else sextet c
            let acc := if c == pad then acc else byte2 y z :: acc
            let acc ← if d == pad then some acc else (sextet d).map (fun t => byte3 z t :: acc)
            pure acc.reverse
        else
          let z ← sextet c
          let t ← sextet d
          decodeLoop tail (byte3 z t :: byte2 y z :: acc)
      | _ => none

def decode (payload : List UInt8) : Option (List UInt8) := decodeLoop payload []

private theorem sextet_alphabet (n : UInt8) (h : n < 64) : sextet (alphabet n) = some n := by
  grind (splits := 16) [alphabet, sextet]

private theorem alphabet_ne_pad (n : UInt8) : (alphabet n == pad) = false := by
  grind [alphabet, pad]

private theorem or_lt_64 {x y : UInt8} (hx : x < 64) (hy : y < 64) : (x ||| y) < 64 := by
  change (x ||| y).toNat < 64
  rw [UInt8.toNat_or]
  exact Nat.or_lt_two_pow (show x.toNat < 2 ^ 6 from hx) (show y.toNat < 2 ^ 6 from hy)

private theorem sextet_first (a : UInt8) : sextet (alphabet (first a)) = some (first a) :=
  sextet_alphabet _ (by
    change (a >>> 2).toNat < 64
    have := a.toNat_lt
    simp [UInt8.toNat_shiftRight, Nat.shiftRight_eq_div_pow]
    omega)

private theorem sextet_second (a b : UInt8) : sextet (alphabet (second a b)) = some (second a b) :=
  sextet_alphabet _ (by
    unfold second
    apply or_lt_64
    · change (((a &&& 3) <<< 4)).toNat < 64
      have h3 : (a.toNat &&& 3) ≤ 3 := Nat.and_le_right
      simp [UInt8.toNat_shiftLeft, UInt8.toNat_and, Nat.shiftLeft_eq]
      omega
    · change (b >>> 4).toNat < 64
      have := b.toNat_lt
      simp [UInt8.toNat_shiftRight, Nat.shiftRight_eq_div_pow]
      omega)

private theorem sextet_third (b c : UInt8) : sextet (alphabet (third b c)) = some (third b c) :=
  sextet_alphabet _ (by
    unfold third
    apply or_lt_64
    · change (((b &&& 15) <<< 2)).toNat < 64
      have h15 : (b.toNat &&& 15) ≤ 15 := Nat.and_le_right
      simp [UInt8.toNat_shiftLeft, UInt8.toNat_and, Nat.shiftLeft_eq]
      omega
    · change (c >>> 6).toNat < 64
      have := c.toNat_lt
      simp [UInt8.toNat_shiftRight, Nat.shiftRight_eq_div_pow]
      omega)

private theorem sextet_fourth (c : UInt8) : sextet (alphabet (fourth c)) = some (fourth c) :=
  sextet_alphabet _ (by
    change (c &&& 63).toNat < 64
    have h63 : (c.toNat &&& 63) ≤ 63 := Nat.and_le_right
    simp [UInt8.toNat_and]
    omega)

private theorem mask3_u8_fin : ∀ j : Fin 8, (3#8).getLsbD j.val = decide (j.val < 2) := by decide
private theorem mask15_u8_fin : ∀ j : Fin 8, (15#8).getLsbD j.val = decide (j.val < 4) := by decide
private theorem mask63_u8_fin : ∀ j : Fin 8, (63#8)[j.val] = decide (j.val < 6) := by decide

private theorem mask3_u8 (i : Nat) : (3#8).getLsbD i = decide (i < 2) := by
  by_cases h : i < 8
  · exact mask3_u8_fin ⟨i, h⟩
  · have hge : 8 ≤ i := by omega
    simp [BitVec.getLsbD_of_ge _ _ hge]
    omega

private theorem mask15_u8 (i : Nat) : (15#8).getLsbD i = decide (i < 4) := by
  by_cases h : i < 8
  · exact mask15_u8_fin ⟨i, h⟩
  · have hge : 8 ≤ i := by omega
    simp [BitVec.getLsbD_of_ge _ _ hge]
    omega

private theorem mask63_u8 (i : Nat) (hi : i < 8) : (63#8)[i] = decide (i < 6) :=
  mask63_u8_fin ⟨i, hi⟩

private theorem byte1_roundTrip (a b : UInt8) : byte1 (first a) (second a b) = a := by
  apply UInt8.eq_of_toBitVec_eq
  ext i hi
  simp [byte1, first, second, mask3_u8]
  grind

private theorem byte2_roundTrip (a b c : UInt8) : byte2 (second a b) (third b c) = b := by
  apply UInt8.eq_of_toBitVec_eq
  ext i hi
  simp [byte2, second, third, mask15_u8]
  grind

private theorem byte3_roundTrip (b c : UInt8) : byte3 (third b c) (fourth c) = c := by
  apply UInt8.eq_of_toBitVec_eq
  ext i hi
  simp [byte3, third, fourth, mask63_u8]
  grind

private theorem encodeLoop_acc (bytes acc : List UInt8) :
    encodeLoop bytes acc = acc.reverse ++ encodeLoop bytes [] := by
  match bytes with
  | [] => simp [encodeLoop]
  | [a] => simp [encodeLoop, List.reverse_cons, List.append_assoc]
  | [a, b] => simp [encodeLoop, List.reverse_cons, List.append_assoc]
  | a :: b :: c :: tail =>
    simp only [encodeLoop]
    rw [encodeLoop_acc tail (_ :: _ :: _ :: _ :: acc), encodeLoop_acc tail [_, _, _, _]]
    simp [List.reverse_cons, List.append_assoc]

private theorem decodeLoop_encode (bytes acc : List UInt8) :
    decodeLoop (encode bytes) acc = some (acc.reverse ++ bytes) := by
  match bytes with
  | [] => simp [encode, encodeLoop, decodeLoop]
  | [a] =>
    simp [encode, encodeLoop, decodeLoop, List.reverse_cons, alphabet_ne_pad,
      sextet_first, sextet_second, byte1_roundTrip]
  | [a, b] =>
    simp [encode, encodeLoop, decodeLoop, List.reverse_cons, alphabet_ne_pad,
      sextet_first, sextet_second, sextet_third, byte1_roundTrip, byte2_roundTrip, List.append_assoc]
  | a :: b :: c :: tail =>
    simp only [encode, encodeLoop]
    rw [encodeLoop_acc]
    change decodeLoop (alphabet (first a) :: alphabet (second a b) :: alphabet (third b c) ::
      alphabet (fourth c) :: encode tail) acc = _
    rw [decodeLoop]
    simp only [alphabet_ne_pad, Bool.false_or, Bool.false_eq_true, ite_false, sextet_first,
      sextet_second, sextet_third, sextet_fourth]
    change decodeLoop (encode tail) (byte3 (third b c) (fourth c) ::
      byte2 (second a b) (third b c) :: byte1 (first a) (second a b) :: acc) = _
    rw [byte1_roundTrip, byte2_roundTrip, byte3_roundTrip, decodeLoop_encode tail]
    simp [List.reverse_cons, List.append_assoc]

theorem decode_encode (bytes : List UInt8) : decode (encode bytes) = some bytes := by
  simpa [decode] using decodeLoop_encode bytes []

end ParserProofs.MetadataConstBase64
