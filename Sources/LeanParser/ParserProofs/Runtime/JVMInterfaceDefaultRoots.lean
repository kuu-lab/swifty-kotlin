import ParserProofs.JVMInterfaceDefaultForwarders

namespace ParserProofs.Runtime.JVMInterfaceDefaultRoots

structure ScanInput where
  strictSubtypes : Array UInt64
  count : UInt64

structure ScanResult where
  indices : Array UInt64

-- @describe word
def run (input : ScanInput) : ScanResult :=
  if input.strictSubtypes.size == input.count.toNat * input.count.toNat then
    ⟨JVMInterfaceDefaultForwarders.mostSpecific input.strictSubtypes input.count.toNat⟩
  else ⟨#[]⟩

end ParserProofs.Runtime.JVMInterfaceDefaultRoots
