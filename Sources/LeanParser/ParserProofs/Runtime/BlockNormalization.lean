/-
Record-shaped block normalization plan for the generated scan binding.
Input words are the instruction kind bytes; the entry plan is emitted in
the trailing array. An empty plan (count zero) is reported with valid = 0
to match the original nil-on-empty contract.
-/
import ParserProofs.BlockNormalization

namespace ParserProofs.Runtime.BlockNormalization

structure Input where
  words : Array UInt64

structure Result where
  valid : UInt64
  entries : Array UInt64

private def decodeKind (byte : UInt64) : ParserProofs.BlockNormalization.InstructionKind :=
  match byte.toNat with
  | 0 => .beginBlock
  | 1 => .endBlock
  | 2 => .returnUnit
  | 3 => .returnValue
  | _ => .other

-- @describe word
def run (input : Input) : Result :=
  let kinds := input.words.toList.map decodeKind
  let plan := ParserProofs.BlockNormalization.outputEntries kinds
  if plan.isEmpty then
    ⟨0, #[]⟩
  else
    ⟨1, (plan.map UInt64.ofNat).toArray⟩

end ParserProofs.Runtime.BlockNormalization
