import ParserProofs.OverrideDefaultProvider
import ParserProofs.Runtime.LeanBatch

set_option warningAsError true

namespace ParserProofs.Runtime.OverrideDefaultProviderFFI

structure NodeData where
  hasDefault : Bool
  isOverride : Bool
  candidates : List Nat

def decodeNodes (nodeCount remaining : Nat) (cells : Array UInt64) (cursor : Nat)
    (acc : List NodeData) : Option (List NodeData) :=
  match remaining with
  | 0 => if cursor == cells.size then some acc.reverse else none
  | steps + 1 =>
    if cursor + 2 ≤ cells.size then
      let flags := cells.getD cursor 0
      let countCell := cells.getD (cursor + 1) 0
      let candidateCount := countCell.toNat
      let candidateStart := cursor + 2
      if candidateCount ≤ cells.size - candidateStart then
        let candidates := (List.range candidateCount).map fun index =>
          (cells.getD (candidateStart + index) 0).toNat
        if candidates.all (· < nodeCount) then
          decodeNodes nodeCount steps cells (candidateStart + candidateCount) (({
            hasDefault := flags &&& 1 != 0
            isOverride := flags &&& 2 != 0
            candidates := candidates
          } : NodeData) :: acc)
        else
          none
      else
        none
    else
      none
termination_by remaining

@[export kswiftk_lean_override_default_provider_compute]
def compute (context inputCount : USize) : IO Unit := do
  let nodeCount := (← LeanBatch.read context 0).toNat
  let rootCount := (← LeanBatch.read context 1).toNat
  if inputCount.toNat < 2 + rootCount + 2 * nodeCount then
    throw (IO.userError "Truncated override default provider graph")
  let mut roots := []
  for index in [2:2 + rootCount] do
    let root := (← LeanBatch.read context index.toUSize).toNat
    if root >= nodeCount then
      throw (IO.userError "Override default provider root out of bounds")
    roots := root :: roots
  let mut cells := #[]
  for index in [2 + rootCount:inputCount.toNat] do
    cells := cells.push (← LeanBatch.read context index.toUSize)
  let some nodes := decodeNodes nodeCount nodeCount cells 0 []
    | throw (IO.userError "Invalid override default provider nodes")
  let nodeArray := nodes.toArray
  let nodeAt (node : Nat) := nodeArray.getD node { hasDefault := false, isOverride := false, candidates := [] }
  let candOf := fun node => (nodeAt node).candidates
  let hasDefault := fun node => (nodeAt node).hasDefault
  let isOverride := fun node => (nodeAt node).isOverride
  for root in roots.reverse do
    let result := ParserProofs.resolveDefaultProvider candOf hasDefault isOverride nodeCount root
    LeanBatch.append context (result.map UInt64.ofNat |>.getD (UInt64.ofNat (UInt64.size - 1)))

end ParserProofs.Runtime.OverrideDefaultProviderFFI
