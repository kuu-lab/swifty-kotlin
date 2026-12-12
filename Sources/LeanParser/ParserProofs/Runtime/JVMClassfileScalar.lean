import ParserProofs.JVMClassfileScalar

namespace ParserProofs.Runtime.JVMClassfileScalar

open ParserProofs.JVMClassfileScalar

structure Input where
  width : UInt64
  value : UInt64

structure Result where
  count : UInt64
  b0 : UInt64
  b1 : UInt64
  b2 : UInt64
  b3 : UInt64

-- @describe word
def run (input : Input) : Result :=
  let value := input.value.toNat
  if input.width = 2 then
    if h : value < 65536 then
      let (b0, b1) := u2 ⟨value, h⟩
      ⟨2, b0.val.toUInt64, b1.val.toUInt64, 0, 0⟩
    else ⟨0, 0, 0, 0, 0⟩
  else if input.width = 4 then
    if h : value < 4294967296 then
      let (b0, b1, b2, b3) := u4 ⟨value, h⟩
      ⟨4, b0.val.toUInt64, b1.val.toUInt64, b2.val.toUInt64, b3.val.toUInt64⟩
    else ⟨0, 0, 0, 0, 0⟩
  else ⟨0, 0, 0, 0, 0⟩

theorem run_accepts_exactly (input : Input) :
    (run input).count ≠ 0 ↔
      (input.width = 2 ∧ input.value.toNat < 65536) ∨
      (input.width = 4 ∧ input.value.toNat < 4294967296) := by
  by_cases h2 : input.width = 2 <;> by_cases h4 : input.width = 4
  · have : (2 : UInt64) = 4 := h2.symm.trans h4
    contradiction
  · by_cases hv : input.value.toNat < 65536 <;> simp [run, h2, h4, hv]
  · by_cases hv : input.value.toNat < 4294967296 <;> simp [run, h2, h4, hv]
  · simp [run, h2, h4]

end ParserProofs.Runtime.JVMClassfileScalar
