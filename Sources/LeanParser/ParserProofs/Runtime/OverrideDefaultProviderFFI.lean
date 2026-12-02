import ParserProofs.OverrideDefaultProvider
import ParserProofs.Runtime.LeanBatch

set_option warningAsError true

namespace ParserProofs.Runtime.OverrideDefaultProviderFFI

@[extern "kswiftk_lean_word_buffer_read"]
opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_buffer_write"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

def readValues (context : USize) (count : Nat) : IO (List UInt64) := do
  let mut values := []
  for index in List.range count do
    values := readInput context (UInt64.ofNat index) :: values
  return values.reverse

def writeAll (context : USize) (values : List UInt64) : IO UInt64 := do
  for pair in values.zipIdx do
    writeOutput context (UInt64.ofNat pair.2) pair.1
  return UInt64.ofNat values.length

structure NodeData where
  hasDefault : Bool
  isOverride : Bool
  candidates : List Nat

def decodeNodes (nodeCount remaining : Nat) (cells : List UInt64)
    (acc : List NodeData) : Option (List NodeData) :=
  match remaining with
  | 0 => if cells.isEmpty then some acc.reverse else none
  | steps + 1 =>
    match cells with
    | flags :: countCell :: rest =>
      let candidateCount := countCell.toNat
      if rest.length < candidateCount then
        none
      else
        let candidates := (rest.take candidateCount).map UInt64.toNat
        if candidates.all (· < nodeCount) then
          decodeNodes nodeCount steps (rest.drop candidateCount) (({
            hasDefault := flags &&& 1 != 0
            isOverride := flags &&& 2 != 0
            candidates := candidates
          } : NodeData) :: acc)
        else
          none
    | _ => none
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
  let mut cells := []
  for index in [2 + rootCount:inputCount.toNat] do
    cells := (← LeanBatch.read context index.toUSize) :: cells
  let some nodes := decodeNodes nodeCount nodeCount cells.reverse []
    | throw (IO.userError "Invalid override default provider nodes")
  let nodeAt (node : Nat) := nodes.getD node { hasDefault := false, isOverride := false, candidates := [] }
  let candOf := fun node => (nodeAt node).candidates
  let hasDefault := fun node => (nodeAt node).hasDefault
  let isOverride := fun node => (nodeAt node).isOverride
  for root in roots.reverse do
    let result := ParserProofs.resolveDefaultProvider candOf hasDefault isOverride nodeCount root
    LeanBatch.append context (result.map UInt64.ofNat |>.getD (UInt64.ofNat (UInt64.size - 1)))

end ParserProofs.Runtime.OverrideDefaultProviderFFI
