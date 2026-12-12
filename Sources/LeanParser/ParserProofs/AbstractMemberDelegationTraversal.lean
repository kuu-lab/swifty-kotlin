import Std.Data.HashSet

namespace ParserProofs.AbstractMemberDelegationTraversal

structure Node where
  kind : UInt8
  supertypes : Array UInt64
  delegatedInterfaces : Array UInt64
  deriving Inhabited

structure Graph where
  rootClass : UInt64
  nodes : Array (Option Node)
  deriving Inhabited

structure Plan where
  delegatedPairs : Array UInt64
  delegatedNominals : Array UInt64
  deriving Inhabited

private def classLike (kind : UInt8) : Bool := kind == 1
private def interfaceKind (kind : UInt8) : Bool := kind == 2

private def nodeAt (graph : Graph) (symbol : UInt64) : Option Node :=
  graph.nodes[symbol.toNat]?.getD none

/-- Collect direct and inherited delegation pairs in the same LIFO order as
`unimplementedAbstractMembers`, skipping non-class supertypes and re-entries. -/
def delegatedPairs (graph : Graph) : Array UInt64 × Array UInt64 := Id.run do
  let mut pairs : Array UInt64 := #[]
  let mut delegatedQueue : Array UInt64 := #[]
  let mut classQueue : Array UInt64 := #[]
  let mut visited := Array.replicate graph.nodes.size false

  if graph.rootClass.toNat < graph.nodes.size then
    visited := visited.set! graph.rootClass.toNat true

  if let some root := nodeAt graph graph.rootClass then
    classQueue := root.supertypes
    for interface in root.delegatedInterfaces do
      pairs := pairs.push graph.rootClass |>.push interface
      delegatedQueue := delegatedQueue.push interface

  while !classQueue.isEmpty do
    let ancestor := classQueue.back?.getD 0
    classQueue := classQueue.pop
    if ancestor.toNat < graph.nodes.size then
      let index := ancestor.toNat
      if !(visited[index]?.getD false) then
        if let some node := nodeAt graph ancestor then
          if classLike node.kind then
            visited := visited.set! index true
            for interface in node.delegatedInterfaces do
              pairs := pairs.push ancestor |>.push interface
              delegatedQueue := delegatedQueue.push interface
            classQueue := classQueue.append node.supertypes

  return (pairs, delegatedQueue)

/-- Follow interface supertypes from delegated interfaces, retaining each
nominal once so diamonds and malformed cycles terminate. -/
def delegatedNominals (graph : Graph) (delegatedQueue : Array UInt64) : Array UInt64 := Id.run do
  let mut pending := delegatedQueue
  let mut visited : Std.HashSet UInt64 := {}
  let mut nominals : Array UInt64 := #[]
  while !pending.isEmpty do
    let interface := pending.back?.getD 0
    pending := pending.pop
    if !visited.contains interface then
      visited := visited.insert interface
      nominals := nominals.push interface
      if let some node := nodeAt graph interface then
        for supertype in node.supertypes do
          if let some superNode := nodeAt graph supertype then
            if interfaceKind superNode.kind then
              pending := pending.push supertype
  return nominals

def plan (graph : Graph) : Plan :=
  let (pairs, delegatedQueue) := delegatedPairs graph
  { delegatedPairs := pairs, delegatedNominals := delegatedNominals graph delegatedQueue }

end ParserProofs.AbstractMemberDelegationTraversal
