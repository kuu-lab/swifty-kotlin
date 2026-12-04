import Lean

namespace ParserProofs.JVMMethodParameters

def allowedNameByte (byte : UInt8) : Bool :=
  byte != 46 && byte != 59 && byte != 91 && byte != 47

def checkNameByte (valid : Option Bool) (byte : UInt8) : Option Bool :=
  some (valid.getD true && allowedNameByte byte)

private theorem checkNameByte_foldl (bytes : List UInt8) (valid : Bool) :
    bytes.foldl checkNameByte (some valid) = some (valid && bytes.all allowedNameByte) := by
  induction bytes generalizing valid with
  | nil => simp
  | cons byte rest ih =>
    simp [checkNameByte, ih, Bool.and_assoc]

def validName (bytes : List UInt8) : Bool :=
  (bytes.foldl checkNameByte none).getD false

theorem validName_iff (bytes : List UInt8) :
    validName bytes = true ↔ bytes ≠ [] ∧
      ∀ byte ∈ bytes, byte ≠ 46 ∧ byte ≠ 59 ∧ byte ≠ 91 ∧ byte ≠ 47 := by
  have h : validName bytes = (!bytes.isEmpty && bytes.all allowedNameByte) := by
    cases bytes with
    | nil => rfl
    | cons byte rest => simp [validName, checkNameByte, checkNameByte_foldl]
  rw [h]
  simp [List.all_eq_true, allowedNameByte, and_assoc]

def countByte (count : Nat) : Option UInt8 :=
  if count < 256 then some (UInt8.ofNat count) else none

theorem countByte_exact (count : Nat) (byte : UInt8) :
    countByte count = some byte ↔ count < 256 ∧ byte.toNat = count := by
  unfold countByte
  split <;> rename_i h
  · simp [h, UInt8.toNat_ofNat', Nat.mod_eq_of_lt h, ← UInt8.toNat_inj, eq_comm]
  · simp [h]

structure Parameter where
  nameIndex : UInt16
  accessFlags : UInt16

def encodeU2 (value : UInt16) : List UInt8 :=
  [UInt8.ofNat (value.toNat / 256), UInt8.ofNat (value.toNat % 256)]

theorem encodeU2_bigEndian (value : UInt16) :
    ((encodeU2 value)[0]!).toNat * 256 + ((encodeU2 value)[1]!).toNat = value.toNat := by
  have h := value.toNat_lt
  simp [encodeU2, UInt8.toNat_ofNat']
  omega

def encodeParameter (parameter : Parameter) : List UInt8 :=
  encodeU2 parameter.nameIndex ++ encodeU2 parameter.accessFlags

def encode (parameters : List Parameter) : Option (List UInt8) :=
  (countByte parameters.length).map fun count => count :: parameters.flatMap encodeParameter

theorem entries_length (parameters : List Parameter) :
    (parameters.flatMap encodeParameter).length = 4 * parameters.length := by
  induction parameters with
  | nil => simp
  | cons parameter rest ih =>
    simp only [List.flatMap_cons, List.length_append, ih, encodeParameter, encodeU2,
      List.length_cons, List.length_nil]
    omega

theorem encode_count_and_length (parameters : List Parameter) (bytes : List UInt8)
    (h : encode parameters = some bytes) :
    ∃ count : UInt8, bytes.head? = some count ∧ count.toNat = parameters.length ∧
      bytes.length = 1 + 4 * parameters.length := by
  unfold encode at h
  cases hc : countByte parameters.length with
  | none => simp [hc] at h
  | some count =>
    simp [hc] at h
    subst bytes
    refine ⟨count, rfl, (countByte_exact _ _).mp hc |>.2, ?_⟩
    simp only [List.length_cons, entries_length]
    omega

private theorem entries_parameter_order (parameters : List Parameter) (i : Nat) (parameter : Parameter)
    (h : parameters[i]? = some parameter) :
    ((parameters.flatMap encodeParameter).drop (4 * i)).take 4 =
      encodeU2 parameter.nameIndex ++ encodeU2 parameter.accessFlags := by
  induction parameters generalizing i with
  | nil => simp at h
  | cons head tail ih =>
    cases i with
    | zero =>
      simp at h
      subst head
      simp [encodeParameter, encodeU2]
    | succ i =>
      have hIndex : 4 * (i + 1) = 4 + 4 * i := by omega
      simp only [List.getElem?_cons_succ] at h
      rw [List.flatMap_cons, hIndex, ← List.drop_drop]
      have front : (encodeParameter head ++ tail.flatMap encodeParameter).drop 4 =
          tail.flatMap encodeParameter := by
        simp [encodeParameter, encodeU2]
      rw [front]
      exact ih i h

theorem encode_parameter_order (parameters : List Parameter) (bytes : List UInt8) (i : Nat)
    (parameter : Parameter) (h : encode parameters = some bytes)
    (hParam : parameters[i]? = some parameter) :
    (bytes.drop (1 + 4 * i)).take 4 =
      encodeU2 parameter.nameIndex ++ encodeU2 parameter.accessFlags := by
  unfold encode at h
  cases hc : countByte parameters.length with
  | none => simp [hc] at h
  | some count =>
    simp [hc] at h
    subst bytes
    rw [Nat.add_comm, List.drop_succ_cons]
    exact entries_parameter_order parameters i parameter hParam

end ParserProofs.JVMMethodParameters
