import ParserProofs.WasmRuntimeShimPlanning

namespace ParserProofs.Runtime.WasmReceiverShim

structure Input where
  bytes : ByteArray
  memberSize : Nat
  ownerComponents : Nat
  arity : Nat

structure Result where
  words : Array UInt64

-- @describe word
def run (input : Input) : Result :=
  let helper := do
    guard (input.ownerComponents == 2 && input.memberSize <= input.bytes.size)
    let member ← String.fromUTF8? (input.bytes.extract 0 input.memberSize)
    let owner ← String.fromUTF8? (input.bytes.extract input.memberSize input.bytes.size)
    ParserProofs.WasmReceiverShim.select owner member input.arity
  ⟨helper.elim #[] fun name => name.toUTF8.data.map UInt8.toUInt64⟩

end ParserProofs.Runtime.WasmReceiverShim
