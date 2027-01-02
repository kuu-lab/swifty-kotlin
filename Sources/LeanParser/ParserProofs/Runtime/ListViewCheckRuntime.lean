import ParserProofs.ListViewModificationChecks

set_option warningAsError true

section

/- Original module: ListViewCheckContinuation. -/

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

-- @describe borrowedQueryScan ParserProofs.Runtime.ListViewCheckContinuation.compute ParserProofs.Runtime.ListViewCheckContinuation.readWord
@[export kswiftk_lean_list_view_check_continuation_compute]
def compute (context count : USize) (thrown : UInt32) : USize :=
  (prefixLength (readInstruction context) count.toNat thrown).toUSize

end ParserProofs.Runtime.ListViewCheckContinuation

end

section

/- Original module: ListViewCheckTargetsFFI. -/

namespace ParserProofs.Runtime.ListViewMemberCheck

structure Input where
  bytes : ByteArray
  ownerByteCount : UInt64

structure Result where
  valid : Bool
  needsCheck : Bool

-- @describe word ParserProofs.Runtime.ListViewMemberCheck.run
def run (input : Input) : Result := Id.run do
  let split := input.ownerByteCount.toNat
  if split > input.bytes.size then
    return ⟨false, false⟩
  let some owner := String.fromUTF8? (input.bytes.extract 0 split)
    | return ⟨false, false⟩
  let some member := String.fromUTF8? (input.bytes.extract split input.bytes.size)
    | return ⟨false, false⟩
  return ⟨true, ParserProofs.ListViewCheckTargets.memberNeedsCheck owner member⟩

end ParserProofs.Runtime.ListViewMemberCheck

namespace ParserProofs.Runtime.ListViewABINameCheck

structure Input where
  bytes : ByteArray
  isBridge : Bool

structure Result where
  valid : Bool
  needsCheck : Bool

-- @describe word ParserProofs.Runtime.ListViewABINameCheck.run
def run (input : Input) : Result := Id.run do
  let some name := String.fromUTF8? input.bytes
    | return ⟨false, false⟩
  return ⟨true, if input.isBridge then
    ParserProofs.ListViewCheckTargets.bridgeChecksItself name
  else ParserProofs.ListViewCheckTargets.argumentNeedsCheck name⟩

end ParserProofs.Runtime.ListViewABINameCheck

end
