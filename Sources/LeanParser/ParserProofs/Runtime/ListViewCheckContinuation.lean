import ParserProofs.ListViewModificationChecks

namespace ParserProofs.Runtime.ListViewCheckContinuation

open ParserProofs.ListViewCheckContinuation

@[extern "kswiftk_lean_list_view_instruction_word"]
opaque readWord (context index : USize) (field : UInt8) : UInt64

private def readInstruction (context : USize) (offset : Nat) : Instruction :=
  let index := offset.toUSize
  let word := readWord context index 0
  let operand := (word >>> 8).toUInt32
  match word.toUInt8 with
  | 1 => .constant
  | 2 => .copy operand (readWord context index 1).toUInt32
  | 3 => .jumpIfNotNull operand
  | _ => .other

@[export kswiftk_lean_list_view_check_continuation_compute]
def compute (context count : USize) (thrown : UInt32) : USize :=
  (prefixLength (readInstruction context) count.toNat thrown).toUSize

end ParserProofs.Runtime.ListViewCheckContinuation
