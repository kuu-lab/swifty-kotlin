import ParserProofs.ClassInitializationAndFlowPlans

namespace ParserProofs.Runtime.SupertypeCompanionInit

open ParserProofs.SupertypeCompanionInit

structure ScanInput where
  words : Array UInt64
  anyIndex : UInt64
  nodeCount : UInt64

structure ScanResult where
  valid : UInt8
  order : Array UInt64

private def decode (input : ScanInput) : Option Graph := do
  let count := input.nodeCount.toNat
  guard (count ≤ input.words.size / 4)
  let mut graph := #[]
  let mut cursor := 0
  for _ in [:count] do
    guard (cursor + 4 ≤ input.words.size)
    let kind ← match input.words[cursor]! with
      | 0 => some Kind.other
      | 1 => some Kind.classLike
      | 2 => some Kind.interface
      | _ => none
    let companion := input.words[cursor + 1]!
    let memberCount := input.words[cursor + 2]!.toNat
    let supertypeCount := input.words[cursor + 3]!.toNat
    let memberStart := cursor + 4
    let supertypeStart := memberStart + memberCount
    cursor := supertypeStart + supertypeCount
    guard (cursor ≤ input.words.size && companion ≤ 1)
    let members := input.words.extract memberStart supertypeStart
    let supertypes := input.words.extract supertypeStart cursor
    guard (members.all (· ≤ 1) && supertypes.all (·.toNat < count))
    graph := graph.push ⟨kind, companion == 1, members.toList.map (· == 1),
      supertypes.toList.map UInt64.toNat⟩
  guard (cursor == input.words.size)
  return graph

-- @describe word
def run (input : ScanInput) : ScanResult :=
  match decode input with
  | none => ⟨0, #[]⟩
  | some graph => ⟨1, ((plan graph input.anyIndex.toNat).map UInt64.ofNat).toArray⟩

end ParserProofs.Runtime.SupertypeCompanionInit
