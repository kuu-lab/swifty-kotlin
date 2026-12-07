import Std.Tactic.BVDecide

namespace ParserProofs.FileFingerprintSHA256

structure State where
  a : UInt32
  b : UInt32
  c : UInt32
  d : UInt32
  e : UInt32
  f : UInt32
  g : UInt32
  h : UInt32
  deriving Inhabited

private def initial : State :=
  ⟨0x6A09E667, 0xBB67AE85, 0x3C6EF372, 0xA54FF53A,
   0x510E527F, 0x9B05688C, 0x1F83D9AB, 0x5BE0CD19⟩

@[inline] private def rotr (x n : UInt32) : UInt32 :=
  (x >>> n) ||| (x <<< (32 - n))

@[inline] private def smallSigma0 (x : UInt32) : UInt32 :=
  rotr x 7 ^^^ rotr x 18 ^^^ (x >>> 3)

@[inline] private def smallSigma1 (x : UInt32) : UInt32 :=
  rotr x 17 ^^^ rotr x 19 ^^^ (x >>> 10)

@[inline] private def bigSigma0 (x : UInt32) : UInt32 :=
  rotr x 2 ^^^ rotr x 13 ^^^ rotr x 22

@[inline] private def bigSigma1 (x : UInt32) : UInt32 :=
  rotr x 6 ^^^ rotr x 11 ^^^ rotr x 25

@[inline] private def choose (x y z : UInt32) : UInt32 :=
  (x &&& y) ^^^ (~~~x &&& z)

@[inline] private def majority (x y z : UInt32) : UInt32 :=
  (x &&& y) ^^^ (x &&& z) ^^^ (y &&& z)

@[inline] private def scheduleWord (w16 w15 w7 w2 : UInt32) : UInt32 :=
  w16 + smallSigma0 w15 + w7 + smallSigma1 w2

private def schedulePrefix (readWord : Fin 16 → UInt32) (steps : Nat) :
    Vector UInt32 (16 + steps) :=
  Nat.rec (motive := fun i => Vector UInt32 (16 + i)) (Vector.ofFn readWord)
    (fun i words => words.push (scheduleWord words[i] words[i + 1] words[i + 9] words[i + 14])) steps

private def schedule (readWord : Fin 16 → UInt32) : Vector UInt32 64 :=
  schedulePrefix readWord 48

private def constants : Vector UInt32 64 := #v[
  0x428A2F98, 0x71374491, 0xB5C0FBCF, 0xE9B5DBA5, 0x3956C25B, 0x59F111F1, 0x923F82A4, 0xAB1C5ED5,
  0xD807AA98, 0x12835B01, 0x243185BE, 0x550C7DC3, 0x72BE5D74, 0x80DEB1FE, 0x9BDC06A7, 0xC19BF174,
  0xE49B69C1, 0xEFBE4786, 0x0FC19DC6, 0x240CA1CC, 0x2DE92C6F, 0x4A7484AA, 0x5CB0A9DC, 0x76F988DA,
  0x983E5152, 0xA831C66D, 0xB00327C8, 0xBF597FC7, 0xC6E00BF3, 0xD5A79147, 0x06CA6351, 0x14292967,
  0x27B70A85, 0x2E1B2138, 0x4D2C6DFC, 0x53380D13, 0x650A7354, 0x766A0ABB, 0x81C2C92E, 0x92722C85,
  0xA2BFE8A1, 0xA81A664B, 0xC24B8B70, 0xC76C51A3, 0xD192E819, 0xD6990624, 0xF40E3585, 0x106AA070,
  0x19A4C116, 0x1E376C08, 0x2748774C, 0x34B0BCB5, 0x391C0CB3, 0x4ED8AA4A, 0x5B9CCA4F, 0x682E6FF3,
  0x748F82EE, 0x78A5636F, 0x84C87814, 0x8CC70208, 0x90BEFFFA, 0xA4506CEB, 0xBEF9A3F7, 0xC67178F2]

@[inline] private def step (s : State) (k w : UInt32) : State :=
  let t1 := s.h + bigSigma1 s.e + choose s.e s.f s.g + k + w
  let t2 := bigSigma0 s.a + majority s.a s.b s.c
  ⟨t1 + t2, s.a, s.b, s.c, s.d + t1, s.e, s.f, s.g⟩

-- Pass the working words as scalars so the hot loop can keep them in registers.
private def roundScan (words : @& Vector UInt32 64) (i fuel : Nat) (bound : i + fuel ≤ 64)
    (a b c d e f g h : UInt32) : State :=
  match fuel with
  | 0 => ⟨a, b, c, d, e, f, g, h⟩
  | fuel + 1 =>
    have hi : i < 64 := by omega
    let next := step ⟨a, b, c, d, e, f, g, h⟩ constants[i] words[i]
    roundScan words (i + 1) fuel (by omega) next.a next.b next.c next.d next.e next.f next.g next.h

private def rounds (s : State) (words : Vector UInt32 64) : State :=
  roundScan words 0 64 (by decide) s.a s.b s.c s.d s.e s.f s.g s.h

private def feedForward (s t : State) : State :=
  ⟨s.a + t.a, s.b + t.b, s.c + t.c, s.d + t.d, s.e + t.e, s.f + t.f, s.g + t.g, s.h + t.h⟩

@[inline] private def decodeWord (a b c d : UInt8) : UInt32 :=
  (a.toUInt32 <<< 24) ||| (b.toUInt32 <<< 16) ||| (c.toUInt32 <<< 8) ||| d.toUInt32

@[inline] private def readWordAt (readByte : Nat → UInt8) (offset : Nat) : UInt32 :=
  decodeWord (readByte offset) (readByte (offset + 1)) (readByte (offset + 2)) (readByte (offset + 3))

@[specialize] private def compress (s : State) (readWord : Fin 16 → UInt32) : State :=
  feedForward s (rounds s (schedule readWord))

private def paddedTailSize (remaining : Nat) : Nat := if remaining < 56 then 64 else 128

private def encodeLength (length : Nat) : UInt64 := UInt64.ofNat (length * 8)

@[inline] private def lengthByte (bits : UInt64) (index : Nat) : UInt8 :=
  (bits >>> UInt64.ofNat (8 * (7 - index))).toUInt8

@[inline] private def tailByte (readByte : Nat → UInt8) (length remaining offset : Nat) : UInt8 :=
  if offset < remaining then readByte (length - remaining + offset)
  else if offset == remaining then 0x80
  else
    let lengthStart := paddedTailSize remaining - 8
    if offset < lengthStart then 0 else lengthByte (encodeLength length) (offset - lengthStart)

@[inline] private def encodeWord (word : UInt32) : List UInt8 :=
  [(word >>> 24).toUInt8, (word >>> 16).toUInt8, (word >>> 8).toUInt8, word.toUInt8]

private def stateWords (s : State) : List UInt32 := [s.a, s.b, s.c, s.d, s.e, s.f, s.g, s.h]

private def digestBytes (s : State) : List UInt8 := (stateWords s).flatMap encodeWord

@[specialize] def digest (readWord : Nat → UInt32) (readByte : Nat → UInt8) (length : Nat) : ByteArray := Id.run do
  let remaining := length % 64
  let mut state := initial
  for block in [:length / 64] do
    state := compress state (fun i => readWord (block * 64 + i.val * 4))
  let readTail := tailByte readByte length remaining
  for block in [:paddedTailSize remaining / 64] do
    state := compress state (fun i => readWordAt readTail (block * 64 + i.val * 4))
  return (digestBytes state).foldl ByteArray.push (ByteArray.emptyWithCapacity 32)

theorem sigma_words (x : UInt32) :
    (smallSigma0 x).toBitVec = (x.toBitVec.rotateRight 7 ^^^ x.toBitVec.rotateRight 18 ^^^
      (x.toBitVec >>> (3 : Nat))) ∧
    (smallSigma1 x).toBitVec = (x.toBitVec.rotateRight 17 ^^^ x.toBitVec.rotateRight 19 ^^^
      (x.toBitVec >>> (10 : Nat))) ∧
    (bigSigma0 x).toBitVec = (x.toBitVec.rotateRight 2 ^^^ x.toBitVec.rotateRight 13 ^^^
      x.toBitVec.rotateRight 22) ∧
    (bigSigma1 x).toBitVec = (x.toBitVec.rotateRight 6 ^^^ x.toBitVec.rotateRight 11 ^^^
      x.toBitVec.rotateRight 25) := by
  refine ⟨?_, ?_, ?_, ?_⟩ <;>
    simp only [smallSigma0, smallSigma1, bigSigma0, bigSigma1, rotr,
      UInt32.toBitVec_xor, UInt32.toBitVec_or, UInt32.toBitVec_shiftRight,
      UInt32.toBitVec_shiftLeft, BitVec.rotateRight_def] <;> bv_decide

theorem boolean_words (x y z : UInt32) :
    (choose x y z).toBitVec = ((x.toBitVec &&& y.toBitVec) ||| (~~~x.toBitVec &&& z.toBitVec)) ∧
    (majority x y z).toBitVec =
      ((x.toBitVec &&& y.toBitVec) ||| (x.toBitVec &&& z.toBitVec) ||| (y.toBitVec &&& z.toBitVec)) := by
  constructor <;> simp only [choose, majority, UInt32.toBitVec_xor, UInt32.toBitVec_and,
    UInt32.toBitVec_not] <;> bv_decide

theorem schedule_word_mod32 (w16 w15 w7 w2 : UInt32) :
    (scheduleWord w16 w15 w7 w2).toNat =
      (w16.toNat + (smallSigma0 w15).toNat + w7.toNat + (smallSigma1 w2).toNat) % 2^32 := by
  simp only [scheduleWord, UInt32.toNat_add, Nat.mod_add_mod]

theorem schedule_expands (read : Fin 16 → UInt32) (i : Nat) :
    let words := schedulePrefix read i
    (schedulePrefix read (i + 1))[16 + i] =
      scheduleWord words[i] words[i + 1] words[i + 9] words[i + 14] := by
  exact Vector.getElem_push_eq

theorem schedule_keeps_prefix (read : Fin 16 → UInt32) (i j : Nat) (h : j < 16 + i) :
    (schedulePrefix read (i + 1))[j] = (schedulePrefix read i)[j] := by
  exact Vector.getElem_push_lt h

theorem schedule_initial_words (read : Fin 16 → UInt32) (i : Fin 16) :
    (schedulePrefix read 0)[i.val] = read i := by
  exact Vector.getElem_ofFn _

private def stepAt (words : Vector UInt32 64) (s : State) (i : Nat) : State :=
  step s constants[i]! words[i]!

private theorem roundScan_fold (words : Vector UInt32 64) (i fuel : Nat) (bound : i + fuel ≤ 64)
    (s : State) :
    roundScan words i fuel bound s.a s.b s.c s.d s.e s.f s.g s.h =
      (List.range' i fuel).foldl (stepAt words) s := by
  induction fuel generalizing i s with
  | zero => cases s; rfl
  | succ fuel ih =>
    have hi : i < 64 := by omega
    rw [roundScan, ih, List.range'_succ, List.foldl_cons]
    cases s
    simp [stepAt, getElem!_pos constants i hi, getElem!_pos words i hi]

theorem sixtyFourRounds (s : State) (words : Vector UInt32 64) :
    rounds s words = (List.range' 0 64).foldl (stepAt words) s :=
  roundScan_fold words 0 64 (by decide) s

theorem round_mod32 (s : State) (k w : UInt32) :
    let t1 := s.h.toNat + (bigSigma1 s.e).toNat + (choose s.e s.f s.g).toNat + k.toNat + w.toNat
    let t2 := (bigSigma0 s.a).toNat + (majority s.a s.b s.c).toNat
    (step s k w).a.toNat = (t1 + t2) % 2^32 ∧
    (step s k w).e.toNat = (s.d.toNat + t1) % 2^32 ∧
    (step s k w).b = s.a ∧ (step s k w).c = s.b ∧ (step s k w).d = s.c ∧
    (step s k w).f = s.e ∧ (step s k w).g = s.f ∧ (step s k w).h = s.g := by
  simp [step, Nat.mod_add_mod, Nat.add_mod_mod]

theorem feed_forward_mod32 (s t : State) :
    (stateWords (feedForward s t)).map UInt32.toNat =
      (stateWords s).zipWith (fun x y => (x.toNat + y.toNat) % 2^32) (stateWords t) := by
  simp [stateWords, feedForward]

theorem padding_layout (length : Nat) :
    let remaining := length % 64
    let tailSize := paddedTailSize remaining
    let zeros := tailSize - remaining - 9
    (tailSize = 64 ∨ tailSize = 128) ∧
    remaining + 1 + zeros + 8 = tailSize ∧
    (length + 1 + zeros) % 64 = 56 ∧ zeros < 64 := by
  dsimp [paddedTailSize]
  split <;> omega

theorem tailByte_message (read : Nat → UInt8) (length offset : Nat) (h : offset < length % 64) :
    tailByte read length (length % 64) offset = read (length - length % 64 + offset) := by
  simp [tailByte, h]

theorem tailByte_marker (read : Nat → UInt8) (length : Nat) :
    tailByte read length (length % 64) (length % 64) = 0x80 := by
  simp [tailByte]

theorem tailByte_zero (read : Nat → UInt8) (length offset : Nat)
    (afterMarker : length % 64 < offset)
    (beforeLength : offset < paddedTailSize (length % 64) - 8) :
    tailByte read length (length % 64) offset = 0 := by
  simp [tailByte, beforeLength, Nat.not_lt_of_ge (Nat.le_of_lt afterMarker), Nat.ne_of_gt afterMarker]

theorem tailByte_length (read : Nat → UInt8) (length : Nat) (i : Fin 8) :
    tailByte read length (length % 64) (paddedTailSize (length % 64) - 8 + i.val) =
      lengthByte (encodeLength length) i.val := by
  have h : length % 64 < paddedTailSize (length % 64) - 8 := by
    unfold paddedTailSize
    split <;> omega
  have afterMarker : length % 64 < paddedTailSize (length % 64) - 8 + i.val := by omega
  have atOrAfterLength : ¬paddedTailSize (length % 64) - 8 + i.val <
      paddedTailSize (length % 64) - 8 := by omega
  simp [tailByte, Nat.not_lt_of_ge (Nat.le_of_lt afterMarker), Nat.ne_of_gt afterMarker,
    atOrAfterLength, Nat.add_sub_cancel_left]

theorem length_word (length : Nat) : (encodeLength length).toNat = (length * 8) % 2^64 :=
  UInt64.toNat_ofNat'

theorem length_big_endian (bits : UInt64) :
    ((lengthByte bits 0).toBitVec ++ (lengthByte bits 1).toBitVec ++
      (lengthByte bits 2).toBitVec ++ (lengthByte bits 3).toBitVec ++
      (lengthByte bits 4).toBitVec ++ (lengthByte bits 5).toBitVec ++
      (lengthByte bits 6).toBitVec ++ (lengthByte bits 7).toBitVec) = bits.toBitVec := by
  simp only [lengthByte, UInt64.toBitVec_toUInt8, UInt64.toBitVec_shiftRight,
    UInt64.toBitVec_ofNat']
  bv_decide

theorem word_big_endian (word : UInt32) :
    (encodeWord word).map UInt8.toBitVec =
      [word.toBitVec.extractLsb' 24 8, word.toBitVec.extractLsb' 16 8,
       word.toBitVec.extractLsb' 8 8, word.toBitVec.extractLsb' 0 8] := by
  simp only [encodeWord, List.map_cons, List.map_nil, List.cons.injEq, UInt32.toBitVec_toUInt8,
    UInt32.toBitVec_shiftRight]
  exact ⟨by bv_decide, by bv_decide, by bv_decide, by bv_decide⟩

theorem digest_output_size (s : State) : (digestBytes s).length = 32 := by
  simp [digestBytes, stateWords, encodeWord]

end ParserProofs.FileFingerprintSHA256
