import ParserProofs.JVMMethodParameters

namespace ParserProofs.Runtime.JVMBootstrapMethods

structure ScanInput where
  -- Each method is a handle, an untruncated count, then that many argument indices.
  entries : Array UInt64
  methodCount : UInt64

inductive Status where
  | encoded
  | tooManyMethods
  | tooManyArguments
  | malformed
  deriving BEq, Repr

structure ScanResult where
  status : Status
  bytes : Array UInt64
  deriving BEq, Repr

private def appendU2 (bytes : Array UInt64) (value : UInt64) : Array UInt64 :=
  (JVMMethodParameters.encodeU2 value.toUInt16).foldl (fun acc b => acc.push b.toUInt64) bytes

-- @describe word
def run (input : ScanInput) : ScanResult := Id.run do
  if input.methodCount > 65535 then return ⟨.tooManyMethods, #[]⟩
  let mut bytes := appendU2 #[] input.methodCount
  let mut cursor := 0
  for _ in [:input.methodCount.toNat] do
    let some handle := input.entries[cursor]? | return ⟨.malformed, #[]⟩
    let some count := input.entries[cursor + 1]? | return ⟨.malformed, #[]⟩
    if handle > 65535 then return ⟨.malformed, #[]⟩
    if count > 65535 then return ⟨.tooManyArguments, #[]⟩
    bytes := appendU2 (appendU2 bytes handle) count
    cursor := cursor + 2
    for _ in [:count.toNat] do
      let some arg := input.entries[cursor]? | return ⟨.malformed, #[]⟩
      if arg > 65535 then return ⟨.malformed, #[]⟩
      bytes := appendU2 bytes arg
      cursor := cursor + 1
  if cursor != input.entries.size then return ⟨.malformed, #[]⟩
  return ⟨.encoded, bytes⟩

end ParserProofs.Runtime.JVMBootstrapMethods
