import ParserProofs.AbstractMemberDelegationTraversal

namespace ParserProofs.Runtime.AbstractMemberDelegationTraversalScan

structure Input where
  values : Array UInt64
  rootClass : UInt64
  symbolCount : UInt64

structure Result where
  valid : UInt8
  pairCount : UInt64
  values : Array UInt64

private def nodeAt (nodes : Array (Option AbstractMemberDelegationTraversal.Node))
    (symbol : UInt64) : Option AbstractMemberDelegationTraversal.Node :=
  nodes[symbol.toNat]?.getD none

private def decodeRows (values : Array UInt64) (remaining cursor : Nat)
    (nodes : Array (Option AbstractMemberDelegationTraversal.Node)) :
    Option (Array (Option AbstractMemberDelegationTraversal.Node) × Nat) := Id.run do
  let mut currentNodes := nodes
  let mut currentCursor := cursor
  for _ in [:remaining] do
    if currentCursor > values.size || values.size - currentCursor < 3 then
      return none
    let symbol := values[currentCursor]!
    let kind := values[currentCursor + 1]!.toUInt8
    let superCount := values[currentCursor + 2]!.toNat
    let superStart := currentCursor + 3
    if symbol.toNat >= currentNodes.size || superCount > values.size - superStart then
      return none
    let superEnd := superStart + superCount
    if superEnd >= values.size then return none
    let delegatedCount := values[superEnd]!.toNat
    let delegatedStart := superEnd + 1
    if delegatedCount > values.size - delegatedStart then return none
    match currentNodes[symbol.toNat]?.getD none with
    | some _ => return none
    | none => pure ()
    let node := AbstractMemberDelegationTraversal.Node.mk
      kind (values.extract superStart superEnd) (values.extract delegatedStart (delegatedStart + delegatedCount))
    currentNodes := currentNodes.set! symbol.toNat (some node)
    currentCursor := delegatedStart + delegatedCount
  return some (currentNodes, currentCursor)

-- @describe word
def run (input : Input) : Result := Id.run do
  let values := input.values
  let symbolCount := input.symbolCount.toNat
  if values.isEmpty || symbolCount == 0 || input.rootClass.toNat >= symbolCount then
    return ⟨0, 0, #[]⟩
  let recordCount := values[0]!.toNat
  if recordCount > values.size then return ⟨0, 0, #[]⟩
  let nodes := Array.replicate symbolCount (none : Option AbstractMemberDelegationTraversal.Node)
  let some (nodes, cursor) := decodeRows values recordCount 1 nodes
    | return ⟨0, 0, #[]⟩
  if cursor != values.size then return ⟨0, 0, #[]⟩
  let graph : AbstractMemberDelegationTraversal.Graph := ⟨input.rootClass, nodes⟩
  let some root := nodeAt nodes input.rootClass
    | return ⟨0, 0, #[]⟩
  if root.kind != 1 then return ⟨0, 0, #[]⟩

  let result := AbstractMemberDelegationTraversal.plan graph
  let pairCount := result.delegatedPairs.size / 2
  ⟨1, UInt64.ofNat pairCount, result.delegatedPairs ++ result.delegatedNominals⟩

end ParserProofs.Runtime.AbstractMemberDelegationTraversalScan
