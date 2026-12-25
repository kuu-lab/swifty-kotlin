import ParserProofs.JVMNominalTypeValidationPlans

namespace ParserProofs.Runtime.JVMJavaAncestry

structure ScanInput where
  edges : Array UInt64
  nodeCount : UInt64

structure ScanResult where
  masks : Array UInt64

-- @describe word
def run (input : ScanInput) : ScanResult := Id.run do
  let count := input.nodeCount.toNat
  if count < 4 || input.edges.size % 2 != 0 then return ⟨#[]⟩
  let mut children : Array (List Nat) := Array.replicate count []
  for edge in [:input.edges.size / 2] do
    let parent := input.edges[2 * edge]!.toNat
    let child := input.edges[2 * edge + 1]!.toNat
    if parent >= count || child >= count then return ⟨#[]⟩
    children := children.set! parent (child :: children[parent]!)
  return ⟨ParserProofs.JVMJavaAncestry.classify children⟩

end ParserProofs.Runtime.JVMJavaAncestry
