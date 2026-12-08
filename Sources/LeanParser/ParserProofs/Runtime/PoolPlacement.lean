import ParserProofs.JVMConstantPool

namespace ParserProofs.Runtime.PoolPlacement

structure Request where
  occupied : UInt16
  existing : UInt16
  tag : UInt8

structure Result where
  index : UInt16
  slots : UInt8

-- @describe scalar
def run (request : Request) : Result :=
  let hit := if request.existing == 0 then none else some request.existing.toNat
  match inline (ParserProofs.JVMConstantPool.place request.occupied.toNat hit request.tag) with
  | .full => ⟨0, 0⟩
  | .reuse index => ⟨index.toUInt16, 0⟩
  | .insert index slots => ⟨index.toUInt16, slots.toUInt8⟩

end ParserProofs.Runtime.PoolPlacement
