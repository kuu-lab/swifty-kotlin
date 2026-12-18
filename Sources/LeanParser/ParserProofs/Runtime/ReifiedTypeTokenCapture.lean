import ParserProofs.ReifiedTypeTokenCapture

namespace ParserProofs.Runtime.ReifiedTypeTokenCapture

open ParserProofs.ReifiedTypeTokenCapture

private def decodeTypeShape : UInt64 → Option TypeShape
  | 0 => some .other
  | 1 => some .typeParameter
  | 2 => some .classType
  | 3 => some .functionType
  | 4 => some .kClassType
  | 5 => some .intersection
  | _ => none

private def decodeEdgeShape : UInt64 → Option EdgeShape
  | 0 => some .invariant
  | 1 => some .out
  | 2 => some .in
  | 3 => some .star
  | 4 => some .contextReceiver
  | 5 => some .receiver
  | 6 => some .parameter
  | 7 => some .result
  | 8 => some .kClassArgument
  | 9 => some .intersectionMember
  | _ => none

private def validEdgeShape (node : TypeShape) (edge : EdgeShape) : Bool :=
  match node, edge with
  | .classType, .invariant | .classType, .out | .classType, .in | .classType, .star => true
  | .functionType, .contextReceiver | .functionType, .receiver
  | .functionType, .parameter | .functionType, .result => true
  | .kClassType, .kClassArgument => true
  | .intersection, .intersectionMember => true
  | _, _ => false

private def readRoots (words : Array UInt64) (rootCount nodeCount : Nat) :
    Option (List Nat × Nat) := do
  guard (rootCount ≤ words.size - 2)
  let mut roots := []
  let mut cursor := 2
  for _ in [:rootCount] do
    let root := (words.getD cursor 0).toNat
    guard (root < nodeCount)
    roots := root :: roots
    cursor := cursor + 1
  return (roots.reverse, cursor)

private def readNodes (words : Array UInt64) (cursor nodeCount : Nat) :
    Option (Array TypeNode × Nat) := do
  let mut nodes := #[]
  let mut next := cursor
  for _ in [:nodeCount] do
    guard (next ≤ words.size && 4 ≤ words.size - next)
    let some shape := decodeTypeShape (words.getD next 0) | none
    let symbol := words.getD (next + 1) 0
    guard (symbol ≤ 4294967295)
    let reified := words.getD (next + 2) 0
    guard (reified ≤ 1)
    let edgeCount := (words.getD (next + 3) 0).toNat
    next := next + 4
    guard (next ≤ words.size && edgeCount * 2 ≤ words.size - next)
    let mut edges := #[]
    for _ in [:edgeCount] do
      let some edgeShape := decodeEdgeShape (words.getD next 0) | none
      guard (validEdgeShape shape edgeShape)
      let targetWord := words.getD (next + 1) 0
      let target :=
        if targetWord == 18446744073709551615 then
          none
        else
          some targetWord.toNat
      match target with
      | none => guard (edgeShape == .star)
      | some index => guard (edgeShape != .star && index < nodeCount)
      edges := edges.push ⟨edgeShape, target⟩
      next := next + 2
    if shape == .other || shape == .typeParameter then
      guard (edges.isEmpty)
    nodes := nodes.push {
      shape,
      symbol := symbol.toUInt32,
      reified := reified != 0,
      edges
    }
  return (nodes, next)

def run (words : Array UInt64) : Option (Array UInt32) := do
  guard (words.size ≥ 2)
  let rootCount := (words.getD 0 0).toNat
  let nodeCount := (words.getD 1 0).toNat
  if rootCount == 0 then
    guard (words.size == 2)
    return #[]
  guard (nodeCount > 0)
  let some (roots, afterRoots) := readRoots words rootCount nodeCount | none
  let some (nodes, afterNodes) := readNodes words afterRoots nodeCount | none
  guard (afterNodes == words.size)
  return collect nodes roots

end ParserProofs.Runtime.ReifiedTypeTokenCapture
