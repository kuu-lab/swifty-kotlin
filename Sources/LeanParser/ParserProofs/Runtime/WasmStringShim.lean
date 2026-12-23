import ParserProofs.WasmRuntimeShimPlanning

namespace ParserProofs.Runtime.WasmStringShim

structure Input where
  bytes : ByteArray
  arity : Nat
  isChar : Bool

structure Result where
  words : Array UInt64

-- @describe word
def run (input : Input) : Result :=
  let helper := (String.fromUTF8? input.bytes).bind fun name =>
    ParserProofs.WasmStringShim.select name input.arity input.isChar
  ⟨helper.elim #[] fun name => name.toUTF8.data.map UInt8.toUInt64⟩

end ParserProofs.Runtime.WasmStringShim
