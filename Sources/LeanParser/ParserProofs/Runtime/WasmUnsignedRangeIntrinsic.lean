import ParserProofs.WasmUnsignedRangeIntrinsic

namespace ParserProofs.Runtime.WasmUnsignedRangeIntrinsic

open ParserProofs.WasmUnsignedRangeIntrinsic

structure Input where
  bytes : ByteArray
  memberByteCount : Nat
  receiverTag : UInt8
  ownerComponentCount : Nat
  arity : Nat

structure Result where
  words : Array UInt64

private def decodeReceiver (tag : UInt8) (ownerComponentCount : Nat) (owner : ByteArray) :
    Option Receiver :=
  match tag with
  | 1 => some .uint
  | 2 => some .ubyte
  | 3 => some .ushort
  | 4 => some .ulong
  | 5 => (String.fromUTF8? owner).map (.nominal ownerComponentCount)
  | _ => none

-- @describe word
def run (input : Input) : Result :=
  let helper := do
    guard (input.memberByteCount <= input.bytes.size)
    let member ← String.fromUTF8? (input.bytes.extract 0 input.memberByteCount)
    let owner := input.bytes.extract input.memberByteCount input.bytes.size
    let receiver ← decodeReceiver input.receiverTag input.ownerComponentCount owner
    select receiver member input.arity
  ⟨helper.elim #[] fun name => name.toUTF8.data.map UInt8.toUInt64⟩

end ParserProofs.Runtime.WasmUnsignedRangeIntrinsic
