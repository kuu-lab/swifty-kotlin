import ParserProofs.CoroutineReachability

namespace ParserProofs.Runtime.CoroutineReachabilityFFI

@[extern "kswiftk_lean_word_plan_read_input"]
opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit



-- The first word is the block count, followed by each row's length and successor IDs.
private def readGraph (context : USize) (inputCount : Nat) : Option CoroutineReachability.Graph := do
  guard (inputCount > 0)
  let blockCount := (readInput context 0).toNat
  guard (blockCount < inputCount)
  let mut graph := Array.mkEmpty blockCount
  let mut cursor := 1
  for _ in [:blockCount] do
    guard (cursor < inputCount)
    let count := (readInput context cursor.toUInt64).toNat
    cursor := cursor + 1
    guard (count ≤ inputCount - cursor)
    let mut row := []
    for _ in [:count] do
      let target := (readInput context cursor.toUInt64).toNat
      guard (target < blockCount)
      row := target :: row
      cursor := cursor + 1
    graph := graph.push row.reverse
  guard (cursor = inputCount)
  return graph

@[export kswiftk_lean_coroutine_reachability_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let some graph := readGraph context inputCount.toNat | return (18446744073709551615 : UInt64)
  let mut index := 0
  for block in CoroutineReachability.blockOrder graph do
    writeOutput context index block.toUInt64
    index := index + 1
  return index

end ParserProofs.Runtime.CoroutineReachabilityFFI
