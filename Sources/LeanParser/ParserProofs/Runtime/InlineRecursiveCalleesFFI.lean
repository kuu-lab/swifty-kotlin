import ParserProofs.InlineRecursiveCallees

/-!
FFI wrapper for inline recursion reachability.

Input layout is `[nodeCount, rowCount, target..., rowCount, target..., ...]`.
Targets are node positions. Output is the ascending list of positions whose
node reaches a positive-length cycle.
-/

namespace ParserProofs.Runtime.InlineRecursiveCalleesFFI

open ParserProofs.InlineRecursiveCallees

@[extern "kswiftk_lean_word_plan_read_input"]
opaque ircReadInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
opaque ircWriteOutput (context : USize) (index value : UInt64) : IO Unit

private def ircWordAt (context : USize) (index : Nat) : Nat :=
  (ircReadInput context index.toUInt64).toNat

private def ircDecode (context : USize) (inputCount : Nat) : Option IRCGraph := do
  guard (inputCount ≥ 1)
  let nodeCount := ircWordAt context 0
  if nodeCount == 0 then
    guard (inputCount == 1)
    return #[]
  guard (nodeCount < inputCount)
  let mut cursor := 1
  let mut graph := Array.mkEmpty nodeCount
  for _ in [:nodeCount] do
    guard (cursor < inputCount)
    let degree := ircWordAt context cursor
    cursor := cursor + 1
    guard (degree ≤ inputCount - cursor)
    let mut targets : List Nat := []
    for _ in [:degree] do
      let target := ircWordAt context cursor
      guard (target < nodeCount)
      targets := target :: targets
      cursor := cursor + 1
    graph := graph.push targets.reverse
  guard (cursor == inputCount)
  return graph

@[export kswiftk_lean_inline_recursive_callees_compute]
def ircCompute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let failure : UInt64 := 18446744073709551615
  let count := inputCount.toNat
  let some graph := ircDecode context count | return failure
  let positions := ircRecursiveCallees graph
  let mut written : UInt64 := 0
  for position in positions do
    ircWriteOutput context written position.toUInt64
    written := written + 1
  return written

end ParserProofs.Runtime.InlineRecursiveCalleesFFI
