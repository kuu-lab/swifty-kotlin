import ParserProofs.OverrideDefaultProvider

set_option warningAsError true

namespace ParserProofs.Runtime.OverrideDefaultProviderFFI

@[extern "kswiftk_lean_override_default_provider_read_input"]
opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_override_default_provider_write_output"]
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

def decodeNodesInto (remaining : Nat) (cells : List UInt64) (acc : List NodeData) : Option (List NodeData) :=
  match remaining with
  | 0 => some acc.reverse
  | steps + 1 =>
    match cells with
    | flags :: countCell :: rest =>
      let candidateCount := countCell.toNat
      if rest.length < candidateCount then
        none
      else
        let candidates := (rest.take candidateCount).map UInt64.toNat
        decodeNodesInto steps (rest.drop candidateCount) (({
          hasDefault := flags &&& 1 != 0
          isOverride := flags &&& 2 != 0
          candidates := candidates
        } : NodeData) :: acc)
    | _ => none
termination_by remaining

def decodeNodes (nodeCount : Nat) (cells : List UInt64) : Option (List NodeData) :=
  decodeNodesInto nodeCount cells []

def run (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let values ← readValues context inputCount.toNat
  if inputCount.toNat < 2 then
    return (18446744073709551615 : UInt64)
  let nodeCount := (values.getD 0 0).toNat
  let rootCount := (values.getD 1 0).toNat
  if values.length < 2 + rootCount then
    return (18446744073709551615 : UInt64)
  let roots := ((values.drop 2).take rootCount).map UInt64.toNat
  let cells := values.drop (2 + rootCount)
  match decodeNodes nodeCount cells with
  | none => return (18446744073709551615 : UInt64)
  | some nodes =>
    if nodes.length != nodeCount then
      return (18446744073709551615 : UInt64)
    let candOf := fun node =>
      match nodes.getD node { hasDefault := false, isOverride := false, candidates := [] } with
      | data => data.candidates
    let hasDefault := fun node => (nodes.getD node { hasDefault := false, isOverride := false, candidates := [] }).hasDefault
    let isOverride := fun node => (nodes.getD node { hasDefault := false, isOverride := false, candidates := [] }).isOverride
    let resolution := roots.map fun root =>
      match ParserProofs.resolveDefaultProvider candOf hasDefault isOverride nodeCount root with
      | some hit => UInt64.ofNat hit
      | none => (18446744073709551615 : UInt64)
    writeAll context resolution

@[export kswiftk_lean_override_default_provider_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 :=
  run context inputCount

end ParserProofs.Runtime.OverrideDefaultProviderFFI
