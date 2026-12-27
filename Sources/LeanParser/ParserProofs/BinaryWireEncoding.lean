import Init.Omega

section

set_option warningAsError true

namespace ParserProofs.LEB128

def encodeUnsigned : Nat → List Nat
  | n =>
    if n < 128 then [n]
    else (n % 128 + 128) :: encodeUnsigned (n / 128)
termination_by n => n
decreasing_by
  simp_wf
  exact Nat.div_lt_self (by omega) (by decide)

def decodeUnsigned : List Nat → Nat
  | [] => 0
  | byte :: rest =>
    if 128 ≤ byte then byte % 128 + 128 * decodeUnsigned rest
    else byte

theorem decodeUnsigned_encodeUnsigned (n : Nat) : decodeUnsigned (encodeUnsigned n) = n := by
  induction n using encodeUnsigned.induct with
  | case1 n copy small =>
    rw [encodeUnsigned.eq_1, ite_eq_left small]
    simp [decodeUnsigned]
    omega
  | case2 n copy large ih =>
    rw [encodeUnsigned.eq_1, ite_eq_right large]
    simp [decodeUnsigned]
    rw [ih]
    omega

def CanonicalUnsigned : List Nat → Prop
  | [] => False
  | byte :: rest =>
    byte < 256 ∧
      if 128 ≤ byte then
        rest ≠ [] ∧ decodeUnsigned rest ≠ 0 ∧ CanonicalUnsigned rest
      else
        rest = []

theorem encodeUnsigned_ne_nil (n : Nat) : encodeUnsigned n ≠ [] := by
  induction n using encodeUnsigned.induct with
  | case1 n copy small =>
    rw [encodeUnsigned.eq_1, ite_eq_left small]
    simp
  | case2 n copy large ih =>
    rw [encodeUnsigned.eq_1, ite_eq_right large]
    simp

theorem encodeUnsigned_canonical (n : Nat) : CanonicalUnsigned (encodeUnsigned n) := by
  induction n using encodeUnsigned.induct with
  | case1 n copy small =>
    rw [encodeUnsigned.eq_1, ite_eq_left small]
    simp [CanonicalUnsigned]
    omega
  | case2 n copy large ih =>
    rw [encodeUnsigned.eq_1, ite_eq_right large]
    simp [CanonicalUnsigned]
    refine ⟨by omega, encodeUnsigned_ne_nil (n / 128), ?_, ih⟩
    rw [decodeUnsigned_encodeUnsigned]
    omega

def unsignedMagnitude : Nat → Nat
  | 0 => 128
  | k + 1 => 128 * unsignedMagnitude k

theorem unsignedMagnitude_pos (k : Nat) : 0 < unsignedMagnitude k := by
  induction k with
  | zero => simp [unsignedMagnitude]
  | succ k ih =>
    simp [unsignedMagnitude]
    omega

theorem encodeUnsigned_length_bounded (k n : Nat)
    (upper : n < unsignedMagnitude k) :
    (encodeUnsigned n).length ≤ k + 1 := by
  revert n
  induction k with
  | zero =>
    intro n upper
    induction n using encodeUnsigned.induct with
    | case1 n copy small =>
      rw [encodeUnsigned.eq_1, ite_eq_left small]
      simp
    | case2 n copy large ih =>
      simp [unsignedMagnitude] at upper
      omega
  | succ k outerIH =>
    intro n upper
    induction n using encodeUnsigned.induct with
    | case1 n copy small =>
      rw [encodeUnsigned.eq_1, ite_eq_left small]
      simp
    | case2 n copy large ih =>
      rw [encodeUnsigned.eq_1, ite_eq_right large]
      simp
      have nextUpper : n / 128 < unsignedMagnitude k := by
        simp [unsignedMagnitude] at upper
        omega
      exact outerIH (n / 128) nextUpper

theorem encodeUnsigned_uint64_length_le_ten (n : Nat)
    (upper : n < 2^64) :
    (encodeUnsigned n).length ≤ 10 := by
  apply encodeUnsigned_length_bounded 9
  have magnitude : unsignedMagnitude 9 = 128^10 := by decide
  rw [magnitude]
  omega

def encodeSigned : Int → List Nat
  | n =>
    let chunk := n % 128
    let next := n / 128
    if (next = 0 ∧ chunk < 64) ∨ (next = -1 ∧ 64 ≤ chunk) then
      [chunk.toNat]
    else
      (chunk.toNat + 128) :: encodeSigned next
termination_by n => n.natAbs
decreasing_by
  simp_wf
  have chunk_nonneg : 0 ≤ n % 128 := Int.emod_nonneg n (by decide)
  by_cases hn : 0 ≤ n
  · have next_nonneg : 0 ≤ n / 128 := Int.ediv_nonneg hn (by decide)
    have hlt : n / 128 < n := by omega
    exact Int.natAbs_lt_natAbs_of_nonneg_of_lt next_nonneg hlt
  · have hnneg : n < 0 := Int.lt_of_not_ge hn
    have next_nonpos : n / 128 ≤ 0 := Int.ediv_nonpos_of_nonpos_of_neg (Int.le_of_lt hnneg) (by decide)
    have hlt : n < n / 128 := by omega
    have neg_next_nonneg : 0 ≤ -(n / 128) := by omega
    have neg_lt : -(n / 128) < -n := by omega
    have result := Int.natAbs_lt_natAbs_of_nonneg_of_lt neg_next_nonneg neg_lt
    rwa [Int.natAbs_neg, Int.natAbs_neg] at result

def decodeSigned : List Nat → Int
  | [] => 0
  | byte :: rest =>
    let chunk : Int := byte % 128
    if 128 ≤ byte then
      chunk + 128 * decodeSigned rest
    else if chunk < 64 then
      chunk
    else
      chunk - 128

theorem decodeSigned_encodeSigned (n : Int) : decodeSigned (encodeSigned n) = n := by
  induction n using encodeSigned.induct with
  | case1 n copy chunk next terminal =>
    rw [encodeSigned.eq_1, ite_eq_left terminal]
    simp [decodeSigned]
    omega
  | case2 n copy chunk next nonterminal ih =>
    rw [encodeSigned.eq_1, ite_eq_right nonterminal]
    simp [decodeSigned]
    rw [ih]
    omega

def CanonicalSigned : List Nat → Prop
  | [] => False
  | byte :: rest =>
    byte < 256 ∧
      if 128 ≤ byte then
        rest ≠ [] ∧ CanonicalSigned rest ∧
          ¬((decodeSigned rest = 0 ∧ byte % 128 < 64) ∨
            (decodeSigned rest = -1 ∧ 64 ≤ byte % 128))
      else
        rest = []

theorem encodeSigned_ne_nil (n : Int) : encodeSigned n ≠ [] := by
  induction n using encodeSigned.induct with
  | case1 n copy chunk next terminal =>
    rw [encodeSigned.eq_1, ite_eq_left terminal]
    simp
  | case2 n copy chunk next nonterminal ih =>
    rw [encodeSigned.eq_1, ite_eq_right nonterminal]
    simp

theorem encodeSigned_canonical (n : Int) : CanonicalSigned (encodeSigned n) := by
  induction n using encodeSigned.induct with
  | case1 n copy chunk next terminal =>
    rw [encodeSigned.eq_1, ite_eq_left terminal]
    simp [CanonicalSigned]
    omega
  | case2 n copy chunk next nonterminal ih =>
    rw [encodeSigned.eq_1, ite_eq_right nonterminal]
    simp [CanonicalSigned]
    refine ⟨by omega, encodeSigned_ne_nil next, ih, ?_⟩
    rw [decodeSigned_encodeSigned]
    have chunk_nonneg : 0 ≤ n % 128 := Int.emod_nonneg n (by decide)
    have chunk_lt : n % 128 < 128 := Int.emod_lt_of_pos n (by decide)
    omega

def signedMagnitude : Nat → Int
  | 0 => 64
  | k + 1 => 128 * signedMagnitude k

theorem signedMagnitude_pos (k : Nat) : 0 < signedMagnitude k := by
  induction k with
  | zero => simp [signedMagnitude]
  | succ k ih =>
    simp [signedMagnitude]
    omega

theorem encodeSigned_length_bounded (k : Nat) (n : Int)
    (lower : -signedMagnitude k ≤ n) (upper : n < signedMagnitude k) :
    (encodeSigned n).length ≤ k + 1 := by
  revert n
  induction k with
  | zero =>
    intro n lower upper
    induction n using encodeSigned.induct with
    | case1 n copy chunk next terminal =>
      rw [encodeSigned.eq_1, ite_eq_left terminal]
      simp
    | case2 n copy chunk next nonterminal ih =>
      simp [signedMagnitude] at lower upper
      omega
  | succ k outerIH =>
    intro n lower upper
    induction n using encodeSigned.induct with
    | case1 n copy chunk next terminal =>
      rw [encodeSigned.eq_1, ite_eq_left terminal]
      simp
    | case2 n copy chunk next nonterminal ih =>
      rw [encodeSigned.eq_1, ite_eq_right nonterminal]
      simp
      have nextLower : -signedMagnitude k ≤ next := by
        simp [signedMagnitude] at lower
        omega
      have nextUpper : next < signedMagnitude k := by
        simp [signedMagnitude] at upper
        omega
      exact outerIH next nextLower nextUpper

theorem encodeSigned_int64_length_le_ten (n : Int)
    (lower : -(2^63) ≤ n) (upper : n < 2^63) :
    (encodeSigned n).length ≤ 10 := by
  apply encodeSigned_length_bounded 9
  · have magnitude : signedMagnitude 9 = 590295810358705651712 := by decide
    rw [magnitude]
    omega
  · have magnitude : signedMagnitude 9 = 590295810358705651712 := by decide
    rw [magnitude]
    omega

end ParserProofs.LEB128

end

section

namespace ParserProofs.ProtoFixed64

inductive ReadError where
  | truncated
  | offsetOutOfRange
  deriving DecidableEq, Repr

def littleEndian (read : Nat → Nat) (start width : Nat) : Nat :=
  (List.range width).foldl
    (fun accumulated index => accumulated + read (start + index) * 256 ^ index) 0

def decode (count : Nat) (read : Nat → Nat) (position : Nat) :
    Except ReadError (Nat × Nat) :=
  if count < position then
    .error .offsetOutOfRange
  else if position + 8 ≤ count then
    .ok (littleEndian read position 8, position + 8)
  else
    .error .truncated

theorem decode_success (count : Nat) (read : Nat → Nat) (position value next : Nat)
    (success : decode count read position = .ok (value, next)) :
    value = littleEndian read position 8 ∧ next = position + 8 ∧ next ≤ count := by
  unfold decode at success
  split at success
  · contradiction
  · split at success
    · next fits =>
      simp only [Except.ok.injEq, Prod.mk.injEq] at success
      exact ⟨success.1.symm, success.2.symm, success.2 ▸ fits⟩
    · contradiction

theorem decode_offset_out_of_range (count : Nat) (read : Nat → Nat) (position : Nat)
    (outside : count < position) :
    decode count read position = .error .offsetOutOfRange := by
  simp [decode, outside]

theorem decode_truncated (count : Nat) (read : Nat → Nat) (position : Nat)
    (inRange : position ≤ count) (short : count < position + 8) :
    decode count read position = .error .truncated := by
  simp [decode, Nat.not_lt.mpr inRange, Nat.not_le.mpr short]

private theorem foldEight (digit : Nat → Nat) :
    (List.range 8).foldl (fun accumulated index => accumulated + digit index) 0 =
      digit 0 + digit 1 + digit 2 + digit 3 + digit 4 + digit 5 + digit 6 + digit 7 := by
  rw [show List.range 8 = [0, 1, 2, 3, 4, 5, 6, 7] by decide]
  simp only [List.foldl_cons, List.foldl_nil, Nat.zero_add]

theorem littleEndian_eight_bytes (read : Nat → Nat) (position : Nat) :
    littleEndian read position 8 =
      read position * 256 ^ 0 +
      read (position + 1) * 256 ^ 1 +
      read (position + 2) * 256 ^ 2 +
      read (position + 3) * 256 ^ 3 +
      read (position + 4) * 256 ^ 4 +
      read (position + 5) * 256 ^ 5 +
      read (position + 6) * 256 ^ 6 +
      read (position + 7) * 256 ^ 7 := by
  exact foldEight (fun index => read (position + index) * 256 ^ index)

theorem littleEndian_fits_uint64 (read : Nat → Nat) (position : Nat)
    (byteBound : ∀ index, read index < 256) :
    littleEndian read position 8 < 2 ^ 64 := by
  rw [littleEndian_eight_bytes]
  have b0 := byteBound position
  have b1 := byteBound (position + 1)
  have b2 := byteBound (position + 2)
  have b3 := byteBound (position + 3)
  have b4 := byteBound (position + 4)
  have b5 := byteBound (position + 5)
  have b6 := byteBound (position + 6)
  have b7 := byteBound (position + 7)
  omega

end ParserProofs.ProtoFixed64

section
set_option warningAsError true

namespace ParserProofs.ProtoVarint

structure Input where
  count : Nat
  read : Nat → Nat

inductive Result where
  | success (value next : Nat)
  | truncated (next : Nat)
  | overflow (next : Nat)
  deriving DecidableEq, Repr

def widthLimit (lastByteLimit : Nat) : Nat → Nat
  | 0 => lastByteLimit
  | slots + 1 => 128 * widthLimit lastByteLimit slots

def decodeFrom (input : Input) (lastByteLimit offset : Nat) : Nat → Result
  | 0 =>
    if offset < input.count then
      let byte := input.read offset
      if byte < lastByteLimit then .success byte (offset + 1) else .overflow (offset + 1)
    else .truncated offset
  | slots + 1 =>
    if offset < input.count then
      let byte := input.read offset
      if byte < 128 then .success byte (offset + 1)
      else
        match decodeFrom input lastByteLimit (offset + 1) slots with
        | .success tail next => .success (byte % 128 + 128 * tail) next
        | .truncated next => .truncated next
        | .overflow next => .overflow next
    else .truncated offset

def decode (input : Input) : Result := decodeFrom input 2 0 9

def decodeUInt32 (input : Input) : Result := decodeFrom input 16 0 4

theorem decodeFrom_read_window (input other : Input) (count : input.count = other.count)
    (lastByteLimit offset slots : Nat)
    (sameBytes : ∀ index, offset ≤ index → index ≤ offset + slots → index < input.count →
      input.read index = other.read index) :
    decodeFrom input lastByteLimit offset slots = decodeFrom other lastByteLimit offset slots := by
  induction slots generalizing offset with
  | zero =>
    by_cases inBounds : offset < input.count
    · have same := sameBytes offset (by omega) (by omega) inBounds
      simp [decodeFrom, inBounds, ← count, same]
    · simp [decodeFrom, inBounds, ← count]
  | succ slots ih =>
    by_cases inBounds : offset < input.count
    · have same := sameBytes offset (by omega) (by omega) inBounds
      have tail := ih (offset + 1) (by
        intro index lower upper valid
        exact sameBytes index (by omega) (by omega) valid)
      simp [decodeFrom, inBounds, ← count, same, tail]
    · simp [decodeFrom, inBounds, ← count]

inductive Reads (input : Input) : Nat → List Nat → Prop where
  | empty : Reads input offset []
  | step (inBounds : offset < input.count) (rest : Reads input (offset + 1) bytes) :
      Reads input offset (input.read offset :: bytes)

theorem Reads.endInBounds (path : Reads input offset bytes) (start : offset ≤ input.count) :
    offset + bytes.length ≤ input.count := by
  induction path with
  | empty => simpa
  | step inBounds _ ih =>
    simp only [List.length_cons]
    have bound := ih (by omega)
    omega

theorem Reads.split (path : Reads input offset (byte :: rest)) :
    offset < input.count ∧ input.read offset = byte ∧ Reads input (offset + 1) rest := by
  cases path with
  | step inBounds tail => exact ⟨inBounds, rfl, tail⟩

def Specification (input : Input) (lastByteLimit offset slots : Nat) : Result → Prop
  | .success value next =>
    ∃ continuedBytes last, Reads input offset (continuedBytes ++ [last]) ∧
      (∀ b ∈ continuedBytes, 128 ≤ b) ∧ continuedBytes.length ≤ slots ∧
      last < (if continuedBytes.length = slots then lastByteLimit else 128) ∧
      value = LEB128.decodeUnsigned (continuedBytes ++ [last]) ∧
      value < widthLimit lastByteLimit slots ∧ next = offset + continuedBytes.length + 1
  | .truncated next =>
    ∃ continuedBytes, Reads input offset continuedBytes ∧ (∀ b ∈ continuedBytes, 128 ≤ b) ∧
      continuedBytes.length ≤ slots ∧ next = offset + continuedBytes.length ∧ next = input.count
  | .overflow next =>
    ∃ continuedBytes last, Reads input offset (continuedBytes ++ [last]) ∧
      (∀ b ∈ continuedBytes, 128 ≤ b) ∧ continuedBytes.length = slots ∧
      lastByteLimit ≤ last ∧ next = offset + slots + 1

private theorem widthLimit_pos (lastByteLimit slots : Nat) (positive : 0 < lastByteLimit) :
    0 < widthLimit lastByteLimit slots := by
  induction slots with
  | zero => exact positive
  | succ slots ih =>
    simp only [widthLimit]
    omega

theorem decodeFrom_spec (input : Input) (lastByteLimit offset slots : Nat)
    (positive : 0 < lastByteLimit) (terminalBound : lastByteLimit ≤ 128) (start : offset ≤ input.count) :
    Specification input lastByteLimit offset slots (decodeFrom input lastByteLimit offset slots) := by
  induction slots generalizing offset with
  | zero =>
    by_cases inBounds : offset < input.count
    · by_cases valid : input.read offset < lastByteLimit
      · have terminal : ¬ 128 ≤ input.read offset := by omega
        simp only [decodeFrom, inBounds, ite_true, valid, Specification]
        refine ⟨[], input.read offset, .step inBounds .empty, ?_⟩
        simp [valid, LEB128.decodeUnsigned, terminal, widthLimit]
      · simp only [decodeFrom, inBounds, ite_true, valid, ite_false, Specification]
        exact ⟨[], input.read offset, .step inBounds .empty, by simp, rfl, by omega, by simp⟩
    · simp only [decodeFrom, inBounds, ite_false, Specification]
      exact ⟨[], .empty, by simp, by simp, by simp, by omega⟩
  | succ slots ih =>
    by_cases inBounds : offset < input.count
    · by_cases terminal : input.read offset < 128
      · have valueBound : input.read offset < widthLimit lastByteLimit (slots + 1) := by
          have := widthLimit_pos lastByteLimit slots positive
          simp only [widthLimit]
          omega
        have notContinued : ¬ 128 ≤ input.read offset := by omega
        simp only [decodeFrom, inBounds, ite_true, terminal, Specification]
        refine ⟨[], input.read offset, .step inBounds .empty, ?_⟩
        simp [terminal, LEB128.decodeUnsigned, notContinued, valueBound]
      · have continued : 128 ≤ input.read offset := by omega
        have tailSpec := ih (offset + 1) (by omega)
        cases result : decodeFrom input lastByteLimit (offset + 1) slots with
        | success tail next =>
          rw [result] at tailSpec
          obtain ⟨continuedBytes, last, path, allContinued, lengthBound, lastBound, value, bound, atNext⟩ := tailSpec
          simp only [decodeFrom, inBounds, ite_true, terminal, ite_false, result, Specification]
          refine ⟨input.read offset :: continuedBytes, last, .step inBounds path,
            by simpa [continued] using allContinued, by simpa using lengthBound,
            by simpa using lastBound, ?_, ?_, ?_⟩
          · simp [LEB128.decodeUnsigned, continued, value]
          · simp only [widthLimit]
            omega
          · simp only [List.length_cons]
            omega
        | truncated next =>
          rw [result] at tailSpec
          obtain ⟨continuedBytes, path, allContinued, lengthBound, atNext, atEnd⟩ := tailSpec
          simp only [decodeFrom, inBounds, ite_true, terminal, ite_false, result, Specification]
          refine ⟨input.read offset :: continuedBytes, .step inBounds path,
            by simpa [continued] using allContinued, by simpa using lengthBound, ?_, atEnd⟩
          simp only [List.length_cons]
          omega
        | overflow next =>
          rw [result] at tailSpec
          obtain ⟨continuedBytes, last, path, allContinued, length, lastBound, atNext⟩ := tailSpec
          simp only [decodeFrom, inBounds, ite_true, terminal, ite_false, result, Specification]
          exact ⟨input.read offset :: continuedBytes, last, .step inBounds path, by simpa [continued] using allContinued,
            by simpa using length, lastBound, by omega⟩
    · simp only [decodeFrom, inBounds, ite_false, Specification]
      exact ⟨[], .empty, by simp, by simp, by simp, by omega⟩

theorem decode_spec (input : Input) : Specification input 2 0 9 (decode input) :=
  decodeFrom_spec input 2 0 9 (by decide) (by decide) (Nat.zero_le _)

theorem decodeUInt32_spec (input : Input) : Specification input 16 0 4 (decodeUInt32 input) :=
  decodeFrom_spec input 16 0 4 (by decide) (by decide) (Nat.zero_le _)

theorem decodeUInt32_success_bounds (success : decodeUInt32 input = .success value next) :
    value < 2^32 ∧ 0 < next ∧ next ≤ min 5 input.count := by
  have spec := decodeUInt32_spec input
  rw [success] at spec
  obtain ⟨continuedBytes, last, path, _, lengthBound, _, _, valueBound, nextEq⟩ := spec
  have bytesEnd := path.endInBounds (Nat.zero_le _)
  simp at bytesEnd
  refine ⟨valueBound, ?_, ?_⟩
  · omega
  · simp only [Nat.le_min]
    omega

theorem decode_success_uint64 (success : decode input = .success value next) : value < 2^64 := by
  have spec := decode_spec input
  rw [success] at spec
  obtain ⟨_, _, _, _, _, _, _, bound, _⟩ := spec
  exact bound

theorem decode_read_bound (input : Input) :
    match decode input with
    | .success _ next | .truncated next | .overflow next => next ≤ min 10 input.count := by
  have spec := decode_spec input
  cases result : decode input with
  | success value next =>
    rw [result] at spec
    obtain ⟨continuedBytes, last, path, _, lengthBound, _, _, _, atNext⟩ := spec
    have bound := path.endInBounds (Nat.zero_le _)
    simp at bound
    simp only [Nat.le_min]
    omega
  | truncated next =>
    rw [result] at spec
    obtain ⟨continuedBytes, _, _, lengthBound, atNext, atEnd⟩ := spec
    simp only [Nat.le_min]
    omega
  | overflow next =>
    rw [result] at spec
    obtain ⟨continuedBytes, last, path, _, length, _, atNext⟩ := spec
    have bound := path.endInBounds (Nat.zero_le _)
    simp [length] at bound
    simp only [Nat.le_min]
    omega

theorem decodeFrom_encodeUnsigned (path : Reads input offset (LEB128.encodeUnsigned n))
    (fits : n < widthLimit 2 slots) :
    decodeFrom input 2 offset slots = .success n (offset + (LEB128.encodeUnsigned n).length) := by
  induction slots generalizing offset n with
  | zero =>
    have small : n < 2 := fits
    rw [LEB128.encodeUnsigned.eq_1, ite_eq_left (show n < 128 by omega)] at path ⊢
    obtain ⟨inBounds, byte, _⟩ := path.split
    simp [decodeFrom, inBounds, byte, small]
  | succ slots ih =>
    by_cases small : n < 128
    · rw [LEB128.encodeUnsigned.eq_1, ite_eq_left small] at path ⊢
      obtain ⟨inBounds, byte, _⟩ := path.split
      simp [decodeFrom, inBounds, byte, small]
    · have encoded : LEB128.encodeUnsigned n = (n % 128 + 128) :: LEB128.encodeUnsigned (n / 128) := by
        rw [LEB128.encodeUnsigned.eq_1, ite_eq_right small]
      rw [encoded] at path ⊢
      obtain ⟨inBounds, byte, tail⟩ := path.split
      have tailFits : n / 128 < widthLimit 2 slots := by
        simp only [widthLimit] at fits
        omega
      have continued : 128 ≤ n % 128 + 128 := by omega
      have value := LEB128.decodeUnsigned_encodeUnsigned n
      rw [encoded, LEB128.decodeUnsigned, ite_eq_left continued, LEB128.decodeUnsigned_encodeUnsigned] at value
      simp only [decodeFrom, inBounds, ite_true, byte, show ¬ n % 128 + 128 < 128 by omega,
        ite_false, ih tail tailFits, value, List.length_cons]
      congr 1
      omega

theorem decode_encodeUnsigned (path : Reads input 0 (LEB128.encodeUnsigned n)) (fits : n < 2^64) :
    decode input = .success n (LEB128.encodeUnsigned n).length := by
  simpa [decode] using decodeFrom_encodeUnsigned (slots := 9) path fits

end ParserProofs.ProtoVarint

namespace ParserProofs.ProtoFields

structure Input where
  count : Nat
  read : Nat → Nat

inductive ScanError where
  | invalidTag (tag : Nat)
  | unsupportedWire (wire field : Nat)
  | truncatedVarint
  | overflowVarint
  | lengthTooLarge
  | truncatedLength
  | truncatedFixed32
  | truncatedFixed64
  | scanLimit
  deriving DecidableEq, Repr

structure ParsedValue where
  value : Nat
  payloadStart : Nat
  payloadLength : Nat
  entryEnd : Nat
  deriving DecidableEq, Repr

structure Entry where
  field : Nat
  wire : Nat
  value : Nat
  payloadStart : Nat
  payloadLength : Nat
  entryStart : Nat
  entryEnd : Nat
  deriving DecidableEq, Repr

private def protoInput (input : Input) : ProtoVarint.Input :=
  ⟨input.count, input.read⟩

private def readVarint (input : Input) (position : Nat) : Except ScanError (Nat × Nat) :=
  match ProtoVarint.decodeFrom (protoInput input) 2 position 9 with
  | .success value next => .ok (value, next)
  | .truncated _ => .error .truncatedVarint
  | .overflow _ => .error .overflowVarint

def readLengthDelimited (input : Input) (position : Nat) : Except ScanError ParsedValue :=
  match readVarint input position with
  | .error error => .error error
  | .ok (rawLength, afterLength) =>
    if 9223372036854775807 < rawLength then
      .error .lengthTooLarge
    else if afterLength + rawLength ≤ input.count then
      .ok ⟨0, afterLength, rawLength, afterLength + rawLength⟩
    else
      .error .truncatedLength

/-- Parses the payload after a tag. `value` is numeric for scalar fields;
    length-delimited fields expose `payloadStart` and `payloadLength` instead. -/
def parseValue (input : Input) (afterTag field wire : Nat) : Except ScanError ParsedValue :=
  if wire = 0 then
    match readVarint input afterTag with
    | .error error => .error error
    | .ok (value, next) => .ok ⟨value, afterTag, next - afterTag, next⟩
  else if wire = 1 then
    match ProtoFixed64.decode input.count input.read afterTag with
    | .ok (value, next) => .ok ⟨value, afterTag, 8, next⟩
    | .error _ => .error .truncatedFixed64
  else if wire = 2 then
    readLengthDelimited input afterTag
  else if wire = 5 then
    if afterTag + 4 ≤ input.count then
      .ok ⟨ProtoFixed64.littleEndian input.read afterTag 4, afterTag, 4, afterTag + 4⟩
    else
      .error .truncatedFixed32
  else
    .error (.unsupportedWire wire field)

/-- Scans one protobuf message. Entries are in input order, including repeated
    occurrences of the same field number. Fuel is bounded by the input size;
    every accepted field consumes at least one tag byte and one payload/length
    byte, so `input.count + 1` cannot be exhausted by a successful scan. -/
def scanFrom (input : Input) (position : Nat) : Nat → Except ScanError (List Entry × Nat)
  | 0 =>
    if input.count ≤ position then .ok ([], position) else .error .scanLimit
  | fuel + 1 =>
    if input.count ≤ position then
      .ok ([], position)
    else
      match readVarint input position with
      | .error error => .error error
      | .ok (tag, afterTag) =>
        if tag / 8 = 0 ∨ 0x1FFFFFFF < tag / 8 then
          .error (.invalidTag tag)
        else
          match parseValue input afterTag (tag / 8) (tag % 8) with
          | .error error => .error error
          | .ok parsed =>
            match scanFrom input parsed.entryEnd fuel with
            | .error error => .error error
            | .ok (rest, endPosition) =>
              .ok (⟨tag / 8, tag % 8, parsed.value, parsed.payloadStart, parsed.payloadLength,
                position, parsed.entryEnd⟩ :: rest, endPosition)

def scan (input : Input) : Except ScanError (List Entry × Nat) :=
  scanFrom input 0 (input.count + 1)

inductive Contiguous : Nat → List Entry → Nat → Prop where
  | nil (position : Nat) : Contiguous position [] position
  | cons (entry : Entry) (rest : List Entry) (start endPosition : Nat) :
      entry.entryStart = start →
      Contiguous entry.entryEnd rest endPosition →
      Contiguous start (entry :: rest) endPosition

def EntryBounded (input : Input) (entry : Entry) : Prop :=
  entry.entryStart < entry.entryEnd ∧
  entry.entryEnd ≤ input.count ∧
  entry.payloadStart + entry.payloadLength ≤ entry.entryEnd

private theorem decodeFrom_success_bounds (input : ProtoVarint.Input) (offset slots value next : Nat)
    (start : offset ≤ input.count)
    (success : ProtoVarint.decodeFrom input 2 offset slots = .success value next) :
    offset < next ∧ next ≤ input.count := by
  have specification := ProtoVarint.decodeFrom_spec input 2 offset slots (by decide) (by decide) start
  rw [success] at specification
  obtain ⟨continuedBytes, last, path, _, _, _, _, _, atNext⟩ := specification
  have bytesEnd := path.endInBounds start
  simp at bytesEnd
  constructor <;> omega

private theorem readVarint_success_bounds (input : Input) (position value next : Nat)
    (positionBound : position ≤ input.count)
    (success : readVarint input position = .ok (value, next)) :
    position < next ∧ next ≤ input.count := by
  have bound : position ≤ (protoInput input).count := positionBound
  grind [readVarint, protoInput, → decodeFrom_success_bounds]

theorem readLengthDelimited_spec (input : Input) (position : Nat) :
    readLengthDelimited input position =
      match ProtoVarint.decodeFrom (protoInput input) 2 position 9 with
      | .truncated _ => .error .truncatedVarint
      | .overflow _ => .error .overflowVarint
      | .success length payloadStart =>
        if length < 2^63 then
          if length ≤ input.count - payloadStart ∧ payloadStart ≤ input.count then
            .ok ⟨0, payloadStart, length, payloadStart + length⟩
          else .error .truncatedLength
        else .error .lengthTooLarge := by
  unfold readLengthDelimited readVarint
  cases decoded : ProtoVarint.decodeFrom (protoInput input) 2 position 9 with
  | success length payloadStart =>
    have intBound : ¬ (9223372036854775807 < length) ↔ length < 2^63 := by omega
    have rangeBound : payloadStart + length ≤ input.count ↔
        length ≤ input.count - payloadStart ∧ payloadStart ≤ input.count := by omega
    by_cases fits : length < 2^63
    · simp [fits, intBound.mpr fits, rangeBound]
    · have tooLarge : 9223372036854775807 < length := by omega
      simp [fits, tooLarge]
  | truncated next => rfl
  | overflow next => rfl

theorem readLengthDelimited_read_window (input other : Input) (position : Nat)
    (count : input.count = other.count)
    (sameBytes : ∀ index, position ≤ index → index < position + 10 → index < input.count →
      input.read index = other.read index) :
    readLengthDelimited input position = readLengthDelimited other position := by
  have decoded := ProtoVarint.decodeFrom_read_window (protoInput input) (protoInput other)
    count 2 position 9 (by
      intro index lower upper valid
      exact sameBytes index lower (by omega) valid)
  rw [readLengthDelimited_spec, readLengthDelimited_spec, decoded, count]

theorem parseValue_lengthDelimited (input : Input) (position field : Nat) :
    parseValue input position field 2 = readLengthDelimited input position := by
  simp [parseValue]

theorem unsupported_wire_rejected (input : Input) (afterTag field wire : Nat)
    (notVarint : wire ≠ 0) (notFixed64 : wire ≠ 1)
    (notLengthDelimited : wire ≠ 2) (notFixed32 : wire ≠ 5) :
    parseValue input afterTag field wire = .error (.unsupportedWire wire field) := by
  simp [parseValue, notVarint, notFixed64, notLengthDelimited, notFixed32]

private theorem parseValue_success_properties (input : Input) (afterTag field wire : Nat)
    (parsed : ParsedValue) (afterTagBound : afterTag ≤ input.count)
    (success : parseValue input afterTag field wire = .ok parsed) :
    afterTag < parsed.entryEnd ∧
    parsed.entryEnd ≤ input.count ∧
    parsed.payloadStart + parsed.payloadLength ≤ parsed.entryEnd := by
  grind [parseValue, ProtoFixed64.decode, readLengthDelimited, → readVarint_success_bounds]

theorem scanFrom_success_properties (input : Input) (position endPosition : Nat) (fuel : Nat)
    (entries : List Entry) (positionBound : position ≤ input.count)
    (success : scanFrom input position fuel = .ok (entries, endPosition)) :
    position ≤ endPosition ∧ endPosition ≤ input.count ∧
      Contiguous position entries endPosition ∧
      ∀ entry ∈ entries, EntryBounded input entry := by
  induction fuel generalizing position entries endPosition with
  | zero =>
    rw [scanFrom] at success
    split at success <;> simp_all
    exact .nil endPosition
  | succ fuel ih =>
    rw [scanFrom] at success
    split at success
    · simp_all
      exact .nil endPosition
    · cases tagResult : readVarint input position with
      | error _ => simp [tagResult] at success
      | ok tagAndNext =>
        obtain ⟨tag, afterTag⟩ := tagAndNext
        have tagBounds := readVarint_success_bounds input position tag afterTag positionBound tagResult
        simp only [tagResult] at success
        split at success
        · contradiction
        · cases valueResult : parseValue input afterTag (tag / 8) (tag % 8) with
          | error _ => simp [valueResult] at success
          | ok parsed =>
            simp only [valueResult] at success
            cases restResult : scanFrom input parsed.entryEnd fuel with
            | error _ => simp [restResult] at success
            | ok restAndEnd =>
              obtain ⟨rest, scanEnd⟩ := restAndEnd
              simp only [restResult] at success
              simp at success
              obtain ⟨rfl, rfl⟩ := success
              have valueProperties := parseValue_success_properties input afterTag (tag / 8) (tag % 8) parsed
                tagBounds.2 valueResult
              have restProperties := ih parsed.entryEnd scanEnd rest valueProperties.2.1 restResult
              refine ⟨by omega, restProperties.2.1,
                .cons ⟨tag / 8, tag % 8, parsed.value, parsed.payloadStart, parsed.payloadLength,
                  position, parsed.entryEnd⟩ rest position scanEnd rfl restProperties.2.2.1, ?_⟩
              grind [EntryBounded]

theorem scan_success_properties (input : Input) (entries : List Entry) (endPosition : Nat)
    (success : scan input = .ok (entries, endPosition)) :
    endPosition ≤ input.count ∧ Contiguous 0 entries endPosition ∧
      ∀ entry ∈ entries, EntryBounded input entry := by
  have properties := scanFrom_success_properties input 0 endPosition (input.count + 1) entries
    (Nat.zero_le _) (by simpa [scan] using success)
  exact ⟨properties.2.1, properties.2.2.1, properties.2.2.2⟩

def unsupportedWireExampleCheck : Bool :=
  match scan ⟨1, fun _ => 0x0B⟩ with
  | .error (.unsupportedWire 3 1) => true
  | _ => false

def repeatedFieldExampleCheck : Bool :=
  match scan ⟨4, fun index => [0x08, 0x01, 0x08, 0x02].getD index 0⟩ with
  | .ok ([first, second], 4) =>
    first.field = 1 ∧ first.wire = 0 ∧ first.value = 1 ∧ first.entryStart = 0 ∧ first.entryEnd = 2 ∧
      second.field = 1 ∧ second.wire = 0 ∧ second.value = 2 ∧ second.entryStart = 2 ∧ second.entryEnd = 4
  | _ => false

theorem unsupported_wire_example : unsupportedWireExampleCheck = true := by decide

theorem repeated_fields_keep_input_order_example : repeatedFieldExampleCheck = true := by decide

end ParserProofs.ProtoFields
end

end
