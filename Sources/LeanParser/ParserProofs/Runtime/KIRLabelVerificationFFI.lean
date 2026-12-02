import ParserProofs.KIRLabelVerification

set_option warningAsError true

namespace ParserProofs.Runtime.KIRLabelVerificationFFI

open ParserProofs.KIRLabelVerification

@[extern "kswiftk_lean_word_plan_read_input"]
opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

@[export kswiftk_lean_kir_label_verify_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  -- Header: inline-only flag, failure budget. Rows: instruction ID, kind, Int32 bits.
  let count := inputCount.toNat
  let invalid : UInt64 := 0xffffffffffffffff
  if count < 2 || (count - 2) % 3 != 0 then return invalid
  let inlineOnly := readInput context 0
  if inlineOnly > 1 then return invalid
  let budget := (readInput context 1).toNat
  let mut instructions : List Instruction := []
  for row in [:((count - 2) / 3)] do
    let offset := UInt64.ofNat (2 + row * 3)
    let id := (readInput context offset).toNat
    let kind ← match readInput context (offset + 1) with
      | 0 => pure Kind.label
      | 1 => pure Kind.jump
      | 2 => pure Kind.conditionalJump
      | _ => return invalid
    let target := readInput context (offset + 2)
    if target > 0xffffffff then return invalid
    instructions := ⟨id, kind, target.toUInt32.toInt32⟩ :: instructions
  let failures := verify instructions.reverse (inlineOnly == 1) budget
  for (id, index) in failures.zipIdx do
    writeOutput context (UInt64.ofNat index) (UInt64.ofNat id)
  return UInt64.ofNat failures.length

end ParserProofs.Runtime.KIRLabelVerificationFFI
