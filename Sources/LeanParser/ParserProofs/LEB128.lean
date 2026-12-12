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
  have magnitude : unsignedMagnitude 9 = 128^10 := by native_decide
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
  · have magnitude : signedMagnitude 9 = 590295810358705651712 := by native_decide
    rw [magnitude]
    omega
  · have magnitude : signedMagnitude 9 = 590295810358705651712 := by native_decide
    rw [magnitude]
    omega

end ParserProofs.LEB128
