import ParserProofs.ClassRefReceiverNullability

namespace ParserProofs.Runtime.ClassRefReceiverNullabilityFFI

open ParserProofs.ClassRefReceiverNullability

@[extern "kswiftk_lean_word_plan_read_input"]
opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

private def decode (read : Nat → Nat) (wordCount : Nat) : Option (Bool × Bool × Array Node) := do
  guard (wordCount ≥ 3)
  let stable := read 0
  let flowNonNull := read 1
  let nodeCount := read 2
  guard (stable ≤ 1 && flowNonNull ≤ 1 && nodeCount > 0 && nodeCount ≤ (wordCount - 3) / 3)
  let mut nodes := Array.mkEmpty nodeCount
  let mut cursor := 3
  for _ in [:nodeCount] do
    guard (cursor + 3 ≤ wordCount)
    let kind := read cursor
    let nullable := read (cursor + 1)
    let dependencyCount := read (cursor + 2)
    cursor := cursor + 3
    guard (nullable ≤ 1 && dependencyCount ≤ wordCount - cursor)
    let mut edges := []
    for _ in [:dependencyCount] do
      let edge := read cursor
      guard (edge < nodeCount)
      edges := edge :: edges
      cursor := cursor + 1
    let node ← match kind with
      | 0 => do
        guard (edges.isEmpty)
        pure (.leaf (nullable == 1))
      | 1 => pure (.parameter (nullable == 1) edges.reverse)
      | 2 => do
        guard (nullable == 0)
        pure (.intersection edges.reverse)
      | _ => none
    nodes := nodes.push node
  guard (cursor == wordCount)
  return (stable == 1, flowNonNull == 1, nodes)

-- Input: [stable, flowNonNull, nodeCount, ...nodes], with the root at index 0.
-- Each node is [kind, nullable, dependencyCount, ...dependencyIndices].
@[export kswiftk_lean_class_ref_receiver_nullability_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let some (stable, flowNonNull, nodes) :=
      decode (fun index => (readInput context index.toUInt64).toNat) inputCount.toNat
    | return 18446744073709551615
  writeOutput context 0 (if canBeNull nodes stable flowNonNull then 1 else 0)
  return 1

end ParserProofs.Runtime.ClassRefReceiverNullabilityFFI
