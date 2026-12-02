set_option warningAsError true

namespace ParserProofs.JVMBranchPatch

inductive Width where
  | short
  | wide
deriving DecidableEq

def Width.bytes : Width → Nat
  | .short => 2
  | .wide => 4

def Width.signBit : Width → Int
  | .short => 32768
  | .wide => 2147483648

abbrev Width.fits (width : Width) (delta : Int) : Prop :=
  -width.signBit ≤ delta ∧ delta < width.signBit

def relativeOffset (opcodePC targetPC : Nat) : Int :=
  (targetPC : Int) - (opcodePC : Int)

/-- The unsigned value of the big-endian operand written after the opcode. -/
def encode (width : Width) (delta : Int) : Nat :=
  (if delta < 0 then delta + 2 * width.signBit else delta).toNat

def decode (width : Width) (operand : Nat) : Int :=
  if (operand : Int) < width.signBit then operand else (operand : Int) - 2 * width.signBit

def bigEndianBytes : Nat → Nat → List Nat
  | 0, _ => []
  | count + 1, operand =>
    let place := 256 ^ count
    operand / place :: bigEndianBytes count (operand % place)

def readBigEndian : List Nat → Nat
  | [] => 0
  | byte :: rest => byte * 256 ^ rest.length + readBigEndian rest

theorem bigEndianBytes_length (count operand : Nat) :
    (bigEndianBytes count operand).length = count := by
  induction count generalizing operand with
  | zero => rfl
  | succ count ih => simp [bigEndianBytes, ih]

theorem readBigEndian_bytes (count operand : Nat) (fits : operand < 256 ^ count) :
    readBigEndian (bigEndianBytes count operand) = operand := by
  induction count generalizing operand with
  | zero =>
    simp [bigEndianBytes, readBigEndian]
    omega
  | succ count ih =>
    simp only [bigEndianBytes, readBigEndian, bigEndianBytes_length]
    rw [ih _ (Nat.mod_lt _ (Nat.pow_pos (by decide)))]
    simpa [Nat.mul_comm] using Nat.div_add_mod operand (256 ^ count)

def plan (width : Width) (codeSize opcodePC : Nat) (target : Option Nat) : Option Nat := do
  let targetPC ← target
  let delta := relativeOffset opcodePC targetPC
  if opcodePC + 1 + width.bytes ≤ codeSize ∧ targetPC < codeSize ∧ width.fits delta then
    some (encode width delta)
  else
    none

theorem encode_range (width : Width) (delta : Int) (fits : width.fits delta) :
    encode width delta < 256 ^ width.bytes := by
  cases width <;> simp [Width.fits, Width.signBit] at fits <;>
    simp [encode, Width.bytes, Width.signBit] <;> split <;> omega

theorem decode_encode (width : Width) (delta : Int) (fits : width.fits delta) :
    decode width (encode width delta) = delta := by
  cases width <;> simp [Width.fits, Width.signBit] at fits <;>
    simp [decode, encode, Width.signBit] <;> split <;> split <;> omega

theorem wide_fits_in_method (codeSize opcodePC targetPC : Nat)
    (size : codeSize ≤ 65535) (source : opcodePC < codeSize) (target : targetPC < codeSize) :
    Width.wide.fits (relativeOffset opcodePC targetPC) := by
  simp [Width.fits, Width.signBit, relativeOffset]
  omega

theorem plan_missing (width : Width) (codeSize opcodePC : Nat) :
    plan width codeSize opcodePC none = none := rfl

theorem plan_some_iff (width : Width) (codeSize opcodePC targetPC operand : Nat) :
    plan width codeSize opcodePC (some targetPC) = some operand ↔
      opcodePC + 1 + width.bytes ≤ codeSize ∧ targetPC < codeSize ∧
      width.fits (relativeOffset opcodePC targetPC) ∧
      operand = encode width (relativeOffset opcodePC targetPC) := by
  change (if _ then _ else _) = _ ↔ _
  split
  · rename_i valid
    simp only [Option.some.injEq]
    exact ⟨fun eq => ⟨valid.1, valid.2.1, valid.2.2, eq.symm⟩, fun h => h.2.2.2.symm⟩
  · rename_i invalid
    constructor
    · intro impossible
      contradiction
    · intro h
      exact (invalid ⟨h.1, h.2.1, h.2.2.1⟩).elim

theorem plan_reaches_target (width : Width) (codeSize opcodePC targetPC operand : Nat)
    (planned : plan width codeSize opcodePC (some targetPC) = some operand) :
    opcodePC + 1 + width.bytes ≤ codeSize ∧ targetPC < codeSize ∧
    operand < 256 ^ width.bytes ∧
    (opcodePC : Int) + decode width (readBigEndian (bigEndianBytes width.bytes operand)) = targetPC := by
  obtain ⟨source, target, fits, rfl⟩ := (plan_some_iff ..).mp planned
  have range := encode_range width _ fits
  refine ⟨source, target, range, ?_⟩
  rw [readBigEndian_bytes _ _ range, decode_encode width _ fits]
  unfold relativeOffset
  omega

end ParserProofs.JVMBranchPatch
