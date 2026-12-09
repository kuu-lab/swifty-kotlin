import ParserProofs.ImportedNominalLayoutValidation

namespace ParserProofs.Runtime.ImportedNominalLayoutValidation

open ParserProofs.ImportedNominalLayoutValidation
open ParserProofs.JSONRPCFrame (ByteInput)

structure Input where
  bytes : ByteArray
  kind : UInt64
  maximum : UInt64

structure Result where
  valid : UInt64
  accepted : UInt64

-- @describe word
def run (input : Input) : Result :=
  let bytes := ByteInput.ofArray input.bytes
  let maximum := input.maximum.toNat
  if input.kind == 0 then
    ⟨1, if validIndex bytes 0 bytes.size maximum then 1 else 0⟩
  else if input.kind == 1 then
    ⟨1, if validateSlots bytes false maximum then 1 else 0⟩
  else if input.kind == 2 then
    ⟨1, if validateSlots bytes true maximum then 1 else 0⟩
  else
    ⟨0, 0⟩

end ParserProofs.Runtime.ImportedNominalLayoutValidation
