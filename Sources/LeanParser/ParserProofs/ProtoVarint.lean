import ParserProofs.LEB128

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

def widthLimit : Nat → Nat
  | 0 => 2
  | slots + 1 => 128 * widthLimit slots

def decodeFrom (input : Input) (offset : Nat) : Nat → Result
  | 0 =>
    if offset < input.count then
      let byte := input.read offset
      if byte < 2 then .success byte (offset + 1) else .overflow (offset + 1)
    else .truncated offset
  | slots + 1 =>
    if offset < input.count then
      let byte := input.read offset
      if byte < 128 then .success byte (offset + 1)
      else
        match decodeFrom input (offset + 1) slots with
        | .success tail next => .success (byte % 128 + 128 * tail) next
        | .truncated next => .truncated next
        | .overflow next => .overflow next
    else .truncated offset

def decode (input : Input) : Result := decodeFrom input 0 9

theorem decodeFrom_read_window (input other : Input) (count : input.count = other.count)
    (offset slots : Nat)
    (sameBytes : ∀ index, offset ≤ index → index ≤ offset + slots → index < input.count →
      input.read index = other.read index) :
    decodeFrom input offset slots = decodeFrom other offset slots := by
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

def Specification (input : Input) (offset slots : Nat) : Result → Prop
  | .success value next =>
    ∃ continuedBytes last, Reads input offset (continuedBytes ++ [last]) ∧
      (∀ b ∈ continuedBytes, 128 ≤ b) ∧ continuedBytes.length ≤ slots ∧
      last < (if continuedBytes.length = slots then 2 else 128) ∧
      value = LEB128.decodeUnsigned (continuedBytes ++ [last]) ∧
      value < widthLimit slots ∧ next = offset + continuedBytes.length + 1
  | .truncated next =>
    ∃ continuedBytes, Reads input offset continuedBytes ∧ (∀ b ∈ continuedBytes, 128 ≤ b) ∧
      continuedBytes.length ≤ slots ∧ next = offset + continuedBytes.length ∧ next = input.count
  | .overflow next =>
    ∃ continuedBytes last, Reads input offset (continuedBytes ++ [last]) ∧
      (∀ b ∈ continuedBytes, 128 ≤ b) ∧ continuedBytes.length = slots ∧
      2 ≤ last ∧ next = offset + slots + 1

theorem widthLimit_ge_two (slots : Nat) : 2 ≤ widthLimit slots := by
  induction slots with
  | zero => decide
  | succ slots ih =>
    simp only [widthLimit]
    omega

theorem decodeFrom_spec (input : Input) (offset slots : Nat) (start : offset ≤ input.count) :
    Specification input offset slots (decodeFrom input offset slots) := by
  induction slots generalizing offset with
  | zero =>
    by_cases inBounds : offset < input.count
    · by_cases valid : input.read offset < 2
      · have terminal : ¬ 128 ≤ input.read offset := by omega
        simp only [decodeFrom, inBounds, if_true, valid, Specification]
        refine ⟨[], input.read offset, .step inBounds .empty, ?_⟩
        simp [valid, LEB128.decodeUnsigned, terminal, widthLimit]
      · simp only [decodeFrom, inBounds, if_true, valid, if_false, Specification]
        exact ⟨[], input.read offset, .step inBounds .empty, by simp, rfl, by omega, by simp⟩
    · simp only [decodeFrom, inBounds, if_false, Specification]
      exact ⟨[], .empty, by simp, by simp, by simp, by omega⟩
  | succ slots ih =>
    by_cases inBounds : offset < input.count
    · by_cases terminal : input.read offset < 128
      · have valueBound : input.read offset < widthLimit (slots + 1) := by
          have := widthLimit_ge_two slots
          simp only [widthLimit]
          omega
        have notContinued : ¬ 128 ≤ input.read offset := by omega
        simp only [decodeFrom, inBounds, if_true, terminal, Specification]
        refine ⟨[], input.read offset, .step inBounds .empty, ?_⟩
        simp [terminal, LEB128.decodeUnsigned, notContinued, valueBound]
      · have continued : 128 ≤ input.read offset := by omega
        have tailSpec := ih (offset + 1) (by omega)
        cases result : decodeFrom input (offset + 1) slots with
        | success tail next =>
          rw [result] at tailSpec
          obtain ⟨continuedBytes, last, path, allContinued, lengthBound, lastBound, value, bound, atNext⟩ := tailSpec
          simp only [decodeFrom, inBounds, if_true, terminal, if_false, result, Specification]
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
          simp only [decodeFrom, inBounds, if_true, terminal, if_false, result, Specification]
          refine ⟨input.read offset :: continuedBytes, .step inBounds path,
            by simpa [continued] using allContinued, by simpa using lengthBound, ?_, atEnd⟩
          simp only [List.length_cons]
          omega
        | overflow next =>
          rw [result] at tailSpec
          obtain ⟨continuedBytes, last, path, allContinued, length, lastBound, atNext⟩ := tailSpec
          simp only [decodeFrom, inBounds, if_true, terminal, if_false, result, Specification]
          exact ⟨input.read offset :: continuedBytes, last, .step inBounds path, by simpa [continued] using allContinued,
            by simpa using length, lastBound, by omega⟩
    · simp only [decodeFrom, inBounds, if_false, Specification]
      exact ⟨[], .empty, by simp, by simp, by simp, by omega⟩

theorem decode_spec (input : Input) : Specification input 0 9 (decode input) :=
  decodeFrom_spec input 0 9 (Nat.zero_le _)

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
    (fits : n < widthLimit slots) :
    decodeFrom input offset slots = .success n (offset + (LEB128.encodeUnsigned n).length) := by
  induction slots generalizing offset n with
  | zero =>
    have small : n < 2 := fits
    rw [LEB128.encodeUnsigned.eq_1, if_pos (show n < 128 by omega)] at path ⊢
    obtain ⟨inBounds, byte, _⟩ := path.split
    simp [decodeFrom, inBounds, byte, small]
  | succ slots ih =>
    by_cases small : n < 128
    · rw [LEB128.encodeUnsigned.eq_1, if_pos small] at path ⊢
      obtain ⟨inBounds, byte, _⟩ := path.split
      simp [decodeFrom, inBounds, byte, small]
    · have encoded : LEB128.encodeUnsigned n = (n % 128 + 128) :: LEB128.encodeUnsigned (n / 128) := by
        rw [LEB128.encodeUnsigned.eq_1, if_neg small]
      rw [encoded] at path ⊢
      obtain ⟨inBounds, byte, tail⟩ := path.split
      have tailFits : n / 128 < widthLimit slots := by
        simp only [widthLimit] at fits
        omega
      have continued : 128 ≤ n % 128 + 128 := by omega
      have value := LEB128.decodeUnsigned_encodeUnsigned n
      rw [encoded, LEB128.decodeUnsigned, if_pos continued, LEB128.decodeUnsigned_encodeUnsigned] at value
      simp only [decodeFrom, inBounds, if_true, byte, show ¬ n % 128 + 128 < 128 by omega,
        if_false, ih tail tailFits, value, List.length_cons]
      congr 1
      omega

theorem decode_encodeUnsigned (path : Reads input 0 (LEB128.encodeUnsigned n)) (fits : n < 2^64) :
    decode input = .success n (LEB128.encodeUnsigned n).length := by
  simpa [decode] using decodeFrom_encodeUnsigned (slots := 9) path fits

end ParserProofs.ProtoVarint
