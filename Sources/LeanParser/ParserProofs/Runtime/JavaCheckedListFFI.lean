import ParserProofs.CoroutineGC

namespace ParserProofs.Runtime.JavaCheckedListFFI

@[extern "kswiftk_lean_java_checked_list_read"]
opaque readWord (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_java_checked_list_arity"]
opaque liftedArity (context index : USize) : UInt64

/- Input is [node count, rows...], where each row contains a child count followed
   by child indices in Swift push order. Node zero is the original argument. -/
private def decode (context : USize) (inputCount : Nat) : Option CoroutineReachability.Graph := do
  guard (inputCount > 0)
  let nodeCount := (readWord context 0).toNat
  guard (nodeCount > 0 && nodeCount < inputCount)
  let mut graph := Array.mkEmpty nodeCount
  let mut offset := 1
  for _ in [:nodeCount] do
    guard (offset < inputCount)
    let childCount := (readWord context offset.toUInt64).toNat
    offset := offset + 1
    guard (childCount ≤ inputCount - offset)
    let mut children := []
    for _ in [:childCount] do
      let child := (readWord context offset.toUInt64).toNat
      guard (child < nodeCount)
      children := child :: children
      offset := offset + 1
    graph := graph.push children
  guard (offset == inputCount)
  return graph

-- @describe borrowedMultiQueryScan ParserProofs.Runtime.JavaCheckedListFFI.compute ParserProofs.Runtime.JavaCheckedListFFI.readWord ParserProofs.Runtime.JavaCheckedListFFI.liftedArity
@[export kswiftk_lean_java_checked_list_compute]
def compute (context : USize) (inputCount : UInt64) : UInt64 := Id.run do
  let some graph := decode context inputCount.toNat | return 18446744073709551615
  let some selected := CoroutineReachability.firstDepthFirstMatch graph
    (fun node => liftedArity context node.toUSize == 1) | return 0
  return (selected + 1).toUInt64

end ParserProofs.Runtime.JavaCheckedListFFI
