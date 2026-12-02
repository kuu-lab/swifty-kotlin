import ParserProofs.JVMConstantPool

namespace ParserProofs.Runtime.JVMConstantPoolFFI

/-- Zero signals overflow. Otherwise the low 16 bits carry the index and the
high bits carry the number of slots to append (zero for reuse). -/
@[export kswiftk_lean_jvm_constant_pool_place]
def compute (occupied existing : UInt16) (tag : UInt8) : UInt32 :=
  let hit := if existing == 0 then none else some existing.toNat
  match JVMConstantPool.place occupied.toNat hit tag with
  | .full => 0
  | .reuse index => UInt32.ofNat index
  | .insert index slots => (UInt32.ofNat slots <<< 16) ||| UInt32.ofNat index

end ParserProofs.Runtime.JVMConstantPoolFFI
