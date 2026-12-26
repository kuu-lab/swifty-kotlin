import BackendProofs.WasmRuntimeShimPlanning

namespace ParserProofs.Runtime.WasmRangeBoxType

structure ScanInput where
  helper : ByteArray

structure ScanResult where
  bytes : Array UInt64

-- @describe word ParserProofs.Runtime.WasmRangeBoxType.run
def run (input : ScanInput) : ScanResult :=
  let helper := (String.fromUTF8? input.helper).getD ""
  let name := ParserProofs.WasmRangeBoxType.classify helper
  ⟨name.toUTF8.data.map UInt8.toUInt64⟩

end ParserProofs.Runtime.WasmRangeBoxType

namespace ParserProofs.Runtime.WasmReceiverShim

structure Input where
  bytes : ByteArray
  memberSize : Nat
  ownerComponents : Nat
  arity : Nat

structure Result where
  words : Array UInt64

-- @describe word ParserProofs.Runtime.WasmReceiverShim.run
def run (input : Input) : Result :=
  let helper := do
    guard (input.ownerComponents == 2 && input.memberSize <= input.bytes.size)
    let member ← String.fromUTF8? (input.bytes.extract 0 input.memberSize)
    let owner ← String.fromUTF8? (input.bytes.extract input.memberSize input.bytes.size)
    ParserProofs.WasmReceiverShim.select owner member input.arity
  ⟨helper.elim #[] fun name => name.toUTF8.data.map UInt8.toUInt64⟩

end ParserProofs.Runtime.WasmReceiverShim

namespace ParserProofs.Runtime.WasmStringShim

structure Input where
  bytes : ByteArray
  arity : Nat
  isChar : Bool

structure Result where
  words : Array UInt64

-- @describe word ParserProofs.Runtime.WasmStringShim.run
def run (input : Input) : Result :=
  let helper := (String.fromUTF8? input.bytes).bind fun name =>
    ParserProofs.WasmStringShim.select name input.arity input.isChar
  ⟨helper.elim #[] fun name => name.toUTF8.data.map UInt8.toUInt64⟩

end ParserProofs.Runtime.WasmStringShim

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

-- @describe word ParserProofs.Runtime.WasmUnsignedRangeIntrinsic.run
def run (input : Input) : Result :=
  let helper := do
    guard (input.memberByteCount <= input.bytes.size)
    let member ← String.fromUTF8? (input.bytes.extract 0 input.memberByteCount)
    let owner := input.bytes.extract input.memberByteCount input.bytes.size
    let receiver ← decodeReceiver input.receiverTag input.ownerComponentCount owner
    select receiver member input.arity
  ⟨helper.elim #[] fun name => name.toUTF8.data.map UInt8.toUInt64⟩

end ParserProofs.Runtime.WasmUnsignedRangeIntrinsic
